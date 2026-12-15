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

// MARK: - Shared list plumbing

enum VGTarget: Equatable {
    case section(String)
    case url(String)
    case copy(String)
}

private final class VGArguments {
    let open: (VGTarget) -> Void
    let toggle: (VGKey, Bool) -> Void
    let updateQuery: (String) -> Void

    init(open: @escaping (VGTarget) -> Void, toggle: @escaping (VGKey, Bool) -> Void, updateQuery: @escaping (String) -> Void) {
        self.open = open
        self.toggle = toggle
        self.updateQuery = updateQuery
    }
}

private enum VGEntry: ItemListNodeEntry {
    case header(id: Int32, section: Int32, text: String)
    case footer(id: Int32, section: Int32, text: String)
    case link(id: Int32, section: Int32, icon: VGIcon?, title: String, subtitle: String?, label: String, target: VGTarget?)
    case toggle(id: Int32, section: Int32, key: VGKey, title: String, subtitle: String?, value: Bool, enabled: Bool)
    case query(id: Int32, section: Int32, text: String)

    var section: ItemListSectionId {
        switch self {
        case let .header(_, section, _), let .footer(_, section, _), let .link(_, section, _, _, _, _, _), let .toggle(_, section, _, _, _, _, _), let .query(_, section, _):
            return section
        }
    }

    var stableId: Int32 {
        switch self {
        case let .header(id, _, _), let .footer(id, _, _), let .link(id, _, _, _, _, _, _), let .toggle(id, _, _, _, _, _, _), let .query(id, _, _):
            return id
        }
    }

    static func <(lhs: VGEntry, rhs: VGEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! VGArguments
        switch self {
        case let .header(_, section, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: section)
        case let .footer(_, section, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: section)
        case let .link(_, section, icon, title, subtitle, label, target):
            return ItemListDisclosureItem(
                presentationData: presentationData,
                systemStyle: .glass,
                icon: icon.flatMap(vgIconImage),
                title: title,
                label: label,
                additionalDetailLabel: subtitle,
                sectionId: section,
                style: .blocks,
                disclosureStyle: target == nil ? .none : .arrow,
                action: actionForTarget(target, arguments: arguments)
            )
        case let .toggle(_, section, key, title, subtitle, value, enabled):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, text: subtitle, value: value, enabled: enabled, sectionId: section, style: .blocks, updated: { value in
                arguments.toggle(key, value)
            })
        case let .query(_, section, text):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(string: ""), text: text, placeholder: "Найти опцию", type: .regular(capitalization: false, autocorrection: false), clearType: .always, sectionId: section, textUpdated: { value in
                arguments.updateQuery(value)
            }, action: {})
        }
    }
}

private func actionForTarget(_ target: VGTarget?, arguments: VGArguments) -> (() -> Void)? {
    guard let target = target else {
        return nil
    }
    return {
        arguments.open(target)
    }
}

/// Builds entries with increasing ids, so the list keeps the order they were added in.
private struct VGEntryBuilder {
    private(set) var entries: [VGEntry] = []
    private var nextId: Int32 = 0
    private(set) var sectionIndex: Int32 = 0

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

    mutating func link(icon: VGIcon? = nil, title: String, subtitle: String? = nil, label: String = "", target: VGTarget?) {
        self.entries.append(.link(id: self.takeId(), section: self.sectionIndex, icon: icon, title: title, subtitle: subtitle, label: label, target: target))
    }

    mutating func addSection(_ section: VGSection) {
        self.link(icon: section.icon, title: section.title, subtitle: section.subtitle, label: section.isPlanned ? "скоро" : "", target: .section(section.id))
    }

    mutating func toggle(_ toggle: VGToggle, values: [VGKey: Bool]) {
        let value = values[toggle.key] ?? toggle.key.defaultValue
        var enabled = true
        if let dependsOn = toggle.dependsOn {
            enabled = values[dependsOn] ?? dependsOn.defaultValue
        }
        self.entries.append(.toggle(id: self.takeId(), section: self.sectionIndex, key: toggle.key, title: toggle.title, subtitle: toggle.subtitle, value: value, enabled: enabled))
    }

    mutating func query(_ text: String) {
        self.entries.append(.query(id: self.takeId(), section: self.sectionIndex, text: text))
    }
}

private func vgSettingsSignal() -> Signal<[VGKey: Bool], NoError> {
    return Signal { subscriber in
        subscriber.putNext(VGSettings.shared.snapshot())
        let observer = NotificationCenter.default.addObserver(forName: VGSettings.didChangeNotification, object: nil, queue: .main, using: { _ in
            subscriber.putNext(VGSettings.shared.snapshot())
        })
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}

private func vgAppVersion() -> String {
    let info = Bundle.main.infoDictionary
    let version = info?["CFBundleShortVersionString"] as? String ?? "?"
    let build = info?["CFBundleVersion"] as? String ?? "?"
    return "\(version) (\(build))"
}

/// One list screen of Venggram: its entries are rebuilt from the settings and the screen's own query.
private func vgListController(context: AccountContext, title: String, buildEntries: @escaping (_ values: [VGKey: Bool], _ query: String) -> [VGEntry]) -> ViewController {
    let queryPromise = ValuePromise<String>("", ignoreRepeated: true)

    var pushImpl: ((ViewController) -> Void)?
    var presentImpl: ((ViewController) -> Void)?

    let arguments = VGArguments(open: { target in
        switch target {
        case let .section(id):
            if let controller = venggramSectionController(context: context, sectionId: id) {
                pushImpl?(controller)
            }
        case let .url(url):
            context.sharedContext.applicationBindings.openUrl(url)
        case let .copy(text):
            UIPasteboard.general.string = text
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let alert = textAlertController(context: context, title: nil, text: "Скопировано: \(text)", actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})])
            presentImpl?(alert)
        }
    }, toggle: { key, value in
        VGSettings.shared.set(key, value)
    }, updateQuery: { query in
        queryPromise.set(query)
    })

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        vgSettingsSignal(),
        queryPromise.get()
    )
    |> map { presentationData, values, query -> (ItemListControllerState, (ItemListNodeState, Any)) in
        var presentationData = presentationData
        presentationData = presentationData.withUpdated(theme: presentationData.theme.withModalBlocksBackground())

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: buildEntries(values, query), style: .blocks, animateChanges: true)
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

