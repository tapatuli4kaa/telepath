import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
import ItemListUI
import PresentationDataUtils
import AlertUI
import AccountContext
import LegacyMediaPickerUI

// Telepath: an advanced theme editor. It edits every value of the theme file format
// (`encodePresentationTheme` / `makePresentationTheme(data:)`), so every colour the app reads from
// `PresentationTheme` can be changed, not only the accent and bubble colours.

// MARK: - Theme document

struct AdvancedThemeLine: Equatable {
    var level: Int
    var key: String
    var value: String?
    var path: [String]
}

enum AdvancedThemeValueKind: Equatable {
    case color
    case bool
    case choice([String])
    case other
}

private let advancedThemeChoiceSets: [[String]] = [["black", "white"], ["light", "dark"]]

func advancedThemeValueKind(_ value: String) -> AdvancedThemeValueKind {
    let lowercased = value.lowercased()
    if lowercased == "clear" {
        return .color
    }
    if lowercased == "true" || lowercased == "false" {
        return .bool
    }
    for set in advancedThemeChoiceSets {
        if set.contains(lowercased) {
            return .choice(set)
        }
    }
    if value.count == 6 || value.count == 8 {
        let hexDigits = CharacterSet(charactersIn: "0123456789abcdefABCDEF")
        if value.unicodeScalars.allSatisfy({ hexDigits.contains($0) }) {
            return .color
        }
    }
    return .other
}

func advancedThemeColor(_ value: String) -> UIColor? {
    if value.lowercased() == "clear" {
        return UIColor.clear
    }
    return UIColor(hexString: value)
}

func advancedThemeColorString(_ color: UIColor) -> String {
    var red: CGFloat = 0.0
    var green: CGFloat = 0.0
    var blue: CGFloat = 0.0
    var alpha: CGFloat = 0.0
    if !color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
        var white: CGFloat = 0.0
        if color.getWhite(&white, alpha: &alpha) {
            red = white
            green = white
            blue = white
        } else {
            return "000000"
        }
    }
    func component(_ value: CGFloat) -> UInt32 {
        return UInt32((min(1.0, max(0.0, value)) * 255.0).rounded())
    }
    let a = component(alpha)
    if a == 0 {
        return "clear"
    }
    let rgb = (component(red) << 16) | (component(green) << 8) | component(blue)
    if a < 255 {
        return String(format: "%08x", (a << 24) | rgb)
    } else {
        return String(format: "%06x", rgb)
    }
}

func parseAdvancedThemeLines(_ text: String) -> [AdvancedThemeLine] {
    var result: [AdvancedThemeLine] = []
    var stack: [String] = []
    for rawLine in text.split(whereSeparator: { $0.isNewline }) {
        let line = String(rawLine)
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.hasPrefix("//") {
            continue
        }
        guard let colonIndex = line.firstIndex(of: ":") else {
            continue
        }
        let keyPart = line[line.startIndex ..< colonIndex]
        var spaces = 0
        for c in keyPart {
            if c == " " {
                spaces += 1
            } else {
                break
            }
        }
        let level = spaces / 2
        let key = keyPart.trimmingCharacters(in: .whitespaces)
        let valuePart = line[line.index(after: colonIndex)...].trimmingCharacters(in: .whitespaces)
        if stack.count > level {
            stack.removeLast(stack.count - level)
        }
        let path = stack + [key]
        if valuePart.isEmpty {
            result.append(AdvancedThemeLine(level: level, key: key, value: nil, path: path))
            stack = path
        } else {
            result.append(AdvancedThemeLine(level: level, key: key, value: valuePart, path: path))
        }
    }
    return result
}

func renderAdvancedThemeLines(_ lines: [AdvancedThemeLine]) -> String {
    var result = ""
    for line in lines {
        result.append(String(repeating: "  ", count: line.level))
        result.append(line.key)
        result.append(":")
        if let value = line.value {
            result.append(" ")
            result.append(value)
        }
        result.append("\n")
    }
    return result
}

// MARK: - Russian labels

private let advancedThemeGroupTitles: [String: String] = [
    "intro": "Экран приветствия",
    "passcode": "Код-пароль",
    "root": "Основа: навбар, таббар, поиск",
    "list": "Списки и настройки",
    "chatList": "Список чатов",
    "chat": "Чат",
    "actionSheet": "Меню действий (снизу)",
    "contextMenu": "Контекстное меню",
    "notification": "Уведомления в приложении",
    "chart": "Графики статистики"
]

private let advancedThemeGroupOrder: [String] = ["chat", "chatList", "root", "list", "actionSheet", "contextMenu", "notification", "passcode", "intro", "chart"]

