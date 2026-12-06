// The menu of a long press on a reaction under a message (who reacted, the emoji pack): features add
// their actions (OWN1108-B item 11: «Добавить в мой набор» of «Набор реакций»). One call site: the end of
// `ChatControllerImpl.openMessageReactionContextMenu` (ChatControllerOpenMessageReactionContextMenu.swift),
// through `ggAppendReactionMenuActions` (GGHooks/TelegramUI).

import Foundation
import TelegramCore
import AccountContext
import GGCore

public struct GGReactionMenuAction {
    public let title: String
    /// Bundle image of the icon ("Chat/Context Menu/…").
    public let iconName: String
    /// Runs after the menu is dismissed.
    public let perform: () -> Void

    public init(title: String, iconName: String, perform: @escaping () -> Void) {
        self.title = title
        self.iconName = iconName
        self.perform = perform
    }
}

public enum GGReactionMenuHooks {
    /// Providers (all, in order): actions for the long-pressed reaction of a message. Main thread.
    public static let actions = GGHookPoint<(AccountContext, MessageReaction.Reaction) -> [GGReactionMenuAction]>("reactionMenu.actions")

    public static func collect(context: AccountContext, reaction: MessageReaction.Reaction) -> [GGReactionMenuAction] {
        var result: [GGReactionMenuAction] = []
        for handler in GGReactionMenuHooks.actions.handlers {
            result.append(contentsOf: handler(context, reaction))
        }
        return result
    }
}
