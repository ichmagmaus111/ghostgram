import Foundation
import UIKit
import Display
import SwiftSignalKit
import Postbox
import TelegramCore
import TelegramPresentationData
import AccountContext
import ContextUI
import GGCore
import GGHooks
import GGSettingsUI
import GGFeaturesShared

/// «Пункты меню» of the message menu (OWN1108-B item 12): every item of the long-press menu of a message
/// — Telegram's and Princegram's — in a list ordered by its grip ≡, with show / hide for the ones that can
/// be hidden. The screen lives here because this zone owns the reorderable list; the hiding itself stays
/// GGMessages' filter (`GGMessageMenuCustomization`), this file only orders.
///
/// Items are told apart by stable ids («tg.reply», «gg.saveToCloud»…), never by stored text: a menu item
/// carries no id, so its id is found by the text it is built with, in the current language, at the moment
/// the menu is built. An item no id is known for (Telegram's rare ones, counters like «История (3)») keeps
/// its own relative order next to the ordered block.
struct GGMessageMenuCatalogItem {
    let id: String
    /// The row's title on the screen.
    let title: (PresentationStrings) -> String
    /// Every text the item can have in a menu of these messages.
    let texts: (PresentationStrings, [Message]) -> [String]
    /// The switch that hides the item (with «Своё меню сообщения» on); nil = it can only be moved.
    let visibility: GGSetting<Bool>?

    init(id: String, title: @escaping (PresentationStrings) -> String, texts: ((PresentationStrings, [Message]) -> [String])? = nil, visibility: GGSetting<Bool>? = nil) {
        self.id = id
        self.title = title
        if let texts {
            self.texts = texts
        } else {
            self.texts = { strings, _ in
                return [title(strings)]
            }
        }
        self.visibility = visibility
    }
}

enum GGMessageMenuOrder {
    /// Telegram's order, Princegram's items where they appear by default (top ones first, bottom ones last).
    static let catalog: [GGMessageMenuCatalogItem] = [
        GGMessageMenuCatalogItem(id: "gg.read", title: { _ in GGStrings.GhostMode.Action.read }),
        GGMessageMenuCatalogItem(id: "gg.markOpened", title: { _ in GGStrings.Restrictions.KeptMedia.markOpened }),
        GGMessageMenuCatalogItem(id: "tg.reply", title: { _ in GGStrings.MessageMenu.Menu.reply }, texts: { strings, _ in
            return [strings.Conversation_ContextMenuReply]
        }, visibility: GGMessagesSettings.menuShowReply),
        GGMessageMenuCatalogItem(id: "tg.copy", title: { $0.Conversation_ContextMenuCopy }),
        GGMessageMenuCatalogItem(id: "tg.translate", title: { $0.Conversation_ContextMenuTranslate }),
        GGMessageMenuCatalogItem(id: "tg.speak", title: { $0.Conversation_ContextMenuSpeak }),
        GGMessageMenuCatalogItem(id: "tg.saveMedia", title: { _ in GGStrings.MessageMenu.Menu.saveMedia }, texts: { strings, _ in
            return [strings.Gallery_SaveImage, strings.Gallery_SaveVideo]
        }, visibility: GGMessagesSettings.menuShowSaveMedia),
        GGMessageMenuCatalogItem(id: "tg.saveToFiles", title: { $0.Conversation_SaveToFiles }),
        GGMessageMenuCatalogItem(id: "tg.replies", title: { _ in GGStrings.MessageMenu.Menu.replies }, texts: { strings, messages in
            var result = [strings.Conversation_ContextViewThread]
            for message in messages {
                for attribute in message.attributes {
                    if let attribute = attribute as? ReplyThreadMessageAttribute, attribute.count > 0 {
                        result.append(strings.Conversation_ContextViewReplies(attribute.count))
                    }
                }
            }
            return result
        }, visibility: GGMessagesSettings.menuShowReplies),
        GGMessageMenuCatalogItem(id: "tg.edit", title: { $0.Conversation_MessageDialogEdit }),
        GGMessageMenuCatalogItem(id: "tg.pin", title: { _ in GGStrings.MessageMenu.Menu.pin }, texts: { strings, _ in
            return [strings.Conversation_Pin, strings.Conversation_Unpin]
        }, visibility: GGMessagesSettings.menuShowPin),
        GGMessageMenuCatalogItem(id: "tg.copyLink", title: { $0.Conversation_ContextMenuCopyLink }),
        GGMessageMenuCatalogItem(id: "tg.saveGif", title: { $0.Conversation_SaveGif }),
        GGMessageMenuCatalogItem(id: "tg.forward", title: { $0.Conversation_ContextMenuForward }),
        GGMessageMenuCatalogItem(id: "tg.report", title: { _ in GGStrings.MessageMenu.Menu.report }, texts: { strings, _ in
            return [strings.Conversation_ContextMenuReport]
        }, visibility: GGMessagesSettings.menuShowReport),
        GGMessageMenuCatalogItem(id: "tg.stats", title: { $0.Conversation_ContextViewStats }),
        GGMessageMenuCatalogItem(id: "tg.delete", title: { $0.Conversation_ContextMenuDelete }),
        GGMessageMenuCatalogItem(id: "tg.select", title: { $0.Conversation_ContextMenuSelect }, texts: { strings, messages in
            return [strings.Conversation_ContextMenuSelect, strings.Conversation_ContextMenuSelectAll(Int32(messages.count))]
        }),
        GGMessageMenuCatalogItem(id: "gg.localEdit", title: { _ in GGStrings.AntiDelete.MessageMenu.localEdit }, texts: { _, _ in
            return [GGStrings.AntiDelete.MessageMenu.localEdit, GGStrings.AntiDelete.MessageMenu.resetLocalEdit]
        }),
        GGMessageMenuCatalogItem(id: "gg.bookmark", title: { _ in GGStrings.Bookmarks.MessageMenu.add }, texts: { _, _ in
            return [GGStrings.Bookmarks.MessageMenu.add, GGStrings.Bookmarks.MessageMenu.remove]
        }),
        GGMessageMenuCatalogItem(id: "gg.deleteForMe", title: { _ in GGStrings.AntiDelete.MessageMenu.deleteForMe }),
        GGMessageMenuCatalogItem(id: "gg.saveToCloud", title: { _ in GGStrings.MessageMenu.Menu.saveToCloud }, visibility: GGMessagesSettings.menuSaveToCloud),
        GGMessageMenuCatalogItem(id: "gg.forwardWithoutAuthor", title: { _ in GGStrings.MessageMenu.Menu.forwardWithoutAuthor }, visibility: GGMessagesSettings.menuForwardWithoutAuthor),
        GGMessageMenuCatalogItem(id: "gg.restrict", title: { _ in GGStrings.MessageMenu.Menu.restrict }, visibility: GGMessagesSettings.menuShowRestrict)
    ]