private let advancedThemeWords: [String: String] = [
    "accent": "акцент",
    "accentControl": "акцентный элемент",
    "accentControlDisabled": "акцентный элемент (неактивен)",
    "accentText": "акцентный текст",
    "actionButtonsBg": "фон кнопок действий",
    "actionButtonsStroke": "обводка кнопок действий",
    "actionButtonsText": "текст кнопок действий",
    "actionControlBg": "фон кнопки действия",
    "actionControlFg": "значок кнопки действия",
    "actionSheet": "меню действий",
    "activeFill": "активная заливка",
    "activeForeground": "активный значок",
    "activeIcon": "активная иконка",
    "authorName": "имя автора",
    "background": "фон",
    "badgeBackground": "фон счётчика",
    "badgeBg": "фон счётчика",
    "badgeFill": "заливка счётчика",
    "badgeForeground": "текст счётчика",
    "badgeInactiveFill": "заливка счётчика (неактивный)",
    "badgeInactiveForeground": "текст счётчика (неактивный)",
    "badgeStroke": "обводка счётчика",
    "badgeText": "текст счётчика",
    "bar": "полоса",
    "barIconForeground": "иконки панели",
    "barNegative": "столбец (минус)",
    "barPositive": "столбец (плюс)",
    "barStrongLines": "линии панели",
    "bg": "фон",
    "bgList": "фон списка",
    "bgType": "тип фона",
    "blocksBg": "фон под блоками",
    "blocksSeparator": "разделитель блоков",
    "bottom": "низ",
    "bubble": "пузырь",
    "button": "кнопка",
    "buttonBg": "фон кнопки",
    "buttonHighlight": "нажатая кнопка",
    "buttonHighlightedBg": "фон нажатой кнопки",
    "buttonHighlightedStroke": "обводка нажатой кнопки",
    "buttonStroke": "обводка кнопки",
    "buttonText": "текст кнопки",
    "chart": "графики",
    "chat": "чат",
    "chatList": "список чатов",
    "check": "галочка",
    "checkContent": "значок галочки",
    "checkmark": "галочка",
    "clearButtonBackground": "фон кнопки очистки",
    "clearButtonForeground": "значок кнопки очистки",
    "color": "цвет",
    "color1": "цвет 1",
    "color2": "цвет 2",
    "color3": "цвет 3",
    "components": "элементы",
    "constructive": "позитивное действие",
    "content": "содержимое",
    "contextMenu": "контекстное меню",
    "control": "элемент управления",
    "controlAccent": "акцентный элемент",
    "controlSecondary": "второстепенный элемент",
    "dark": "тёмная",
    "dateFillFloat": "фон даты (плавающей)",
    "dateFillStatic": "фон даты",
    "dateText": "текст даты",
    "defaultWallpaper": "обои по умолчанию",
    "deliveryFailed": "ошибка отправки",
    "destructive": "опасное действие",
    "destructiveActionText": "текст опасного действия",
    "detailsArrow": "стрелка подробностей",
    "detailsText": "текст подробностей",
    "detailsView": "подробности",
    "dim": "затемнение",
    "disabledActionText": "текст неактивного действия",
    "disabledButton": "неактивная кнопка",
    "disabledText": "неактивный текст",
    "disclosureActions": "действия свайпа",
    "disclosureArrow": "стрелка «>»",
    "dot": "точка",
    "expanded": "развёрнутое",
    "extractedTint": "подсветка выбранного",
    "failedFg": "значок ошибки",
    "failedFill": "фон ошибки",
    "fg": "значок",
    "fileDescription": "описание файла",
    "fileDuration": "длительность файла",
    "fileTitle": "название файла",
    "foreground": "передний план",
    "frame": "рамка",
    "freeInputField": "поле ввода",
    "freeMonoIcon": "монохромная иконка",
    "freePlainInputField": "простое поле ввода",
    "freeText": "текст",
    "freeTextError": "текст ошибки",
    "freeTextSuccess": "текст успеха",
    "freeform": "свободные элементы",
    "gifsBg": "фон GIF",
    "gradientBg": "градиентный фон",
    "handle": "ручка",
    "helperLines": "вспомогательные линии",
    "highlight": "подсветка",
    "highlighted": "нажатый",
    "highlightedBg": "фон при нажатии",
    "historyNav": "кнопки прокрутки истории",
    "icon": "иконка",
    "inactive": "неактивный",
    "inactiveFill": "неактивная заливка",
    "inactiveForeground": "неактивный значок",
    "incoming": "входящие",
    "infoLinkText": "ссылка в описании",
    "infoPrimaryText": "текст описания",
    "inputBg": "фон поля ввода",
    "inputBorder": "рамка поля ввода",
    "inputButtonPanel": "панель кнопок бота",
    "inputClearButton": "кнопка очистки",
    "inputControl": "элемент поля ввода",
    "inputControl_v2": "элемент поля ввода",
    "inputFill": "заливка поля ввода",
    "inputHollowBg": "прозрачный фон поля ввода",
    "inputIcon": "иконка поля ввода",
    "inputMediaPanel": "панель стикеров и эмодзи",
    "inputPanel": "панель ввода",
    "inputPlaceholder": "подсказка в поле ввода",
    "inputPlaceholder_v2": "подсказка в поле ввода",
    "inputPlaceholderText": "текст подсказки",
    "inputStroke": "обводка поля ввода",
    "inputText": "текст в поле ввода",
    "inputText_v2": "текст в поле ввода",
    "intro": "приветствие",
    "itemBarChart": "полосы диаграммы",
    "itemBg": "фон строки",
    "itemBlocksBg": "фон строк в блоках",
    "itemHighlightedBg": "фон нажатой строки",
    "itemInputField": "поле ввода в строке",
    "itemModalBlocksBg": "фон строк в модальном окне",
    "itemSelectedBg": "фон выбранной строки",
    "itemSeparator": "разделитель строк",
    "keyboard": "клавиатура",
    "labels": "подписи",
    "linkHighlight": "подсветка ссылки",
    "linkText": "текст ссылки",
    "list": "списки",
    "mediaActiveControl": "активный элемент медиа",
    "mediaControlInnerBg": "фон кнопки медиа",
    "mediaDateAndStatusBg": "фон времени на медиа",
    "mediaDateAndStatusText": "время на медиа",
    "mediaHighlightOverlay": "подсветка медиа",
    "mediaInactiveControl": "неактивный элемент медиа",
    "mediaOverlayControl": "кнопка поверх медиа",
    "mediaPlaceholder": "заглушка медиа",
    "mediaRecordControl": "кнопка записи",
    "mediaRecordDot": "точка записи",
    "message": "сообщения",
    "messageDraftText": "текст черновика",
    "messageHighlightedText": "подсвеченный текст",
    "messageText": "текст сообщения",
    "micLevel": "уровень микрофона",
    "modalBlocksBg": "фон блоков в модальном окне",
    "modalPlainBg": "фон модального окна",
    "muteIcon": "иконка «без звука»",
    "name": "название",
    "navBar": "навигационная панель",
    "negative": "отрицательное",
    "neutral1": "нейтральный 1",
    "neutral2": "нейтральный 2",
    "notification": "уведомления",
    "onlineDot": "точка «в сети»",
    "opaqueBackground": "непрозрачный фон",
    "opaqueItemBg": "непрозрачный фон строки",
    "opaqueItemHighlightedBg": "непрозрачный фон нажатой строки",
    "opaqueItemSeparator": "непрозрачный разделитель",
    "outgoing": "исходящие",
    "outgoingCheck": "галочки прочтения",
    "pageIndicatorInactive": "неактивная точка страниц",
    "panelBg": "фон панели",
    "panelBgNoWallpaper": "фон панели без обоев",
    "panelContentControlOpaqueOverlay": "оверлей элемента (непрозрачный)",
    "panelContentControlOpaqueSelection": "выделение элемента (непрозрачное)",
    "panelContentControlVibrantOverlay": "оверлей элемента (размытый)",
    "panelContentControlVibrantSelection": "выделение элемента (размытое)",
    "panelContentOpaqueSearchOverlay": "оверлей поиска (непрозрачный)",
    "panelContentOpaqueSearchOverlayHighlight": "подсветка поиска (непрозрачная)",
    "panelContentOpaqueSearchOverlaySelected": "выбранный поиск (непрозрачный)",
    "panelContentVibrantOverlay": "оверлей (размытый)",
    "panelContentVibrantSearchOverlay": "оверлей поиска (размытый)",
    "panelContentVibrantSearchOverlayHighlight": "подсветка поиска (размытая)",
    "panelContentVibrantSearchOverlaySelected": "выбранный поиск (размытый)",
    "panelControl": "кнопки панели",
    "panelControl_v2": "кнопки панели",
    "panelControlAccent": "акцентная кнопка панели",
    "panelControlDestructive": "опасная кнопка панели",
    "panelControlDisabled": "неактивная кнопка панели",
    "panelHighlightedIcon": "выделенная иконка панели",
    "panelHighlightedIconBg": "фон выделенной иконки",
    "panelIcon": "иконка панели",
    "panelSeparator": "разделитель панели",
    "passcode": "код-пароль",
    "paymentOption": "способ оплаты",
    "pendingActivity": "индикатор отправки",
    "pendingIndicator": "индикатор ожидания",
    "pinnedArchiveAvatar": "аватар архива (закреплён)",
    "pinnedBadge": "значок закрепления",
    "pinnedItemBg": "фон закреплённого чата",
    "pinnedItemHighlightedBg": "фон нажатого закреплённого чата",
    "pinnedSearchBar": "закреплённый поиск",
    "placeholder": "заглушка",
    "placeholderText": "текст подсказки",
    "plainBg": "фон списка",
    "plainSeparator": "разделитель списка",
    "polls": "опросы",
    "positive": "положительное",
    "primary": "основной",
    "primaryText": "основной текст",
    "radioButton": "радиокнопка",
    "radioProgress": "прогресс радиокнопки",
    "radius": "радиус",
    "rangeViewFrame": "рамка выбора диапазона",
    "rangeViewMarker": "маркер диапазона",
    "reactionActiveBg": "фон своей реакции",
    "reactionActiveFg": "текст своей реакции",
    "reactionActiveMediaPlaceholder": "заглушка своей реакции",
    "reactionBadgeActiveBg": "фон счётчика реакций",
    "reactionInactiveBg": "фон реакции",
    "reactionInactiveFg": "текст реакции",
    "reactionInactiveMediaPlaceholder": "заглушка реакции",
    "regularSearchBar": "поиск",
    "root": "основа",
    "scam": "метка SCAM",
    "scrollIndicator": "полоса прокрутки",
    "searchBar": "поиск",
    "secondary": "второстепенный",
    "secondaryText": "второстепенный текст",
    "secretIcon": "иконка секретного чата",
    "secretTitle": "название секретного чата",
    "sectionHeaderBg": "фон заголовка секции",
    "sectionHeaderText": "текст заголовка секции",
    "sectionSeparator": "разделитель секций",
    "segmentedBg": "фон переключателя",
    "segmentedDivider": "разделитель переключателя",
    "segmentedFg": "выбранный сегмент",
    "segmentedText": "текст переключателя",
    "selectedIcon": "выбранная иконка",
    "selectedText": "выбранный текст",
    "selectionControl": "кружок выбора",
    "separator": "разделитель",
    "serviceMessage": "служебные сообщения",
    "shadow": "тень",
    "shareButtonBg": "фон кнопки «поделиться»",
    "shareButtonFg": "значок кнопки «поделиться»",
    "shareButtonStroke": "обводка кнопки «поделиться»",
    "standardActionText": "текст действия",
    "startButton": "кнопка «Начать»",
    "statusBar": "строка состояния",
    "stickerPlaceholder": "заглушка стикера",
    "stickerPlaceholderShimmer": "блик заглушки стикера",
    "stickersBg": "фон стикеров",
    "stickersSearchBg": "фон поиска стикеров",
    "stickersSearchControl": "кнопки поиска стикеров",
    "stickersSearchPlaceholder": "подсказка поиска стикеров",
    "stickersSearchPrimary": "текст поиска стикеров",
    "stickersSectionText": "заголовки наборов",
    "storySeen": "просмотренная история",
    "storyUnseen": "новая история",
    "storyUnseenPrivate": "новая история (близкие друзья)",
    "stroke": "обводка",
    "strongLines": "основные линии",
    "switch": "переключатель",
    "tabBar": "таббар",
    "text": "текст",
    "textHighlight": "подсветка текста",
    "textSelection": "выделение текста",
    "textSelectionKnob": "ручка выделения",
    "title": "заголовок",
    "top": "верх",
    "unpinnedArchiveAvatar": "аватар архива",
    "unreadBadgeActiveBg": "фон счётчика непрочитанных",
    "unreadBadgeActiveText": "текст счётчика непрочитанных",
    "unreadBadgeInactiveBg": "фон счётчика (без звука)",
    "unreadBadgeInactiveText": "текст счётчика (без звука)",
    "unreadBarBg": "фон «непрочитанные сообщения»",
    "unreadBarStroke": "обводка «непрочитанные сообщения»",
    "unreadBarText": "текст «непрочитанные сообщения»",
    "verifiedIconBg": "фон галочки верификации",
    "verifiedIconFg": "галочка верификации",
    "verticalOffset": "вертикальный сдвиг",
    "warning": "предупреждение",
    "withCustomWp": "с пользовательскими обоями",
    "withDefaultWp": "со стандартными обоями",
    "withWp": "с обоями",
    "withoutWp": "без обоев",
    "basedOn": "основана на",
    "animateMessageColors": "анимировать цвета сообщений",
    "navigationBar": "навигационная панель",
    "inputField": "поле ввода",
    "item": "строка",
    "fill": "заливка"
]

