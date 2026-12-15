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
import VenggramCore

// Венграм: оформление. Темы Венграм — это готовые сочетания встроенной темы Telegram, акцентного цвета и цвета
// своих сообщений. Применяются через обычные настройки темы, поэтому их можно дальше менять в «Оформлении» Telegram
// и они переживают перезапуск.

struct VGThemePreset: Equatable {
    let id: Int32
    let title: String
    let subtitle: String
    let isDark: Bool
    let accent: UInt32
    let bubbles: [UInt32]
}

enum VGThemePresets {
    /// Индексы 900+ не пересекаются с пресетами Telegram (101–106).
    static let all: [VGThemePreset] = [
        VGThemePreset(id: 901, title: "Венграм", subtitle: "Чистый чёрный (OLED), фиолетовый акцент", isDark: true, accent: 0x9472EE, bubbles: [0x6A3DE8, 0x9C4DFF]),
        VGThemePreset(id: 902, title: "Неон", subtitle: "Чёрный фон, бирюзовое свечение", isDark: true, accent: 0x00D8FF, bubbles: [0x0077B6, 0x00A6A6]),
        VGThemePreset(id: 903, title: "Багровый", subtitle: "Чёрный фон, красный акцент", isDark: true, accent: 0xFF4D6A, bubbles: [0xA4161A, 0xD7263D]),
        VGThemePreset(id: 904, title: "Золото", subtitle: "Чёрный фон, золотой акцент", isDark: true, accent: 0xF5B700, bubbles: [0x7A5200, 0xA87400]),
        VGThemePreset(id: 905, title: "Изумруд", subtitle: "Чёрный фон, зелёный акцент", isDark: true, accent: 0x2ED47A, bubbles: [0x0B6E4F, 0x138A5E]),
        VGThemePreset(id: 906, title: "Лаванда", subtitle: "Светлая, сиреневые сообщения", isDark: false, accent: 0x7E5FE5, bubbles: [0xEDE4FF]),
        VGThemePreset(id: 907, title: "Мята", subtitle: "Светлая, мятные сообщения", isDark: false, accent: 0x00A884, bubbles: [0xD9FDD3]),
        VGThemePreset(id: 908, title: "Персик", subtitle: "Светлая, тёплые сообщения", isDark: false, accent: 0xF07C2A, bubbles: [0xFFE8D6])
    ]

    static func preset(id: Int32) -> VGThemePreset? {
        return all.first(where: { $0.id == id })
    }
}

/// Встроенная тема Telegram, на которой строится пресет, с учётом режима без пузырей.
private func vgBaseTheme(isDark: Bool, bubbleMode: Bool) -> PresentationThemeReference {
    if bubbleMode {
        return .builtin(isDark ? .night : .day)
    } else {
        return .builtin(isDark ? .neutralNight : .neutral)
    }
}

/// Какой пресет Венграм сейчас применён, если применён.
private func vgCurrentPresetId(_ settings: PresentationThemeSettings) -> Int32? {
    let theme = settings.currentModeTheme
    guard let accent = settings.themeSpecificAccentColors[theme.index], let preset = VGThemePresets.preset(id: accent.index) else {
        return nil
    }
    if theme == vgBaseTheme(isDark: preset.isDark, bubbleMode: settings.chatBubbleSettings.bubbleMode) {
        return preset.id
    }
    return nil
}

private func vgApplyPreset(_ preset: VGThemePreset?, accountManager: AccountManager<TelegramAccountManagerTypes>) {
    let _ = updatePresentationThemeSettingsInteractively(accountManager: accountManager, { current in
        var updated = current
        let bubbleMode = current.chatBubbleSettings.bubbleMode
        var accents = updated.themeSpecificAccentColors

        if let preset = preset {
            let theme = vgBaseTheme(isDark: preset.isDark, bubbleMode: bubbleMode)
            accents[theme.index] = PresentationThemeAccentColor(index: preset.id, baseColor: .preset, accentColor: preset.accent, bubbleColors: preset.bubbles, wallpaper: nil)
            updated.currentModeTheme = theme
            if preset.isDark {
                // Ночной режим по расписанию тоже открывает эту тему, а не стандартную ночную.
                var automatic = updated.currentModeAutomaticThemeSwitchSetting
                automatic.theme = theme
                updated.currentModeAutomaticThemeSwitchSetting = automatic
            }
        } else {
            // Стандартная тема Telegram: убираем цвета Венграм со всех тем, где они стояли.
            for (key, accent) in accents where VGThemePresets.preset(id: accent.index) != nil {
                accents[key] = nil
            }
            updated.currentModeTheme = bubbleMode ? .builtin(.dayClassic) : .builtin(.neutral)
        }
        updated.themeSpecificAccentColors = accents
        return updated
    }).start()
}

