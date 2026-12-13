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

"my badges": a person arranges the badges they were given (which side of the
name, the order, hidden ones, whose title the profile shows) from the app. the
app proves who it is through the telepath bot once: it makes a device key,
asks for a binding code (POST /v1/bind/begin), sends "/start <code>" to the
bot from the account, and the bot, which telegram tells who wrote, binds the
key to that account. after that every request is signed with the device key
(POST /v1/own). the bindings and arrangements live in own.json, written by the
service; the bot token is in /etc/telepath-badges/bot.token (no token: the
arranging part is off, lookups work as before).
"""
import argparse
import base64
import hashlib
import json
import os
import re
import secrets
import shutil
import sys
import tempfile
import threading
import time
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from cryptography.hazmat.primitives import serialization
from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey, Ed25519PublicKey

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
OWN_PATH = os.path.join(DATA_DIR, "own.json")
BOT_TOKEN_PATH = os.environ.get("TELEPATH_BADGES_BOT_TOKEN", "/etc/telepath-badges/bot.token")
BIND_TTL = 600
CLOCK_SKEW = 300
MAX_BODY = 8192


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
        self.by_user = {}
        self.lock = threading.Lock()

    def refresh(self):
        try:
            mtime = os.stat(BADGES_PATH).st_mtime
        except FileNotFoundError:
            mtime = None
        with self.lock:
            if mtime != self.mtime:
                self.mtime = mtime
                users = load_badges().get("users", {})
                self.by_user = {str(uid): entry.get("items", []) for uid, entry in users.items()}
                self.by_key = {user_key(uid): str(uid) for uid in users}

    def granted(self, user_id):
        self.refresh()
        return self.by_user.get(str(user_id), [])

    def get(self, lookup_key, own):
        self.refresh()
        uid = self.by_key.get(lookup_key)
        if uid is None:
            return []
        return arranged(self.by_user.get(uid, []), own.arrangement(uid))


def arranged(items, arrangement):
    """the granted items as their owner arranged them: the left ones, then the right ones, each in the owner's order,
    then any the owner has not placed yet, as granted; hidden ones left out, the chosen title's item marked "desc"."""
    if not arrangement:
        return list(items)
    by_id = {i["emoji"]: i for i in items}
    hidden = set(arrangement.get("hidden", []))
    result = []
    placed = set()
    for side in ("left", "right"):
        for emoji in arrangement.get(side, []):
            if emoji in by_id and emoji not in placed and emoji not in hidden:
                item = dict(by_id[emoji])
                item["placement"] = side
                result.append(item)
                placed.add(emoji)
    for item in items:
        if item["emoji"] not in placed and item["emoji"] not in hidden:
            result.append(dict(item))
    desc = arrangement.get("desc")
    if desc:
        for item in result:
            if item["emoji"] == desc and item.get("title"):
                item["desc"] = True
    return result


class Own:
    """device bindings and arrangements (own.json), and the binding codes waiting for the bot (memory only)."""

    def __init__(self):
        self.lock = threading.Lock()
        try:
            with open(OWN_PATH, encoding="utf-8") as f:
                data = json.load(f)
        except FileNotFoundError:
            data = {}
        self.devices = data.get("devices", {})
        self.arrangements = data.get("arrangements", {})
        self.pending = {}
        self.nonces = {}

    def save(self):
        data = {"devices": self.devices, "arrangements": self.arrangements}
        fd, tmp = tempfile.mkstemp(dir=DATA_DIR, prefix=".own-")
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=1, sort_keys=True)
        os.chmod(tmp, 0o600)
        os.replace(tmp, OWN_PATH)

    def arrangement(self, user_id):
        with self.lock:
            return self.arrangements.get(str(user_id))

    def begin(self, pub):
        now = time.time()
        with self.lock:
            for code in [c for c, p in self.pending.items() if now - p["created"] > BIND_TTL]:
                del self.pending[code]
            if len(self.pending) > 1000:
                return None
            code = "tp_" + secrets.token_urlsafe(24)
            self.pending[code] = {"pub": pub, "created": now, "user": None}
            return code

    def confirm(self, code, user_id):
        with self.lock:
            entry = self.pending.get(code)
            if entry is None or time.time() - entry["created"] > BIND_TTL:
                return False
            entry["user"] = str(user_id)
            self.devices[entry["pub"]] = str(user_id)
            self.save()
            return True

    def status(self, code):
        with self.lock:
            entry = self.pending.get(code)
            if entry is None or time.time() - entry["created"] > BIND_TTL:
                return None
            return entry["user"]

    def check(self, pub, ts, nonce):
        """the account a signed request's device is bound to, once per nonce and only while its time is fresh."""
        now = time.time()
        with self.lock:
            user = self.devices.get(pub)
            if user is None or abs(now - ts) > CLOCK_SKEW:
                return None
            for key in [k for k, t in self.nonces.items() if now - t > 2 * CLOCK_SKEW]:
                del self.nonces[key]
            if (pub, nonce) in self.nonces:
                return None
            self.nonces[(pub, nonce)] = now
            return user

    def store(self, user_id, arrangement):
        with self.lock:
            self.arrangements[str(user_id)] = arrangement
            self.save()