private func advancedThemeHumanize(_ key: String) -> String {
    if let word = advancedThemeWords[key] {
        return word
    }
    if let index = Int(key) {
        return "цвет \(index + 1)"
    }
    var words: [String] = []
    var current = ""
    for c in key {
        if c.isUppercase && !current.isEmpty {
            words.append(current)
            current = ""
        }
        if c != "_" {
            current.append(c)
        }
    }
    if !current.isEmpty {
        words.append(current)
    }
    return words.map { $0.lowercased() }.joined(separator: " ")
}

private func advancedThemeCapitalized(_ string: String) -> String {
    guard let first = string.first else {
        return string
    }
    return String(first).uppercased() + string.dropFirst()
}

func advancedThemeFieldTitle(path: [String]) -> String {
    guard let last = path.last else {
        return ""
    }
    if Int(last) != nil, path.count >= 2 {
        return advancedThemeCapitalized(advancedThemeHumanize(path[path.count - 2]) + ", " + advancedThemeHumanize(last))
    }
    return advancedThemeCapitalized(advancedThemeHumanize(last))
}

func advancedThemeSectionTitle(path: [String]) -> String {
    var components = Array(path.dropLast())
    if let last = path.last, Int(last) != nil, !components.isEmpty {
        components.removeLast()
    }
    if components.count <= 1 {
        let group = components.first ?? ""
        return advancedThemeGroupTitles[group] ?? advancedThemeCapitalized(advancedThemeHumanize(group))
    }
    return components.dropFirst().map { advancedThemeCapitalized(advancedThemeHumanize($0)) }.joined(separator: " › ")
}

