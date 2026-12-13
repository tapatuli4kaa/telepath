import Foundation
import CryptoKit
import SwiftSignalKit

/// A badge shown with a person's name: a custom emoji, before the name or after it.
public struct TelepathBadge: Equatable, Codable {
    public enum Placement: String, Codable {
        /// Before the name.
        case left
        /// After the name, beside the Premium status.
        case right
    }

    public let customEmojiFileId: Int64
    public let placement: Placement
    public let title: String?
    // optional so that answers cached before it decode.
    private let desc: Bool?

    /// whether the owner chose this badge's title for their profile ("my badges").
    public var isDescription: Bool {
        return self.desc ?? false
    }

    public init(customEmojiFileId: Int64, placement: Placement, title: String?, isDescription: Bool = false) {
        self.customEmojiFileId = customEmojiFileId
        self.placement = placement
        self.title = title
        self.desc = isDescription ? true : nil
    }
}

/// Telepath's badges, granted on the owner's server (tools/badges/telepath_badges.py).
///
/// The app asks about one person at a time, by a hash of their id, so the server never hands out a list. Every answer
/// is signed with the server's ed25519 key and checked here against the public key below: an answer that does not
/// verify, is about someone else or has expired is thrown away, so nobody but the server's owner can make a badge
/// appear. Answers are kept in memory and on disk until they expire (a few days), and asked for again after six hours.
public final class TelepathBadgeStore {
    public static let shared = TelepathBadgeStore()

    private static let lookupPath = "/v1/badge/"
    private static let publicKeyBase64 = "218anCLmf2sccA8+D363vzeSw++PXQD1tbuqw7Mv3ek="
    private static let keyPrefix = "telepath-badge-v1:"
    private static let refreshInterval: Double = 6.0 * 60.0 * 60.0

    private struct Entry: Codable {
        var badges: [TelepathBadge]
        var expires: Double
        var fetched: Double
    }

    private struct Payload: Decodable {
        struct Item: Decodable {
            let emoji: String
            let placement: String?
            let title: String?
            let desc: Bool?
        }
        let v: Int
        let key: String
        let exp: Double
        let items: [Item]
    }

    private struct Answer: Decodable {
        let payload: String
        let sig: String
    }

    private let lock = NSLock()
    private var entries: [Int64: Entry] = [:]
    private var pending = Set<Int64>()
    // internal: this device's copy of the account's own arrangement (`TelepathBadgeArrangement.swift`) announces through it too.
    let updatedPipe = ValuePipe<Int64>()
    private let cacheUrl: URL?
    private let session: URLSession

    /// The id of a person whose badges changed.
    public var updated: Signal<Int64, NoError> {
        return self.updatedPipe.signal()
    }

    private var flagsDisposable: Disposable?
    private var shownFlags: (Bool, Bool) = (true, true)

    private init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15.0
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        self.session = URLSession(configuration: configuration)

