import Foundation
import UIKit
import Display
import SwiftSignalKit
import Postbox
import TelegramCore
import TelegramPresentationData
import AccountContext
import EntityKeyboard
import EmojiStatusSelectionComponent
import GGCore
import GGFeaturesShared

// MARK: - Custom recent reactions (custom_recent_reactions)

enum GGReactionScreens {
    static let maxCount = 16

    /// The user's set: order (≡), delete, and one «Добавить» that opens Telegram's own reaction picker —
    /// the expanded reaction panel: popular and recent reactions, every reaction of Telegram, custom emoji
    /// from the packs, with search (OWN1108-B item 11; the four text buttons and the text field are gone).
    static func makeEditor(context: AccountContext) -> ViewController {
        weak var controllerRef: ViewController?
        let files = Promise<[Int64: TelegramMediaFile]>([:])
        files.set(InterfaceSettings.customReactionsList.signal
        |> mapToSignal { list -> Signal<[Int64: TelegramMediaFile], NoError> in
            return GGCustomReactions.resolvedFiles(context: context, entries: list.compactMap(GGCustomReactions.Entry.init))
        })
        let box = GGReactionEditorBox()
        let update = combineLatest(files.get(), GGReactionScreens.accountIsPremium(context: context))
        |> deliverOnMainQueue
        |> map { value, isPremium -> Void in
            box.files = value
            box.isPremium = isPremium
            return Void()
        }

        let actions = GGListActions(select: { id in
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            switch id {
            case "add":
                GGReactionScreens.pickReaction(context: context, from: controllerRef)
            case "reset":
                ggConfirmDestructive(context: context, from: controllerRef, title: GGStrings.Interface.Common.resetTitle, text: GGStrings.Interface.Reactions.resetText, confirm: GGStrings.Interface.Common.reset, action: {
                    InterfaceSettings.customReactionsList.reset()
                })
            default:
                let list = InterfaceSettings.customReactionsList.value
                guard list.contains(id) else {
                    return
                }
                var buttons: [(title: String, isDestructive: Bool, action: () -> Void)] = []
                buttons.append((presentationData.strings.Common_Delete, true, {
                    InterfaceSettings.customReactionsList.set(list.filter { $0 != id })
                }))
                ggPresentActionSheet(context: context, from: controllerRef, buttons: buttons)
            }
        }, reorder: { ids in
            // Values the list cannot show keep their place at the end.
            let rest = InterfaceSettings.customReactionsList.value.filter { !ids.contains($0) }
            InterfaceSettings.customReactionsList.set(ids + rest)
        })
        let controller = ggMakeInterfaceList(context: context, title: { GGStrings.Interface.Reactions.editorTitle }, update: update, sections: { _ in
            let list = InterfaceSettings.customReactionsList.value
            var rows: [GGListRow] = [.header(GGStrings.Interface.Reactions.listHeader)]
            var hasCustom = false
            for value in list {
                guard let entry = GGCustomReactions.Entry(value) else {
                    continue
                }
                if case .custom = entry {
                    hasCustom = true
                }
                let title = GGReactionScreens.title(entry, files: box.files)
                let label = GGReactionScreens.label(entry)
                if list.count > 1 {
                    rows.append(.reorderable(id: value, title: title, label: label))
                } else {
                    rows.append(.disclosure(id: value, title: title, label: label, icon: nil))
                }
            }
            if list.isEmpty {
                rows.append(.footer(GGStrings.Interface.Reactions.empty))
            } else {
                rows.append(.footer(GGStrings.Interface.Reactions.listFooter))
            }
            var sections = [GGListSection(rows)]
            if hasCustom && !box.isPremium {
                // The server takes a custom emoji as a reaction only from a Premium account: said, not hidden.
                sections.append(GGListSection([.footer(GGStrings.Interface.Reactions.premiumNote)]))
            }
            if list.count < GGReactionScreens.maxCount {
                sections.append(GGListSection([
                    .action(id: "add", title: GGStrings.Interface.Reactions.add, isDestructive: false),
                    .footer(GGStrings.Interface.Reactions.addInfo)
                ]))
            }
            if !InterfaceSettings.customReactionsList.isDefault {
                sections.append(GGListSection([.action(id: "reset", title: GGStrings.Interface.Common.reset, isDestructive: true)]))
            }
            return sections
        }, actions: actions)
        controllerRef = controller
        return controller
    }

    static func title(_ entry: GGCustomReactions.Entry, files: [Int64: TelegramMediaFile]) -> String {
        switch entry {
        case let .builtin(value):
            return value
        case let .custom(id):
            if let file = files[id] {
                for attribute in file.attributes {
                    if case let .CustomEmoji(_, _, alt, _) = attribute, !alt.isEmpty {
                        return alt
                    }
                }
            }
            return GGStrings.Interface.Reactions.customEmoji
        }
    }

    static func label(_ entry: GGCustomReactions.Entry) -> String {
        if case .custom = entry {
            return GGStrings.Interface.Reactions.customLabel
        }
        return ""
    }

