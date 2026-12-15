import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext
import PromptUI
import VenggramCore

// Венграм: экраны локальных подарков — «Маркет», «История подарков» и раздел «Подарки» в настройках Венграм.
// Данные лежат в `VGLocalGiftStore` (TelegramCore), сами подарки открываются нативным экраном подарка.

// MARK: - Список

private enum VGGiftRowAction: Equatable {
    case openGift(Int64)
    case lotMenu(Int64)
    case listGift(Int64)
    case market
    case shop
    case history
    case resetBalance
    case clearHistory
}

private final class VGGiftArguments {
    let perform: (VGGiftRowAction) -> Void

    init(perform: @escaping (VGGiftRowAction) -> Void) {
        self.perform = perform
    }
}

private enum VGGiftEntry: ItemListNodeEntry {
    case header(id: Int32, section: Int32, text: String)
    case footer(id: Int32, section: Int32, text: String)
    case row(id: Int32, section: Int32, icon: VGIcon?, title: String, subtitle: String?, label: String, action: VGGiftRowAction?)
    case button(id: Int32, section: Int32, title: String, destructive: Bool, action: VGGiftRowAction)

    var section: ItemListSectionId {
        switch self {
        case let .header(_, section, _), let .footer(_, section, _), let .row(_, section, _, _, _, _, _), let .button(_, section, _, _, _):
            return section
        }
    }

    var stableId: Int32 {
        switch self {
        case let .header(id, _, _), let .footer(id, _, _), let .row(id, _, _, _, _, _, _), let .button(id, _, _, _, _):
            return id
        }
    }

    static func <(lhs: VGGiftEntry, rhs: VGGiftEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! VGGiftArguments
        switch self {
        case let .header(_, section, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: section)
        case let .footer(_, section, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: section)
        case let .row(_, section, icon, title, subtitle, label, action):
            return ItemListDisclosureItem(
                presentationData: presentationData,
                systemStyle: .glass,
                icon: icon.flatMap(vgIconImage),
                title: title,
                label: label,
                additionalDetailLabel: subtitle,
                sectionId: section,
                style: .blocks,
                disclosureStyle: action == nil ? .none : .arrow,
                action: action.map { action -> (() -> Void) in
                    return {
                        arguments.perform(action)
                    }
                }
            )
        case let .button(_, section, title, destructive, action):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: destructive ? .destructive : .generic, alignment: .natural, sectionId: section, style: .blocks, action: {
                arguments.perform(action)
            })
        }
    }
}

private struct VGGiftEntryBuilder {
    private(set) var entries: [VGGiftEntry] = []
    private var nextId: Int32 = 0
    private var sectionIndex: Int32 = 0

    mutating func newSection() {
        if !self.entries.isEmpty {
            self.sectionIndex += 1
        }
    }

    private mutating func takeId() -> Int32 {
        let id = self.nextId
        self.nextId += 1
        return id
    }

    mutating func header(_ text: String) {
        self.entries.append(.header(id: self.takeId(), section: self.sectionIndex, text: text.uppercased()))
    }

    mutating func footer(_ text: String) {
        self.entries.append(.footer(id: self.takeId(), section: self.sectionIndex, text: text))
    }

    mutating func row(icon: VGIcon? = nil, title: String, subtitle: String? = nil, label: String = "", action: VGGiftRowAction?) {
        self.entries.append(.row(id: self.takeId(), section: self.sectionIndex, icon: icon, title: title, subtitle: subtitle, label: label, action: action))
    }

    mutating func button(_ title: String, destructive: Bool = false, action: VGGiftRowAction) {
        self.entries.append(.button(id: self.takeId(), section: self.sectionIndex, title: title, destructive: destructive, action: action))
    }
}

