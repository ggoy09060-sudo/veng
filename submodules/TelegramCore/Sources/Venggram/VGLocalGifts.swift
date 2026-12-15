import Foundation
import SwiftSignalKit
import Postbox
import VenggramCore

// Венграм: локальные подарки.
//
// Копии подарков, которые пользователь сделал из чужих профилей, живут только на этом устройстве: в JSON-файле в
// Application Support. Сервер о них не знает, ни один запрос к Telegram их не создаёт и не меняет. Оригинал у другого
// пользователя не трогается.
//
// Каждая копия получает ссылку `.slug("vglocal-<id>")`. По этой ссылке `ProfileGiftsContext` узнаёт локальный подарок и
// выполняет действия (удалить, передать, закрепить, улучшить, выставить на маркет) здесь, а не на сервере.
//
// Звёзды и TON здесь демонстрационные: это числа в том же файле, они никак не связаны с настоящим балансом.

public enum VGLocalGiftCurrency: Int32, Codable, Equatable {
    case stars = 0
    case ton = 1
}

/// Цена в демо-валюте. Для TON сумма в нанотонах, как у `CurrencyAmount`.
public struct VGLocalGiftPrice: Codable, Equatable {
    public let currency: VGLocalGiftCurrency
    public let amount: Int64

    public init(currency: VGLocalGiftCurrency, amount: Int64) {
        self.currency = currency
        self.amount = amount
    }

    public init(_ amount: CurrencyAmount) {
        switch amount.currency {
        case .stars:
            self.init(currency: .stars, amount: amount.amount.value)
        case .ton:
            self.init(currency: .ton, amount: amount.amount.value)
        }
    }

    public var currencyAmount: CurrencyAmount {
        switch self.currency {
        case .stars:
            return CurrencyAmount(amount: StarsAmount(value: self.amount, nanos: 0), currency: .stars)
        case .ton:
            return CurrencyAmount(amount: StarsAmount(value: self.amount, nanos: 0), currency: .ton)
        }
    }

    /// "150 ⭐️" или "2.5 TON".
    public var displayString: String {
        switch self.currency {
        case .stars:
            return "\(self.amount) ⭐️"
        case .ton:
            return "\(vgFormatNanotons(self.amount)) TON"
        }
    }
}

public func vgFormatNanotons(_ value: Int64) -> String {
    let whole = value / 1_000_000_000
    var fraction = abs(value % 1_000_000_000)
    if fraction == 0 {
        return "\(whole)"
    }
    var digits = 9
    while fraction % 10 == 0 {
        fraction /= 10
        digits -= 1
    }
    var fractionString = "\(fraction)"
    while fractionString.count < digits {
        fractionString = "0" + fractionString
    }
    return "\(whole).\(fractionString)"
}

/// Один локальный экземпляр подарка.
public struct VGLocalGift: Codable, Equatable {
    public enum Origin: Int32, Codable {
        /// «Скопировать себе» из чужого профиля.
        case copied = 0
        /// «Купить подарок» за демо-валюту.
        case bought = 1
        /// «Скопировать подарок»: копия своего локального подарка.
        case duplicated = 2
    }

    public let localId: Int64
    public internal(set) var gift: StarGift
    /// Чей профиль был источником. nil, если неизвестно.
    public let sourcePeerId: EnginePeer.Id?
    public let sourceTitle: String?
    public let origin: Origin
    public let createdAt: Int32
    public internal(set) var savedToProfile: Bool
    public internal(set) var pinnedToTop: Bool
    public internal(set) var pinOrder: Int32
    /// Цена на локальном маркете. nil — не выставлен.
    public internal(set) var listing: VGLocalGiftPrice?
    public internal(set) var upgradedAt: Int32?

    public var reference: StarGiftReference {
        return .venggramLocal(self.localId)
    }

    public var title: String {
        switch self.gift {
        case let .generic(gift):
            return gift.title ?? "Подарок"
        case let .unique(gift):
            return "\(gift.title) #\(gift.number)"
        }
    }

