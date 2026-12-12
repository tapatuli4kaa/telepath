import Foundation

/// Telepath's own interface text.
///
/// Telegram ships only English strings in the bundle and downloads every other language from its server, which knows
/// nothing of Telepath. So Telepath keeps its text here: Russian when the interface language is Russian, English
/// otherwise.
public struct TelepathStrings {
    public let isRussian: Bool

    public init(_ strings: PresentationStrings) {
        self.isRussian = strings.baseLanguageCode.lowercased().hasPrefix("ru")
    }

    private func text(_ en: String, _ ru: String) -> String {
        return self.isRussian ? ru : en
    }

    // MARK: - Client settings

    public var settingsTitle: String { return "Telepath" }
    public var settingsProfilesHeader: String { return self.text("PROFILES", "ПРОФИЛИ") }
    public var settingsShowIds: String { return self.text("Show IDs", "Показывать ID") }
    public var settingsShowIdsInfo: String { return self.text("The ID of users, bots, groups and channels is shown in their profile.", "ID пользователей, ботов, групп и каналов показывается в их профиле.") }
    public var settingsMessagesHeader: String { return self.text("MESSAGES", "СООБЩЕНИЯ") }
    public var settingsMessageSeconds: String { return self.text("Seconds in Message Time", "Секунды во времени сообщений") }
    public var settingsForwardDates: String { return self.text("Original Date of Forwards", "Дата оригинала у пересланных") }
    public var settingsForwardDatesInfo: String { return self.text("The menu of a forwarded message shows when its original was written.", "В меню пересланного сообщения показывается, когда был написан оригинал.") }
    public var settingsGroupsHeader: String { return self.text("GROUPS AND CHANNELS", "ГРУППЫ И КАНАЛЫ") }
    public var settingsJoinDates: String { return self.text("Member Join Dates", "Дата вступления участников") }
    public var settingsJoinDatesInfo: String { return self.text("Member lists of groups and channels show when each person joined.", "В списке участников группы или канала под именем показывается, когда человек вступил.") }

    public func settingsVersion(_ version: String, _ build: String) -> String {
        return "Telepath \(version) (\(build))"
    }

    // MARK: - Profiles, member lists, messages

    public var peerIdLabel: String { return "ID" }

    public func joined(_ date: String) -> String {
        return self.text("joined \(date)", "вступил(а) \(date)")
    }

    public func forwardedWrittenToday(_ time: String) -> String {
        return self.text("written today at \(time)", "написано сегодня в \(time)")
    }

    public func forwardedWrittenYesterday(_ time: String) -> String {
        return self.text("written yesterday at \(time)", "написано вчера в \(time)")
    }

    public func forwardedWrittenDate(_ date: String) -> String {
        return self.text("written \(date)", "написано \(date)")
    }

    // MARK: - Theme editor

    public var themeEditorOpen: String { return self.text("Advanced Theme Editor", "Расширенный редактор темы") }
    public var themeEditorTitle: String { return self.text("Theme Editor", "Редактор темы") }
    public var themeEditorSearchPlaceholder: String { return self.text("Search: “background”, “bubble”, “007aff”…", "Поиск: «фон», «пузырь», «bubble», «007aff»…") }
    public var themeEditorNothingFound: String { return self.text("Nothing found", "Ничего не найдено") }
    public var themeEditorIntro: String { return self.text("Every color of the app, grouped by screen. Changes show in the preview above at once. Under each color is its key, as in a .tgios-theme file.", "Все цвета приложения разложены по разделам ниже. Изменения сразу видны в превью сверху. Под каждым цветом указан его ключ — такой же, как в файле .tgios-theme.") }
    public var themeEditorSectionsHeader: String { return self.text("SECTIONS", "РАЗДЕЛЫ") }
    public var themeEditorGeneralHeader: String { return self.text("GENERAL", "ОБЩЕЕ") }
    public var themeEditorDarkSystem: String { return self.text("Dark Theme (for system elements)", "Тёмная тема (для системных элементов)") }
    public var themeEditorChangesHeader: String { return self.text("CHANGES", "ИЗМЕНЕНИЯ") }
    public var themeEditorUndo: String { return self.text("Undo Last Change", "Отменить последнее изменение") }
    public var themeEditorReset: String { return self.text("Reset All Changes", "Сбросить все изменения") }
    public var themeEditorResetTitle: String { return self.text("Reset Changes?", "Сбросить изменения?") }
    public var themeEditorResetText: String { return self.text("All colors will return to what they were when the editor was opened.", "Все цвета вернутся к тем, что были при открытии редактора.") }
    public var themeEditorResetAction: String { return self.text("Reset", "Сбросить") }
    public var themeEditorFileHeader: String { return self.text("THEME FILE", "ФАЙЛ ТЕМЫ") }
    public var themeEditorImport: String { return self.text("Import .tgios-theme", "Импортировать .tgios-theme") }
    public var themeEditorExport: String { return self.text("Export File…", "Экспортировать файл…") }
    public var themeEditorSendToSaved: String { return self.text("Send File to Saved Messages", "Отправить файл в «Избранное»") }
    public var themeEditorSentToSaved: String { return self.text("The theme file was sent to Saved Messages.", "Файл темы отправлен в «Избранное».") }
    public var themeEditorPaletteHeader: String { return self.text("PALETTE: REPLACE A COLOR EVERYWHERE", "ПАЛИТРА: ЗАМЕНИТЬ ЦВЕТ ВЕЗДЕ") }
    public var themeEditorPaletteInfo: String { return self.text("Tap a color to replace it everywhere in the theme at once, for example to swap the accent blue for your own.", "Нажмите на цвет, чтобы заменить его во всех местах темы сразу — например, поменять акцентный синий на свой.") }
    public var themeEditorColorRejected: String { return self.text("This color can't be applied.", "Этот цвет нельзя применить.") }
    public var themeEditorImportFailed: String { return self.text("Couldn't read the theme file. It must be a .tgios-theme file from Telegram for iOS.", "Не удалось прочитать файл темы. Нужен файл .tgios-theme из Telegram для iOS.") }
    public var themeEditorExportFailed: String { return self.text("Couldn't save the theme file.", "Не удалось сохранить файл темы.") }
    public var themeEditorPreviewReplyText: String { return self.text("How do you like the new theme?", "Как тебе новая тема?") }
    public var themeEditorPreviewIncoming: String { return self.text("Every color here can be changed 🎨", "Каждый цвет здесь можно поменять 🎨") }
    public var themeEditorPreviewOutgoing: String { return self.text("Looks great!", "Выглядит отлично!") }

    public func themeEditorPaletteUsage(_ count: Int) -> String {
        return self.text("used: \(count)", "используется: \(count)")
    }

    public func themeEditorChoice(_ value: String) -> String {
        switch value.lowercased() {
        case "black":
            return self.text("dark text", "тёмный текст")
        case "white":
            return self.text("light text", "светлый текст")
        case "light":
            return self.text("light", "светлая")
        case "dark":
            return self.text("dark", "тёмная")
        default:
            return value
        }
    }
}
