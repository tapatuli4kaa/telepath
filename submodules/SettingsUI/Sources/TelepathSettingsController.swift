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
import UndoUI
import QuickReactionSetupController

// Telepath's settings: a main page with the feature groups, with icons. Every page is a
// list of plain rows (`TelepathSettingsRow`) built from the current values; a row's id says what it does.

private enum TelepathSettingsRow: Equatable {
    case header(String)
    case toggle(String, Bool, enabled: Bool)
    /// A value picked by tapping through the options.
    case choice(String, String)
    case link(String)
    // Telepath: a link with an icon of the app's bundle (`telepathMenuIcon`) and a value on its right.
    case iconLink(String, icon: String, label: String)
    /// Telepath: a button that does something at once, in the accent colour.
    case action(String)
    case info(String)
    // Telepath: the live previews of the appearance page: the tab bar, the folder strip and the quick
    // reactions over a sample message.
    case tabsPreview(TelepathTabsPreviewState)
    case foldersPreview(TelepathFoldersPreviewState)
    case quickReactionsPreview(author: TelegramUser, reactions: [MessageReaction.Reaction], availableReactions: AvailableReactions?)
}

private struct TelepathSettingsEntry: ItemListNodeEntry {
    let id: Int32
    let sectionId: Int32
    let row: TelepathSettingsRow
    /// the row's place on its page. the list keeps rows in this order, not the id's, so a row can come first in its
    /// section (a preview) without renumbering the rows after it.
    let order: Int32

    var section: ItemListSectionId {
        return self.sectionId
    }

    var stableId: Int32 {
        return self.id
    }

    static func <(lhs: TelepathSettingsEntry, rhs: TelepathSettingsEntry) -> Bool {
        return lhs.order < rhs.order
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! TelepathSettingsArguments
        let id = self.id
        switch self.row {
        case let .header(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .toggle(title, value, enabled):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, enabled: enabled, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { value in
                arguments.toggle(id, value)
            })
        case let .choice(title, value):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: value, sectionId: self.section, style: .blocks, disclosureStyle: .optionArrows, action: {
                arguments.select(id)
            })
        case let .link(title):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: "", sectionId: self.section, style: .blocks, action: {
                arguments.select(id)
            })
        case let .iconLink(title, icon, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: telepathMenuIcon(icon, theme: presentationData.theme), title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.select(id)
            })
        case let .action(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.select(id)
            })
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .tabsPreview(state):
            let strings = TelepathStrings(presentationData.strings)
            return TelepathTabsPreviewItem(context: arguments.context, presentationData: presentationData, previewTitle: strings.appearancePreview, state: state, sectionId: self.section)
        case let .foldersPreview(state):
            return TelepathFoldersPreviewItem(context: arguments.context, presentationData: presentationData, strings: TelepathStrings(presentationData.strings), state: state, sectionId: self.section)
        case let .quickReactionsPreview(author, reactions, availableReactions):
            let fullPresentationData = arguments.context.sharedContext.currentPresentationData.with { $0 }
            let strings = TelepathStrings(presentationData.strings)
            return TelepathQuickReactionsPreviewItem(context: arguments.context, presentationData: fullPresentationData, systemStyle: .glass, author: author, chatTitle: "telepath", messageText: strings.appearanceQuickReactionsPreviewText, reactions: reactions, availableReactions: availableReactions, selectReaction: { index, sourceView in
                arguments.selectQuickReaction(index, sourceView)
            }, moveReaction: { fromIndex, toIndex in
                arguments.moveQuickReaction(fromIndex, toIndex)
            }, sectionId: self.section)
        }
    }
}

private final class TelepathSettingsArguments {
    let context: AccountContext
    let toggle: (Int32, Bool) -> Void
    let select: (Int32) -> Void
    let selectQuickReaction: (Int, UIView) -> Void
    let moveQuickReaction: (Int, Int) -> Void

    init(context: AccountContext, toggle: @escaping (Int32, Bool) -> Void, select: @escaping (Int32) -> Void, selectQuickReaction: @escaping (Int, UIView) -> Void, moveQuickReaction: @escaping (Int, Int) -> Void) {
        self.context = context
        self.toggle = toggle
        self.select = select
        self.selectQuickReaction = selectQuickReaction
        self.moveQuickReaction = moveQuickReaction
    }
}