    /// Подпись, которую нативный экран подарка показывает как комментарий: копия всегда подписана.
    public var labelText: String {
        var text = "Локальная копия Венграм. Видна только на этом устройстве, это не настоящий подарок Telegram."
        if let sourceTitle = self.sourceTitle, !sourceTitle.isEmpty {
            switch self.origin {
            case .copied:
                text += "\nСкопирован из профиля: \(sourceTitle)."
            case .bought:
                text += "\nКуплен за демо-валюту, образец из профиля: \(sourceTitle)."
            case .duplicated:
                text += "\nКопия локального подарка."
            }
        }
        if let listing = self.listing {
            text += "\nНа локальном маркете за \(listing.displayString)."
        }
        return text
    }

    /// Вид, в котором локальный подарок показывается в профиле и на экране подарка.
    public var profileGift: ProfileGiftsContext.State.StarGift {
        var canUpgrade = false
        var upgradeStars: Int64?
        var number: Int32?
        if case let .generic(gift) = self.gift {
            // Улучшение бесплатное и локальное: нативный экран идёт по ветке «предоплачено» и не просит платёжную форму.
            canUpgrade = true
            upgradeStars = max(1, gift.upgradeStars ?? 1)
            if let availability = gift.availability {
                number = Int32(truncatingIfNeeded: (self.localId % Int64(max(1, availability.total))) + 1)
            }
        }
        return ProfileGiftsContext.State.StarGift(
            gift: self.gift,
            reference: self.reference,
            fromPeer: nil,
            date: self.createdAt,
            text: self.labelText,
            entities: nil,
            nameHidden: true,
            savedToProfile: self.savedToProfile,
            pinnedToTop: self.pinnedToTop,
            convertStars: nil,
            canUpgrade: canUpgrade,
            canExportDate: nil,
            upgradeStars: upgradeStars,
            transferStars: nil,
            canTransferDate: nil,
            canResaleDate: nil,
            collectionIds: nil,
            prepaidUpgradeHash: nil,
            upgradeSeparate: false,
            dropOriginalDetailsStars: nil,
            number: number,
            isRefunded: false,
            canCraftAt: nil
        )
    }
}

/// Запись в «Истории подарков».
public struct VGLocalGiftOperation: Codable, Equatable {
    public enum Kind: Int32, Codable {
        case copied = 0
        case bought = 1
        case duplicated = 2
        case transferred = 3
        case deleted = 4
        case upgraded = 5
        case listed = 6
        case unlisted = 7
        case converted = 8
        case balanceReset = 9
    }

    public let id: Int64
    public let kind: Kind
    public let date: Int32
    public let giftLocalId: Int64?
    public let giftTitle: String
    /// Кому передан, у кого скопирован или куплен.
    public let peerId: EnginePeer.Id?
    public let peerTitle: String?
    public let price: VGLocalGiftPrice?
    /// Превью подарка для строки истории.
    public let gift: StarGift?

    public var title: String {
        switch self.kind {
        case .copied:
            return "Скопирован себе"
        case .bought:
            return "Куплен"
        case .duplicated:
            return "Скопирован"
        case .transferred:
            return "Передан"
        case .deleted:
            return "Удалён"
        case .upgraded:
            return "Улучшен"
        case .listed:
            return "Выставлен на маркет"
        case .unlisted:
            return "Снят с маркета"
        case .converted:
            return "Обменян на звёзды"
        case .balanceReset:
            return "Демо-баланс сброшен"
        }
    }
}

public struct VGLocalGiftsSnapshot: Codable, Equatable {
    public static let initialStars: Int64 = 10_000
    public static let initialTon: Int64 = 100 * 1_000_000_000

    public internal(set) var gifts: [VGLocalGift]
    public internal(set) var history: [VGLocalGiftOperation]
    /// Демо-звёзды.
    public internal(set) var starsBalance: Int64
    /// Демо-TON в нанотонах.
    public internal(set) var tonBalance: Int64
    var nextId: Int64

    static var empty: VGLocalGiftsSnapshot {
        return VGLocalGiftsSnapshot(gifts: [], history: [], starsBalance: VGLocalGiftsSnapshot.initialStars, tonBalance: VGLocalGiftsSnapshot.initialTon, nextId: 1)
    }

