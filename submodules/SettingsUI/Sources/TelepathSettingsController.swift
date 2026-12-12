import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
import ItemListUI
import PresentationDataUtils
import AccountContext

private final class TelepathSettingsControllerArguments {
    let toggle: (TelepathSettingsToggle, Bool) -> Void

    init(toggle: @escaping (TelepathSettingsToggle, Bool) -> Void) {
        self.toggle = toggle
    }
}

private enum TelepathSettingsToggle: Equatable {
    case peerIds
    case messageSeconds
    case forwardDates
    case joinDates
}

private struct TelepathSettingsState: Equatable {
    var showPeerIds: Bool
    var showMessageSeconds: Bool
    var showForwardDates: Bool
    var showJoinDates: Bool

    static func current() -> TelepathSettingsState {
        return TelepathSettingsState(showPeerIds: TelepathSettings.showPeerIds, showMessageSeconds: TelepathSettings.showMessageSeconds, showForwardDates: TelepathSettings.showForwardDates, showJoinDates: TelepathSettings.showJoinDates)
    }
}

private enum TelepathSettingsEntry: ItemListNodeEntry {
    case header(Int32, Int32, String)
    case toggle(Int32, Int32, String, TelepathSettingsToggle, Bool)
    case info(Int32, Int32, String)

    var section: ItemListSectionId {
        switch self {
        case let .header(_, section, _), let .toggle(_, section, _, _, _), let .info(_, section, _):
            return section
        }
    }

    var stableId: Int32 {
        switch self {
        case let .header(id, _, _), let .toggle(id, _, _, _, _), let .info(id, _, _):
            return id
        }
    }

    static func ==(lhs: TelepathSettingsEntry, rhs: TelepathSettingsEntry) -> Bool {
        switch lhs {
        case let .header(lhsId, lhsSection, lhsText):
            if case let .header(rhsId, rhsSection, rhsText) = rhs, lhsId == rhsId, lhsSection == rhsSection, lhsText == rhsText {
                return true
            }
            return false
        case let .toggle(lhsId, lhsSection, lhsText, lhsToggle, lhsValue):
            if case let .toggle(rhsId, rhsSection, rhsText, rhsToggle, rhsValue) = rhs, lhsId == rhsId, lhsSection == rhsSection, lhsText == rhsText, lhsToggle == rhsToggle, lhsValue == rhsValue {
                return true
            }
            return false
        case let .info(lhsId, lhsSection, lhsText):
            if case let .info(rhsId, rhsSection, rhsText) = rhs, lhsId == rhsId, lhsSection == rhsSection, lhsText == rhsText {
                return true
            }
            return false
        }
    }

    static func <(lhs: TelepathSettingsEntry, rhs: TelepathSettingsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! TelepathSettingsControllerArguments
        switch self {
        case let .header(_, _, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .toggle(_, _, text, toggle, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: text, value: value, sectionId: self.section, style: .blocks, updated: { updatedValue in
                arguments.toggle(toggle, updatedValue)
            })
        case let .info(_, _, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

private func telepathSettingsEntries(state: TelepathSettingsState, strings: TelepathStrings) -> [TelepathSettingsEntry] {
    var entries: [TelepathSettingsEntry] = []

    entries.append(.header(0, 0, strings.settingsProfilesHeader))
    entries.append(.toggle(1, 0, strings.settingsShowIds, .peerIds, state.showPeerIds))
    entries.append(.info(2, 0, strings.settingsShowIdsInfo))

    entries.append(.header(10, 1, strings.settingsMessagesHeader))
    entries.append(.toggle(11, 1, strings.settingsMessageSeconds, .messageSeconds, state.showMessageSeconds))
    entries.append(.toggle(12, 1, strings.settingsForwardDates, .forwardDates, state.showForwardDates))
    entries.append(.info(13, 1, strings.settingsForwardDatesInfo))

    entries.append(.header(20, 2, strings.settingsGroupsHeader))
    entries.append(.toggle(21, 2, strings.settingsJoinDates, .joinDates, state.showJoinDates))
    entries.append(.info(22, 2, strings.settingsJoinDatesInfo))

    let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
    let build = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? ""
    entries.append(.info(30, 3, strings.settingsVersion(version, build)))

    return entries
}

public func telepathSettingsController(context: AccountContext) -> ViewController {
    let statePromise = ValuePromise(TelepathSettingsState.current(), ignoreRepeated: true)

    let arguments = TelepathSettingsControllerArguments(toggle: { toggle, value in
        switch toggle {
        case .peerIds:
            TelepathSettings.showPeerIds = value
        case .messageSeconds:
            TelepathSettings.showMessageSeconds = value
        case .forwardDates:
            TelepathSettings.showForwardDates = value
        case .joinDates:
            TelepathSettings.showJoinDates = value
        }
        statePromise.set(TelepathSettingsState.current())
    })

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, statePromise.get())
    |> map { presentationData, state -> (ItemListControllerState, (ItemListNodeState, TelepathSettingsControllerArguments)) in
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(TelepathStrings(presentationData.strings).settingsTitle), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: telepathSettingsEntries(state: state, strings: TelepathStrings(presentationData.strings)), style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    return ItemListController(context: context, state: signal)
}
