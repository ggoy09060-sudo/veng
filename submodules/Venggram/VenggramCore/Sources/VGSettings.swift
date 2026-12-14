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

    public var defaultValue: Bool {
        switch self {
        case .ghostHideOnline, .ghostHideRead, .ghostHideTyping:
            // The master switch decides; these say what it hides once it is on.
            return true
        case .showPeerId:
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