    public func balance(_ currency: VGLocalGiftCurrency) -> Int64 {
        switch currency {
        case .stars:
            return self.starsBalance
        case .ton:
            return self.tonBalance
        }
    }

    public func gift(localId: Int64) -> VGLocalGift? {
        return self.gifts.first(where: { $0.localId == localId })
    }

    public var listedGifts: [VGLocalGift] {
        return self.gifts.filter { $0.listing != nil }
    }

    /// Порядок, в котором подарки идут в профиле: закреплённые, потом новые сверху.
    public var orderedGifts: [VGLocalGift] {
        let pinned = self.gifts.filter { $0.pinnedToTop }.sorted(by: { $0.pinOrder < $1.pinOrder })
        let rest = self.gifts.filter { !$0.pinnedToTop }.sorted(by: { lhs, rhs in
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt > rhs.createdAt
            }
            return lhs.localId > rhs.localId
        })
        return pinned + rest
    }
}

public enum VGLocalGiftError: Error, Equatable {
    case notFound
    case insufficientFunds(VGLocalGiftCurrency)
    case alreadyUnique
    case noUpgradeAttributes
}

public extension StarGiftReference {
    static let venggramLocalPrefix = "vglocal-"

    static func venggramLocal(_ localId: Int64) -> StarGiftReference {
        return .slug(slug: StarGiftReference.venggramLocalPrefix + "\(localId)")
    }

    /// Номер локального подарка, если ссылка ведёт на него.
    var venggramLocalId: Int64? {
        if case let .slug(slug) = self, slug.hasPrefix(StarGiftReference.venggramLocalPrefix) {
            return Int64(slug.dropFirst(StarGiftReference.venggramLocalPrefix.count))
        }
        return nil
    }

    var isVenggramLocal: Bool {
        return self.venggramLocalId != nil
    }
}

public extension ProfileGiftsContext.State.StarGift {
    var isVenggramLocal: Bool {
        return self.reference?.isVenggramLocal ?? false
    }
}

/// Хранилище локальных подарков. Потокобезопасно: читать и менять можно с любой очереди.
public final class VGLocalGiftStore {
    public static let shared = VGLocalGiftStore()

    private let lock = NSLock()
    private var snapshots: [EnginePeer.Id: VGLocalGiftsSnapshot] = [:]
    private let updatesPipe = ValuePipe<(EnginePeer.Id, VGLocalGiftsSnapshot)>()
    private let writeQueue = Queue(name: "org.venggram.localgifts")

    private init() {
    }

    // MARK: - Чтение

    public func snapshot(accountPeerId: EnginePeer.Id) -> VGLocalGiftsSnapshot {
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        return self.loadedSnapshot(accountPeerId: accountPeerId)
    }

    /// Текущее состояние, затем каждое изменение.
    public func updates(accountPeerId: EnginePeer.Id) -> Signal<VGLocalGiftsSnapshot, NoError> {
        return Signal { [weak self] subscriber in
            guard let self else {
                subscriber.putCompletion()
                return EmptyDisposable
            }
            let disposable = self.updatesPipe.signal().start(next: { peerId, snapshot in
                if peerId == accountPeerId {
                    subscriber.putNext(snapshot)
                }
            })
            subscriber.putNext(self.snapshot(accountPeerId: accountPeerId))
            return disposable
        }
    }

    public func hasGifts(accountPeerId: EnginePeer.Id) -> Bool {
        return !self.snapshot(accountPeerId: accountPeerId).gifts.isEmpty
    }

    // MARK: - Действия

    /// «Скопировать себе»: отдельный экземпляр чужого подарка в своём профиле.
    @discardableResult
    public func copyToSelf(accountPeerId: EnginePeer.Id, gift: ProfileGiftsContext.State.StarGift, sourcePeer: EnginePeer?) -> VGLocalGift? {
        var result: VGLocalGift?
        self.mutate(accountPeerId: accountPeerId) { snapshot in
            var item = self.makeLocalGift(snapshot: &snapshot, gift: gift.gift, sourcePeer: sourcePeer, origin: .copied)
            if VGSettings.shared.giftsAutoPinCopied {
                // Настройка «Закреплять скопированные»: новая копия сразу наверху коллекции.
                item.pinnedToTop = true
                let maxOrder = snapshot.gifts.filter { $0.pinnedToTop }.map { $0.pinOrder }.max() ?? 0
                item.pinOrder = maxOrder + 1
            }
            snapshot.gifts.append(item)
            self.appendOperation(&snapshot, kind: .copied, gift: item, peerId: sourcePeer?.id, peerTitle: sourcePeer?.debugDisplayTitle, price: nil)
            result = item
        }
        return result
    }