/// Collects a page's rows, numbering them in order and starting a new section at each header.
private struct TelepathSettingsBuilder {
    private(set) var entries: [TelepathSettingsEntry] = []
    private var sectionId: Int32 = -1

    mutating func header(_ text: String) {
        self.sectionId += 1
        self.add(id: self.sectionId * 100, .header(text))
    }

    mutating func add(id: Int32, _ row: TelepathSettingsRow) {
        if self.sectionId < 0 {
            self.sectionId = 0
        }
        self.entries.append(TelepathSettingsEntry(id: id, sectionId: self.sectionId, row: row, order: Int32(self.entries.count)))
    }

    /// A row's id: its section's hundreds plus its place.
    func id(_ index: Int32) -> Int32 {
        return max(self.sectionId, 0) * 100 + index
    }
}

/// what a page's rows are built from besides the flags.
private struct TelepathSettingsPageData {
    let callListSettings: CallListSettings
    let availableReactions: AvailableReactions?
    let accountPeer: EnginePeer?
}

/// A settings page: what it shows, and what each row id does when toggled or tapped.
private struct TelepathSettingsPage {
    let title: (TelepathStrings) -> String
    let entries: (TelepathStrings, TelepathSettingsPageData) -> [TelepathSettingsEntry]
    let toggle: (Int32, Bool) -> Void
    let select: (Int32) -> Void
    // Telepath: the quick reactions preview: a reaction tapped (its index and view) and one dragged to another place.
    var selectQuickReaction: (Int, UIView) -> Void = { _, _ in }
    var moveQuickReaction: (Int, Int) -> Void = { _, _ in }
}

private func telepathSettingsPageController(context: AccountContext, page: @escaping (@escaping (ViewController) -> Void) -> TelepathSettingsPage) -> ViewController {
    let version = ValuePromise<Int>(0, ignoreRepeated: false)
    var pushImpl: ((ViewController) -> Void)?

    let currentPage = page({ controller in
        pushImpl?(controller)
    })
    let arguments = TelepathSettingsArguments(context: context, toggle: { id, value in
        currentPage.toggle(id, value)
        version.set(0)
    }, select: { id in
        currentPage.select(id)
        version.set(0)
    }, selectQuickReaction: { index, sourceView in
        currentPage.selectQuickReaction(index, sourceView)
    }, moveQuickReaction: { fromIndex, toIndex in
        currentPage.moveQuickReaction(fromIndex, toIndex)
    })

    let callListSettings = context.sharedContext.accountManager.sharedData(keys: [ApplicationSpecificSharedDataKeys.callListSettings])
    |> map { sharedData -> CallListSettings in
        return sharedData.entries[ApplicationSpecificSharedDataKeys.callListSettings]?.get(CallListSettings.self) ?? CallListSettings.defaultSettings
    }

    let flagsUpdated: Signal<Void, NoError> = .single(Void()) |> then(TelepathFlags.updated)

    // Telepath: for the quick reactions preview of the appearance page.
    let reactionData = combineLatest(
        context.engine.stickers.availableReactions(),
        context.engine.data.subscribe(TelegramEngine.EngineData.Item.Peer.Peer(id: context.account.peerId))
    )

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, version.get(), flagsUpdated, callListSettings, reactionData)
    |> map { presentationData, _, _, callListSettings, reactionData -> (ItemListControllerState, (ItemListNodeState, TelepathSettingsArguments)) in
        let strings = TelepathStrings(presentationData.strings)
        let pageData = TelepathSettingsPageData(callListSettings: callListSettings, availableReactions: reactionData.0, accountPeer: reactionData.1)
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(currentPage.title(strings)), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: currentPage.entries(strings, pageData), style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    pushImpl = { [weak controller] c in
        controller?.push(c)
    }
    return controller
}

// MARK: - Main

