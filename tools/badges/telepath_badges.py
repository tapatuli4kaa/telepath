#!/usr/bin/env python3
"""telepath badges: a tiny signed lookup service, and the command that manages it.

the app asks for one person at a time: GET /v1/badge/<key>, where key is
sha256("telepath-badge-v1:" + user id) in hex. there is no listing endpoint, so
the server only ever answers about the person asked about, and nginx limits how
fast one address may ask. every answer is signed with an ed25519 key that never
leaves this server; the app carries only the public key, so nobody else can make
a badge appear, even by putting another server in the middle.

    telepath_badges.py serve                      run the service (systemd does this)
    telepath_badges.py keygen                     make the signing key, print the public key
    telepath_badges.py pubkey                     print the public key again
    telepath_badges.py add <user id> <emoji id> [--left] [--title TEXT]
    telepath_badges.py remove <user id> [emoji id]
    telepath_badges.py list

state lives in /var/lib/telepath-badges (badges.json, readable by root and the
service only) and the key in /etc/telepath-badges/signing.key.
"""
import argparse
import base64
import hashlib
import json
import os
import re
import shutil
import sys
import tempfile
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

DATA_DIR = os.environ.get("TELEPATH_BADGES_DATA", "/var/lib/telepath-badges")
KEY_PATH = os.environ.get("TELEPATH_BADGES_KEY", "/etc/telepath-badges/signing.key")
BADGES_PATH = os.path.join(DATA_DIR, "badges.json")
LISTEN = ("127.0.0.1", int(os.environ.get("TELEPATH_BADGES_PORT", "4590")))
KEY_PREFIX = "telepath-badge-v1:"
# how long an answer stays valid in the app; a removed badge disappears at the latest this long after removal.
ANSWER_TTL = 3 * 24 * 3600
MAX_ITEMS = 6
SERVICE_GROUP = "telepath-badges"
KEY_RE = re.compile(r"^[0-9a-f]{64}$")


def user_key(user_id):
    return hashlib.sha256((KEY_PREFIX + str(int(user_id))).encode()).hexdigest()


def load_badges():
    try:
        with open(BADGES_PATH, encoding="utf-8") as f:
            return json.load(f)
    except FileNotFoundError:
        return {"users": {}}


def save_badges(data):
    os.makedirs(DATA_DIR, mode=0o750, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=DATA_DIR, prefix=".badges-")
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=1, sort_keys=True)
    os.chmod(tmp, 0o640)
    try:
        shutil.chown(tmp, group=SERVICE_GROUP)  # readable by the service, no one else
    except (LookupError, PermissionError):
        pass
    os.replace(tmp, BADGES_PATH)


def load_key():
    with open(KEY_PATH, "rb") as f:
        return serialization.load_pem_private_key(f.read(), password=None)


def public_key_b64(key):
    raw = key.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)
    return base64.b64encode(raw).decode()


def signed_answer(key, lookup_key, items):
    payload = json.dumps({
        "v": 1,
        "key": lookup_key,
        "exp": int(time.time()) + ANSWER_TTL,
        "items": items,
    }, ensure_ascii=False, separators=(",", ":"), sort_keys=True).encode()
    return {
        "payload": base64.b64encode(payload).decode(),
        "sig": base64.b64encode(key.sign(payload)).decode(),
    }


class Index:
    """badges by lookup key, reloaded when the file changes."""

    def __init__(self):
        self.mtime = None
        self.by_key = {}

    def get(self, lookup_key):
        try:
            mtime = os.stat(BADGES_PATH).st_mtime
        except FileNotFoundError:
            mtime = None
        if mtime != self.mtime:
            self.mtime = mtime
            users = load_badges().get("users", {})
            self.by_key = {user_key(uid): entry.get("items", []) for uid, entry in users.items()}
        return self.by_key.get(lookup_key, [])


def serve():
    key = load_key()
    index = Index()

    class Handler(BaseHTTPRequestHandler):
        server_version = "telepath"
        sys_version = ""

        def log_message(self, *args):
            pass  # nginx logs requests; nothing about who asked is kept here

        def reply(self, code, body=None):
            data = json.dumps(body, separators=(",", ":")).encode() if body is not None else b""
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "public, max-age=3600" if code == 200 else "no-store")
            self.end_headers()
            self.wfile.write(data)

        def do_GET(self):
            parts = self.path.split("?", 1)[0].strip("/").split("/")
            if len(parts) == 3 and parts[0] == "v1" and parts[1] == "badge" and KEY_RE.match(parts[2]):
                self.reply(200, signed_answer(key, parts[2], index.get(parts[2])))
            else:
                self.reply(404)

    ThreadingHTTPServer(LISTEN, Handler).serve_forever()


def main():
    parser = argparse.ArgumentParser(description="telepath badges")
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("serve")
    sub.add_parser("keygen")
    sub.add_parser("pubkey")
    add = sub.add_parser("add")
    add.add_argument("user_id", type=int)
    add.add_argument("emoji_id", type=int, help="custom emoji document id")
    add.add_argument("--left", action="store_true", help="before the name instead of after it")
    add.add_argument("--title", default=None, help="shown when the badge is tapped")
    remove = sub.add_parser("remove")
    remove.add_argument("user_id", type=int)
    remove.add_argument("emoji_id", type=int, nargs="?")
    sub.add_parser("list")
    args = parser.parse_args()

    if args.command == "serve":
        serve()
    elif args.command == "keygen":
        if os.path.exists(KEY_PATH):
            sys.exit("a key already exists; a new one would invalidate every app build")
        os.makedirs(os.path.dirname(KEY_PATH), mode=0o750, exist_ok=True)
        key = Ed25519PrivateKey.generate()
        pem = key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption())
        fd = os.open(KEY_PATH, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o640)
        with os.fdopen(fd, "wb") as f:
            f.write(pem)
        print(public_key_b64(key))
    elif args.command == "pubkey":
        print(public_key_b64(load_key()))
    elif args.command == "add":
        data = load_badges()
        entry = data["users"].setdefault(str(args.user_id), {"items": []})
        items = [i for i in entry["items"] if i["emoji"] != str(args.emoji_id)]
        item = {"emoji": str(args.emoji_id), "placement": "left" if args.left else "right"}
        if args.title:
            item["title"] = args.title[:48]
        items.append(item)
        entry["items"] = items[-MAX_ITEMS:]
        save_badges(data)
        print("ok:", args.user_id, entry["items"])
    elif args.command == "remove":
        data = load_badges()
        entry = data["users"].get(str(args.user_id))
        if entry is None:
            sys.exit("no badges for this user")
        if args.emoji_id is None:
            del data["users"][str(args.user_id)]
        else:
            entry["items"] = [i for i in entry["items"] if i["emoji"] != str(args.emoji_id)]
            if not entry["items"]:
                del data["users"][str(args.user_id)]
        save_badges(data)
        print("ok")
    elif args.command == "list":
        for uid, entry in sorted(load_badges()["users"].items()):
            print(uid, json.dumps(entry["items"], ensure_ascii=False))


if __name__ == "__main__":
    main()