    /// «Купить подарок» за демо-звёзды или демо-TON.
    public func buy(accountPeerId: EnginePeer.Id, gift: ProfileGiftsContext.State.StarGift, sourcePeer: EnginePeer?, price: VGLocalGiftPrice) -> Result<VGLocalGift, VGLocalGiftError> {
        var result: Result<VGLocalGift, VGLocalGiftError> = .failure(.notFound)
        self.mutate(accountPeerId: accountPeerId) { snapshot in
            guard snapshot.balance(price.currency) >= price.amount else {
                result = .failure(.insufficientFunds(price.currency))
                return
            }
            self.changeBalance(&snapshot, currency: price.currency, delta: -price.amount)
            let item = self.makeLocalGift(snapshot: &snapshot, gift: gift.gift, sourcePeer: sourcePeer, origin: .bought)
            snapshot.gifts.append(item)
            self.appendOperation(&snapshot, kind: .bought, gift: item, peerId: sourcePeer?.id, peerTitle: sourcePeer?.debugDisplayTitle, price: price)
            result = .success(item)
        }
        return result
    }

    /// «Купить подарок в магазине»: покупка подарка из каталога Telegram за демо-валюту. Создаёт локальную копию.
    public func buyCatalogGift(accountPeerId: EnginePeer.Id, gift: StarGift, price: VGLocalGiftPrice) -> Result<VGLocalGift, VGLocalGiftError> {
        var result: Result<VGLocalGift, VGLocalGiftError> = .failure(.notFound)
        self.mutate(accountPeerId: accountPeerId) { snapshot in
            guard snapshot.balance(price.currency) >= price.amount else {
                result = .failure(.insufficientFunds(price.currency))
                return
            }
            self.changeBalance(&snapshot, currency: price.currency, delta: -price.amount)
            let item = self.makeLocalGift(snapshot: &snapshot, gift: gift, sourcePeer: nil, origin: .bought)
            snapshot.gifts.append(item)
            self.appendOperation(&snapshot, kind: .bought, gift: item, peerId: nil, peerTitle: nil, price: price)
            result = .success(item)
        }
        return result
    }

    /// «Скопировать подарок»: ещё один экземпляр своего локального подарка.
    @discardableResult
    public func duplicate(accountPeerId: EnginePeer.Id, localId: Int64) -> VGLocalGift? {
        var result: VGLocalGift?
        self.mutate(accountPeerId: accountPeerId) { snapshot in
            guard let source = snapshot.gift(localId: localId) else {
                return
            }
            var item = self.makeLocalGift(snapshot: &snapshot, gift: source.gift, sourcePeerId: source.sourcePeerId, sourceTitle: source.sourceTitle, origin: .duplicated)
            item.upgradedAt = source.upgradedAt
            snapshot.gifts.append(item)
            self.appendOperation(&snapshot, kind: .duplicated, gift: item, peerId: nil, peerTitle: nil, price: nil)
            result = item
        }
        return result
    }

    /// «Удалить подарок».
    public func remove(accountPeerId: EnginePeer.Id, localId: Int64) {
        self.mutate(accountPeerId: accountPeerId) { snapshot in
            guard let index = snapshot.gifts.firstIndex(where: { $0.localId == localId }) else {
                return
            }
            let item = snapshot.gifts.remove(at: index)
            self.appendOperation(&snapshot, kind: .deleted, gift: item, peerId: nil, peerTitle: nil, price: nil)
        }
    }