public func telepathSettingsController(context: AccountContext) -> ViewController {
    return telepathSettingsPageController(context: context, page: { push in
        return TelepathSettingsPage(title: { $0.settingsTitle }, entries: { strings, _ in
            var b = TelepathSettingsBuilder()
            // Telepath: the feature groups with their icons.
            b.header(strings.settingsFunctionsHeader)
            b.add(id: b.id(1), .iconLink(strings.settingsAccounts, icon: "TelepathMenuAccounts", label: ""))
            b.add(id: b.id(2), .iconLink(strings.settingsMessages, icon: "TelepathMenuMessages", label: ""))
            b.add(id: b.id(3), .iconLink(strings.settingsAppearance, icon: "TelepathMenuAppearance", label: ""))
            b.add(id: b.id(4), .iconLink(strings.settingsSettings, icon: "TelepathMenuSettings", label: ""))
            b.header(strings.settingsAboutHeader)
            // Telepath: the channel with telepath's news, before the version (the version keeps its row id).
            b.add(id: b.id(2), .iconLink(strings.settingsChannel, icon: "TelepathMenuChannel", label: "@\(telepathChannelUsername)"))
            let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
            let build = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? ""
            b.add(id: b.id(1), .info(strings.settingsVersion(version, build)))
            return b.entries
        }, toggle: { _, _ in
        }, select: { id in
            switch id {
            case 1:
                push(telepathAccountsController(context: context))
            case 2:
                push(telepathMessagesController(context: context))
            case 3:
                push(telepathAppearanceController(context: context))
            case 4:
                push(telepathAppSettingsController(context: context))
            case 102:
                telepathOpenChannel(context: context)
            default:
                break
            }
        })
    })
}

/// telepath's news channel, on the main page's about section.
private let telepathChannelUsername = "telepathupdates"

/// resolves the channel by its username and opens its chat, as settings open telegram's tips channel.
private func telepathOpenChannel(context: AccountContext) {
    let _ = (context.engine.peers.resolvePeerByName(name: telepathChannelUsername, referrer: nil)
    |> mapToSignal { result -> Signal<EnginePeer?, NoError> in
        guard case let .result(result) = result else {
            return .complete()
        }
        return .single(result)
    }
    |> deliverOnMainQueue).startStandalone(next: { peer in
        guard let peer, let navigationController = context.sharedContext.mainWindow?.viewController as? NavigationController else {
            return
        }
        context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(peer)))
    })
}

// MARK: - Accounts

/// the coverings a profile value cycles through when its row is tapped: off, then (where the row can be left out)
/// full, then spoiler, screen capture, and both.
private func telepathProfileCoverings(allowsFull: Bool) -> [TelepathProfileCovering] {
    var result: [TelepathProfileCovering] = [TelepathProfileCovering(full: false, spoiler: false, onCapture: false)]
    if allowsFull {
        result.append(TelepathProfileCovering(full: true, spoiler: false, onCapture: false))
    }
    result.append(TelepathProfileCovering(full: false, spoiler: true, onCapture: false))
    result.append(TelepathProfileCovering(full: false, spoiler: false, onCapture: true))
    result.append(TelepathProfileCovering(full: false, spoiler: true, onCapture: true))
    return result
}

private func telepathProfileCoveringTitle(_ covering: TelepathProfileCovering, strings: TelepathStrings) -> String {
    if covering.full {
        return strings.accountsCoveringFull
    }
    var parts: [String] = []
    if covering.spoiler {
        parts.append(strings.accountsCoveringSpoiler)
    }
    if covering.onCapture {
        parts.append(strings.accountsCoveringCapture)
    }
    if parts.isEmpty {
        return strings.accountsCoveringOff
    }
    return parts.joined(separator: ", ")
}

/// the row id of a covering choice: my profile's in section 3, other profiles' in section 4.
private func telepathProfileCoveringRowId(_ field: TelepathProfileField, own: Bool) -> Int32 {
    let index: Int32
    switch field {
    case .phone:
        index = 1
    case .id:
        index = 2
    case .usernames:
        index = 3
    }
    return (own ? 300 : 400) + index
}