private func advancedThemeGroupTitle(_ group: String) -> String {
    return advancedThemeGroupTitles[group] ?? advancedThemeCapitalized(advancedThemeHumanize(group))
}

// MARK: - Model

private final class AdvancedThemeEditorModel {
    let context: AccountContext
    let baseTheme: PresentationTheme
    private let initialLines: [AdvancedThemeLine]
    private(set) var lines: [AdvancedThemeLine]
    private(set) var theme: PresentationTheme
    private var undoStack: [[AdvancedThemeLine]] = []
    private var versionValue: Int = 0
    let version = ValuePromise<Int>(0, ignoreRepeated: true)
    var searchQuery: String = ""
    var onThemeUpdated: ((PresentationTheme) -> Void)?
    var pickerDelegate: AnyObject?
    private var pendingApply: DispatchWorkItem?

    init?(context: AccountContext, theme: PresentationTheme) {
        guard let text = encodePresentationTheme(theme) else {
            return nil
        }
        self.context = context
        self.baseTheme = theme
        let lines = parseAdvancedThemeLines(text)
        self.initialLines = lines
        self.lines = lines
        self.theme = theme
    }

    var canUndo: Bool {
        return !self.undoStack.isEmpty
    }

    var hasChanges: Bool {
        return self.lines != self.initialLines
    }

    var text: String {
        return renderAdvancedThemeLines(self.lines)
    }

    private func bump() {
        self.versionValue += 1
        self.version.set(self.versionValue)
    }

    func pushUndo() {
        self.undoStack.append(self.lines)
        if self.undoStack.count > 100 {
            self.undoStack.removeFirst()
        }
    }

    @discardableResult
    func apply(lines: [AdvancedThemeLine], recordUndo: Bool) -> Bool {
        let text = renderAdvancedThemeLines(lines)
        guard let data = text.data(using: .utf8), let decoded = makePresentationTheme(data: data) else {
            return false
        }
        let wallpaperChanged = zip(lines, self.initialLines).contains(where: { $0.0.path.contains("defaultWallpaper") && $0.0.value != $0.1.value }) || lines.count != self.initialLines.count
        let updatedTheme: PresentationTheme
        if wallpaperChanged {
            updatedTheme = decoded.withUpdated(name: nil, defaultWallpaper: decoded.chat.defaultWallpaper)
        } else {
            updatedTheme = decoded.withUpdated(name: nil, defaultWallpaper: self.baseTheme.chat.defaultWallpaper)
        }
        if recordUndo {
            self.pushUndo()
        }
        self.lines = lines
        self.theme = updatedTheme
        self.onThemeUpdated?(updatedTheme)
        self.bump()
        return true
    }

    @discardableResult
    func setValue(_ value: String, at index: Int, recordUndo: Bool) -> Bool {
        self.pendingApply?.cancel()
        self.pendingApply = nil
        guard index >= 0 && index < self.lines.count else {
            return false
        }
        var lines = self.lines
        lines[index].value = value
        return self.apply(lines: lines, recordUndo: recordUndo)
    }

    func setValueDeferred(_ value: String, at index: Int) {
        self.pendingApply?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else {
                return
            }
            self.pendingApply = nil
            self.applyDeferred(value, at: index)
        }
        self.pendingApply = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: item)
    }

    private func applyDeferred(_ value: String, at index: Int) {
        guard index >= 0 && index < self.lines.count else {
            return
        }
        var lines = self.lines
        lines[index].value = value
        self.apply(lines: lines, recordUndo: false)
    }

    func replaceColorEverywhere(_ oldValue: String, with newValue: String, recordUndo: Bool) -> Bool {
        var lines = self.lines
        let comparable = oldValue.lowercased()
        for i in 0 ..< lines.count {
            if let value = lines[i].value, value.lowercased() == comparable {
                lines[i].value = newValue
            }
        }
        return self.apply(lines: lines, recordUndo: recordUndo)
    }

    func undo() {
        guard let previous = self.undoStack.popLast() else {
            return
        }
        self.apply(lines: previous, recordUndo: false)
    }

    func reset() {
        self.apply(lines: self.initialLines, recordUndo: true)
    }

    func load(text: String) -> Bool {
        let lines = parseAdvancedThemeLines(text)
        if lines.isEmpty {
            return false
        }
        return self.apply(lines: lines, recordUndo: true)
    }

    func refresh() {
        self.bump()
    }

    var groups: [(String, Int)] {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for line in self.lines {
            guard let value = line.value, line.path.count > 1, let group = line.path.first else {
                continue
            }
            if case .other = advancedThemeValueKind(value) {
                continue
            }
            if counts[group] == nil {
                order.append(group)
            }
            counts[group, default: 0] += 1
        }
        let sorted = order.sorted { lhs, rhs in
            let lhsIndex = advancedThemeGroupOrder.firstIndex(of: lhs) ?? Int.max
            let rhsIndex = advancedThemeGroupOrder.firstIndex(of: rhs) ?? Int.max
            return lhsIndex < rhsIndex
        }
        return sorted.map { ($0, counts[$0] ?? 0) }
    }

    var palette: [(String, Int)] {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for line in self.lines {
            guard let value = line.value, case .color = advancedThemeValueKind(value), value.lowercased() != "clear" else {
                continue
            }
            let key = value.lowercased()
            if counts[key] == nil {
                order.append(key)
            }
            counts[key, default: 0] += 1
        }
        let sorted = order.enumerated().sorted { lhs, rhs in
            let lhsCount = counts[lhs.element] ?? 0
            let rhsCount = counts[rhs.element] ?? 0
            if lhsCount != rhsCount {
                return lhsCount > rhsCount
            }
            return lhs.offset < rhs.offset
        }
        return sorted.prefix(40).map { ($0.element, counts[$0.element] ?? 0) }
    }

    func valueIndex(forTopLevelKey key: String) -> Int? {
        return self.lines.firstIndex(where: { $0.path == [key] && $0.value != nil })
    }
}

// MARK: - Swatch