    static func item(_ id: String) -> GGMessageMenuCatalogItem? {
        return GGMessageMenuOrder.catalog.first(where: { $0.id == id })
    }

    /// The stored order with the ids it does not know yet (new items of a later version) where the
    /// catalog has them: after the known item that precedes them there.
    static func effectiveOrder(_ stored: [String]) -> [String] {
        let known = Set(GGMessageMenuOrder.catalog.map { $0.id })
        var result: [String] = []
        for id in stored where known.contains(id) && !result.contains(id) {
            result.append(id)
        }
        var previous: String?
        for item in GGMessageMenuOrder.catalog {
            if !result.contains(item.id) {
                if let previous, let index = result.firstIndex(of: previous) {
                    result.insert(item.id, at: index + 1)
                } else {
                    result.insert(item.id, at: 0)
                }
            }
            previous = item.id
        }
        return result
    }

    static func register() {
        // After the hiding (GGMessages, order 300) and every feature's items.
        GGMessageMenuHooks.filter.register({ items, context in
            return GGMessageMenuOrder.apply(items, context: context)
        }, order: 400)

        GGMenuRegistry.register(GGMenuRow(id: "messageMenu.items", section: GGMenuSectionID.main(of: .messagesMenuGestures), order: 150, title: { GGStrings.MessageMenu.Menu.items }, subtitle: { GGStrings.MessageMenu.Menu.itemsInfo }, kind: .action({ menu in
            menu.push(GGMessageMenuOrder.makeScreen(context: menu.context))
        }), isVisible: { _ in GGMessagesSettings.customMessageMenu.value }, label: { _ in
            return GGMessageMenuOrder.isChanged ? GGStrings.Interface.Menu.changedLabel : nil
        }))
    }

    static var isChanged: Bool {
        if !GGMessagesSettings.menuOrder.isDefault {
            return true
        }
        return GGMessageMenuOrder.catalog.contains(where: { item in
            return !(item.visibility?.isDefault ?? true)
        })
    }

    // MARK: The menu