private func telepathCycleProfileCovering(_ field: TelepathProfileField, own: Bool) {
    let options = telepathProfileCoverings(allowsFull: !own || field == .phone)
    let current = TelepathFlags.profileCovering(field, own: own)
    let index = options.firstIndex(of: current) ?? -1
    TelepathFlags.setProfileCovering(field, own: own, options[(index + 1) % options.count])
}

// telepath: the accounts page: adding accounts past the limit, notifications per account, what profiles show
// (ids, data centers, mutual contacts, join dates) and which of their values are kept out of sight.
private func telepathAccountsController(context: AccountContext) -> ViewController {
    return telepathSettingsPageController(context: context, page: { push in
        return TelepathSettingsPage(title: { $0.settingsAccounts }, entries: { strings, _ in
            var b = TelepathSettingsBuilder()
            b.header(strings.accountsHeader)
            b.add(id: b.id(1), .toggle(strings.accountsUnlimited, TelepathFlags.unlimitedAccounts, enabled: true))
            b.add(id: b.id(2), .link(strings.accountsNotifications))
            b.add(id: b.id(3), .info(strings.accountsUnlimitedInfo))

            b.header(strings.settingsProfilesHeader)
            let showIds = TelepathSettings.showPeerIds
            b.add(id: b.id(1), .toggle(strings.settingsShowIds, showIds, enabled: true))
            if showIds {
                b.add(id: b.id(2), .toggle(strings.accountsShowDataCenter, TelepathFlags.showDataCenter, enabled: true))
                if TelepathFlags.showDataCenter {
                    b.add(id: b.id(3), .toggle(strings.accountsDataCenterWithId, TelepathFlags.showDataCenterWithId, enabled: true))
                }
            }
            b.add(id: b.id(4), .toggle(strings.accountsMutualContact, TelepathFlags.showMutualContact, enabled: true))
            b.add(id: b.id(5), .info(strings.accountsProfileInfoInfo))

            b.header(strings.settingsGroupsHeader)
            b.add(id: b.id(1), .toggle(strings.settingsJoinDates, TelepathSettings.showJoinDates, enabled: true))
            b.add(id: b.id(2), .info(strings.settingsJoinDatesInfo))

            // with ids not shown there is no id row to cover.
            b.header(strings.accountsMyProfileHeader)
            b.add(id: telepathProfileCoveringRowId(.phone, own: true), .choice(strings.accountsHidePhone, telepathProfileCoveringTitle(TelepathFlags.profileCovering(.phone, own: true), strings: strings)))
            if showIds {
                b.add(id: telepathProfileCoveringRowId(.id, own: true), .choice(strings.accountsHideId, telepathProfileCoveringTitle(TelepathFlags.profileCovering(.id, own: true), strings: strings)))
            }
            b.add(id: telepathProfileCoveringRowId(.usernames, own: true), .choice(strings.accountsHideUsernames, telepathProfileCoveringTitle(TelepathFlags.profileCovering(.usernames, own: true), strings: strings)))
            b.add(id: b.id(4), .toggle(strings.accountsHideBalance, TelepathFlags.hideMyProfileVisualBalance, enabled: true))
            b.add(id: b.id(5), .info(strings.accountsMyProfileInfo))

            b.header(strings.accountsOtherProfilesHeader)
            b.add(id: telepathProfileCoveringRowId(.phone, own: false), .choice(strings.accountsHidePhone, telepathProfileCoveringTitle(TelepathFlags.profileCovering(.phone, own: false), strings: strings)))
            if showIds {
                b.add(id: telepathProfileCoveringRowId(.id, own: false), .choice(strings.accountsHideId, telepathProfileCoveringTitle(TelepathFlags.profileCovering(.id, own: false), strings: strings)))
            }
            b.add(id: telepathProfileCoveringRowId(.usernames, own: false), .choice(strings.accountsHideUsernames, telepathProfileCoveringTitle(TelepathFlags.profileCovering(.usernames, own: false), strings: strings)))
            b.add(id: b.id(4), .toggle(strings.accountsHideBalance, TelepathFlags.hideOtherProfilesVisualBalance, enabled: true))
            b.add(id: b.id(5), .info(strings.accountsOtherProfilesInfo))
            return b.entries
        }, toggle: { id, value in
            switch id {
            case 1:
                TelepathFlags.unlimitedAccounts = value
            case 101:
                TelepathSettings.showPeerIds = value
            case 102:
                TelepathFlags.showDataCenter = value
            case 103:
                TelepathFlags.showDataCenterWithId = value
            case 104:
                TelepathFlags.showMutualContact = value
            case 201:
                TelepathSettings.showJoinDates = value
            case 304:
                TelepathFlags.hideMyProfileVisualBalance = value
            case 404:
                TelepathFlags.hideOtherProfilesVisualBalance = value
            default:
                break
            }
        }, select: { id in
            if id == 2 {
                push(telepathAccountNotificationsController(context: context))
                return
            }
            for own in [true, false] {
                for field in TelepathProfileField.allCases {
                    if telepathProfileCoveringRowId(field, own: own) == id {
                        telepathCycleProfileCovering(field, own: own)
                        return
                    }
                }
            }
        })
    })
}