def clean_arrangement(raw, items):
    """the owner's arrangement with only their own badges, each once; None when it is not one."""
    if not isinstance(raw, dict):
        return None
    granted = {i["emoji"]: i for i in items}
    seen = set()
    result = {}
    for side in ("left", "right", "hidden"):
        values = raw.get(side, [])
        if not isinstance(values, list):
            return None
        cleaned = []
        for value in values:
            value = str(value)
            if value in granted and value not in seen:
                seen.add(value)
                cleaned.append(value)
        result[side] = cleaned
    desc = raw.get("desc")
    desc = str(desc) if desc is not None else None
    result["desc"] = desc if desc in granted and granted[desc].get("title") else None
    return result


class Bot:
    """the telepath bot: takes "/start <code>" from a person and binds the code's device key to them."""

    def __init__(self, token, own):
        self.token = token
        self.own = own
        self.username = None

    def call(self, method, params, timeout=10):
        data = urllib.parse.urlencode(params).encode()
        url = "https://api.telegram.org/bot%s/%s" % (self.token, method)
        with urllib.request.urlopen(url, data=data, timeout=timeout) as response:
            answer = json.load(response)
        if not answer.get("ok"):
            raise RuntimeError(answer.get("description", "telegram error"))
        return answer["result"]

    def run(self):
        offset = 0
        while True:
            try:
                if self.username is None:
                    self.username = self.call("getMe", {})["username"]
                updates = self.call("getUpdates", {"offset": offset, "timeout": 50, "allowed_updates": '["message"]'}, timeout=60)
                for update in updates:
                    offset = max(offset, update["update_id"] + 1)
                    self.handle(update.get("message") or {})
            except Exception as error:
                print("bot:", type(error).__name__, file=sys.stderr, flush=True)
                time.sleep(5)

    def handle(self, message):
        chat = message.get("chat") or {}
        sender = message.get("from") or {}
        text = message.get("text") or ""
        if chat.get("type") != "private" or sender.get("is_bot") or not sender.get("id"):
            return
        parts = text.split()
        if parts and parts[0] == "/start" and len(parts) > 1 and parts[1].startswith("tp_"):
            if self.own.confirm(parts[1], sender["id"]):
                reply = "устройство подключено. вернитесь в telepath: настройки ▸ оформление ▸ мои значки.\n\nthis device is connected; go back to telepath."
            else:
                reply = "код устарел. нажмите «подключить» в telepath ещё раз.\n\nthis code has expired; tap connect in telepath again."
        else:
            reply = "это бот telepath: через него приложение подтверждает, что настройки значков меняете именно вы.\n\nthis is telepath's bot: the app uses it to confirm that it is you who arranges your badges."
        try:
            self.call("sendMessage", {"chat_id": chat["id"], "text": reply})
        except Exception:
            pass


def serve():
    key = load_key()
    index = Index()
    own = Own()
    bot = None
    try:
        with open(BOT_TOKEN_PATH, encoding="utf-8") as f:
            token = f.read().strip()
        if token:
            bot = Bot(token, own)
            threading.Thread(target=bot.run, daemon=True).start()
    except FileNotFoundError:
        pass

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
                self.reply(200, signed_answer(key, parts[2], index.get(parts[2], own)))
            else:
                self.reply(404)

        def do_POST(self):
            path = self.path.split("?", 1)[0].strip("/")
            try:
                length = int(self.headers.get("Content-Length", "0"))
                if length <= 0 or length > MAX_BODY:
                    raise ValueError()
                body = json.loads(self.rfile.read(length))
                if not isinstance(body, dict):
                    raise ValueError()
            except ValueError:
                self.reply(400)
                return
            if path == "v1/bind/begin":
                if bot is None or bot.username is None:
                    self.reply(503)
                    return
                pub = body.get("pub")
                try:
                    if not isinstance(pub, str) or len(base64.b64decode(pub, validate=True)) != 32:
                        raise ValueError()
                except ValueError:
                    self.reply(400)
                    return
                code = own.begin(pub)
                if code is None:
                    self.reply(503)
                else:
                    self.reply(200, {"code": code, "bot": bot.username})
            elif path == "v1/bind/status":
                code = body.get("code")
                user = own.status(code) if isinstance(code, str) else None
                if user is None and (not isinstance(code, str) or code not in own.pending):
                    self.reply(404)
                else:
                    self.reply(200, {"state": "bound" if user else "pending", "userId": int(user) if user else None})
            elif path == "v1/own":
                self.own_request(body)
            else:
                self.reply(404)

        def own_request(self, body):
            try:
                payload_data = base64.b64decode(body["payload"], validate=True)
                signature = base64.b64decode(body["sig"], validate=True)
                payload = json.loads(payload_data)
                pub = payload["pub"]
                Ed25519PublicKey.from_public_bytes(base64.b64decode(pub, validate=True)).verify(signature, payload_data)
                ts = float(payload["ts"])
                nonce = str(payload["nonce"])[:64]
                op = payload["op"]
            except (KeyError, TypeError, ValueError, InvalidSignature):
                self.reply(403)
                return
            if payload.get("v") != 1:
                self.reply(400)
                return
            user = own.check(pub, ts, nonce)
            if user is None:
                self.reply(403)
                return
            items = index.granted(user)
            if op == "set":
                arrangement = clean_arrangement(payload.get("arrangement"), items)
                if arrangement is None:
                    self.reply(400)
                    return
                own.store(user, arrangement)
            elif op != "get":
                self.reply(400)
                return
            self.reply(200, {"userId": int(user), "items": items, "arrangement": own.arrangement(user)})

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