    /// The menu with its known items in the user's order, as one block where the first of them stood:
    /// what comes before it (Telegram's read-receipt header, an item no id is known for) stays before it,
    /// unknown items after it follow the block in their own order, past one separator. No stored order or
    /// the custom menu off = the menu as it is.
    static func apply(_ items: [ContextMenuItem], context: GGMessageMenuContext) -> [ContextMenuItem] {
        guard GGMessagesSettings.customMessageMenu.value else {
            return items
        }
        let stored = GGMessagesSettings.menuOrder.value
        if stored.isEmpty {
            return items
        }
        var rank: [String: Int] = [:]
        for (index, id) in GGMessageMenuOrder.effectiveOrder(stored).enumerated() {
            rank[id] = index
        }
        let strings = context.presentationData.strings
        var idByText: [String: String] = [:]
        for item in GGMessageMenuOrder.catalog {
            for text in item.texts(strings, context.messages) where idByText[text] == nil {
                idByText[text] = item.id
            }
        }
        var ids: [String?] = []
        for item in items {
            guard case let .action(action) = item else {
                ids.append(nil)
                continue
            }
            // Princegram's own items carry their id; Telegram's are known by their text.
            if let ownId = action.id?.base as? String, rank[ownId] != nil {
                ids.append(ownId)
            } else {
                ids.append(idByText[action.text])
            }
        }
        let slots = ids.indices.filter { ids[$0] != nil }
        guard slots.count >= 2, let firstSlot = slots.first else {
            return items
        }
        let ordered = slots.sorted(by: { lhs, rhs in
            let lhsRank = rank[ids[lhs] ?? ""] ?? Int.max
            let rhsRank = rank[ids[rhs] ?? ""] ?? Int.max
            if lhsRank != rhsRank {
                return lhsRank < rhsRank
            }
            return lhs < rhs
        })
        var assembled: [ContextMenuItem] = Array(items[..<firstSlot])
        assembled.append(contentsOf: ordered.map { items[$0] })
        assembled.append(.separator)
        for index in items.indices where index > firstSlot && ids[index] == nil {
            assembled.append(items[index])
        }
        var result: [ContextMenuItem] = []
        for item in assembled {
            if case .separator = item {
                if result.isEmpty {
                    continue
                }
                if case .separator? = result.last {
                    continue
                }
            }
            result.append(item)
        }
        while case .separator? = result.last {
            result.removeLast()
        }
        return result
    }

    // MARK: The screen

    static func makeScreen(context: AccountContext) -> ViewController {
        weak var controllerRef: ViewController?
        let actions = GGListActions(select: { id in
            if id == "reset" {
                ggConfirmDestructive(context: context, from: controllerRef, title: GGStrings.Interface.Common.resetTitle, text: GGStrings.MessageMenu.Items.resetText, confirm: GGStrings.Interface.Common.reset, action: {
                    GGMessagesSettings.menuOrder.reset()
                    for item in GGMessageMenuOrder.catalog {
                        item.visibility?.reset()
                    }
                })
                return
            }
            guard let item = GGMessageMenuOrder.item(id), let visibility = item.visibility else {
                return
            }
            let strings = context.sharedContext.currentPresentationData.with { $0 }.strings
            let isShown = visibility.value
            var buttons: [(title: String, isDestructive: Bool, action: () -> Void)] = []
            buttons.append((isShown ? GGStrings.Interface.Common.hide : GGStrings.Interface.Common.show, isShown, {
                visibility.set(!isShown)
            }))
            ggPresentActionSheet(context: context, from: controllerRef, title: item.title(strings), buttons: buttons)
        }, reorder: { ids in
            GGMessagesSettings.menuOrder.set(ids)
        })
        let controller = ggMakeInterfaceList(context: context, title: { GGStrings.MessageMenu.Menu.items }, sections: { presentationData in
            var rows: [GGListRow] = [.header(GGStrings.MessageMenu.Items.header)]
            for id in GGMessageMenuOrder.effectiveOrder(GGMessagesSettings.menuOrder.value) {
                guard let item = GGMessageMenuOrder.item(id) else {
                    continue
                }
                let isHidden = item.visibility.map { !$0.value } ?? false
                rows.append(.reorderable(id: id, title: item.title(presentationData.strings), label: isHidden ? GGStrings.Interface.Common.hiddenLabel : ""))
            }
            rows.append(.footer(GGStrings.MessageMenu.Items.footer))
            var sections = [GGListSection(rows)]
            if GGMessageMenuOrder.isChanged {
                sections.append(GGListSection([.action(id: "reset", title: GGStrings.Interface.Common.reset, isDestructive: true)]))
            }
            return sections
        }, actions: actions)
        controllerRef = controller
        return controller
    }
}