// MARK: - Messages

private func telepathMessagesController(context: AccountContext) -> ViewController {
    return telepathSettingsPageController(context: context, page: { _ in
        return TelepathSettingsPage(title: { $0.settingsMessages }, entries: { strings, _ in
            var b = TelepathSettingsBuilder()
            b.header(strings.settingsMessagesHeader)
            b.add(id: b.id(1), .toggle(strings.settingsMessageSeconds, TelepathSettings.showMessageSeconds, enabled: true))
            b.add(id: b.id(2), .toggle(strings.settingsForwardDates, TelepathSettings.showForwardDates, enabled: true))
            b.add(id: b.id(3), .info(strings.settingsForwardDatesInfo))
            return b.entries
        }, toggle: { id, value in
            switch id {
            case 1:
                TelepathSettings.showMessageSeconds = value
            case 2:
                TelepathSettings.showForwardDates = value
            default:
                break
            }
        }, select: { _ in
        })
    })
}

// MARK: - Appearance

private let telepathTripleTapReactions: [String] = ["❤", "👍", "🔥", "😁", "👎", "🤡"]

/// the quick reactions the appearance page's preview shows, kept for the preview's taps and drags, which act on the
/// list as shown (the defaults while none are stored).
private final class TelepathQuickReactionsPreviewState {
    var reactions: [MessageReaction.Reaction] = []
    var availableReactions: AvailableReactions?
}