private enum VGBubbleShape: Int32, CaseIterable {
    case sharp = 8
    case medium = 12
    case standard = 16

    var title: String {
        switch self {
        case .sharp:
            return "Острые"
        case .medium:
            return "Средние"
        case .standard:
            return "Стандартные"
        }
    }

    var auxiliaryRadius: Int32 {
        return self.rawValue / 2
    }
}

private enum VGAppearanceAction {
    case preset(Int32)
    case standard
    case bubbles(VGBubbleShape)
    case mergeCorners(Bool)
    case largeEmoji(Bool)
    case reduceMotion(Bool)
}

private final class VGAppearanceArguments {
    let perform: (VGAppearanceAction) -> Void

    init(perform: @escaping (VGAppearanceAction) -> Void) {
        self.perform = perform
    }
}

private enum VGAppearanceEntry: ItemListNodeEntry {
    case header(id: Int32, section: Int32, text: String)
    case footer(id: Int32, section: Int32, text: String)
    case check(id: Int32, section: Int32, title: String, subtitle: String?, checked: Bool, action: VGAppearanceAction)
    case toggle(id: Int32, section: Int32, title: String, subtitle: String?, value: Bool, action: (Bool) -> VGAppearanceAction)

    var section: ItemListSectionId {
        switch self {
        case let .header(_, section, _), let .footer(_, section, _), let .check(_, section, _, _, _, _), let .toggle(_, section, _, _, _, _):
            return section
        }
    }

    var stableId: Int32 {
        switch self {
        case let .header(id, _, _), let .footer(id, _, _), let .check(id, _, _, _, _, _), let .toggle(id, _, _, _, _, _):
            return id
        }
    }

    static func ==(lhs: VGAppearanceEntry, rhs: VGAppearanceEntry) -> Bool {
        switch lhs {
        case let .header(id, section, text):
            if case .header(id, section, text) = rhs {
                return true
            }
            return false
        case let .footer(id, section, text):
            if case .footer(id, section, text) = rhs {
                return true
            }
            return false
        case let .check(id, section, title, subtitle, checked, _):
            if case .check(id, section, title, subtitle, checked, _) = rhs {
                return true
            }
            return false
        case let .toggle(id, section, title, subtitle, value, _):
            if case .toggle(id, section, title, subtitle, value, _) = rhs {
                return true
            }
            return false
        }
    }

    static func <(lhs: VGAppearanceEntry, rhs: VGAppearanceEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! VGAppearanceArguments
        switch self {
        case let .header(_, section, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: section)
        case let .footer(_, section, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: section)
        case let .check(_, section, title, subtitle, checked, action):
            return ItemListCheckboxItem(presentationData: presentationData, systemStyle: .glass, title: title, subtitle: subtitle, style: .right, checked: checked, zeroSeparatorInsets: false, sectionId: section, action: {
                arguments.perform(action)
            })
        case let .toggle(_, section, title, subtitle, value, action):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, text: subtitle, value: value, sectionId: section, style: .blocks, updated: { value in
                arguments.perform(action(value))
            })
        }
    }
}

