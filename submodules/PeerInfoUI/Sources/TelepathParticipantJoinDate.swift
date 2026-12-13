import Foundation
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
import TelegramStringFormatting

// Telepath: when a member joined the group or channel, for the line under the username in the admin and member rights
// screens ("joined 27.10.2026 at 3:25 PM"; a channel's says "subscribed"). Nil when join dates are off or unknown.
func telepathParticipantJoinedText(participant: ChannelParticipant?, channelPeer: EnginePeer?, presentationData: PresentationData) -> String? {
    guard TelepathSettings.showJoinDates, let participant, case let .member(_, invitedAt, _, _, _, _) = participant, invitedAt > 0 else {
        return nil
    }
    let telepathStrings = TelepathStrings(presentationData.strings)
    let dateString = telepathJoinDateShortString(strings: presentationData.strings, dateTimeFormat: presentationData.dateTimeFormat, timestamp: invitedAt)
    if case let .channel(channel) = channelPeer, case .broadcast = channel.info {
        return telepathStrings.subscribed(dateString)
    }
    return telepathStrings.joined(dateString)
}

// Telepath: the line under a member's name in those screens: the username, then the join date.
func telepathParticipantInfoLabel(peer: EnginePeer, joinedText: String?) -> String? {
    var lines: [String] = []
    if let username = peer.addressName, !username.isEmpty {
        lines.append("@\(username)")
    }
    if let joinedText {
        lines.append(joinedText)
    }
    return lines.isEmpty ? nil : lines.joined(separator: "\n")
}