private func telepathAppearanceController(context: AccountContext) -> ViewController {
    let accountManager = context.sharedContext.accountManager
    let quickReactionsState = TelepathQuickReactionsPreviewState()
    return telepathSettingsPageController(context: context, page: { push in
        var page = TelepathSettingsPage(title: { $0.settingsAppearance }, entries: { strings, pageData in
            let callListSettings = pageData.callListSettings
            var b = TelepathSettingsBuilder()

            // a preview row comes first in its section with an id past the section's other rows (the list orders rows
            // by their place, not their id), so the ids of the rows after it stay as they were.
            b.header(strings.appearanceTabsHeader)
            b.add(id: b.id(50), .tabsPreview(TelepathTabsPreviewState(showContactsTab: TelepathFlags.showContactsTab, showCallsTab: callListSettings.showTab, showNewsTab: TelepathFlags.showNewsTab, showTabNames: TelepathFlags.showTabNames, wideTabBar: TelepathFlags.wideTabBar)))
            b.add(id: b.id(1), .toggle(strings.appearanceShowContactsTab, TelepathFlags.showContactsTab, enabled: true))
            b.add(id: b.id(2), .toggle(strings.appearanceShowCallsTab, callListSettings.showTab, enabled: true))
            b.add(id: b.id(3), .toggle(strings.appearanceShowNewsTab, TelepathFlags.showNewsTab, enabled: true))
            b.add(id: b.id(4), .toggle(strings.appearanceShowTabNames, TelepathFlags.showTabNames, enabled: true))
            b.add(id: b.id(5), .toggle(strings.appearanceWideTabBar, TelepathFlags.wideTabBar, enabled: true))

            b.header(strings.appearanceFoldersHeader)
            b.add(id: b.id(50), .foldersPreview(TelepathFoldersPreviewState(foldersAtBottom: TelepathFlags.foldersAtBottom, hideAllChats: TelepathFlags.hideAllChats, smallerSpacing: TelepathFlags.smallerFolderSpacing, allChatsTitle: TelepathFlags.allChatsTitle, folderBadge: TelepathFlags.folderBadge)))
            b.add(id: b.id(1), .toggle(strings.appearanceFoldersAtBottom, TelepathFlags.foldersAtBottom, enabled: true))
            b.add(id: b.id(2), .toggle(strings.appearanceHideAllChats, TelepathFlags.hideAllChats, enabled: true))
            b.add(id: b.id(3), .toggle(strings.appearanceSmallerSpacing, TelepathFlags.smallerFolderSpacing, enabled: true))
            let allChatsTitle: String
            switch TelepathFlags.allChatsTitle {
            case .automatic:
                allChatsTitle = strings.appearanceAllChatsTitleDefault
            case .short:
                allChatsTitle = strings.appearanceAllChatsTitleShort
            case .long:
                allChatsTitle = strings.appearanceAllChatsTitleLong
            }
            b.add(id: b.id(4), .choice(strings.appearanceAllChatsTitle, allChatsTitle))
            b.add(id: b.id(5), .toggle(strings.appearanceOpenLastFolder, TelepathFlags.openLastFolder, enabled: true))
            b.add(id: b.id(6), .toggle(strings.appearanceFolderBadge, TelepathFlags.folderBadge, enabled: true))

            // the switches below "hide reactions" have nothing to do while it is on; the preview
            // shows while the bar follows the chosen reactions (neither hidden nor telegram's own).
            b.header(strings.appearanceReactionsHeader)
            let hideReactions = TelepathFlags.hideReactions
            b.add(id: b.id(1), .toggle(strings.appearanceHideReactions, hideReactions, enabled: true))
            b.add(id: b.id(2), .toggle(strings.appearanceDoubleTapReactions, TelepathFlags.doubleTapReactions, enabled: !hideReactions))
            b.add(id: b.id(3), .toggle(strings.appearanceTripleTapReactions, TelepathFlags.tripleTapReactions, enabled: !hideReactions))
            if !hideReactions && TelepathFlags.tripleTapReactions {
                b.add(id: b.id(4), .choice(strings.appearanceTripleTapReaction, TelepathFlags.tripleTapReaction))
            }
            let availableReactionValues = pageData.availableReactions?.reactions.filter { $0.isEnabled }.map { $0.value } ?? []
            let quickReactions = Array(TelepathFlags.effectiveQuickReactions(available: availableReactionValues).prefix(TelepathFlags.quickReactionsVisibleCount))
            quickReactionsState.reactions = quickReactions
            quickReactionsState.availableReactions = pageData.availableReactions
            let editsQuickReactions = !hideReactions && !TelepathFlags.hideSuggestedReactions && !TelepathFlags.serverSuggestedReactions && !quickReactions.isEmpty
            if editsQuickReactions {
                b.add(id: b.id(5), .quickReactionsPreview(author: telepathQuickReactionsPreviewAuthor(accountPeer: pageData.accountPeer), reactions: quickReactions, availableReactions: pageData.availableReactions))
            }
            b.add(id: b.id(6), .toggle(strings.appearanceHideSuggestedReactions, TelepathFlags.hideSuggestedReactions, enabled: !hideReactions))
            if !hideReactions && !TelepathFlags.hideSuggestedReactions {
                b.add(id: b.id(7), .toggle(strings.appearanceServerSuggestedReactions, TelepathFlags.serverSuggestedReactions, enabled: true))
            }
            if editsQuickReactions {
                b.add(id: b.id(8), .info(strings.appearanceQuickReactionsInfo))
            }

            b.header(strings.appearanceGalleryHeader)
            b.add(id: b.id(1), .toggle(strings.appearanceGalleryCamera, TelepathFlags.galleryCamera, enabled: true))
            b.add(id: b.id(2), .toggle(strings.appearanceGalleryCameraPreview, TelepathFlags.galleryCameraPreview, enabled: TelepathFlags.galleryCamera))

            b.header(strings.appearanceAdsHeader)
            b.add(id: b.id(1), .toggle(strings.appearanceDisableAds, TelepathFlags.disableAds, enabled: true))
            b.add(id: b.id(2), .toggle(strings.appearanceDisableProxySponsor, TelepathFlags.disableProxySponsor, enabled: true))

            b.header(strings.appearanceNamesHeader)
            b.add(id: b.id(1), .toggle(strings.appearanceFixInvisibleName, TelepathFlags.fixInvisibleName, enabled: true))

            b.header(strings.appearanceOtherHeader)
            b.add(id: b.id(1), .link(strings.appearanceStickersAndEmoji))
            b.add(id: b.id(2), .toggle(strings.appearanceChatSnowfall, TelepathFlags.chatSnowfall, enabled: true))
            b.add(id: b.id(3), .link(strings.appearanceChatsAndChannels))
            // Telepath: which rows telegram's settings screen shows.
            b.add(id: b.id(4), .iconLink(strings.settingsMenu, icon: "TelepathMenuSettings", label: ""))

            // Last, so the sections above keep their row ids.
            b.header(strings.appearanceBadgesHeader)
            b.add(id: b.id(1), .toggle(strings.appearanceShowBadges, TelepathFlags.showBadges, enabled: true))
            b.add(id: b.id(2), .toggle(strings.appearanceBadgeParticles, TelepathFlags.badgeParticles, enabled: TelepathFlags.showBadges))
            // Telepath: how the account's own badges are arranged (`TelepathMyBadgesController.swift`).
            b.add(id: b.id(3), .link(strings.myBadges))

            return b.entries
        }, toggle: { id, value in
            switch id {
            case 1:
                TelepathFlags.showContactsTab = value
            case 2:
                let _ = updateCallListSettingsInteractively(accountManager: accountManager, { settings in
                    var settings = settings
                    settings.showTab = value
                    return settings
                }).start()
            case 3:
                TelepathFlags.showNewsTab = value
            case 4:
                TelepathFlags.showTabNames = value
            case 5:
                TelepathFlags.wideTabBar = value
            case 101:
                TelepathFlags.foldersAtBottom = value
            case 102:
                TelepathFlags.hideAllChats = value
            case 103:
                TelepathFlags.smallerFolderSpacing = value
            case 105:
                TelepathFlags.openLastFolder = value
            case 106:
                TelepathFlags.folderBadge = value
            case 201:
                TelepathFlags.hideReactions = value
            case 202:
                TelepathFlags.doubleTapReactions = value
            case 203:
                TelepathFlags.tripleTapReactions = value
            case 206:
                TelepathFlags.hideSuggestedReactions = value
            case 207:
                TelepathFlags.serverSuggestedReactions = value
            case 301:
                TelepathFlags.galleryCamera = value
            case 302:
                TelepathFlags.galleryCameraPreview = value
            case 401:
                TelepathFlags.disableAds = value
            case 402:
                TelepathFlags.disableProxySponsor = value
            case 501:
                TelepathFlags.fixInvisibleName = value
            case 602:
                TelepathFlags.chatSnowfall = value
            case 701:
                TelepathFlags.showBadges = value
            case 702:
                TelepathFlags.badgeParticles = value
            default:
                break
            }
        }, select: { id in
            switch id {
            case 104:
                switch TelepathFlags.allChatsTitle {
                case .automatic:
                    TelepathFlags.allChatsTitle = .short
                case .short:
                    TelepathFlags.allChatsTitle = .long
                case .long:
                    TelepathFlags.allChatsTitle = .automatic
                }
            case 204:
                let current = telepathTripleTapReactions.firstIndex(of: TelepathFlags.tripleTapReaction) ?? -1
                TelepathFlags.tripleTapReaction = telepathTripleTapReactions[(current + 1) % telepathTripleTapReactions.count]
            case 601:
                push(telepathStickersSettingsController(context: context))
            case 603:
                push(telepathChatsSettingsController(context: context))
            case 604:
                push(telepathSettingsMenuController(context: context))
            case 703:
                push(telepathMyBadgesController(context: context))
            default:
                break
            }
        })
        page.selectQuickReaction = { index, sourceView in
            telepathPresentQuickReactionPicker(context: context, reactions: quickReactionsState.reactions, availableReactions: quickReactionsState.availableReactions, index: index, sourceView: sourceView)
        }
        page.moveQuickReaction = { fromIndex, toIndex in
            telepathMoveQuickReaction(reactions: quickReactionsState.reactions, fromIndex: fromIndex, toIndex: toIndex)
        }
        return page
    })
}

