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

// Telepath's settings: a main page with the feature groups, laid out as Patchgram's, without icons. Every page is a
// list of plain rows (`TelepathSettingsRow`) built from the current values; a row's id says what it does.

private enum TelepathSettingsRow: Equatable {
    case header(String)
    case toggle(String, Bool, enabled: Bool)
    /// A value picked by tapping through the options.
    case choice(String, String)
    case link(String)
    /// Telepath: a button that does something at once, in the accent colour.
    case action(String)
    case info(String)
}

private struct TelepathSettingsEntry: ItemListNodeEntry {
    let id: Int32
    let sectionId: Int32
    let row: TelepathSettingsRow

    var section: ItemListSectionId {
        return self.sectionId
    }

    var stableId: Int32 {
        return self.id
    }

    static func <(lhs: TelepathSettingsEntry, rhs: TelepathSettingsEntry) -> Bool {
        return lhs.id < rhs.id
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
        case let .action(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.select(id)
            })
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

private final class TelepathSettingsArguments {
    let toggle: (Int32, Bool) -> Void
    let select: (Int32) -> Void

    init(toggle: @escaping (Int32, Bool) -> Void, select: @escaping (Int32) -> Void) {
        self.toggle = toggle
        self.select = select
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
        self.entries.append(TelepathSettingsEntry(id: id, sectionId: self.sectionId, row: row))
    }

    /// A row's id: its section's hundreds plus its place.
    func id(_ index: Int32) -> Int32 {
        return max(self.sectionId, 0) * 100 + index
    }
}

/// A settings page: what it shows, and what each row id does when toggled or tapped.
private struct TelepathSettingsPage {
    let title: (TelepathStrings) -> String
    let entries: (TelepathStrings, CallListSettings) -> [TelepathSettingsEntry]
    let toggle: (Int32, Bool) -> Void
    let select: (Int32) -> Void
}

private func telepathSettingsPageController(context: AccountContext, page: @escaping (@escaping (ViewController) -> Void) -> TelepathSettingsPage) -> ViewController {
    let version = ValuePromise<Int>(0, ignoreRepeated: false)
    var pushImpl: ((ViewController) -> Void)?

    let currentPage = page({ controller in
        pushImpl?(controller)
    })
    let arguments = TelepathSettingsArguments(toggle: { id, value in
        currentPage.toggle(id, value)
        version.set(0)
    }, select: { id in
        currentPage.select(id)
        version.set(0)
    })

    let callListSettings = context.sharedContext.accountManager.sharedData(keys: [ApplicationSpecificSharedDataKeys.callListSettings])
    |> map { sharedData -> CallListSettings in
        return sharedData.entries[ApplicationSpecificSharedDataKeys.callListSettings]?.get(CallListSettings.self) ?? CallListSettings.defaultSettings
    }

    let flagsUpdated: Signal<Void, NoError> = .single(Void()) |> then(TelepathFlags.updated)

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, version.get(), flagsUpdated, callListSettings)
    |> map { presentationData, _, _, callListSettings -> (ItemListControllerState, (ItemListNodeState, TelepathSettingsArguments)) in
        let strings = TelepathStrings(presentationData.strings)
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(currentPage.title(strings)), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: currentPage.entries(strings, callListSettings), style: .blocks, animateChanges: false)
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
            b.header(strings.settingsFunctionsHeader)
            b.add(id: b.id(1), .link(strings.settingsAccounts))
            b.add(id: b.id(2), .link(strings.settingsMessages))
            b.add(id: b.id(3), .link(strings.settingsAppearance))
            b.add(id: b.id(4), .link(strings.settingsSettings))
            b.header(strings.settingsAboutHeader)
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
            default:
                break
            }
        })
    })
}

// MARK: - Accounts

private func telepathAccountsController(context: AccountContext) -> ViewController {
    return telepathSettingsPageController(context: context, page: { _ in
        return TelepathSettingsPage(title: { $0.settingsAccounts }, entries: { strings, _ in
            var b = TelepathSettingsBuilder()
            b.header(strings.settingsProfilesHeader)
            b.add(id: b.id(1), .toggle(strings.settingsShowIds, TelepathSettings.showPeerIds, enabled: true))
            b.add(id: b.id(2), .info(strings.settingsShowIdsInfo))
            b.header(strings.settingsGroupsHeader)
            b.add(id: b.id(1), .toggle(strings.settingsJoinDates, TelepathSettings.showJoinDates, enabled: true))
            b.add(id: b.id(2), .info(strings.settingsJoinDatesInfo))
            return b.entries
        }, toggle: { id, value in
            switch id {
            case 1:
                TelepathSettings.showPeerIds = value
            case 101:
                TelepathSettings.showJoinDates = value
            default:
                break
            }
        }, select: { _ in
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

private func telepathAppearanceController(context: AccountContext) -> ViewController {
    let accountManager = context.sharedContext.accountManager
    return telepathSettingsPageController(context: context, page: { push in
        return TelepathSettingsPage(title: { $0.settingsAppearance }, entries: { strings, callListSettings in
            var b = TelepathSettingsBuilder()

            b.header(strings.appearanceTabsHeader)
            b.add(id: b.id(1), .toggle(strings.appearanceShowContactsTab, TelepathFlags.showContactsTab, enabled: true))
            b.add(id: b.id(2), .toggle(strings.appearanceShowCallsTab, callListSettings.showTab, enabled: true))
            b.add(id: b.id(3), .toggle(strings.appearanceShowNewsTab, TelepathFlags.showNewsTab, enabled: true))
            b.add(id: b.id(4), .toggle(strings.appearanceShowTabNames, TelepathFlags.showTabNames, enabled: true))
            b.add(id: b.id(5), .toggle(strings.appearanceWideTabBar, TelepathFlags.wideTabBar, enabled: true))

            b.header(strings.appearanceFoldersHeader)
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

            b.header(strings.appearanceReactionsHeader)
            b.add(id: b.id(1), .toggle(strings.appearanceHideReactions, TelepathFlags.hideReactions, enabled: true))
            b.add(id: b.id(2), .toggle(strings.appearanceDoubleTapReactions, TelepathFlags.doubleTapReactions, enabled: true))
            b.add(id: b.id(3), .toggle(strings.appearanceTripleTapReactions, TelepathFlags.tripleTapReactions, enabled: true))
            if TelepathFlags.tripleTapReactions {
                b.add(id: b.id(4), .choice(strings.appearanceTripleTapReaction, TelepathFlags.tripleTapReaction))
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

            // Last, so the sections above keep their row ids.
            b.header(strings.appearanceBadgesHeader)
            b.add(id: b.id(1), .toggle(strings.appearanceShowBadges, TelepathFlags.showBadges, enabled: true))
            b.add(id: b.id(2), .toggle(strings.appearanceBadgeParticles, TelepathFlags.badgeParticles, enabled: TelepathFlags.showBadges))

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
            default:
                break
            }
        })
    })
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
