// Compiled into TelegramUI (filegroup //Princegram/GGHooks:TelegramUIHookSources): call-site helpers
// of `GGAppShortcutHooks` (home-screen quick actions, OWN1108-B item 4) in AppDelegate.

import Foundation
import UIKit
import SwiftSignalKit
import AccountContext
import GGHooks

/// iOS shows at most four quick actions on the icon.
private let ggQuickActionLimit = 4

/// GHOST hook target: AppDelegate's quick actions — the features' items of the active account go first,
/// nearest to the icon; when the total passes four, Telegram's least needed ones make room: «App Icon»
/// (Princegram ships one icon), then «New Message». Re-emits whenever a feature's list changes. Without
/// providers: Telegram's items unchanged.
func ggApplicationShortcutItems(_ items: [ApplicationShortcutItem], context: AccountContext) -> Signal<[ApplicationShortcutItem], NoError> {
    if GGAppShortcutHooks.items.isEmpty {
        return .single(items)
    }
    return GGAppShortcutHooks.itemsSignal(context: context)
    |> map { features -> [ApplicationShortcutItem] in
        if features.isEmpty {
            return items
        }
        var result: [ApplicationShortcutItem] = features.map { feature in
            return ApplicationShortcutItem(type: .ggFeature, title: feature.title, subtitle: feature.subtitle, ggFeatureItem: feature)
        }
        var rest = items
        for dropped in [ApplicationShortcutItemType.appIcon, ApplicationShortcutItemType.compose] where result.count + rest.count > ggQuickActionLimit {
            rest.removeAll(where: { $0.type == dropped })
        }
        result.append(contentsOf: rest)
        return Array(result.prefix(ggQuickActionLimit))
    }
}

/// GHOST hook target: `AppDelegate.handleShortcutItem` — a feature's quick action. Announced at once (a
/// cold launch has no account yet), performed with the first authorized context and not held behind the
/// passcode lock: the actions only take away what the app reveals (ghost mode). False = Telegram's own.
func ggHandleFeatureShortcutItem(_ shortcutItem: UIApplicationShortcutItem, authorizedContext: Signal<AuthorizedApplicationContext?, NoError>, completionHandler: @escaping (Bool) -> Void) -> Bool {
    let type = shortcutItem.type
    if !GGAppShortcutHooks.isFeatureShortcut(type) {
        return false
    }
    GGAppShortcutHooks.notifyWillPerform(type)
    let _ = (authorizedContext
    |> filter { $0 != nil }
    |> take(1)
    |> deliverOnMainQueue).start(next: { authorized in
        guard let authorized else {
            completionHandler(false)
            return
        }
        completionHandler(GGAppShortcutHooks.performFeatureShortcut(type, context: authorized.context))
    })
    return true
}
