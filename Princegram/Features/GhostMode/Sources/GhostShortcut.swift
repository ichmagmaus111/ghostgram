import Foundation
import SwiftSignalKit
import TelegramCore
import AccountContext
import GGCore
import GGHooks
import GGFeaturesShared

/// «Войти с призраком» on the app icon (OWN1108-B item 4): offered while ghost mode of the active
/// account is off, gone as soon as it is on. A tap turns ghost mode on exactly as the master switch of
/// the menu does (`GGGhostSettings.isEnabled`; everything that follows the setting follows it), and the
/// app opens as usual. On a cold launch the presence starts before the action reaches the account, so
/// "online" is held back from the tap until ghost mode is on.
enum GGGhostShortcut {
    static let enterType = "princegram.ghostMode.enter"

    static func register() {
        GGAppShortcutHooks.items.register({ context in
            let account = context.account.id.gg
            return combineLatest(GGGhostSettings.isEnabled.signal(for: account), GGLocalization.shared.languageCodeSignal)
            |> map { isEnabled, _ -> [GGAppShortcutItem] in
                if isEnabled {
                    return []
                }
                return [GGAppShortcutItem(type: GGGhostShortcut.enterType, title: GGStrings.GhostMode.Shortcut.enter, systemImageName: "eye.slash")]
            }
        })
        GGAppShortcutHooks.willPerform.register({ type in
            if type == GGGhostShortcut.enterType {
                GGGhostPresence.shared.holdForLaunchShortcut()
            }
        })
        GGAppShortcutHooks.perform.register({ type, context in
            if type != GGGhostShortcut.enterType {
                return false
            }
            let account = context.account.id.gg
            if !GGGhostSettings.isEnabled.value(for: account) {
                GGGhostSettings.isEnabled.set(true, for: account)
            }
            GGGhostPresence.shared.releaseLaunchShortcutHold()
            return true
        })
    }
}