    /// «Передать подарок». Получатель ничего не получит на сервере: подарок уходит из локального инвентаря, а передача
    /// записывается в историю.
    public func transfer(accountPeerId: EnginePeer.Id, localId: Int64, toPeerId: EnginePeer.Id, toPeerTitle: String?) {
        self.mutate(accountPeerId: accountPeerId) { snapshot in
            guard let index = snapshot.gifts.firstIndex(where: { $0.localId == localId }) else {
                return
            }
            let item = snapshot.gifts.remove(at: index)
            self.appendOperation(&snapshot, kind: .transferred, gift: item, peerId: toPeerId, peerTitle: toPeerTitle, price: nil)
        }
    }

    /// Нативное «Обменять на звёзды»: подарок исчезает, на демо-баланс приходят звёзды.
    public func convert(accountPeerId: EnginePeer.Id, localId: Int64) {
        self.mutate(accountPeerId: accountPeerId) { snapshot in
            guard let index = snapshot.gifts.firstIndex(where: { $0.localId == localId }) else {
                return
            }
            let item = snapshot.gifts.remove(at: index)
            var stars: Int64 = 0
            if case let .generic(gift) = item.gift {
                stars = max(gift.convertStars, 0)
            }
            self.changeBalance(&snapshot, currency: .stars, delta: stars)
            self.appendOperation(&snapshot, kind: .converted, gift: item, peerId: nil, peerTitle: nil, price: VGLocalGiftPrice(currency: .stars, amount: stars))
        }
    }

    /// «Выставить на маркет» (цена) или «Снять с маркета» (nil).
    public func setListing(accountPeerId: EnginePeer.Id, localId: Int64, price: VGLocalGiftPrice?) {
        self.mutate(accountPeerId: accountPeerId) { snapshot in
            guard let index = snapshot.gifts.firstIndex(where: { $0.localId == localId }) else {
                return
            }
            let wasListed = snapshot.gifts[index].listing != nil
            snapshot.gifts[index].listing = price
            if let price {
                self.appendOperation(&snapshot, kind: .listed, gift: snapshot.gifts[index], peerId: nil, peerTitle: nil, price: price)
            } else if wasListed {
                self.appendOperation(&snapshot, kind: .unlisted, gift: snapshot.gifts[index], peerId: nil, peerTitle: nil, price: nil)
            }
        }
    }

    public func setSavedToProfile(accountPeerId: EnginePeer.Id, localId: Int64, saved: Bool) {
        self.mutate(accountPeerId: accountPeerId) { snapshot in
            guard let index = snapshot.gifts.firstIndex(where: { $0.localId == localId }) else {
                return
            }
            snapshot.gifts[index].savedToProfile = saved
            if !saved {
                snapshot.gifts[index].pinnedToTop = false
            }
        }
    }

    public func setPinned(accountPeerId: EnginePeer.Id, localId: Int64, pinned: Bool) {
        self.mutate(accountPeerId: accountPeerId) { snapshot in
            guard let index = snapshot.gifts.firstIndex(where: { $0.localId == localId }) else {
                return
            }
            snapshot.gifts[index].pinnedToTop = pinned
            if pinned {
                snapshot.gifts[index].savedToProfile = true
                let maxOrder = snapshot.gifts.filter { $0.pinnedToTop }.map { $0.pinOrder }.max() ?? 0
                snapshot.gifts[index].pinOrder = maxOrder + 1
            }
        }
    }

    /// Закрепляет ровно эти подарки в этом порядке, остальные открепляет.
    public func setPinnedOrder(accountPeerId: EnginePeer.Id, localIds: [Int64]) {
        self.mutate(accountPeerId: accountPeerId) { snapshot in
            for i in 0 ..< snapshot.gifts.count {
                if let order = localIds.firstIndex(of: snapshot.gifts[i].localId) {
                    snapshot.gifts[i].pinnedToTop = true
                    snapshot.gifts[i].savedToProfile = true
                    snapshot.gifts[i].pinOrder = Int32(order)
                } else {
                    snapshot.gifts[i].pinnedToTop = false
                }
            }
        }
    }

    public func replaceUniqueGift(accountPeerId: EnginePeer.Id, localId: Int64, gift: StarGift.UniqueGift) {
        self.mutate(accountPeerId: accountPeerId) { snapshot in
            guard let index = snapshot.gifts.firstIndex(where: { $0.localId == localId }) else {
                return
            }
            snapshot.gifts[index].gift = .unique(VGLocalGiftStore.sanitized(gift))
        }
    }

