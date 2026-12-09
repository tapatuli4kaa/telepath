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
    let openThemeEditor: () -> Void

    init(toggle: @escaping (TelepathSettingsToggle, Bool) -> Void, openThemeEditor: @escaping () -> Void) {
        self.toggle = toggle
        self.openThemeEditor = openThemeEditor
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
    case action(Int32, Int32, String)

    var section: ItemListSectionId {
        switch self {
        case let .header(_, section, _), let .toggle(_, section, _, _, _), let .info(_, section, _), let .action(_, section, _):
            return section
        }
    }

    var stableId: Int32 {
        switch self {
        case let .header(id, _, _), let .toggle(id, _, _, _, _), let .info(id, _, _), let .action(id, _, _):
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
        case let .action(lhsId, lhsSection, lhsText):
            if case let .action(rhsId, rhsSection, rhsText) = rhs, lhsId == rhsId, lhsSection == rhsSection, lhsText == rhsText {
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
        case let .action(_, _, text):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: text, label: "", sectionId: self.section, style: .blocks, action: {
                arguments.openThemeEditor()
            })
        }
    }
}

private func telepathSettingsEntries(state: TelepathSettingsState) -> [TelepathSettingsEntry] {
    var entries: [TelepathSettingsEntry] = []

    entries.append(.header(0, 0, "ПРОФИЛИ"))
    entries.append(.toggle(1, 0, "Показывать ID", .peerIds, state.showPeerIds))
    entries.append(.info(2, 0, "ID пользователей, ботов, групп и каналов показывается в их профиле. Нажмите на ID, чтобы скопировать его."))

    entries.append(.header(10, 1, "СООБЩЕНИЯ"))
    entries.append(.toggle(11, 1, "Секунды во времени сообщений", .messageSeconds, state.showMessageSeconds))
    entries.append(.toggle(12, 1, "Дата написания пересланных", .forwardDates, state.showForwardDates))
    entries.append(.info(13, 1, "У пересланного сообщения рядом со временем показывается, когда его написал автор оригинала: «↪ 12.03.2024 14:22 · 15:01»."))

    entries.append(.header(20, 2, "ГРУППЫ И КАНАЛЫ"))
    entries.append(.toggle(21, 2, "Дата вступления участников", .joinDates, state.showJoinDates))
    entries.append(.info(22, 2, "В списке участников группы или подписчиков канала под именем показывается, когда человек вступил."))

    entries.append(.header(30, 3, "ОФОРМЛЕНИЕ"))
    entries.append(.action(31, 3, "Редактор темы"))

    let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
    let build = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? ""
    entries.append(.info(32, 3, "Telepath \(version) (\(build))"))

    return entries
}

public func telepathSettingsController(context: AccountContext) -> ViewController {
    let statePromise = ValuePromise(TelepathSettingsState.current(), ignoreRepeated: true)

    var pushControllerImpl: ((ViewController) -> Void)?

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
    }, openThemeEditor: {
        pushControllerImpl?(editThemeController(context: context, mode: .create(nil, nil)))
    })

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, statePromise.get())
    |> map { presentationData, state -> (ItemListControllerState, (ItemListNodeState, TelepathSettingsControllerArguments)) in
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("Telepath"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: telepathSettingsEntries(state: state), style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    pushControllerImpl = { [weak controller] c in
        controller?.push(c)
    }
    return controller
}
