import Foundation
import CryptoKit
import SwiftSignalKit

/// what the badge server answers about the account's own arrangement.
public enum TelepathOwnBadgesResult {
    /// the arrangement the server keeps (hidden badges included), and every badge granted to the account, with titles.
    case success(TelepathOwnBadgeArrangement, granted: [TelepathBadge])
    /// the request did not get through, or the server did not accept it.
    case failed
    /// the account's badges are arranged from another device, which the server binds them to.
    case otherDevice
}

/// the badge server's side of the "my badges" page: reading and writing the account's arrangement
/// (`TelepathOwnBadgeArrangement`), which the server then applies in the signed answers everyone gets.
///
/// the device proves itself with an ed25519 key it makes once and keeps; every request is signed with it, and the first
/// key that arranges an account's badges owns them (the server's owner can hand them to another device). the app only
/// ever asks about the account signed in on it.
public final class TelepathOwnBadges {
    public static let shared = TelepathOwnBadges()

    private static let devicePath = "/v1/own"
    private static let deviceKeyDefaultsKey = "telepath.badges.deviceKey"

    private let session: URLSession
    private let lock = NSLock()
    private var cachedDeviceKey: Curve25519.Signing.PrivateKey?

    private init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20.0
        self.session = URLSession(configuration: configuration)
    }

    /// the arrangement the server keeps for the account `userId`.
    public func load(userId: Int64, completion: @escaping (TelepathOwnBadgesResult) -> Void) {
        self.send(userId: userId, op: "get", arrangement: nil, completion: completion)
    }

    /// writes `arrangement` for the account `userId` and answers with what the server now keeps.
    public func save(userId: Int64, _ arrangement: TelepathOwnBadgeArrangement, completion: @escaping (TelepathOwnBadgesResult) -> Void) {
        self.send(userId: userId, op: "set", arrangement: arrangement, completion: completion)
    }

    private func deviceKey() -> Curve25519.Signing.PrivateKey {
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        if let cachedDeviceKey = self.cachedDeviceKey {
            return cachedDeviceKey
        }
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: TelepathOwnBadges.deviceKeyDefaultsKey), let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: data) {
            self.cachedDeviceKey = key
            return key
        }
        let key = Curve25519.Signing.PrivateKey()
        defaults.set(key.rawRepresentation, forKey: TelepathOwnBadges.deviceKeyDefaultsKey)
        self.cachedDeviceKey = key
        return key
    }

    private func send(userId: Int64, op: String, arrangement: TelepathOwnBadgeArrangement?, completion: @escaping (TelepathOwnBadgesResult) -> Void) {
        let key = self.deviceKey()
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
        guard let bodyData = try? JSONSerialization.data(withJSONObject: body, options: []), let request = TelepathServerClient.request(path: TelepathOwnBadges.devicePath, method: "POST", body: bodyData) else {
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