private func advancedThemeSwatchImage(_ color: UIColor, borderColor: UIColor) -> UIImage? {
    let size = CGSize(width: 28.0, height: 28.0)
    return generateImage(size, rotatedContext: { size, context in
        let bounds = CGRect(origin: CGPoint(), size: size)
        context.clear(bounds)
        let path = UIBezierPath(roundedRect: bounds.insetBy(dx: 1.0, dy: 1.0), cornerRadius: 7.0)
        context.saveGState()
        context.addPath(path.cgPath)
        context.clip()
        if color.alpha < 1.0 {
            context.setFillColor(UIColor.white.cgColor)
            context.fill(bounds)
            context.setFillColor(UIColor(rgb: 0xcccccc).cgColor)
            let cell: CGFloat = 7.0
            var y: CGFloat = 0.0
            var row = 0
            while y < size.height {
                var x: CGFloat = (row % 2 == 0) ? 0.0 : cell
                while x < size.width {
                    context.fill(CGRect(x: x, y: y, width: cell, height: cell))
                    x += cell * 2.0
                }
                y += cell
                row += 1
            }
        }
        context.setFillColor(color.cgColor)
        context.fill(bounds)
        context.restoreGState()
        context.addPath(path.cgPath)
        context.setStrokeColor(borderColor.cgColor)
        context.setLineWidth(1.0)
        context.strokePath()
    })
}

// MARK: - Entries

private enum AdvancedThemeEditorAction: Equatable {
    case openGroup(String)
    case undo
    case reset
    case importFile
    case exportFile
    case sendToSavedMessages
}

private final class AdvancedThemeEditorArguments {
    let context: AccountContext
    let perform: (AdvancedThemeEditorAction) -> Void
    let editColor: (Int) -> Void
    let setBool: (Int, Bool) -> Void
    let cycleChoice: (Int) -> Void
    let updateSearch: (String) -> Void
    let editPaletteColor: (String) -> Void

    init(context: AccountContext, perform: @escaping (AdvancedThemeEditorAction) -> Void, editColor: @escaping (Int) -> Void, setBool: @escaping (Int, Bool) -> Void, cycleChoice: @escaping (Int) -> Void, updateSearch: @escaping (String) -> Void, editPaletteColor: @escaping (String) -> Void) {
        self.context = context
        self.perform = perform
        self.editColor = editColor
        self.setBool = setBool
        self.cycleChoice = cycleChoice
        self.updateSearch = updateSearch
        self.editPaletteColor = editPaletteColor
    }
}

private enum AdvancedThemeEditorEntryKind: Equatable {
    case preview(PresentationTheme, Int)
    case header(String)
    case info(String)
    case action(String, Bool, AdvancedThemeEditorAction)
    case disclosure(String, String, AdvancedThemeEditorAction)
    case color(Int, String, String, String)
    case toggle(Int, String, Bool)
    case choice(Int, String, String)
    case search(String)
    case palette(String, Int)

    static func ==(lhs: AdvancedThemeEditorEntryKind, rhs: AdvancedThemeEditorEntryKind) -> Bool {
        switch lhs {
        case let .preview(lhsTheme, lhsVersion):
            if case let .preview(rhsTheme, rhsVersion) = rhs, lhsTheme === rhsTheme, lhsVersion == rhsVersion {
                return true
            }
            return false
        case let .header(lhsText):
            if case let .header(rhsText) = rhs, lhsText == rhsText {
                return true
            }
            return false
        case let .info(lhsText):
            if case let .info(rhsText) = rhs, lhsText == rhsText {
                return true
            }
            return false
        case let .action(lhsTitle, lhsDestructive, lhsAction):
            if case let .action(rhsTitle, rhsDestructive, rhsAction) = rhs, lhsTitle == rhsTitle, lhsDestructive == rhsDestructive, lhsAction == rhsAction {
                return true
            }
            return false
        case let .disclosure(lhsTitle, lhsLabel, lhsAction):
            if case let .disclosure(rhsTitle, rhsLabel, rhsAction) = rhs, lhsTitle == rhsTitle, lhsLabel == rhsLabel, lhsAction == rhsAction {
                return true
            }
            return false
        case let .color(lhsIndex, lhsTitle, lhsDetail, lhsValue):
            if case let .color(rhsIndex, rhsTitle, rhsDetail, rhsValue) = rhs, lhsIndex == rhsIndex, lhsTitle == rhsTitle, lhsDetail == rhsDetail, lhsValue == rhsValue {
                return true
            }
            return false
        case let .toggle(lhsIndex, lhsTitle, lhsValue):
            if case let .toggle(rhsIndex, rhsTitle, rhsValue) = rhs, lhsIndex == rhsIndex, lhsTitle == rhsTitle, lhsValue == rhsValue {
                return true
            }
            return false
        case let .choice(lhsIndex, lhsTitle, lhsValue):
            if case let .choice(rhsIndex, rhsTitle, rhsValue) = rhs, lhsIndex == rhsIndex, lhsTitle == rhsTitle, lhsValue == rhsValue {
                return true
            }
            return false
        case let .search(lhsQuery):
            if case let .search(rhsQuery) = rhs, lhsQuery == rhsQuery {
                return true
            }
            return false
        case let .palette(lhsValue, lhsCount):
            if case let .palette(rhsValue, rhsCount) = rhs, lhsValue == rhsValue, lhsCount == rhsCount {
                return true
            }
            return false
        }
    }
}

private struct AdvancedThemeEditorEntry: ItemListNodeEntry {
    let stableId: Int
    let sectionId: Int32
    let kind: AdvancedThemeEditorEntryKind

    var section: ItemListSectionId {
        return self.sectionId
    }

    static func ==(lhs: AdvancedThemeEditorEntry, rhs: AdvancedThemeEditorEntry) -> Bool {
        return lhs.stableId == rhs.stableId && lhs.sectionId == rhs.sectionId && lhs.kind == rhs.kind
    }

