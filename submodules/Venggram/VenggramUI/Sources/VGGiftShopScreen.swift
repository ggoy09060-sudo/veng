import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext
import VenggramCore

// Венграм: «Магазин подарков» — каталог подарков Telegram, которые можно купить за демонстрационные звёзды или TON.
// Покупка создаёт локальную копию и списывает демо-баланс. Реальных платежей нет.

private final class VGShopState {
    var gifts: [StarGift] = []
}

private final class VGShopArguments {
    let buy: (Int) -> Void

    init(buy: @escaping (Int) -> Void) {
        self.buy = buy
    }
}

private enum VGShopEntry: ItemListNodeEntry {
    case balance(id: Int32, section: Int32, stars: Int64, ton: Int64)
    case header(id: Int32, section: Int32, text: String)
    case footer(id: Int32, section: Int32, text: String)
    case gift(id: Int32, section: Int32, index: Int, title: String, price: String)

    var section: ItemListSectionId {
        switch self {
        case let .balance(_, section, _, _), let .header(_, section, _), let .footer(_, section, _), let .gift(_, section, _, _, _):
            return section
        }
    }

    var stableId: Int32 {
        switch self {
        case let .balance(id, _, _, _), let .header(id, _, _), let .footer(id, _, _), let .gift(id, _, _, _, _):
            return id
        }
    }

    static func <(lhs: VGShopEntry, rhs: VGShopEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! VGShopArguments
        switch self {
        case let .balance(_, section, stars, ton):
            return ItemListTextItem(presentationData: presentationData, text: .plain("Демо-баланс: \(stars) ⭐  ·  \(vgFormatNanotons(ton)) TON"), sectionId: section)
        case let .header(_, section, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: section)
        case let .footer(_, section, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: section)
        case let .gift(_, section, index, title, price):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: vgIconImage(VGIcon(symbol: "gift.fill", color: 0xAF52DE)), title: title, label: price, sectionId: section, style: .blocks, disclosureStyle: .none, action: {
                arguments.buy(index)
            })
        }
    }
}

public func vgGiftShopController(context: AccountContext) -> ViewController {
    let accountPeerId = context.account.peerId
    let state = VGShopState()

    var presentImpl: ((ViewController) -> Void)?

    let arguments = VGShopArguments(buy: { index in
        guard index >= 0, index < state.gifts.count else {
            return
        }
        let gift = state.gifts[index]
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }

        let starsPrice = vgSuggestedPrice(for: gift, currency: .stars)
        let tonPrice = vgSuggestedPrice(for: gift, currency: .ton)

        let performBuy: (VGLocalGiftPrice) -> Void = { price in
            switch VGLocalGiftStore.shared.buyCatalogGift(accountPeerId: accountPeerId, gift: gift, price: price) {
            case .success:
                presentImpl?(textAlertController(context: context, title: "Куплено", text: "Подарок добавлен в твою коллекцию. Это локальная копия, не настоящий подарок Telegram.", actions: [
                    TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})
                ]))
            case .failure(.insufficientFunds):
                presentImpl?(textAlertController(context: context, title: "Не хватает демо-валюты", text: "Пополни демо-баланс сбросом в разделе «Подарки» и попробуй снова.", actions: [
                    TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})
                ]))
            case .failure:
                break
            }
        }

        let starsButton = ActionSheetButtonItem(title: "Купить за \(starsPrice.displayString)", action: { [weak actionSheet] in
            actionSheet?.dismissAnimated()
            performBuy(starsPrice)
        })
        let tonButton = ActionSheetButtonItem(title: "Купить за \(tonPrice.displayString)", action: { [weak actionSheet] in
            actionSheet?.dismissAnimated()
            performBuy(tonPrice)
        })
        // Настройка «Покупать за TON по умолчанию» решает, какая кнопка идёт первой.
        let priceButtons: [ActionSheetButtonItem] = VGSettings.shared.giftsDefaultCurrencyTon ? [tonButton, starsButton] : [starsButton, tonButton]
        var buyItems: [ActionSheetItem] = [ActionSheetTextItem(title: "Купить за демо-валюту", parseMarkdown: false)]
        buyItems.append(contentsOf: priceButtons)

        let actionSheet = ActionSheetController(presentationData: presentationData)
        actionSheet.setItemGroups([
            ActionSheetItemGroup(items: buyItems),
            ActionSheetItemGroup(items: [
                ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                })
            ])
        ])
        presentImpl?(actionSheet)
    })

    let giftsSignal: Signal<[StarGift], NoError> = context.engine.payments.cachedStarGifts()
    |> map { gifts -> [StarGift] in
        guard let gifts else {
            return []
        }
        return gifts.filter { gift in
            if case .generic = gift {
                return true
            }
            return false
        }
    }

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        giftsSignal,
        VGLocalGiftStore.shared.updates(accountPeerId: accountPeerId)
    )
    |> map { presentationData, gifts, snapshot -> (ItemListControllerState, (ItemListNodeState, Any)) in
        state.gifts = gifts
        let presentationData = presentationData.withUpdated(theme: presentationData.theme.withModalBlocksBackground())

        var entries: [VGShopEntry] = []
        var id: Int32 = 0
        func takeId() -> Int32 {
            let value = id
            id += 1
            return value
        }

        entries.append(.balance(id: takeId(), section: 0, stars: snapshot.starsBalance, ton: snapshot.tonBalance))

        entries.append(.header(id: takeId(), section: 1, text: "Подарки (\(gifts.count))"))
        if gifts.isEmpty {
            entries.append(.footer(id: takeId(), section: 1, text: "Каталог подарков ещё загружается или недоступен. Зайди позже."))
        } else {
            for (index, gift) in gifts.enumerated() {
                var title = "Подарок"
                if case let .generic(generic) = gift, let giftTitle = generic.title {
                    title = giftTitle
                }
                let price = vgSuggestedPrice(for: gift, currency: .stars).displayString
                entries.append(.gift(id: takeId(), section: 1, index: index, title: title, price: price))
            }
            entries.append(.footer(id: takeId(), section: 1, text: "Покупка создаёт локальную копию и списывает демонстрационные звёзды или TON. Реальных платежей нет, оригинальный каталог Telegram не меняется."))
        }

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("Магазин подарков"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    return controller
}