private let vgStarsIcon = VGIcon(symbol: "star.fill", color: 0xFFA800)
private let vgTonIcon = VGIcon(symbol: "diamond.fill", color: 0x0098EA)
private let vgMarketIcon = VGIcon(symbol: "cart.fill", color: 0x34C759)
private let vgShopIcon = VGIcon(symbol: "bag.fill", color: 0xFF9500)
private let vgHistoryIcon = VGIcon(symbol: "clock.arrow.circlepath", color: 0x007AFF)
private let vgGiftIcon = VGIcon(symbol: "gift.fill", color: 0xAF52DE)

private func vgDateString(_ timestamp: Int32) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "ru_RU")
    formatter.dateFormat = "d MMM yyyy, HH:mm"
    return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(timestamp)))
}

private func vgOperationIcon(_ kind: VGLocalGiftOperation.Kind) -> VGIcon {
    switch kind {
    case .copied, .duplicated:
        return VGIcon(symbol: "doc.on.doc.fill", color: 0x007AFF)
    case .bought:
        return VGIcon(symbol: "bag.fill", color: 0x34C759)
    case .transferred:
        return VGIcon(symbol: "arrowshape.turn.up.right.fill", color: 0x5856D6)
    case .deleted:
        return VGIcon(symbol: "trash.fill", color: 0xFF3B30)
    case .upgraded:
        return VGIcon(symbol: "sparkles", color: 0xAF52DE)
    case .listed, .unlisted:
        return VGIcon(symbol: "tag.fill", color: 0xFF9500)
    case .converted:
        return vgStarsIcon
    case .balanceReset:
        return VGIcon(symbol: "arrow.counterclockwise", color: 0x8E8E93)
    }
}

/// Экран-список Венграм для подарков: перестраивается при каждом изменении локального хранилища.
private func vgGiftListController(context: AccountContext, title: String, buildEntries: @escaping (VGLocalGiftsSnapshot, [EnginePeer.Id: EnginePeer]) -> [VGGiftEntry]) -> ViewController {
    let accountPeerId = context.account.peerId

    var pushImpl: ((ViewController) -> Void)?
    var presentImpl: ((ViewController) -> Void)?

    let arguments = VGGiftArguments(perform: { action in
        let snapshot = VGLocalGiftStore.shared.snapshot(accountPeerId: accountPeerId)
        switch action {
        case let .openGift(localId):
            if let gift = snapshot.gift(localId: localId) {
                pushImpl?(vgGiftViewController(context: context, gift: gift))
            }
        case let .lotMenu(localId):
            guard let gift = snapshot.gift(localId: localId) else {
                return
            }
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let actionSheet = ActionSheetController(presentationData: presentationData)
            actionSheet.setItemGroups([
                ActionSheetItemGroup(items: [
                    ActionSheetTextItem(title: "\(gift.title) · \(gift.listing?.displayString ?? "")", parseMarkdown: false),
                    ActionSheetButtonItem(title: "Открыть подарок", action: { [weak actionSheet] in
                        actionSheet?.dismissAnimated()
                        pushImpl?(vgGiftViewController(context: context, gift: gift))
                    }),
                    ActionSheetButtonItem(title: "Изменить цену", action: { [weak actionSheet] in
                        actionSheet?.dismissAnimated()
                        vgPresentListingFlow(context: context, localId: localId, present: { c in presentImpl?(c) }, completion: nil)
                    }),
                    ActionSheetButtonItem(title: "Снять с маркета", color: .destructive, action: { [weak actionSheet] in
                        actionSheet?.dismissAnimated()
                        VGLocalGiftStore.shared.setListing(accountPeerId: accountPeerId, localId: localId, price: nil)
                    })
                ]),
                ActionSheetItemGroup(items: [
                    ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                        actionSheet?.dismissAnimated()
                    })
                ])
            ])
            presentImpl?(actionSheet)
        case let .listGift(localId):
            vgPresentListingFlow(context: context, localId: localId, present: { c in presentImpl?(c) }, completion: nil)
        case .market:
            pushImpl?(vgGiftMarketController(context: context))
        case .shop:
            pushImpl?(vgGiftShopController(context: context))
        case .history:
            pushImpl?(vgGiftHistoryController(context: context))
        case .resetBalance:
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            presentImpl?(textAlertController(context: context, title: "Сбросить демо-баланс?", text: "Будет \(VGLocalGiftsSnapshot.initialStars) демо-звёзд и \(vgFormatNanotons(VGLocalGiftsSnapshot.initialTon)) демо-TON. Подарки останутся.", actions: [
                TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
                TextAlertAction(type: .defaultAction, title: "Сбросить", action: {
                    VGLocalGiftStore.shared.resetDemoBalance(accountPeerId: accountPeerId)
                })
            ]))
        case .clearHistory:
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            presentImpl?(textAlertController(context: context, title: "Очистить историю?", text: "Подарки и баланс не изменятся.", actions: [
                TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
                TextAlertAction(type: .destructiveAction, title: "Очистить", action: {
                    VGLocalGiftStore.shared.clearHistory(accountPeerId: accountPeerId)
                })
            ]))
        }
    })

    let data = VGLocalGiftStore.shared.updates(accountPeerId: accountPeerId)
    |> mapToSignal { snapshot -> Signal<(VGLocalGiftsSnapshot, [EnginePeer.Id: EnginePeer]), NoError> in
        var peerIds = Set<EnginePeer.Id>()
        for operation in snapshot.history {
            if let peerId = operation.peerId {
                peerIds.insert(peerId)
            }
        }
        for gift in snapshot.gifts {
            if let peerId = gift.sourcePeerId {
                peerIds.insert(peerId)
            }
        }
        return context.engine.data.get(EngineDataMap(peerIds.map(TelegramEngine.EngineData.Item.Peer.Peer.init(id:))))
        |> map { peers -> (VGLocalGiftsSnapshot, [EnginePeer.Id: EnginePeer]) in
            var result: [EnginePeer.Id: EnginePeer] = [:]
            for (peerId, peer) in peers {
                if let peer {
                    result[peerId] = peer
                }
            }
            return (snapshot, result)
        }
    }

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, data)
    |> map { presentationData, data -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let (snapshot, peers) = data
        let presentationData = presentationData.withUpdated(theme: presentationData.theme.withModalBlocksBackground())
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: buildEntries(snapshot, peers), style: .blocks, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    pushImpl = { [weak controller] c in
        controller?.push(c)
    }
    presentImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    return controller
}