public func vgAppearanceController(context: AccountContext) -> ViewController {
    let accountManager = context.sharedContext.accountManager

    let arguments = VGAppearanceArguments(perform: { action in
        switch action {
        case let .preset(id):
            vgApplyPreset(VGThemePresets.preset(id: id), accountManager: accountManager)
        case .standard:
            vgApplyPreset(nil, accountManager: accountManager)
        case let .bubbles(shape):
            let _ = updatePresentationThemeSettingsInteractively(accountManager: accountManager, { current in
                var updated = current
                updated.chatBubbleSettings.mainRadius = shape.rawValue
                updated.chatBubbleSettings.auxiliaryRadius = shape.auxiliaryRadius
                return updated
            }).start()
        case let .mergeCorners(value):
            let _ = updatePresentationThemeSettingsInteractively(accountManager: accountManager, { current in
                var updated = current
                updated.chatBubbleSettings.mergeBubbleCorners = value
                return updated
            }).start()
        case let .largeEmoji(value):
            let _ = updatePresentationThemeSettingsInteractively(accountManager: accountManager, { current in
                return current.withUpdatedLargeEmoji(value)
            }).start()
        case let .reduceMotion(value):
            let _ = updatePresentationThemeSettingsInteractively(accountManager: accountManager, { current in
                return current.withUpdatedReduceMotion(value)
            }).start()
        }
    })

    let themeSettings = accountManager.sharedData(keys: [ApplicationSpecificSharedDataKeys.presentationThemeSettings])
    |> map { sharedData -> PresentationThemeSettings in
        return sharedData.entries[ApplicationSpecificSharedDataKeys.presentationThemeSettings]?.get(PresentationThemeSettings.self) ?? PresentationThemeSettings.defaultSettings
    }

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, themeSettings)
    |> map { presentationData, settings -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let presentationData = presentationData.withUpdated(theme: presentationData.theme.withModalBlocksBackground())

        var entries: [VGAppearanceEntry] = []
        var id: Int32 = 0
        func takeId() -> Int32 {
            let value = id
            id += 1
            return value
        }

        let currentPreset = vgCurrentPresetId(settings)

        entries.append(.header(id: takeId(), section: 0, text: "ТЁМНЫЕ ТЕМЫ ВЕНГРАМ"))
        for preset in VGThemePresets.all where preset.isDark {
            entries.append(.check(id: takeId(), section: 0, title: preset.title, subtitle: preset.subtitle, checked: currentPreset == preset.id, action: .preset(preset.id)))
        }
        entries.append(.footer(id: takeId(), section: 0, text: "Фон в тёмных темах — чистый чёрный: на OLED-экранах экономит заряд."))

        entries.append(.header(id: takeId(), section: 1, text: "СВЕТЛЫЕ ТЕМЫ ВЕНГРАМ"))
        for preset in VGThemePresets.all where !preset.isDark {
            entries.append(.check(id: takeId(), section: 1, title: preset.title, subtitle: preset.subtitle, checked: currentPreset == preset.id, action: .preset(preset.id)))
        }

        entries.append(.check(id: takeId(), section: 2, title: "Стандартная тема Telegram", subtitle: "Убрать цвета Венграм", checked: false, action: .standard))
        entries.append(.footer(id: takeId(), section: 2, text: "Тема применяется ко всему приложению сразу. Дальше её можно донастроить в «Настройки → Оформление»: обои, цвета, ночной режим."))

        entries.append(.header(id: takeId(), section: 3, text: "ПУЗЫРИ СООБЩЕНИЙ"))
        let radius = settings.chatBubbleSettings.mainRadius
        for shape in VGBubbleShape.allCases {
            entries.append(.check(id: takeId(), section: 3, title: shape.title, subtitle: "Скругление \(shape.rawValue) pt", checked: radius == shape.rawValue, action: .bubbles(shape)))
        }
        entries.append(.toggle(id: takeId(), section: 3, title: "Склеивать пузыри", subtitle: "Подряд идущие сообщения одной группой", value: settings.chatBubbleSettings.mergeBubbleCorners, action: { .mergeCorners($0) }))

        entries.append(.header(id: takeId(), section: 4, text: "ИНТЕРФЕЙС"))
        entries.append(.toggle(id: takeId(), section: 4, title: "Большие эмодзи", subtitle: "Сообщение из одних эмодзи крупнее", value: settings.largeEmoji, action: { .largeEmoji($0) }))
        entries.append(.toggle(id: takeId(), section: 4, title: "Меньше движения", subtitle: "Без параллакса и лишних анимаций", value: settings.reduceMotion, action: { .reduceMotion($0) }))

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("Внешний вид"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    return ItemListController(context: context, state: signal)
}