    /// Whether the account really has Premium (the server's own flag of the account's user): what decides
    /// if a custom emoji is accepted as a reaction.
    static func accountIsPremium(context: AccountContext) -> Signal<Bool, NoError> {
        return context.engine.data.subscribe(TelegramEngine.EngineData.Item.Peer.Peer(id: context.account.peerId))
        |> map { peer -> Bool in
            return peer?.isPremium ?? false
        }
        |> distinctUntilChanged
    }

    /// Adds a value to the set. False when it is already there or the set is full.
    @discardableResult
    static func add(_ value: String) -> Bool {
        var list = InterfaceSettings.customReactionsList.value
        guard GGCustomReactions.Entry(value) != nil, !list.contains(value), list.count < GGReactionScreens.maxCount else {
            return false
        }
        list.append(value)
        InterfaceSettings.customReactionsList.set(GGCustomReactions.normalized(list))
        return true
    }

    /// The set's value of a reaction («e:<emoji>» / «doc:<id>»); nil for one a set cannot hold (paid stars).
    static func value(for reaction: MessageReaction.Reaction) -> String? {
        switch reaction {
        case let .builtin(value):
            return GGCustomReactions.Entry.builtin(value.replacingOccurrences(of: "\u{FE0F}", with: "")).stringValue
        case let .custom(fileId):
            return GGCustomReactions.Entry.custom(fileId).stringValue
        case .stars:
            return nil
        }
    }

    /// The set's value of an item picked in Telegram's reaction picker: a reaction of Telegram comes as its
    /// animation file, mapped back by that file (as Telegram's own quick reaction picker does); anything
    /// else is a custom emoji.
    private static func value(for file: TelegramMediaFile, availableReactions: AvailableReactions?) -> String? {
        if let availableReactions, let reaction = availableReactions.reactions.first(where: { $0.selectAnimation.fileId == file.fileId }) {
            return GGReactionScreens.value(for: reaction.value)
        }
        if file.isCustomEmoji {
            GGCustomReactions.remember(file)
            return GGCustomReactions.Entry.custom(file.fileId.id).stringValue
        }
        return nil
    }

    /// Telegram's own reaction picker (the expanded reaction panel with search). The set's reactions are
    /// checked; a checked one picked again leaves the set.
    private static func pickReaction(context: AccountContext, from controller: ViewController?) {
        guard let controller else {
            return
        }
        let _ = (context.engine.stickers.availableReactions()
        |> take(1)
        |> deliverOnMainQueue).start(next: { [weak controller] availableReactions in
            guard let controller else {
                return
            }
            var selectedItems = Set<EngineMedia.Id>()
            for entry in GGCustomReactions.entries {
                switch entry {
                case let .builtin(value):
                    if let reaction = availableReactions?.reactions.first(where: { $0.value == .builtin(value) }) {
                        selectedItems.insert(reaction.selectAnimation.fileId)
                    }
                case let .custom(id):
                    selectedItems.insert(EngineMedia.Id(namespace: Namespaces.Media.CloudFile, id: id))
                }
            }
            let selection = EmojiStatusSelectionController(
                context: context,
                mode: .backgroundSelection(completion: { [weak controller] file in
                    guard let file else {
                        return
                    }
                    GGReactionScreens.toggle(file: file, availableReactions: availableReactions, context: context, controller: controller)
                }),
                sourceView: controller.displayNode.view,
                emojiContent: EmojiPagerContentComponent.emojiInputData(
                    context: context,
                    animationCache: context.animationCache,
                    animationRenderer: context.animationRenderer,
                    isStandalone: false,
                    subject: .reaction(onlyTop: false),
                    hasTrending: false,
                    topReactionItems: [],
                    areUnicodeEmojiEnabled: false,
                    areCustomEmojiEnabled: true,
                    chatPeerId: context.account.peerId,
                    selectedItems: selectedItems
                ),
                currentSelection: nil,
                destinationItemView: {
                    return nil
                }
            )
            controller.present(selection, in: .window(.root))
        })
    }

    private static func toggle(file: TelegramMediaFile, availableReactions: AvailableReactions?, context: AccountContext, controller: ViewController?) {
        guard let value = GGReactionScreens.value(for: file, availableReactions: availableReactions) else {
            controller?.present(ggToast(context: context, text: GGStrings.Interface.Reactions.notAllowed), in: .window(.root))
            return
        }
        var list = InterfaceSettings.customReactionsList.value
        if let index = list.firstIndex(of: value) {
            list.remove(at: index)
            InterfaceSettings.customReactionsList.set(list)
            return
        }
        if !GGReactionScreens.add(value) {
            controller?.present(ggToast(context: context, text: GGStrings.Interface.Reactions.full(max: "\(GGReactionScreens.maxCount)")), in: .window(.root))
        }
    }
}

private final class GGReactionEditorBox {
    var files: [Int64: TelegramMediaFile] = [:]
    var isPremium = false
}

// MARK: - Quick buttons (bind_buttons)