    static func <(lhs: AdvancedThemeEditorEntry, rhs: AdvancedThemeEditorEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AdvancedThemeEditorArguments
        switch self.kind {
        case let .preview(theme, _):
            let fullPresentationData = arguments.context.sharedContext.currentPresentationData.with { $0 }
            let strings = fullPresentationData.strings
            return ThemeSettingsChatPreviewItem(context: arguments.context, systemStyle: .glass, theme: fullPresentationData.theme, componentTheme: theme, strings: strings, sectionId: self.section, fontSize: fullPresentationData.chatFontSize, chatBubbleCorners: fullPresentationData.chatBubbleCorners, wallpaper: theme.chat.defaultWallpaper, dateTimeFormat: fullPresentationData.dateTimeFormat, nameDisplayOrder: fullPresentationData.nameDisplayOrder, messageItems: [
                ChatPreviewMessageItem(outgoing: false, reply: ("Telepath", "Как тебе новая тема?"), text: "Каждый цвет здесь можно поменять 🎨", nameColor: .preset(.blue), backgroundEmojiId: nil),
                ChatPreviewMessageItem(outgoing: true, reply: nil, text: "Выглядит отлично!", nameColor: .preset(.blue), backgroundEmojiId: nil)
            ])
        case let .header(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .action(title, destructive, action):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: destructive ? .destructive : .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.perform(action)
            })
        case let .disclosure(title, label, action):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.perform(action)
            })
        case let .color(index, title, detail, value):
            let color = advancedThemeColor(value) ?? UIColor.clear
            let swatch = advancedThemeSwatchImage(color, borderColor: presentationData.theme.list.itemPlainSeparatorColor) ?? UIImage()
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: "", labelStyle: .image(image: swatch, size: CGSize(width: 28.0, height: 28.0)), additionalDetailLabel: detail, sectionId: self.section, style: .blocks, action: {
                arguments.editColor(index)
            })
        case let .toggle(index, title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: { updatedValue in
                arguments.setBool(index, updatedValue)
            })
        case let .choice(index, title, value):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: value, sectionId: self.section, style: .blocks, disclosureStyle: .optionArrows, action: {
                arguments.cycleChoice(index)
            })
        case let .search(query):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(), text: query, placeholder: "Поиск: «фон», «пузырь», «bubble», «007aff»…", type: .regular(capitalization: false, autocorrection: false), clearType: .always, sectionId: self.section, textUpdated: { value in
                arguments.updateSearch(value)
            }, action: {})
        case let .palette(value, count):
            let color = advancedThemeColor(value) ?? UIColor.clear
            let swatch = advancedThemeSwatchImage(color, borderColor: presentationData.theme.list.itemPlainSeparatorColor) ?? UIImage()
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: "#\(value)", label: "", labelStyle: .image(image: swatch, size: CGSize(width: 28.0, height: 28.0)), additionalDetailLabel: "используется: \(count)", sectionId: self.section, style: .blocks, action: {
                arguments.editPaletteColor(value)
            })
        }
    }
}

private func advancedThemeFieldEntries(model: AdvancedThemeEditorModel, filter: (AdvancedThemeLine) -> Bool, firstSectionId: Int32, limit: Int, showPath: Bool) -> [AdvancedThemeEditorEntry] {
    // Entries must be strictly ascending by stable id: a header takes the even id before its first
    // row, a row the odd id of its line, so both stay stable while values change.
    let baseId = 100000
    var entries: [AdvancedThemeEditorEntry] = []
    var sectionId = firstSectionId - 1
    var currentSectionTitle: String?
    var count = 0
    for (index, line) in model.lines.enumerated() {
        guard let value = line.value, line.path.count > 1, filter(line) else {
            continue
        }
        let kind = advancedThemeValueKind(value)
        if case .other = kind {
            continue
        }
        if count >= limit {
            break
        }
        count += 1
        let sectionTitle = advancedThemeSectionTitle(path: line.path)
        if sectionTitle != currentSectionTitle {
            currentSectionTitle = sectionTitle
            sectionId += 1
            entries.append(AdvancedThemeEditorEntry(stableId: baseId + index * 2, sectionId: sectionId, kind: .header(sectionTitle.uppercased())))
        }
        let title = advancedThemeFieldTitle(path: line.path)
        let rawPath = line.path.joined(separator: ".")
        switch kind {
        case .color:
            let detail = showPath ? "#\(value) · \(rawPath)" : "#\(value) · \(line.path.dropFirst().joined(separator: "."))"
            entries.append(AdvancedThemeEditorEntry(stableId: baseId + index * 2 + 1, sectionId: sectionId, kind: .color(index, title, detail, value)))
        case .bool:
            entries.append(AdvancedThemeEditorEntry(stableId: baseId + index * 2 + 1, sectionId: sectionId, kind: .toggle(index, title, value.lowercased() == "true")))
        case .choice:
            let display: String
            switch value.lowercased() {
            case "black":
                display = "тёмный текст"
            case "white":
                display = "светлый текст"
            case "light":
                display = "светлая"
            case "dark":
                display = "тёмная"
            default:
                display = value
            }
            entries.append(AdvancedThemeEditorEntry(stableId: baseId + index * 2 + 1, sectionId: sectionId, kind: .choice(index, title, display)))
        case .other:
            break
        }
    }
    return entries
}