// MARK: - Screens

/// The "Венграм" screen opened from Telegram's settings.
public func venggramSettingsController(context: AccountContext) -> ViewController {
    return vgListController(context: context, title: VGInfo.appName, buildEntries: { _, _ in
        var builder = VGEntryBuilder()

        builder.addSection(VGCatalog.about)
        if let supportURL = VGInfo.supportURL {
            builder.link(icon: VGIcon(symbol: "heart.fill", color: 0xFF2D55), title: "Поддержать разработку", subtitle: "Венграм без рекламы и подписок", target: .url(supportURL))
        }

        builder.newSection()
        builder.addSection(VGCatalog.search)
        for section in VGCatalog.sections {
            builder.addSection(section)
        }
        builder.addSection(VGCatalog.allSettings)
        builder.footer("\(VGInfo.appName) \(vgAppVersion())")

        return builder.entries
    })
}

func venggramSectionController(context: AccountContext, sectionId: String) -> ViewController? {
    guard let section = VGCatalog.section(id: sectionId) else {
        return nil
    }
    switch section.kind {
    case let .options(groups):
        return vgListController(context: context, title: section.title, buildEntries: { values, _ in
            var builder = VGEntryBuilder()
            for group in groups {
                builder.newSection()
                if let header = group.header {
                    builder.header(header)
                }
                for toggle in group.toggles {
                    builder.toggle(toggle, values: values)
                }
                if let footer = group.footer {
                    builder.footer(footer)
                }
            }
            return builder.entries
        })
    case let .planned(features):
        return vgListController(context: context, title: section.title, buildEntries: { _, _ in
            var builder = VGEntryBuilder()
            builder.header("Скоро")
            for feature in features {
                builder.link(title: feature, label: "скоро", target: nil)
            }
            builder.footer("Раздел в разработке. Напиши, что добавить первым.")
            return builder.entries
        })
    case .about:
        return vgListController(context: context, title: section.title, buildEntries: { _, _ in
            var builder = VGEntryBuilder()
            builder.link(title: "Версия", label: vgAppVersion(), target: .copy(vgAppVersion()))
            if let channelURL = VGInfo.channelURL {
                builder.link(title: "Канал", label: "Открыть", target: .url(channelURL))
            } else {
                builder.link(title: "Канал", label: "не задан", target: nil)
            }
            if let sourceCodeURL = VGInfo.sourceCodeURL {
                builder.link(title: "Исходный код", label: "GitHub", target: .url(sourceCodeURL))
            }
            builder.footer("\(VGInfo.appName) — неофициальный клиент на основе открытого кода Telegram для iOS. Он не связан с Telegram и не одобрен им.")
            return builder.entries
        })
    case .search:
        return vgListController(context: context, title: section.title, buildEntries: { values, query in
            var builder = VGEntryBuilder()
            builder.query(query)

            let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if needle.isEmpty {
                builder.footer("Введи название функции или раздела.")
                return builder.entries
            }

            builder.newSection()
            var found = false
            for section in VGCatalog.sections {
                let sectionMatches = section.title.lowercased().contains(needle) || section.subtitle.lowercased().contains(needle)
                if sectionMatches {
                    builder.addSection(section)
                    found = true
                }
            }
            for section in VGCatalog.sections {
                let toggles = section.toggles.filter { toggle in
                    return toggle.title.lowercased().contains(needle) || (toggle.subtitle?.lowercased().contains(needle) ?? false)
                }
                if !toggles.isEmpty {
                    builder.newSection()
                    builder.header(section.title)
                    for toggle in toggles {
                        builder.toggle(toggle, values: values)
                    }
                    found = true
                }
            }
            if !found {
                builder.footer("Ничего не найдено.")
            }
            return builder.entries
        })
    case .gifts:
        return vgGiftsHubController(context: context)
    case .backup:
        return vgBackupController(context: context)
    case .appearance:
        return vgAppearanceController(context: context)
    case .allSettings:
        return vgListController(context: context, title: section.title, buildEntries: { values, _ in
            var builder = VGEntryBuilder()
            for section in VGCatalog.sections {
                let toggles = section.toggles
                if toggles.isEmpty {
                    continue
                }
                builder.newSection()
                builder.header(section.title)
                for toggle in toggles {
                    builder.toggle(toggle, values: values)
                }
            }
            return builder.entries
        })
    }
}
