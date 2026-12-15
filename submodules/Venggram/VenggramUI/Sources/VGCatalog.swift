import Foundation
import VenggramCore

/// Ссылки и названия мода. Меняй здесь.
public enum VGInfo {
    public static let appName = "Венграм"
    /// Ссылка на канал мода, например "https://t.me/venggram". nil — пункт покажет «не задан».
    public static let channelURL: String? = nil
    /// Ссылка для «Поддержать разработку». nil — пункт скрыт.
    public static let supportURL: String? = nil
    /// Ссылка на исходники мода (GPL требует их публиковать). nil — пункт скрыт.
    public static let sourceCodeURL: String? = nil
}

struct VGIcon: Equatable {
    let symbol: String
    let color: UInt32
}

struct VGToggle {
    let key: VGKey
    let title: String
    let subtitle: String?
    /// The switch is greyed out while this one is off.
    let dependsOn: VGKey?

    init(_ key: VGKey, _ title: String, subtitle: String? = nil, dependsOn: VGKey? = nil) {
        self.key = key
        self.title = title
        self.subtitle = subtitle
        self.dependsOn = dependsOn
    }
}

struct VGGroup {
    let header: String?
    let toggles: [VGToggle]
    let footer: String?
}

enum VGSectionKind {
    case options([VGGroup])
    /// Not built yet: what the section will do.
    case planned([String])
    case about
    case search
    case allSettings
    /// Локальные подарки: баланс, маркет, история.
    case gifts
    /// Резервная копия настроек: экспорт, импорт, сброс.
    case backup
    /// Темы Венграм и вид пузырей.
    case appearance
}

struct VGSection {
    let id: String
    let title: String
    let subtitle: String
    let icon: VGIcon
    let kind: VGSectionKind

    var isPlanned: Bool {
        if case .planned = self.kind {
            return true
        }
        return false
    }

    var toggles: [VGToggle] {
        if case let .options(groups) = self.kind {
            return groups.flatMap { $0.toggles }
        }
        return []
    }
}

enum VGCatalog {
    static let about = VGSection(id: "about", title: "О Венграм", subtitle: "Версия, канал, исходники", icon: VGIcon(symbol: "person.fill", color: 0x8E8E93), kind: .about)
    static let search = VGSection(id: "search", title: "Поиск настроек", subtitle: "Найти опцию Венграм", icon: VGIcon(symbol: "magnifyingglass", color: 0x8E8E93), kind: .search)
    static let allSettings = VGSection(id: "all", title: "Все настройки", subtitle: "Полный список переключателей", icon: VGIcon(symbol: "list.bullet", color: 0x8E8E93), kind: .allSettings)