enum GGQuickButtonScreens {
    /// Which of the registered buttons are shown. A button is on unless the user switched it off.
    static func makeScreen(context: AccountContext) -> ViewController {
        let actions = GGListActions(toggle: { id, value in
            var hidden = InterfaceSettings.bindButtonsHidden.value
            if value {
                hidden.removeAll(where: { $0 == id })
            } else if !hidden.contains(id) {
                hidden.append(id)
            }
            InterfaceSettings.bindButtonsHidden.set(hidden)
        })
        return ggMakeInterfaceList(context: context, title: { GGStrings.Interface.Binds.buttonsTitle }, sections: { _ in
            let hidden = Set(InterfaceSettings.bindButtonsHidden.value)
            var rows: [GGListRow] = [.header(GGStrings.Interface.Binds.buttonsHeader)]
            for action in GGQuickActions.all {
                rows.append(.toggle(id: action.id, title: action.title(), value: !hidden.contains(action.id), enabled: true))
            }
            rows.append(.footer(GGStrings.Interface.Binds.buttonsFooter))
            return [GGListSection(rows)]
        }, actions: actions)
    }
}

// MARK: - Chats without message preview (chatlist_tweaks)

enum GGHiddenPreviewScreens {
    /// The chats of «Только выбранные». Adding goes through Telegram's own chat picker.
    static func makeScreen(context: AccountContext) -> ViewController {
        weak var controllerRef: ViewController?
        let account = context.account.id.gg
        let peers = Promise<[EnginePeer]>([])
        peers.set(InterfaceSettings.hidePreviewPeers.signal(for: account)
        |> mapToSignal { keys -> Signal<[EnginePeer], NoError> in
            let ids = keys.map { EnginePeer.Id(ggKey: $0) }
            if ids.isEmpty {
                return .single([])
            }
            return context.engine.data.subscribe(EngineDataMap(ids.map(TelegramEngine.EngineData.Item.Peer.Peer.init(id:))))
            |> map { result -> [EnginePeer] in
                // The setting is a set: a stable order (by name) keeps rows from swapping places
                // whenever a chat is added or removed.
                return GGHiddenPreviewScreens.sorted(ids.compactMap { result[$0] ?? nil })
            }
        })
        let box = GGHiddenPreviewBox()
        let update = peers.get()
        |> deliverOnMainQueue
        |> map { value -> Void in
            box.peers = value
            return Void()
        }
        let actions = GGListActions(select: { id in
            if id == "add" {
                GGHiddenPreviewScreens.pickChat(context: context, from: controllerRef)
                return
            }
            guard let peer = box.peers.first(where: { "\($0.id.ggKey)" == id }) else {
                return
            }
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            ggPresentActionSheet(context: context, from: controllerRef, title: peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder), buttons: [(GGStrings.Interface.ChatList.showPreviewAgain, true, {
                var keys = InterfaceSettings.hidePreviewPeers.value(for: account)
                keys.remove(peer.id.ggKey)
                InterfaceSettings.hidePreviewPeers.set(keys, for: account)
                GGHiddenPreviewScreens.chatsDidChange()
            })])
        })
        let controller = ggMakeInterfaceList(context: context, title: { GGStrings.Interface.ChatList.hiddenPreviewChats }, update: update, sections: { presentationData in
            var rows: [GGListRow] = [.header(GGStrings.Interface.ChatList.hiddenPreviewHeader)]
            for peer in box.peers {
                rows.append(.peer(id: "\(peer.id.ggKey)", peer: peer, title: peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder), label: ""))
            }
            rows.append(.action(id: "add", title: GGStrings.Interface.ChatList.addChat, isDestructive: false))
            rows.append(.footer(GGStrings.Interface.ChatList.hiddenPreviewFooter))
            return [GGListSection(rows)]
        }, actions: actions)
        controllerRef = controller
        return controller
    }

    private static func pickChat(context: AccountContext, from controller: ViewController?) {
        let account = context.account.id.gg
        let picker = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(context: context, filter: [.excludeRecent, .doNotSearchMessages], hasContactSelector: false, title: GGStrings.Interface.ChatList.addChat))
        picker.peerSelected = { [weak picker] peer, _ in
            var keys = InterfaceSettings.hidePreviewPeers.value(for: account)
            keys.insert(peer.id.ggKey)
            InterfaceSettings.hidePreviewPeers.set(keys, for: account)
            GGHiddenPreviewScreens.chatsDidChange()
            picker?.dismiss()
        }
        (controller?.navigationController as? NavigationController)?.pushViewController(picker)
    }

    /// The rows of the chat list ask for the chosen chats only on layout: lay them out again now.
    private static func chatsDidChange() {
        if InterfaceSettings.hidePreview.value && InterfaceSettings.hidePreviewScope.value == "selected" {
            InterfaceTheme.invalidateRows()
        }
    }

    static func sorted(_ peers: [EnginePeer]) -> [EnginePeer] {
        return peers.sorted(by: { lhs, rhs in
            let order = lhs.compactDisplayTitle.localizedStandardCompare(rhs.compactDisplayTitle)
            if order != .orderedSame {
                return order == .orderedAscending
            }
            return lhs.id.toInt64() < rhs.id.toInt64()
        })
    }
}

private final class GGHiddenPreviewBox {
    var peers: [EnginePeer] = []
}