    /// «Улучшить подарок»: обычный подарок становится уникальным с случайными моделью, узором и фоном из образцов,
    /// которые Telegram показывает в превью улучшения.
    public func upgrade(accountPeerId: EnginePeer.Id, localId: Int64, sampleAttributes: [StarGift.UniqueGift.Attribute]) -> Result<VGLocalGift, VGLocalGiftError> {
        var result: Result<VGLocalGift, VGLocalGiftError> = .failure(.notFound)
        self.mutate(accountPeerId: accountPeerId) { snapshot in
            guard let index = snapshot.gifts.firstIndex(where: { $0.localId == localId }) else {
                return
            }
            guard case let .generic(gift) = snapshot.gifts[index].gift else {
                result = .failure(.alreadyUnique)
                return
            }
            let models = sampleAttributes.filter { $0.attributeType == .model }
            let patterns = sampleAttributes.filter { $0.attributeType == .pattern }
            let backdrops = sampleAttributes.filter { $0.attributeType == .backdrop }
            guard let model = models.randomElement(), let backdrop = backdrops.randomElement() else {
                result = .failure(.noUpgradeAttributes)
                return
            }
            var attributes: [StarGift.UniqueGift.Attribute] = [model, backdrop]
            if let pattern = patterns.randomElement() {
                attributes.insert(pattern, at: 1)
            }

            let total = max(gift.availability?.total ?? 100_000, 1)
            let number = Int32.random(in: 1 ... total)
            let uniqueGift = StarGift.UniqueGift(
                id: -localId,
                giftId: gift.id,
                title: gift.title ?? "Подарок",
                number: number,
                slug: StarGiftReference.venggramLocalPrefix + "\(localId)",
                owner: VGLocalGiftStore.localOwner,
                attributes: attributes,
                availability: StarGift.UniqueGift.Availability(issued: total, total: total),
                giftAddress: nil,
                resellAmounts: nil,
                resellForTonOnly: false,
                releasedBy: gift.releasedBy,
                valueAmount: nil,
                valueCurrency: nil,
                valueUsdAmount: nil,
                flags: [],
                themePeerId: nil,
                peerColor: nil,
                hostPeerId: nil,
                minOfferStars: nil,
                minOfferNanotons: nil,
                feeBps: nil,
                craftChancePermille: nil
            )
            snapshot.gifts[index].gift = .unique(uniqueGift)
            snapshot.gifts[index].upgradedAt = Int32(Date().timeIntervalSince1970)
            self.appendOperation(&snapshot, kind: .upgraded, gift: snapshot.gifts[index], peerId: nil, peerTitle: nil, price: nil)
            result = .success(snapshot.gifts[index])
        }
        return result
    }

    public func resetDemoBalance(accountPeerId: EnginePeer.Id) {
        self.mutate(accountPeerId: accountPeerId) { snapshot in
            snapshot.starsBalance = VGLocalGiftsSnapshot.initialStars
            snapshot.tonBalance = VGLocalGiftsSnapshot.initialTon
            self.appendOperation(&snapshot, kind: .balanceReset, gift: nil, peerId: nil, peerTitle: nil, price: nil)
        }
    }

    public func clearHistory(accountPeerId: EnginePeer.Id) {
        self.mutate(accountPeerId: accountPeerId) { snapshot in
            snapshot.history = []
        }
    }

    // MARK: - Внутреннее

    /// Владелец, которого нативный экран показывает у локальной копии уникального подарка: так копию нельзя спутать с
    /// оригиналом, а ветки «это мой подарок» (надеть, сменить цену на сервере) на неё не срабатывают.
    static let localOwner: StarGift.UniqueGift.Owner = .name("Локальная копия")