private func vgGiftViewController(context: AccountContext, gift: VGLocalGift) -> ViewController {
    return context.sharedContext.makeGiftViewScreen(context: context, profileGift: gift.profileGift, profileGiftsContext: nil, dismissed: nil)
}

private func vgBalanceRows(_ builder: inout VGGiftEntryBuilder, snapshot: VGLocalGiftsSnapshot) {
    if VGSettings.shared.giftsHideBalance {
        return
    }
    builder.header("Демо-баланс")
    builder.row(icon: vgStarsIcon, title: "Звёзды", label: "\(snapshot.starsBalance)", action: nil)
    builder.row(icon: vgTonIcon, title: "TON", label: vgFormatNanotons(snapshot.tonBalance), action: nil)
    builder.footer("Демонстрационная валюта для локальных покупок. Она не связана с настоящими звёздами и TON, реальных платежей нет.")
}

// MARK: - Экраны

/// Раздел «Подарки» в настройках Венграм.
public func vgGiftsHubController(context: AccountContext) -> ViewController {
    return vgGiftListController(context: context, title: "Подарки", buildEntries: { snapshot, _ in
        var builder = VGGiftEntryBuilder()
        vgBalanceRows(&builder, snapshot: snapshot)

        builder.newSection()
        builder.row(icon: vgShopIcon, title: "Магазин подарков", subtitle: "Купить за демо-звёзды или TON", label: "", action: .shop)
        builder.row(icon: vgMarketIcon, title: "Маркет", subtitle: "Свои лоты и выставление подарков", label: snapshot.listedGifts.isEmpty ? "" : "\(snapshot.listedGifts.count)", action: .market)
        builder.row(icon: vgHistoryIcon, title: "История подарков", subtitle: "Копирование, покупки, передачи", label: snapshot.history.isEmpty ? "" : "\(snapshot.history.count)", action: .history)

        builder.newSection()
        builder.header("Локальные подарки (\(snapshot.gifts.count))")
        if snapshot.gifts.isEmpty {
            builder.footer("Открой профиль любого пользователя → «Подарки» → подарок → «…» → «Скопировать себе». Копия появится в твоём профиле.")
        } else {
            for gift in snapshot.orderedGifts {
                var subtitle = gift.sourceTitle.flatMap { "из профиля \($0)" } ?? "локальный подарок"
                if !gift.savedToProfile {
                    subtitle += " · скрыт"
                }
                builder.row(icon: vgGiftIcon, title: gift.title, subtitle: subtitle, label: gift.listing?.displayString ?? "", action: .openGift(gift.localId))
            }
            builder.footer("Копии видны только на этом устройстве. Оригиналы у других пользователей не меняются.")
        }

        builder.newSection()
        builder.button("Сбросить демо-баланс", action: .resetBalance)
        return builder.entries
    })
}