/// the quick reactions preview's message author: the account's own name, photo and colour on another id, so the
/// message is drawn incoming, with its avatar and name.
private func telepathQuickReactionsPreviewAuthor(accountPeer: EnginePeer?) -> TelegramUser {
    let authorId = EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value(2))
    if let accountPeer, case let .user(user) = accountPeer {
        return TelegramUser(id: authorId, accessHash: user.accessHash, firstName: user.firstName ?? "telepath", lastName: user.lastName, username: nil, phone: nil, photo: user.photo, botInfo: nil, restrictionInfo: nil, flags: [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: user.nameColor ?? .preset(.blue), backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
    }
    return TelegramUser(id: authorId, accessHash: nil, firstName: "telepath", lastName: "", username: nil, phone: nil, photo: [], botInfo: nil, restrictionInfo: nil, flags: [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: .preset(.blue), backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
}

// MARK: - Settings

private func telepathAppSettingsController(context: AccountContext) -> ViewController {
    return telepathSettingsPageController(context: context, page: { push in
        return TelepathSettingsPage(title: { $0.settingsSettings }, entries: { strings, _ in
            var b = TelepathSettingsBuilder()
            b.header(strings.settingsProfiles.uppercased())
            b.add(id: b.id(1), .link(strings.settingsProfiles))
            b.add(id: b.id(2), .info(strings.settingsProfilesInfo))
            b.header(strings.settingsLanguageHeader)
            let language: String
            switch TelepathFlags.menuLanguage {
            case .automatic:
                language = strings.settingsMenuLanguageAutomatic
            case .english:
                language = "English"
            case .russian:
                language = "Русский"
            }
            b.add(id: b.id(1), .choice(strings.settingsMenuLanguage, language))
            b.add(id: b.id(2), .toggle(strings.settingsLowercaseInterface, TelepathFlags.lowercaseInterface, enabled: true))
            b.add(id: b.id(3), .info(strings.settingsLowercaseInterfaceInfo))
            b.add(id: b.id(4), .toggle(strings.settingsShowTouches, TelepathFlags.showTouches, enabled: true))
            b.add(id: b.id(5), .info(strings.settingsShowTouchesInfo))
            b.header(strings.settingsDebugHeader)
            b.add(id: b.id(1), .link(strings.settingsCrashLogs))
            b.add(id: b.id(2), .action(strings.settingsReloadBadges))
            return b.entries
        }, toggle: { id, value in
            switch id {
            case 102:
                TelepathFlags.lowercaseInterface = value
            case 104:
                TelepathFlags.showTouches = value
            default:
                break
            }
        }, select: { id in
            if id == 1 {
                push(telepathSettingsProfilesController(context: context))
            } else if id == 201 {
                push(telepathCrashLogsController(context: context))
            } else if id == 202 {
                TelepathBadgeStore.shared.reload()
                let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                let strings = TelepathStrings(presentationData.strings)
                context.sharedContext.presentGlobalController(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: strings.settingsReloadBadgesDone, timeout: nil, customUndoText: nil), elevatedLayout: false, animateInAsReplacement: false, action: { _ in return false }), nil)
            } else if id == 101 {
                switch TelepathFlags.menuLanguage {
                case .automatic:
                    TelepathFlags.menuLanguage = .russian
                case .russian:
                    TelepathFlags.menuLanguage = .english
                case .english:
                    TelepathFlags.menuLanguage = .automatic
                }
            }
        })
    })
}