private func advancedThemeMainEntries(model: AdvancedThemeEditorModel) -> [AdvancedThemeEditorEntry] {
    var entries: [AdvancedThemeEditorEntry] = []
    entries.append(AdvancedThemeEditorEntry(stableId: 0, sectionId: 0, kind: .preview(model.theme, 0)))

    entries.append(AdvancedThemeEditorEntry(stableId: 1, sectionId: 1, kind: .search(model.searchQuery)))

    let query = model.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if !query.isEmpty {
        let normalizedQuery = query.hasPrefix("#") ? String(query.dropFirst()) : query
        let results = advancedThemeFieldEntries(model: model, filter: { line in
            let title = (advancedThemeSectionTitle(path: line.path) + " " + advancedThemeFieldTitle(path: line.path)).lowercased()
            let raw = line.path.joined(separator: ".").lowercased()
            let value = (line.value ?? "").lowercased()
            return title.contains(normalizedQuery) || raw.contains(normalizedQuery) || value.hasPrefix(normalizedQuery)
        }, firstSectionId: 2, limit: 150, showPath: true)
        if results.isEmpty {
            entries.append(AdvancedThemeEditorEntry(stableId: 2, sectionId: 1, kind: .info("Ничего не найдено")))
        } else {
            entries.append(contentsOf: results)
        }
        return entries
    }

    entries.append(AdvancedThemeEditorEntry(stableId: 2, sectionId: 1, kind: .info("Все цвета приложения разложены по разделам ниже. Изменения сразу видны в превью сверху. Под каждым цветом указан его ключ — такой же, как в файле .tgios-theme.")))

    entries.append(AdvancedThemeEditorEntry(stableId: 10, sectionId: 2, kind: .header("РАЗДЕЛЫ")))
    var stableId = 11
    for (group, count) in model.groups {
        entries.append(AdvancedThemeEditorEntry(stableId: stableId, sectionId: 2, kind: .disclosure(advancedThemeGroupTitle(group), "\(count)", .openGroup(group))))
        stableId += 1
    }

    if let darkIndex = model.valueIndex(forTopLevelKey: "dark") {
        entries.append(AdvancedThemeEditorEntry(stableId: 200, sectionId: 3, kind: .header("ОБЩЕЕ")))
        let isDark = (model.lines[darkIndex].value ?? "").lowercased() == "true"
        entries.append(AdvancedThemeEditorEntry(stableId: 201, sectionId: 3, kind: .toggle(darkIndex, "Тёмная тема (для системных элементов)", isDark)))
    }

    entries.append(AdvancedThemeEditorEntry(stableId: 300, sectionId: 4, kind: .header("ИЗМЕНЕНИЯ")))
    if model.canUndo {
        entries.append(AdvancedThemeEditorEntry(stableId: 301, sectionId: 4, kind: .action("Отменить последнее изменение", false, .undo)))
    }
    entries.append(AdvancedThemeEditorEntry(stableId: 302, sectionId: 4, kind: .action("Сбросить все изменения", true, .reset)))

    entries.append(AdvancedThemeEditorEntry(stableId: 400, sectionId: 5, kind: .header("ФАЙЛ ТЕМЫ")))
    entries.append(AdvancedThemeEditorEntry(stableId: 401, sectionId: 5, kind: .action("Импортировать .tgios-theme", false, .importFile)))
    entries.append(AdvancedThemeEditorEntry(stableId: 402, sectionId: 5, kind: .action("Экспортировать файл…", false, .exportFile)))
    entries.append(AdvancedThemeEditorEntry(stableId: 403, sectionId: 5, kind: .action("Отправить файл в «Избранное»", false, .sendToSavedMessages)))

    let palette = model.palette
    if !palette.isEmpty {
        entries.append(AdvancedThemeEditorEntry(stableId: 500, sectionId: 6, kind: .header("ПАЛИТРА: ЗАМЕНИТЬ ЦВЕТ ВЕЗДЕ")))
        var paletteId = 501
        for (value, count) in palette {
            entries.append(AdvancedThemeEditorEntry(stableId: paletteId, sectionId: 6, kind: .palette(value, count)))
            paletteId += 1
        }
        entries.append(AdvancedThemeEditorEntry(stableId: 600, sectionId: 6, kind: .info("Нажмите на цвет, чтобы заменить его во всех местах темы сразу — например, поменять акцентный синий на свой.")))
    }

    return entries
}

private func advancedThemeGroupEntries(model: AdvancedThemeEditorModel, group: String) -> [AdvancedThemeEditorEntry] {
    var entries: [AdvancedThemeEditorEntry] = []
    entries.append(AdvancedThemeEditorEntry(stableId: 0, sectionId: 0, kind: .preview(model.theme, 0)))
    entries.append(contentsOf: advancedThemeFieldEntries(model: model, filter: { $0.path.first == group }, firstSectionId: 1, limit: Int.max, showPath: false))
    return entries
}

// MARK: - Presentation helpers

private func advancedThemeTopPresenter(_ controller: ViewController?) -> UIViewController? {
    guard var top = controller?.view.window?.rootViewController else {
        return nil
    }
    while let presented = top.presentedViewController {
        top = presented
    }
    return top
}

@available(iOS 15.0, *)
private final class AdvancedThemeColorPickerDelegate: NSObject, UIColorPickerViewControllerDelegate {
    let update: (UIColor, Bool) -> Void

    init(update: @escaping (UIColor, Bool) -> Void) {
        self.update = update
    }

    func colorPickerViewController(_ viewController: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
        self.update(color, continuously)
    }

    func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
        self.update(viewController.selectedColor, false)
    }
}

// MARK: - Controller