/// «Маркет»: свои лоты и подарки, которые можно выставить.
public func vgGiftMarketController(context: AccountContext) -> ViewController {
    return vgGiftListController(context: context, title: "Маркет", buildEntries: { snapshot, _ in
        var builder = VGGiftEntryBuilder()
        vgBalanceRows(&builder, snapshot: snapshot)

        builder.newSection()
        builder.row(icon: vgShopIcon, title: "Магазин подарков", subtitle: "Купить подарки за демо-звёзды или TON", action: .shop)

        builder.newSection()
        let listed = snapshot.orderedGifts.filter { $0.listing != nil }
        builder.header("Мои лоты (\(listed.count))")
        if listed.isEmpty {
            builder.footer("Пока ничего не выставлено.")
        } else {
            for gift in listed {
                builder.row(icon: vgMarketIcon, title: gift.title, label: gift.listing?.displayString ?? "", action: .lotMenu(gift.localId))
            }
        }

        let unlisted = snapshot.orderedGifts.filter { $0.listing == nil }
        if !unlisted.isEmpty {
            builder.newSection()
            builder.header("Выставить на маркет")
            for gift in unlisted {
                builder.row(icon: vgGiftIcon, title: gift.title, label: "Выставить", action: .listGift(gift.localId))
            }
        }
        builder.footer("Локальный маркет работает только на этом устройстве: лоты не видят другие пользователи и их нельзя продать за настоящие деньги.")
        return builder.entries
    })
}

/// «История подарков».
public func vgGiftHistoryController(context: AccountContext) -> ViewController {
    return vgGiftListController(context: context, title: "История подарков", buildEntries: { snapshot, peers in
        var builder = VGGiftEntryBuilder()
        if snapshot.history.isEmpty {
            builder.footer("Здесь появятся операции с локальными подарками: копирование, покупки, передачи, улучшения и лоты на маркете.")
            return builder.entries
        }
        builder.header("Операции")
        for operation in snapshot.history {
            var parts: [String] = []
            if !operation.giftTitle.isEmpty {
                parts.append(operation.giftTitle)
            }
            let peerTitle = operation.peerId.flatMap { peers[$0]?.debugDisplayTitle } ?? operation.peerTitle
            if let peerTitle {
                switch operation.kind {
                case .transferred:
                    parts.append("→ \(peerTitle)")
                default:
                    parts.append("из профиля \(peerTitle)")
                }
            }
            parts.append(vgDateString(operation.date))

            var label = ""
            if let price = operation.price, price.amount > 0 {
                switch operation.kind {
                case .bought:
                    label = "−\(price.displayString)"
                case .converted:
                    label = "+\(price.displayString)"
                default:
                    label = price.displayString
                }
            }
            var action: VGGiftRowAction?
            if let localId = operation.giftLocalId, snapshot.gift(localId: localId) != nil {
                action = .openGift(localId)
            }
            builder.row(icon: vgOperationIcon(operation.kind), title: operation.title, subtitle: parts.joined(separator: " · "), label: label, action: action)
        }
        builder.newSection()
        builder.button("Очистить историю", destructive: true, action: .clearHistory)
        return builder.entries
    })
}