    /// Копия не должна нести признаков, по которым приложение пойдёт к серверу: продажа, адрес в блокчейне, тема чата.
    static func sanitized(_ gift: StarGift.UniqueGift) -> StarGift.UniqueGift {
        var flags = gift.flags
        flags.remove(.isOnchainSale)
        flags.remove(.isFixedSale)
        flags.remove(.isMySale)
        flags.remove(.isThemeAvailable)
        return StarGift.UniqueGift(
            id: gift.id,
            giftId: gift.giftId,
            title: gift.title,
            number: gift.number,
            slug: gift.slug,
            owner: VGLocalGiftStore.localOwner,
            attributes: gift.attributes,
            availability: gift.availability,
            giftAddress: nil,
            resellAmounts: nil,
            resellForTonOnly: false,
            releasedBy: gift.releasedBy,
            valueAmount: gift.valueAmount,
            valueCurrency: gift.valueCurrency,
            valueUsdAmount: gift.valueUsdAmount,
            flags: flags,
            themePeerId: nil,
            peerColor: nil,
            hostPeerId: nil,
            minOfferStars: nil,
            minOfferNanotons: nil,
            feeBps: nil,
            craftChancePermille: nil
        )
    }

    private func makeLocalGift(snapshot: inout VGLocalGiftsSnapshot, gift: StarGift, sourcePeer: EnginePeer?, origin: VGLocalGift.Origin) -> VGLocalGift {
        return self.makeLocalGift(snapshot: &snapshot, gift: gift, sourcePeerId: sourcePeer?.id, sourceTitle: sourcePeer?.debugDisplayTitle, origin: origin)
    }

    private func makeLocalGift(snapshot: inout VGLocalGiftsSnapshot, gift: StarGift, sourcePeerId: EnginePeer.Id?, sourceTitle: String?, origin: VGLocalGift.Origin) -> VGLocalGift {
        let localId = snapshot.nextId
        snapshot.nextId += 1

        let localGift: StarGift
        switch gift {
        case .generic:
            localGift = gift
        case let .unique(uniqueGift):
            localGift = .unique(VGLocalGiftStore.sanitized(uniqueGift))
        }

        return VGLocalGift(
            localId: localId,
            gift: localGift,
            sourcePeerId: sourcePeerId,
            sourceTitle: sourceTitle,
            origin: origin,
            createdAt: Int32(Date().timeIntervalSince1970),
            savedToProfile: true,
            pinnedToTop: false,
            pinOrder: 0,
            listing: nil,
            upgradedAt: nil
        )
    }

    private func changeBalance(_ snapshot: inout VGLocalGiftsSnapshot, currency: VGLocalGiftCurrency, delta: Int64) {
        switch currency {
        case .stars:
            snapshot.starsBalance += delta
        case .ton:
            snapshot.tonBalance += delta
        }
    }

    private func appendOperation(_ snapshot: inout VGLocalGiftsSnapshot, kind: VGLocalGiftOperation.Kind, gift: VGLocalGift?, peerId: EnginePeer.Id?, peerTitle: String?, price: VGLocalGiftPrice?) {
        let operation = VGLocalGiftOperation(
            id: snapshot.nextId,
            kind: kind,
            date: Int32(Date().timeIntervalSince1970),
            giftLocalId: gift?.localId,
            giftTitle: gift?.title ?? "",
            peerId: peerId,
            peerTitle: peerTitle,
            price: price,
            gift: gift?.gift
        )
        snapshot.nextId += 1
        snapshot.history.insert(operation, at: 0)
        if snapshot.history.count > 500 {
            snapshot.history.removeLast(snapshot.history.count - 500)
        }
    }

    private func mutate(accountPeerId: EnginePeer.Id, _ f: (inout VGLocalGiftsSnapshot) -> Void) {
        self.lock.lock()
        var snapshot = self.loadedSnapshot(accountPeerId: accountPeerId)
        let previous = snapshot
        f(&snapshot)
        let changed = snapshot != previous
        if changed {
            self.snapshots[accountPeerId] = snapshot
        }
        self.lock.unlock()

        if changed {
            self.persist(accountPeerId: accountPeerId, snapshot: snapshot)
            self.updatesPipe.putNext((accountPeerId, snapshot))
        }
    }