        self.cacheUrl = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("telepath-badges.json")
        if let cacheUrl = self.cacheUrl, let data = try? Data(contentsOf: cacheUrl), let stored = try? JSONDecoder().decode([String: Entry].self, from: data) {
            let now = Date().timeIntervalSince1970
            for (key, entry) in stored {
                if let userId = Int64(key), entry.expires > now {
                    self.entries[userId] = entry
                }
            }
        }
        // The badge switches redraw every badge shown: `updated` names each id this store knows.
        self.shownFlags = (TelepathFlags.showBadges, TelepathFlags.badgeParticles)
        self.flagsDisposable = (TelepathFlags.updated |> deliverOnMainQueue).start(next: { [weak self] _ in
            guard let self else {
                return
            }
            let flags = (TelepathFlags.showBadges, TelepathFlags.badgeParticles)
            if flags == self.shownFlags {
                return
            }
            self.shownFlags = flags
            self.lock.lock()
            let userIds = Array(self.entries.keys)
            self.lock.unlock()
            for userId in userIds {
                self.updatedPipe.putNext(userId)
            }
        })
    }

    /// The badges known for `userId` as they are shown: as the server sent them (which applies an owner's arrangement),
    /// with this device's copy of the arrangement laid over them for the account's own id, so an edit on the "my badges"
    /// page shows at once (`TelepathOwnBadgeArrangement`). nil until they have been asked for. Asks the server when they
    /// are missing or stale.
    public func badges(userId: Int64) -> [TelepathBadge]? {
        guard let badges = self.serverBadges(userId: userId) else {
            return nil
        }
        return TelepathOwnBadgeArrangementStorage.shared.arranged(badges: badges, userId: userId)
    }

    /// Asks the server about `userId` again now, keeping what is shown until the answer comes (through `updated` when it
    /// differs): after the account's own arrangement was saved.
    public func reload(userId: Int64) {
        self.request(userId: userId)
    }

    /// The badges known for `userId` as the server sent them, before any arrangement; nil until they have been asked for.
    /// Asks the server when they are missing or stale.
    public func serverBadges(userId: Int64) -> [TelepathBadge]? {
        // Turned off in the appearance settings: none, and nothing is fetched.
        if !TelepathFlags.showBadges {
            return nil
        }
        let now = Date().timeIntervalSince1970
        self.lock.lock()
        let entry = self.entries[userId]
        let isFresh = entry.flatMap { $0.expires > now && now - $0.fetched < TelepathBadgeStore.refreshInterval } ?? false
        self.lock.unlock()
        if !isFresh {
            self.request(userId: userId)
        }
        if let entry, entry.expires > now {
            return entry.badges
        }
        return nil
    }

    /// Forgets every stored answer, on disk too, and asks again about everyone it knew. Badges on screen stay until the
    /// new answers arrive, which then come out through `updated` (a revoked badge as an empty list).
    public func reload() {
        self.lock.lock()
        let userIds = Array(self.entries.keys)
        self.entries.removeAll()
        self.lock.unlock()
        if let cacheUrl = self.cacheUrl {
            try? FileManager.default.removeItem(at: cacheUrl)
        }
        for userId in userIds {
            self.request(userId: userId)
        }
    }

    private func request(userId: Int64) {
        self.lock.lock()
        if self.pending.contains(userId) {
            self.lock.unlock()
            return
        }
        self.pending.insert(userId)
        self.lock.unlock()

        let key = TelepathBadgeStore.lookupKey(userId: userId)
        guard let request = TelepathServerClient.request(path: TelepathBadgeStore.lookupPath + key, method: "GET") else {
            self.lock.lock()
            self.pending.remove(userId)
            self.lock.unlock()
            return
        }
        let task = self.session.dataTask(with: request, completionHandler: { [weak self] data, response, _ in
            guard let self else {
                return
            }
            var badges: [TelepathBadge]?
            var expires: Double = 0.0
            if let data, let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200, let verified = TelepathBadgeStore.verify(data: data, key: key) {
                badges = verified.badges
                expires = verified.expires
            }
            self.lock.lock()
            self.pending.remove(userId)
            var changed = false
            if let badges {
                changed = self.entries[userId]?.badges != badges
                self.entries[userId] = Entry(badges: badges, expires: expires, fetched: Date().timeIntervalSince1970)
            }
            let snapshot = self.entries
            self.lock.unlock()
            if badges != nil {
                self.store(snapshot)
            }
            if changed {
                Queue.mainQueue().async {
                    self.updatedPipe.putNext(userId)
                }
            }
        })
        task.resume()
    }

    private func store(_ entries: [Int64: Entry]) {
        guard let cacheUrl = self.cacheUrl else {
            return
        }
        var stored: [String: Entry] = [:]
        for (userId, entry) in entries {
            stored["\(userId)"] = entry
        }
        if let data = try? JSONEncoder().encode(stored) {
            try? data.write(to: cacheUrl, options: [.atomic])
        }
    }

    private static func lookupKey(userId: Int64) -> String {
        let digest = SHA256.hash(data: Data((TelepathBadgeStore.keyPrefix + "\(userId)").utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// The answer's badges when its signature checks out, it is about `key` and it has not expired.
    private static func verify(data: Data, key: String) -> (badges: [TelepathBadge], expires: Double)? {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data), let payloadData = Data(base64Encoded: answer.payload), let signature = Data(base64Encoded: answer.sig) else {
            return nil
        }
        guard let publicKeyData = Data(base64Encoded: TelepathBadgeStore.publicKeyBase64), let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKeyData) else {
            return nil
        }
        guard publicKey.isValidSignature(signature, for: payloadData) else {
            return nil
        }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: payloadData), payload.v == 1, payload.key == key, payload.exp > Date().timeIntervalSince1970 else {
            return nil
        }
        var badges: [TelepathBadge] = []
        for item in payload.items.prefix(6) {
            guard let fileId = Int64(item.emoji), fileId > 0 else {
                continue
            }
            let placement = item.placement.flatMap(TelepathBadge.Placement.init(rawValue:)) ?? .right
            badges.append(TelepathBadge(customEmojiFileId: fileId, placement: placement, title: item.title, isDescription: item.desc ?? false))
        }
        return (badges, payload.exp)
    }
}

public extension TelepathBadgeStore {
    /// The id a peer's badges are stored under: a user's own id (not a bot's), a channel's or supergroup's in the bot API's
    /// form (-100…), which no user id can take. Nil for anyone else.
    static func badgeId(peer: EnginePeer?) -> Int64? {
        switch peer {
        case let .user(user):
            // A forward's hidden author is a stand-in user outside the cloud's namespace.
            guard user.botInfo == nil, user.id.namespace == Namespaces.Peer.CloudUser else {
                return nil
            }
            return user.id.id._internalGetInt64Value()
        case let .channel(channel):
            guard channel.id.namespace == Namespaces.Peer.CloudChannel else {
                return nil
            }
            return -1000000000000 - channel.id.id._internalGetInt64Value()
        default:
            return nil
        }
    }
}
