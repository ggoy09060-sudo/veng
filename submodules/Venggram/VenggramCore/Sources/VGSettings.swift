import Foundation

/// Every Venggram switch. The raw value is the UserDefaults key (prefixed with `venggram.`), so never rename a case
/// that has shipped: rename only its title in `VenggramUI`.
public enum VGKey: String, CaseIterable {
    // Режим призрака
    case ghostEnabled
    case ghostHideOnline
    case ghostHideRead
    case ghostHideTyping

    // Информация
    case showPeerId
    case showDatacenter
    case showRegistrationDate
    case showAccountAge
    case showUsername

    // Вкладки
    case hideCallsTab

    // Разделы меню
    case hidePremiumRow
    case hideStarsRow
    case hideBusinessRow
    case hideGiftRow
    case hideWalletRow
    case hideHelpRows

    // Вкладки
    case hideContactsTab

    // Конфиденциальность
    case privacyAppSwitcherBlur
    case privacyConfirmCalls

    // Дополнительно
    case advancedFastAnimations

    // Аккаунты
    case accountsUnlimited

    // Сообщения
    case messagesSaveDeleted
    case messagesSaveEdits
    case messagesShowDeletedMark

    public var defaultValue: Bool {
        switch self {
        case .ghostHideOnline, .ghostHideRead, .ghostHideTyping:
            // The master switch decides; these say what it hides once it is on.
            return true
        case .showPeerId:
            return true
        case .accountsUnlimited, .messagesSaveDeleted, .messagesSaveEdits, .messagesShowDeletedMark:
            return true
        default:
            return false
        }
    }
}

/// Venggram's settings. Backed by `UserDefaults.standard` so they can be read synchronously from any thread and from
/// any module (TelegramCore included) without touching Postbox.
public final class VGSettings {
    public static let shared = VGSettings()

    /// Posted on the main queue after any value changes.
    public static let didChangeNotification = Notification.Name("VenggramSettingsDidChange")

    private let defaults: UserDefaults
    private let prefix = "venggram."

    private init() {
        self.defaults = UserDefaults.standard
    }

    public func bool(_ key: VGKey) -> Bool {
        if let value = self.defaults.object(forKey: self.prefix + key.rawValue) as? Bool {
            return value
        }
        return key.defaultValue
    }

    public func set(_ key: VGKey, _ value: Bool) {
        self.defaults.set(value, forKey: self.prefix + key.rawValue)
        let post = {
            NotificationCenter.default.post(name: VGSettings.didChangeNotification, object: nil)
        }
        if Thread.isMainThread {
            post()
        } else {
            DispatchQueue.main.async(execute: post)
        }
    }

    /// All current values, for building screens.
    public func snapshot() -> [VGKey: Bool] {
        var result: [VGKey: Bool] = [:]
        for key in VGKey.allCases {
            result[key] = self.bool(key)
        }
        return result
    }

    // MARK: - Резервная копия настроек

    /// Все переключатели Венграм в виде JSON, для экспорта. Только настройки Венграм, никаких данных аккаунта.
    public func exportJSON() -> String {
        var values: [String: Bool] = [:]
        for key in VGKey.allCases {
            values[key.rawValue] = self.bool(key)
        }
        let payload: [String: Any] = ["venggramSettings": 1, "values": values]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let string = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return string
    }

    /// Применяет настройки из JSON, созданного `exportJSON`. Возвращает число применённых переключателей или nil, если
    /// это не похоже на резервную копию Венграм. Неизвестные ключи игнорируются.
    @discardableResult
    public func importJSON(_ json: String) -> Int? {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let values = object["values"] as? [String: Any] else {
            return nil
        }
        var applied = 0
        for (rawKey, rawValue) in values {
            guard let key = VGKey(rawValue: rawKey), let value = rawValue as? Bool else {
                continue
            }
            self.set(key, value)
            applied += 1
        }
        return applied
    }

    /// Возвращает все переключатели Венграм к значениям по умолчанию.
    public func resetAll() {
        for key in VGKey.allCases {
            self.defaults.removeObject(forKey: self.prefix + key.rawValue)
        }
        let post = {
            NotificationCenter.default.post(name: VGSettings.didChangeNotification, object: nil)
        }
        if Thread.isMainThread {
            post()
        } else {
            DispatchQueue.main.async(execute: post)
        }
    }

    // MARK: - Конфиденциальность

    /// Закрывать содержимое приложения размытием, когда оно уходит в переключатель приложений.
    public var blursInAppSwitcher: Bool {
        return self.bool(.privacyAppSwitcherBlur)
    }

    /// Спрашивать подтверждение перед исходящим звонком.
    public var confirmsCalls: Bool {
        return self.bool(.privacyConfirmCalls)
    }

    // MARK: - Аккаунты

    /// Сколько аккаунтов можно добавить: без ограничения, если включено, иначе как в Telegram.
    public func maximumAccounts(standard: Int) -> Int {
        return self.bool(.accountsUnlimited) ? Int.max : standard
    }

    // MARK: - Сообщения

    /// Подпись к времени удалённого сообщения, которое Венграм оставил на устройстве.
    public static let deletedMarkText = "удалено"

    // MARK: - Effective values, read by the features themselves

    /// Do not send "online": the account reports itself offline instead.
    public var ghostHidesOnline: Bool {
        return self.bool(.ghostEnabled) && self.bool(.ghostHideOnline)
    }

    /// Do not send read receipts: chats are read locally, the server (and the sender) are not told.
    public var ghostHidesRead: Bool {
        return self.bool(.ghostEnabled) && self.bool(.ghostHideRead)
    }

    /// Do not send "typing…" and the other chat actions.
    public var ghostHidesTyping: Bool {
        return self.bool(.ghostEnabled) && self.bool(.ghostHideTyping)
    }
}