public func advancedThemeEditorController(context: AccountContext, theme: PresentationTheme, themeTitle: String, updated: @escaping (PresentationTheme) -> Void) -> ViewController? {
    guard let model = AdvancedThemeEditorModel(context: context, theme: theme) else {
        return nil
    }
    model.onThemeUpdated = updated

    var pushControllerImpl: ((ViewController) -> Void)?
    var presentControllerImpl: ((ViewController) -> Void)?
    var presenterImpl: (() -> ViewController?)?
    var dismissImpl: (() -> Void)?

    let showAlert: (String) -> Void = { text in
        presentControllerImpl?(textAlertController(context: context, title: nil, text: text, actions: [TextAlertAction(type: .defaultAction, title: "OK", action: {})]))
    }

    let openColorPicker: (ViewController?, UIColor, @escaping (String, Bool) -> Void) -> Void = { sourceController, initialColor, apply in
        guard #available(iOS 15.0, *), let presenter = advancedThemeTopPresenter(sourceController ?? presenterImpl?()) else {
            return
        }
        let picker = UIColorPickerViewController()
        picker.supportsAlpha = true
        picker.selectedColor = initialColor
        let delegate = AdvancedThemeColorPickerDelegate(update: { color, continuously in
            apply(advancedThemeColorString(color), continuously)
        })
        model.pickerDelegate = delegate
        picker.delegate = delegate
        if let sheet = picker.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
            sheet.largestUndimmedDetentIdentifier = .medium
        }
        presenter.present(picker, animated: true)
    }

    let themeFileName: () -> String = {
        let trimmed = themeTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? "Telepath" : trimmed
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_"))
        let sanitized = String(base.unicodeScalars.filter { allowed.contains($0) })
        return (sanitized.isEmpty ? "Telepath" : sanitized) + ".tgios-theme"
    }

    let arguments = AdvancedThemeEditorArguments(context: context, perform: { action in
        switch action {
        case let .openGroup(group):
            if let controller = advancedThemeGroupController(context: context, model: model, group: group, presentAlert: showAlert, openColorPicker: openColorPicker) {
                pushControllerImpl?(controller)
            }
        case .undo:
            model.undo()
        case .reset:
            presentControllerImpl?(textAlertController(context: context, title: "Сбросить изменения?", text: "Все цвета вернутся к тем, что были при открытии редактора.", actions: [TextAlertAction(type: .genericAction, title: "Отмена", action: {}), TextAlertAction(type: .destructiveAction, title: "Сбросить", action: {
                model.reset()
            })]))
        case .importFile:
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let picker = legacyICloudFilePicker(theme: presentationData.theme, mode: .import, documentTypes: ["org.telegram.Telegram-iOS.theme", "public.data", "public.plain-text"], completion: { urls in
                guard let url = urls.first else {
                    return
                }
                let accessing = url.startAccessingSecurityScopedResource()
                defer {
                    if accessing {
                        url.stopAccessingSecurityScopedResource()
                    }
                }
                if let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8), model.load(text: text) {
                } else {
                    showAlert("Не удалось прочитать файл темы. Нужен файл .tgios-theme из Telegram для iOS.")
                }
            })
            presentControllerImpl?(picker)
        case .exportFile:
            let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(themeFileName())
            do {
                try model.text.data(using: .utf8)?.write(to: url, options: .atomic)
            } catch {
                showAlert("Не удалось сохранить файл темы.")
                return
            }
            guard let presenter = advancedThemeTopPresenter(presenterImpl?()) else {
                return
            }
            let activityController = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            if let popover = activityController.popoverPresentationController {
                popover.sourceView = presenter.view
                popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.maxY - 1.0, width: 1.0, height: 1.0)
            }
            presenter.present(activityController, animated: true)
        case .sendToSavedMessages:
            guard let data = model.text.data(using: .utf8) else {
                return
            }
            let resource = LocalFileMediaResource(fileId: Int64.random(in: Int64.min ... Int64.max))
            context.engine.resources.storeResourceData(id: EngineMediaResource.Id(resource.id), data: data, synchronous: true)
            let file = TelegramMediaFile(fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: resource.fileId), partialReference: nil, resource: resource, previewRepresentations: [], videoThumbnails: [], immediateThumbnailData: nil, mimeType: "application/x-tgtheme-ios", size: Int64(data.count), attributes: [.FileName(fileName: themeFileName())], alternativeRepresentations: [])
            let message = EnqueueMessage.message(text: "", attributes: [], inlineStickers: [:], mediaReference: .standalone(media: file), threadId: nil, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])
            let _ = enqueueMessages(account: context.account, peerId: context.account.peerId, messages: [message]).start()
            showAlert("Файл темы отправлен в «Избранное».")
        }
    }, editColor: { index in
        guard index < model.lines.count, let value = model.lines[index].value else {
            return
        }
        model.pushUndo()
        openColorPicker(nil, advancedThemeColor(value) ?? .clear, { newValue, continuously in
            if continuously {
                model.setValueDeferred(newValue, at: index)
            } else if !model.setValue(newValue, at: index, recordUndo: false) {
                showAlert("Этот цвет нельзя применить.")
            }
        })
    }, setBool: { index, value in
        if !model.setValue(value ? "true" : "false", at: index, recordUndo: true) {
            model.refresh()
        }
    }, cycleChoice: { index in
        guard index < model.lines.count, let value = model.lines[index].value, case let .choice(options) = advancedThemeValueKind(value) else {
            return
        }
        let currentIndex = options.firstIndex(of: value.lowercased()) ?? 0
        let next = options[(currentIndex + 1) % options.count]
        if !model.setValue(next, at: index, recordUndo: true) {
            model.refresh()
        }
    }, updateSearch: { query in
        model.searchQuery = query
        model.refresh()
    }, editPaletteColor: { value in
        model.pushUndo()
        var currentValue = value
        openColorPicker(nil, advancedThemeColor(value) ?? .clear, { newValue, continuously in
            if continuously {
                return
            }
            if newValue.lowercased() == currentValue.lowercased() {
                return
            }
            if model.replaceColorEverywhere(currentValue, with: newValue, recordUndo: false) {
                currentValue = newValue
            } else {
                showAlert("Этот цвет нельзя применить.")
            }
        })
    })

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, model.version.get())
    |> map { presentationData, version -> (ItemListControllerState, (ItemListNodeState, AdvancedThemeEditorArguments)) in
        let rightButton = ItemListNavigationButton(content: .icon(.done), style: .bold, enabled: true, action: {
            dismissImpl?()
        })
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("Редактор темы"), leftNavigationButton: nil, rightNavigationButton: rightButton, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back), animateChanges: false)
        var entries = advancedThemeMainEntries(model: model)
        if let first = entries.first, case let .preview(theme, _) = first.kind {
            entries[0] = AdvancedThemeEditorEntry(stableId: first.stableId, sectionId: first.sectionId, kind: .preview(theme, version))
        }
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    pushControllerImpl = { [weak controller] c in
        controller?.push(c)
    }
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    presenterImpl = { [weak controller] in
        return controller
    }
    dismissImpl = { [weak controller] in
        controller?.view.endEditing(true)
        let _ = controller?.dismiss()
    }
    return controller
}

private func advancedThemeGroupController(context: AccountContext, model: AdvancedThemeEditorModel, group: String, presentAlert: @escaping (String) -> Void, openColorPicker: @escaping (ViewController?, UIColor, @escaping (String, Bool) -> Void) -> Void) -> ViewController? {
    var dismissImpl: (() -> Void)?
    var sourceControllerImpl: (() -> ViewController?)?

    let arguments = AdvancedThemeEditorArguments(context: context, perform: { _ in
    }, editColor: { index in
        guard index < model.lines.count, let value = model.lines[index].value else {
            return
        }
        model.pushUndo()
        openColorPicker(sourceControllerImpl?(), advancedThemeColor(value) ?? .clear, { newValue, continuously in
            if continuously {
                model.setValueDeferred(newValue, at: index)
            } else if !model.setValue(newValue, at: index, recordUndo: false) {
                presentAlert("Этот цвет нельзя применить.")
            }
        })
    }, setBool: { index, value in
        if !model.setValue(value ? "true" : "false", at: index, recordUndo: true) {
            model.refresh()
        }
    }, cycleChoice: { index in
        guard index < model.lines.count, let value = model.lines[index].value, case let .choice(options) = advancedThemeValueKind(value) else {
            return
        }
        let currentIndex = options.firstIndex(of: value.lowercased()) ?? 0
        let next = options[(currentIndex + 1) % options.count]
        if !model.setValue(next, at: index, recordUndo: true) {
            model.refresh()
        }
    }, updateSearch: { _ in
    }, editPaletteColor: { _ in
    })

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, model.version.get())
    |> map { presentationData, version -> (ItemListControllerState, (ItemListNodeState, AdvancedThemeEditorArguments)) in
        let rightButton = ItemListNavigationButton(content: .icon(.done), style: .bold, enabled: true, action: {
            dismissImpl?()
        })
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(advancedThemeGroupTitle(group)), leftNavigationButton: nil, rightNavigationButton: rightButton, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back), animateChanges: false)
        var entries = advancedThemeGroupEntries(model: model, group: group)
        if let first = entries.first, case let .preview(theme, _) = first.kind {
            entries[0] = AdvancedThemeEditorEntry(stableId: first.stableId, sectionId: first.sectionId, kind: .preview(theme, version))
        }
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    dismissImpl = { [weak controller] in
        let _ = controller?.dismiss()
    }
    sourceControllerImpl = { [weak controller] in
        return controller
    }
    return controller
}
