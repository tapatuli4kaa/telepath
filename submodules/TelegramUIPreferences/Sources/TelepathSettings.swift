import Foundation
import TelegramCore

/// Telepath client options. They live in the app's own user defaults: every reader is in the main app, and a missing
/// value reads as the default, so nothing has to be migrated or synced.
public enum TelepathSettings {
    private static let showPeerIdsKey = "telepath.showPeerIds"
    private static let showMessageSecondsKey = "telepath.showMessageSeconds"
    private static let showJoinDatesKey = "telepath.showJoinDates"
    private static let showForwardDatesKey = "telepath.showForwardDates"

    private static func bool(_ key: String, defaultValue: Bool) -> Bool {
        if let value = UserDefaults.standard.object(forKey: key) as? Bool {
            return value
        }
        return defaultValue
    }

    private static func store(_ value: Bool, _ key: String) {
        UserDefaults.standard.set(value, forKey: key)
    }

    /// IDs of users, bots, groups and channels in their profiles.
    public static var showPeerIds: Bool {
        get {
            return bool(showPeerIdsKey, defaultValue: true)
        }
        set {
            store(newValue, showPeerIdsKey)
        }
    }

    /// Seconds in the time of every message.
    public static var showMessageSeconds: Bool {
        get {
            return bool(showMessageSecondsKey, defaultValue: false)
        }
        set {
            store(newValue, showMessageSecondsKey)
        }
    }

    /// The date a member joined, in the member lists of groups and channels.
    public static var showJoinDates: Bool {
        get {
            return bool(showJoinDatesKey, defaultValue: true)
        }
        set {
            store(newValue, showJoinDatesKey)
        }
    }

    /// The date a forwarded message was originally written, next to its own time.
    public static var showForwardDates: Bool {
        get {
            return bool(showForwardDatesKey, defaultValue: true)
        }
        set {
            store(newValue, showForwardDatesKey)
        }
    }

    /// The ID in the form bots and the Bot API use: users as is, basic groups negative, channels and supergroups
    /// with the -100 prefix.
    public static func displayId(_ peerId: EnginePeer.Id) -> String {
        let value = peerId.id._internalGetInt64Value()
        if peerId.namespace == Namespaces.Peer.CloudChannel {
            return "-100\(value)"
        } else if peerId.namespace == Namespaces.Peer.CloudGroup {
            return "-\(value)"
        } else {
            return "\(value)"
        }
    }

    public static func dateString(_ timestamp: Int32, withTime: Bool, withSeconds: Bool = false) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        if withTime {
            formatter.dateFormat = withSeconds ? "dd.MM.yyyy HH:mm:ss" : "dd.MM.yyyy HH:mm"
        } else {
            formatter.dateFormat = "dd.MM.yyyy"
        }
        return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(timestamp)))
    }
}
