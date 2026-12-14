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

// Венграм: резервная копия настроек. Экспорт/импорт только переключателей Венграм (никаких данных аккаунта),
// перенос между устройствами через буфер обмена и сброс к значениям по умолчанию.

private enum VGBackupAction {
    case export
    case `import`
    case reset
}

private final class VGBackupArguments {
    let perform: (VGBackupAction) -> Void

    init(perform: @escaping (VGBackupAction) -> Void) {
        self.perform = perform
    }
}

private enum VGBackupEntry: ItemListNodeEntry {
    case info(id: Int32, section: Int32, text: String)
    case action(id: Int32, section: Int32, title: String, destructive: Bool, action: VGBackupAction)

    var section: ItemListSectionId {
        switch self {
        case let .info(_, section, _), let .action(_, section, _, _, _):
            return section
        }
    }

    var stableId: Int32 {
        switch self {
        case let .info(id, _, _), let .action(id, _, _, _, _):
            return id
        }
    }

    static func <(lhs: VGBackupEntry, rhs: VGBackupEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! VGBackupArguments
        switch self {
        case let .info(_, section, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: section)
        case let .action(_, section, title, destructive, action):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: destructive ? .destructive : .generic, alignment: .natural, sectionId: section, style: .blocks, action: {
                arguments.perform(action)
            })
        }
    }
}

public func vgBackupController(context: AccountContext) -> ViewController {
    var presentImpl: ((ViewController) -> Void)?

    let arguments = VGBackupArguments(perform: { action in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        switch action {
        case .export:
            UIPasteboard.general.string = VGSettings.shared.exportJSON()
            presentImpl?(textAlertController(context: context, title: "Настройки скопированы", text: "Все настройки Венграм в буфере обмена. Вставь их на другом устройстве через «Вставить из буфера».", actions: [
                TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})
            ]))
        case .import:
            let clipboard = UIPasteboard.general.string ?? ""
            if let applied = VGSettings.shared.importJSON(clipboard) {
                presentImpl?(textAlertController(context: context, title: "Настройки применены", text: "Перенесено переключателей: \(applied). Часть изменений применится после перезапуска приложения.", actions: [
                    TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})
                ]))
            } else {
                presentImpl?(textAlertController(context: context, title: "Не получилось", text: "В буфере обмена нет резервной копии настроек Венграм. Сначала нажми «Скопировать настройки» на другом устройстве.", actions: [
                    TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})
                ]))
            }
        case .reset:
            presentImpl?(textAlertController(context: context, title: "Сбросить настройки Венграм?", text: "Все переключатели вернутся к значениям по умолчанию. Подарки, демо-баланс и чаты это не затронет.", actions: [
                TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
                TextAlertAction(type: .destructiveAction, title: "Сбросить", action: {
                    VGSettings.shared.resetAll()
                })
            ]))
        }
    })

    let signal = context.sharedContext.presentationData
    |> map { presentationData -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let presentationData = presentationData.withUpdated(theme: presentationData.theme.withModalBlocksBackground())

        var entries: [VGBackupEntry] = []
        var id: Int32 = 0
        func takeId() -> Int32 {
            let value = id
            id += 1
            return value
        }

        entries.append(.action(id: takeId(), section: 0, title: "Скопировать настройки", destructive: false, action: .export))
        entries.append(.action(id: takeId(), section: 0, title: "Вставить из буфера", destructive: false, action: .import))
        entries.append(.info(id: takeId(), section: 0, text: "Экспортируются только настройки Венграм. Данные аккаунта, чаты и ключи не входят в копию."))

        entries.append(.action(id: takeId(), section: 1, title: "Сбросить все настройки", destructive: true, action: .reset))

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("Резервная копия"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    return controller
}