    /// The sections in the order the main screen lists them.
    static let sections: [VGSection] = [
        VGSection(id: "appearance", title: "Внешний вид", subtitle: "Темы Венграм, OLED, пузыри сообщений", icon: VGIcon(symbol: "paintbrush.fill", color: 0x5856D6), kind: .appearance),
        VGSection(id: "notifications", title: "Уведомления", subtitle: "Локальные уведомления", icon: VGIcon(symbol: "bell.fill", color: 0xFF3B30), kind: .planned([
            "Уведомление, когда собеседник удалил сообщение",
            "Уведомление, когда собеседник изменил сообщение"
        ])),
        VGSection(id: "glass", title: "Liquid Glass", subtitle: "Стеклянные панели и размытие", icon: VGIcon(symbol: "drop.fill", color: 0x32ADE6), kind: .planned([
            "Включить или выключить размытие панелей",
            "Сила размытия"
        ])),
        VGSection(id: "messages", title: "Сообщения", subtitle: "Удалённые и изменённые", icon: VGIcon(symbol: "bubble.left.fill", color: 0x34C759), kind: .options([
            VGGroup(header: "Удалённые", toggles: [
                VGToggle(.messagesSaveDeleted, "Сохранять удалённые", subtitle: "Сообщение, которое удалил собеседник, остаётся у тебя"),
                VGToggle(.messagesShowDeletedMark, "Пометка «удалено»", subtitle: "Рядом со временем сообщения", dependsOn: .messagesSaveDeleted)
            ], footer: "Работает для сообщений, удалённых после включения, пока приложение получает обновления. Не сохраняются: свои сообщения, удалённые с другого устройства, исчезающие сообщения и медиа «на один просмотр». Сохранённое удалённое можно убрать у себя обычным удалением."),
            VGGroup(header: "Изменённые", toggles: [
                VGToggle(.messagesSaveEdits, "История правок", subtitle: "Запоминать прежний текст изменённых сообщений")
            ], footer: "Зажми изменённое сообщение и выбери «История правок», чтобы увидеть прежние версии. Хранится до 20 версий, только на этом устройстве.")
        ])),
        VGSection(id: "accounts", title: "Аккаунты", subtitle: "Без ограничения на количество", icon: VGIcon(symbol: "person.2.fill", color: 0xFF9500), kind: .options([
            VGGroup(header: nil, toggles: [
                VGToggle(.accountsUnlimited, "Аккаунты без ограничения", subtitle: "Добавлять больше 3 аккаунтов (4 с Premium)")
            ], footer: "Каждый аккаунт работает в фоне и расходует память и заряд. На старых iPhone с большим числом аккаунтов приложение может работать медленнее.")
        ])),
        VGSection(id: "camera", title: "Камера", subtitle: "HD-отправка, кружки", icon: VGIcon(symbol: "camera.fill", color: 0x8E8E93), kind: .planned([
            "Отправлять фото без сжатия по умолчанию",
            "Снимать кружки на заднюю камеру"
        ])),
        VGSection(id: "ghost", title: "Режим призрака", subtitle: "Скрыть онлайн, прочтение и набор", icon: VGIcon(symbol: "eye.slash.fill", color: 0x636366), kind: .options([
            VGGroup(header: nil, toggles: [
                VGToggle(.ghostEnabled, "Режим призрака")
            ], footer: "Главный переключатель. Ниже выбери, что именно скрывать."),
            VGGroup(header: "Скрывать", toggles: [
                VGToggle(.ghostHideOnline, "Статус «в сети»", subtitle: "Для всех ты будешь не в сети", dependsOn: .ghostEnabled),
                VGToggle(.ghostHideRead, "Отметки о прочтении", subtitle: "Собеседник не увидит, что ты прочитал", dependsOn: .ghostEnabled),
                VGToggle(.ghostHideTyping, "«Печатает…»", subtitle: "И другие статусы: запись голосового, выбор фото", dependsOn: .ghostEnabled)
            ], footer: "Чаты, прочитанные в режиме призрака, останутся непрочитанными на других твоих устройствах. Если ответить в чате, собеседник, скорее всего, увидит прочтение.")
        ])),
        VGSection(id: "gifts", title: "Подарки", subtitle: "Локальные копии, маркет, история", icon: VGIcon(symbol: "gift.fill", color: 0xAF52DE), kind: .gifts),
        VGSection(id: "privacy", title: "Конфиденциальность", subtitle: "Защита приложения и звонков", icon: VGIcon(symbol: "lock.fill", color: 0x007AFF), kind: .options([
            VGGroup(header: "Переключатель приложений", toggles: [
                VGToggle(.privacyAppSwitcherBlur, "Размывать приложение", subtitle: "Скрывает содержимое, когда приложение уходит в фон")
            ], footer: "Когда ты сворачиваешь приложение, в переключателе приложений вместо чатов будет размытая заставка."),
            VGGroup(header: "Звонки", toggles: [
                VGToggle(.privacyConfirmCalls, "Подтверждение перед звонком", subtitle: "Спрашивать, прежде чем начать исходящий звонок")
            ], footer: "Защищает от случайного звонка по ошибочному нажатию.")
        ])),
        VGSection(id: "info", title: "Информация", subtitle: "ID, дата-центр, регистрация", icon: VGIcon(symbol: "info.circle.fill", color: 0x007AFF), kind: .options([
            VGGroup(header: "В профиле", toggles: [
                VGToggle(.showPeerId, "Показывать ID", subtitle: "Нажми на ID в профиле, чтобы скопировать"),
                VGToggle(.showUsername, "Показывать @username", subtitle: "Юзернейм отдельной строкой, копируется по нажатию"),
                VGToggle(.showDatacenter, "Показывать дата-центр", subtitle: "Определяется по фото профиля"),
                VGToggle(.showRegistrationDate, "Примерная дата регистрации", subtitle: "Оценка по ID, со знаком «≈», может ошибаться на месяцы"),
                VGToggle(.showAccountAge, "Возраст аккаунта", subtitle: "Сколько примерно лет и месяцев аккаунту")
            ], footer: "Точной даты создания аккаунта у Telegram нет. Дата регистрации и возраст считаются по ID и показываются приблизительно.")
        ])),
        VGSection(id: "advanced", title: "Дополнительно", subtitle: "Вибрация, реакции, ускорение", icon: VGIcon(symbol: "slider.horizontal.3", color: 0x8E8E93), kind: .options([
            VGGroup(header: "Интерфейс", toggles: [
                VGToggle(.advancedFastAnimations, "Ускорить анимации", subtitle: "Переходы и анимации в 1,5 раза быстрее")
            ], footer: "Применяется после перезапуска приложения. Скоро: убрать реакции под сообщениями, полное время у системных сообщений, выключить вибрацию, подтверждение перед отправкой голосового или стикера.")
        ])),
        VGSection(id: "menu", title: "Разделы меню", subtitle: "Что показывать в настройках Telegram", icon: VGIcon(symbol: "eye.fill", color: 0xFF9500), kind: .options([
            VGGroup(header: "Скрыть в настройках", toggles: [
                VGToggle(.hidePremiumRow, "Telegram Premium"),
                VGToggle(.hideStarsRow, "Звёзды"),
                VGToggle(.hideBusinessRow, "Telegram Business"),
                VGToggle(.hideGiftRow, "Отправить подарок"),
                VGToggle(.hideWalletRow, "Кошелёк"),
                VGToggle(.hideHelpRows, "Помощь, FAQ и советы")
            ], footer: nil)
        ])),
        VGSection(id: "tabs", title: "Вкладки", subtitle: "Нижняя панель и её вкладки", icon: VGIcon(symbol: "rectangle.grid.1x2.fill", color: 0x5AC8FA), kind: .options([
            VGGroup(header: "Нижняя панель", toggles: [
                VGToggle(.hideContactsTab, "Скрыть «Контакты»"),
                VGToggle(.hideCallsTab, "Скрыть «Звонки»")
            ], footer: "Применяется после перезапуска приложения.")
        ])),
        VGSection(id: "fonts", title: "Шрифты", subtitle: "Свой шрифт для всего приложения", icon: VGIcon(symbol: "textformat", color: 0xAF52DE), kind: .planned([
            "Свой шрифт TTF или OTF из «Файлов»",
            "Размер текста"
        ])),
        VGSection(id: "translate", title: "Перевод", subtitle: "Перевод входящих и исходящих", icon: VGIcon(symbol: "globe", color: 0x007AFF), kind: .planned([
            "Кнопка перевода у сообщений",
            "Перевод своего текста перед отправкой"
        ])),
        VGSection(id: "traffic", title: "Улучшенный трафик", subtitle: "Маскировка трафика Telegram", icon: VGIcon(symbol: "network", color: 0x34C759), kind: .planned([
            "Список MTProxy с маскировкой под TLS",
            "Быстрое переключение прокси"
        ])),
        VGSection(id: "virustotal", title: "VirusTotal", subtitle: "Проверка ссылок и файлов", icon: VGIcon(symbol: "checkmark.shield.fill", color: 0x007AFF), kind: .planned([
            "Свой ключ VirusTotal API",
            "Проверка ссылки из сообщения",
            "Проверка файла по хэшу"
        ])),
        VGSection(id: "voice", title: "Смена голоса", subtitle: "Изменение своего голоса в записях", icon: VGIcon(symbol: "waveform", color: 0xFF2D55), kind: .planned([
            "Голосовые выше или ниже тоном"
        ])),
        VGSection(id: "player", title: "Плеер", subtitle: "Скорость, кроссфейд, эквалайзер", icon: VGIcon(symbol: "music.note", color: 0xFF2D55), kind: .planned([
            "Скорость от 0.5x до 3x с запоминанием",
            "Кроссфейд между треками",
            "Эквалайзер"
        ])),
        VGSection(id: "radio", title: "Радио", subtitle: "Интернет-радио", icon: VGIcon(symbol: "dot.radiowaves.left.and.right", color: 0xFF9500), kind: .planned([
            "Интернет-радио по ссылкам на потоки"
        ])),
        VGSection(id: "features", title: "Функции Венграм", subtitle: "Значок в профиле, спецэффекты", icon: VGIcon(symbol: "sparkles", color: 0xAF52DE), kind: .planned([
            "Значок Венграм у пользователей мода (нужен свой сервер)",
            "Спецэффекты в чатах"
        ])),
        VGSection(id: "icons", title: "Иконки", subtitle: "Иконка приложения, значки интерфейса", icon: VGIcon(symbol: "square.grid.2x2.fill", color: 0x5856D6), kind: .planned([
            "Альтернативные иконки приложения"
        ])),
        VGSection(id: "plugins", title: "Плагины", subtitle: "JS-плагины без пересборки", icon: VGIcon(symbol: "puzzlepiece.fill", color: 0x34C759), kind: .planned([
            "Плагины на JavaScript в изолированной среде JavaScriptCore"
        ])),
        VGSection(id: "localization", title: "Локализация", subtitle: "Свой перевод меню Венграм", icon: VGIcon(symbol: "character.bubble.fill", color: 0x007AFF), kind: .planned([
            "Экспорт и импорт строк Венграм в JSON"
        ])),

        // Свои разделы Венграм (нет в оригинальном моде).
        VGSection(id: "swipe", title: "Жесты и свайпы", subtitle: "Быстрые действия на свайпе в чате", icon: VGIcon(symbol: "hand.draw.fill", color: 0xFF9500), kind: .planned([
            "Назначить действия на свайп по чату: архив, закрепить, беззвучно, прочитать",
            "Свайп по сообщению: ответить, сохранить, перевести",
            "Двойной тап по сообщению — своё действие"
        ])),
        VGSection(id: "vault", title: "Инкогнито-папка", subtitle: "Скрытые чаты под паролем", icon: VGIcon(symbol: "lock.square.stack.fill", color: 0x1C1C1E), kind: .planned([
            "Прятать выбранные чаты в отдельную папку",
            "Вход по паролю или Face ID",
            "Папка не видна в общем списке чатов"
        ])),
        VGSection(id: "autoclean", title: "Авто-очистка", subtitle: "Кэш и медиа по расписанию", icon: VGIcon(symbol: "trash.circle.fill", color: 0x34C759), kind: .planned([
            "Очищать кэш каждый день или неделю",
            "Удалять скачанное медиа старше N дней",
            "Лимит на размер кэша"
        ])),
        VGSection(id: "selfdestruct", title: "Самоуничтожение", subtitle: "Таймер для своих сообщений", icon: VGIcon(symbol: "timer", color: 0xFF3B30), kind: .planned([
            "Удалять свои отправленные сообщения через заданное время",
            "Отдельный таймер для выбранных чатов"
        ])),
        VGSection(id: "notes", title: "Заметки к чатам", subtitle: "Личные пометки на контактах", icon: VGIcon(symbol: "note.text", color: 0xFFCC00), kind: .planned([
            "Своя заметка на чате или контакте, видна только тебе",
            "Цветные метки для чатов"
        ])),
        VGSection(id: "security", title: "Безопасность входа", subtitle: "Пароль и Face ID на приложение", icon: VGIcon(symbol: "faceid", color: 0x007AFF), kind: .planned([
            "Код-пароль на запуск Венграм",
            "Face ID на отдельные чаты",
            "Скрывать текст сообщений в фоне"
        ])),
        VGSection(id: "backup", title: "Резервная копия настроек", subtitle: "Экспорт и импорт настроек Венграм", icon: VGIcon(symbol: "arrow.up.doc.fill", color: 0x5856D6), kind: .backup),
        VGSection(id: "stats", title: "Статистика", subtitle: "Локальная статистика использования", icon: VGIcon(symbol: "chart.bar.fill", color: 0x32ADE6), kind: .planned([
            "Сколько сообщений отправлено и получено",
            "Самые активные чаты",
            "Всё считается на устройстве и никуда не уходит"
        ]))
    ]

    static func section(id: String) -> VGSection? {
        if id == about.id {
            return about
        }
        if id == search.id {
            return search
        }
        if id == allSettings.id {
            return allSettings
        }
        return sections.first(where: { $0.id == id })
    }
}
