import Foundation
import CryptoKit
import Postbox
import SwiftSignalKit

/// what the badge server answers about the account's own arrangement.
public enum TelepathOwnBadgesResult {
    /// the arrangement the server keeps (hidden badges included), and every badge granted to the account, with titles.
    case success(TelepathOwnBadgeArrangement, granted: [TelepathBadge])
    /// the request did not get through, or the server did not accept it.
    case failed
    /// the server holds another key for the account (somebody else arranged its badges first).
    case otherDevice
}

/// the badge server's side of the "my badges" page: reading and writing the account's arrangement
/// (`TelepathOwnBadgeArrangement`), which the server then applies in the signed answers everyone gets.
///
/// every request is signed with the account's own ed25519 key, which each device of the account derives from the
/// account's access hash for itself: a secret telegram gives only to the account's own sessions (anybody else sees a
/// different access hash for it). so every device of an account signs with the same key and nobody else can make it.
/// the server binds the first key that arranges an account's badges to it.
public final class TelepathOwnBadges {
    public static let shared = TelepathOwnBadges()

    private static let ownPath = "/v1/own"

    private let session: URLSession

    private init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20.0
        self.session = URLSession(configuration: configuration)
    }

    /// the arrangement the server keeps for `account`.
    public func load(account: Account, completion: @escaping (TelepathOwnBadgesResult) -> Void) {
        self.send(account: account, op: "get", arrangement: nil, completion: completion)
    }

    /// writes `arrangement` for `account` and answers with what the server now keeps.
    public func save(account: Account, _ arrangement: TelepathOwnBadgeArrangement, completion: @escaping (TelepathOwnBadgesResult) -> Void) {
        self.send(account: account, op: "set", arrangement: arrangement, completion: completion)
    }

    /// binds the account's key on the server as soon as the account has badges, so that nobody can be first to bind
    /// another key for it: asked at every launch until the server has answered once (one small request, nothing when the
    /// account has no badges yet).
    public func bindIfNeeded(account: Account) {
        let userId = account.peerId.id._internalGetInt64Value()
        let flagKey = "telepath.badges.bound.\(userId)"
        if UserDefaults.standard.bool(forKey: flagKey) {
            return
        }
        self.send(account: account, op: "get", arrangement: nil, completion: { result in
            switch result {
            case .success, .otherDevice:
                // bound, or bound to another key (then only the server's owner can help): nothing more to do here.
                UserDefaults.standard.set(true, forKey: flagKey)
            case .failed:
                break
            }
        })
    }

    /// the account's key, or nil while its own user (with its access hash) is not known yet.
    private static func accountKey(userId: Int64, accessHash: Int64) -> Curve25519.Signing.PrivateKey? {
        let seed = SHA256.hash(data: Data("telepath-own-key-v1:\(userId):\(accessHash)".utf8))
        return try? Curve25519.Signing.PrivateKey(rawRepresentation: Data(seed))
    }

    private func send(account: Account, op: String, arrangement: TelepathOwnBadgeArrangement?, completion: @escaping (TelepathOwnBadgesResult) -> Void) {
        let peerId = account.peerId
        let _ = (account.postbox.transaction { transaction -> Int64? in
            return (transaction.getPeer(peerId) as? TelegramUser)?.accessHash?.value
        }).start(next: { [weak self] accessHash in
            guard let self else {
                return
            }
            let userId = peerId.id._internalGetInt64Value()
            guard let accessHash, accessHash != 0, let key = TelepathOwnBadges.accountKey(userId: userId, accessHash: accessHash) else {
                completion(.failed)
                return
            }
            self.send(key: key, userId: userId, op: op, arrangement: arrangement, completion: completion)
        })
    }

    private func send(key: Curve25519.Signing.PrivateKey, userId: Int64, op: String, arrangement: TelepathOwnBadgeArrangement?, completion: @escaping (TelepathOwnBadgesResult) -> Void) {
        var payload: [String: Any] = [
            "v": 1,
            "pub": key.publicKey.rawRepresentation.base64EncodedString(),
            "userId": userId,
            "ts": Int(Date().timeIntervalSince1970),
            "nonce": UUID().uuidString,
            "op": op
        ]
        if let arrangement {
            var encoded: [String: Any] = [
                "left": arrangement.left.map { "\($0)" },
                "right": arrangement.right.map { "\($0)" },
                "hidden": arrangement.hidden.map { "\($0)" }
            ]
            if let descriptionFileId = arrangement.descriptionFileId {
                encoded["desc"] = "\(descriptionFileId)"
            } else {
                encoded["desc"] = NSNull()
            }
            payload["arrangement"] = encoded
        }
        guard let payloadData = try? JSONSerialization.data(withJSONObject: payload, options: []), let signature = try? key.signature(for: payloadData) else {
            completion(.failed)
            return
        }
        let body: [String: Any] = [
            "payload": payloadData.base64EncodedString(),
            "sig": signature.base64EncodedString()
        ]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: body, options: []), let request = TelepathServerClient.request(path: TelepathOwnBadges.ownPath, method: "POST", body: bodyData) else {
            completion(.failed)
            return
        }
        let task = self.session.dataTask(with: request, completionHandler: { data, response, _ in
            guard let httpResponse = response as? HTTPURLResponse else {
                completion(.failed)
                return
            }
            if httpResponse.statusCode == 409 {
                completion(.otherDevice)
                return
            }
            guard httpResponse.statusCode == 200, let data, let result = TelepathOwnBadges.parse(data: data) else {
                completion(.failed)
                return
            }
            completion(result)
        })
        task.resume()
    }

    private struct Answer: Decodable {
        struct Item: Decodable {
            let emoji: String
            let placement: String?
            let title: String?
        }
        struct Arrangement: Decodable {
            let left: [String]?
            let right: [String]?
            let hidden: [String]?
            let desc: String?
        }
        let items: [Item]
        let arrangement: Arrangement?
    }

    private static func parse(data: Data) -> TelepathOwnBadgesResult? {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else {
            return nil
        }
        var granted: [TelepathBadge] = []
        for item in answer.items {
            guard let fileId = Int64(item.emoji), fileId > 0 else {
                continue
            }
            let placement = item.placement.flatMap(TelepathBadge.Placement.init(rawValue:)) ?? .right
            granted.append(TelepathBadge(customEmojiFileId: fileId, placement: placement, title: item.title))
        }
        let arrangement: TelepathOwnBadgeArrangement
        if let stored = answer.arrangement {
            func ids(_ values: [String]?) -> [Int64] {
                return (values ?? []).compactMap { Int64($0) }
            }
            arrangement = TelepathOwnBadgeArrangement(left: ids(stored.left), right: ids(stored.right), hidden: ids(stored.hidden), descriptionFileId: stored.desc.flatMap { Int64($0) }).normalized(badges: granted)
        } else {
            arrangement = TelepathOwnBadgeArrangement(badges: granted)
        }
        return .success(arrangement, granted: granted)
    }
}