// MARK: - Общие диалоги (их зовёт и экран подарка)

/// «Выставить на маркет»: выбор валюты, затем цена.
public func vgPresentListingFlow(context: AccountContext, localId: Int64, present: @escaping (ViewController) -> Void, completion: ((VGLocalGiftPrice) -> Void)?) {
    let accountPeerId = context.account.peerId
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let current = VGLocalGiftStore.shared.snapshot(accountPeerId: accountPeerId).gift(localId: localId)?.listing

    let askPrice: (VGLocalGiftCurrency) -> Void = { currency in
        var value: String?
        if let current, current.currency == currency {
            value = currency == .stars ? "\(current.amount)" : vgFormatNanotons(current.amount)
        }
        let prompt = promptController(
            context: context,
            text: currency == .stars ? "Цена в демо-звёздах" : "Цена в демо-TON",
            value: value,
            placeholder: currency == .stars ? "Например, 500" : "Например, 2.5",
            characterLimit: 12,
            apply: { text in
                guard let text, let price = vgParsePrice(text, currency: currency) else {
                    return
                }
                VGLocalGiftStore.shared.setListing(accountPeerId: accountPeerId, localId: localId, price: price)
                completion?(price)
            }
        )
        present(prompt)
    }

    let actionSheet = ActionSheetController(presentationData: presentationData)
    actionSheet.setItemGroups([
        ActionSheetItemGroup(items: [
            ActionSheetTextItem(title: "Валюта лота на локальном маркете", parseMarkdown: false),
            ActionSheetButtonItem(title: "Звёзды (демо)", action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
                askPrice(.stars)
            }),
            ActionSheetButtonItem(title: "TON (демо)", action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
                askPrice(.ton)
            })
        ]),
        ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
            })
        ])
    ])
    present(actionSheet)
}

/// Разбор цены: целые звёзды или TON с дробной частью («2.5», «2,5»).
public func vgParsePrice(_ text: String, currency: VGLocalGiftCurrency) -> VGLocalGiftPrice? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
    switch currency {
    case .stars:
        guard let value = Int64(trimmed), value > 0 else {
            return nil
        }
        return VGLocalGiftPrice(currency: .stars, amount: value)
    case .ton:
        guard let value = Decimal(string: trimmed, locale: Locale(identifier: "en_US_POSIX")), value > 0 else {
            return nil
        }
        let nanotons = NSDecimalNumber(decimal: value * Decimal(1_000_000_000)).int64Value
        guard nanotons > 0 else {
            return nil
        }
        return VGLocalGiftPrice(currency: .ton, amount: nanotons)
    }
}

/// Цена «Купить подарок» по умолчанию: цена перепродажи или стоимость оригинала, иначе цена обычного подарка.
public func vgSuggestedPrice(for gift: StarGift, currency: VGLocalGiftCurrency) -> VGLocalGiftPrice {
    switch currency {
    case .stars:
        switch gift {
        case let .generic(gift):
            return VGLocalGiftPrice(currency: .stars, amount: max(gift.price, 1))
        case let .unique(gift):
            if let amount = gift.resellAmounts?.first(where: { $0.currency == .stars }) {
                return VGLocalGiftPrice(currency: .stars, amount: max(amount.amount.value, 1))
            }
            return VGLocalGiftPrice(currency: .stars, amount: 1_000)
        }
    case .ton:
        if case let .unique(gift) = gift, let amount = gift.resellAmounts?.first(where: { $0.currency == .ton }) {
            return VGLocalGiftPrice(currency: .ton, amount: max(amount.amount.value, 1))
        }
        return VGLocalGiftPrice(currency: .ton, amount: 1_000_000_000)
    }
}