    /// Под `lock`.
    private func loadedSnapshot(accountPeerId: EnginePeer.Id) -> VGLocalGiftsSnapshot {
        if let snapshot = self.snapshots[accountPeerId] {
            return snapshot
        }
        var snapshot = VGLocalGiftsSnapshot.empty
        if let url = self.fileURL(accountPeerId: accountPeerId), let data = try? Data(contentsOf: url) {
            if let decoded = try? JSONDecoder().decode(VGLocalGiftsSnapshot.self, from: data) {
                snapshot = decoded
            }
        }
        self.snapshots[accountPeerId] = snapshot
        return snapshot
    }

    private func persist(accountPeerId: EnginePeer.Id, snapshot: VGLocalGiftsSnapshot) {
        guard let url = self.fileURL(accountPeerId: accountPeerId) else {
            return
        }
        self.writeQueue.async {
            guard let data = try? JSONEncoder().encode(snapshot) else {
                return
            }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: nil)
            try? data.write(to: url, options: [.atomic])
        }
    }

    private func fileURL(accountPeerId: EnginePeer.Id) -> URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return base.appendingPathComponent("Venggram", isDirectory: true).appendingPathComponent("local-gifts-\(accountPeerId.toInt64()).json")
    }
}

// MARK: - Слияние с серверным списком (ProfileGiftsContext)

/// Локальные подарки встают после закреплённых серверных: закреплённые локальные первыми, затем остальные.
func vgMergeLocalGifts(_ localGifts: [ProfileGiftsContext.State.StarGift], into gifts: [ProfileGiftsContext.State.StarGift]) -> [ProfileGiftsContext.State.StarGift] {
    if localGifts.isEmpty {
        return gifts
    }
    let serverPinnedCount = gifts.prefix(while: { $0.pinnedToTop }).count
    let localPinned = localGifts.filter { $0.pinnedToTop }
    let localRest = localGifts.filter { !$0.pinnedToTop }
    return Array(gifts.prefix(serverPinnedCount)) + localPinned + localRest + Array(gifts.dropFirst(serverPinnedCount))
}

/// Тот же смысл фильтров, что у сервера: тип подарка и «показан/скрыт».
func vgLocalGiftMatches(_ gift: ProfileGiftsContext.State.StarGift, filter: ProfileGiftsContext.Filters) -> Bool {
    if filter.contains(.peerColor) || filter.contains(.onTonSale) {
        return false
    }
    if gift.savedToProfile {
        if !filter.contains(.displayed) {
            return false
        }
    } else if !filter.contains(.hidden) {
        return false
    }
    switch gift.gift {
    case .unique:
        return filter.contains(.unique)
    case let .generic(genericGift):
        if genericGift.availability == nil {
            return filter.contains(.unlimited)
        } else if gift.canUpgrade {
            return filter.contains(.limitedUpgradable)
        } else {
            return filter.contains(.limitedNonUpgradable)
        }
    }
}

/// «Улучшить подарок» для локальной копии. Образцы модели, узора и фона берутся из превью улучшения Telegram (только
/// чтение), сам подарок меняется в локальном хранилище, платежей нет.
public func vgUpgradeLocalStarGift(account: Account, localId: Int64) -> Signal<ProfileGiftsContext.State.StarGift, UpgradeStarGiftError> {
    let accountPeerId = account.peerId
    guard let localGift = VGLocalGiftStore.shared.snapshot(accountPeerId: accountPeerId).gift(localId: localId) else {
        return .fail(.generic)
    }
    guard case let .generic(gift) = localGift.gift else {
        return .fail(.alreadyUpgraded)
    }
    return _internal_starGiftUpgradePreview(account: account, giftId: gift.id)
    |> castError(UpgradeStarGiftError.self)
    |> mapToSignal { preview -> Signal<ProfileGiftsContext.State.StarGift, UpgradeStarGiftError> in
        guard let preview else {
            return .fail(.generic)
        }
        switch VGLocalGiftStore.shared.upgrade(accountPeerId: accountPeerId, localId: localId, sampleAttributes: preview.attributes) {
        case let .success(upgraded):
            return .single(upgraded.profileGift)
        case .failure(.alreadyUnique):
            return .fail(.alreadyUpgraded)
        case .failure:
            return .fail(.generic)
        }
    }
}
