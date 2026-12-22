import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramStringFormatting
import AccountContext
import TooltipUI
import GGCore
import GGHooks
import GGFeaturesShared

/// The «when?» badge after the username in the Settings header (OWN1108-B item 8): shown while ghost
/// mode and «Не показывать онлайн» are on. A tap tells when other people last saw the account online —
/// what they see while ghost mode hides it. The source is the server (the account's own `was_online`,
/// asked once per tap: the client keeps no presence of its own); if it does not answer, the moment
/// Princegram last stopped showing the account online in this launch.
enum GGGhostLastSeenBadge {
    private static var refreshDisposables: [GGAccountID: Disposable] = [:]

    static func register() {
        GGPeerInfoStatusBadgeHooks.action.register({ request in
            guard request.isSettings, request.peer.id == request.context.account.peerId else {
                return nil
            }
            let account = request.context.account.id.gg
            guard GGGhostLastSeenBadge.isShown(account: account) else {
                return nil
            }
            let context = request.context
            return { sourceView, controller in
                GGGhostLastSeenBadge.showTooltip(context: context, sourceView: sourceView, controller: controller)
            }
        })

        // The Settings tab is rebuilt (and its header asks again) when the badge appears or goes.
        GGLifecycleHooks.rootControllersDidLoad.register({ context, _ in
            let account = context.account.id.gg
            GGGhostLastSeenBadge.refreshDisposables[account]?.dispose()
            GGGhostLastSeenBadge.refreshDisposables[account] = (combineLatest(GGGhostSettings.isEnabled.signal(for: account), GGGhostSettings.hideOnline.signal(for: account))
            |> map { isEnabled, hideOnline -> Bool in
                return isEnabled && hideOnline
            }
            |> distinctUntilChanged
            |> deliverOnMainQueue).start(next: { _ in
                GGSettingsTabHooks.invalidate()
            })
        })
    }

    /// Snapshot reads only: asked on every layout of the header.
    static func isShown(account: GGAccountID) -> Bool {
        return GGGhostSettings.isEnabled.value(for: account) && GGGhostSettings.hideOnline.value(for: account)
    }

    private static func showTooltip(context: AccountContext, sourceView: UIView, controller: ViewController?) {
        guard let controller else {
            return
        }
        let account = context.account.id.gg
        let _ = (GGOwnPresenceRequest.lastSeen(account: context.account)
        |> timeout(4.0, queue: Queue.mainQueue(), alternate: .single(nil))
        |> take(1)
        |> deliverOnMainQueue).start(next: { [weak controller, weak sourceView] presence in
            guard let controller, let sourceView, sourceView.window != nil else {
                return
            }
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let text = GGGhostLastSeenBadge.text(presence: presence, account: account, presentationData: presentationData)
            let sourceFrame = sourceView.convert(sourceView.bounds, to: controller.view)
            controller.present(TooltipScreen(account: context.account, sharedContext: context.sharedContext, text: .plain(text: text), style: .default, icon: nil, location: .point(sourceFrame, .top), shouldDismissOnTouch: { _, _ in
                return .dismiss(consume: false)
            }), in: .current)
        })
    }

    private static func text(presence: EnginePeer.Presence?, account: GGAccountID, presentationData: PresentationData) -> String {
        let now = Int32(Date().timeIntervalSince1970)
        let strings = presentationData.strings
        let dateTimeFormat = presentationData.dateTimeFormat
        let status: String
        if let presence {
            status = GGStrings.GhostMode.LastSeen.server(status: stringAndActivityForUserPresence(strings: strings, dateTimeFormat: dateTimeFormat, presence: presence, relativeTo: now, expanded: true).0)
        } else if GGGhostPresence.shared.isShowingOnline(account: account) {
            status = GGStrings.GhostMode.LastSeen.onlineNow
        } else if let lastSent = GGGhostPresence.shared.lastOnlineSent(account: account) {
            let sentPresence = EnginePeer.Presence(status: .present(until: Int32(lastSent)), lastActivity: 0)
            status = GGStrings.GhostMode.LastSeen.fallback(status: stringAndActivityForUserPresence(strings: strings, dateTimeFormat: dateTimeFormat, presence: sentPresence, relativeTo: now, expanded: true).0)
        } else {
            status = GGStrings.GhostMode.LastSeen.unknown
        }
        return status + "\n" + GGStrings.GhostMode.LastSeen.privacyNote
    }
}
