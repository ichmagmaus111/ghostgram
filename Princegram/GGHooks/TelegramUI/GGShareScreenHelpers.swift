// Compiled into TelegramUI (filegroup //Princegram/GGHooks:TelegramUIHookSources). Call-site helpers of
// `SharedAccountContextImpl.makeShareScreen`: since Telegram 13.5 every share goes through `ShareScreen`
// (the old `ShareController` with its `immediateExternalShare` was removed), so the share features of
// «Ещё» are applied where that screen is made. No feature logic here: the decisions are GGExtrasPolicy's.

import Foundation
import UIKit
import AsyncDisplayKit
import Display
import TelegramCore
import AccountContext
import ShareController
import GGFeaturesShared

/// «Скрыть «В историю»»: the share screen shows the story button only for a non-nil `shareStory`.
func ggShareScreenShareStory(_ shareStory: (() -> Void)?) -> (() -> Void)? {
    if GGExtrasPolicy.hidesRepostToStory {
        return nil
    }
    return shareStory
}

/// «Системное меню «Поделиться»»: the system share sheet instead of Telegram's, only where sharing outside
/// the app is allowed and the share is not aimed at one chat (as the old `immediateExternalShare` was).
/// Returns the controller to hand to the caller instead of the share screen, or nil for Telegram's screen.
func ggImmediateExternalShareController(context: AccountContext, params: ShareControllerParams) -> ViewController? {
    guard params.immediatePeerId == nil, GGExtrasPolicy.opensSystemShareSheet(externalShare: params.externalShare) else {
        return nil
    }
    if case .fromExternal = params.subject {
        return nil
    }
    return GGImmediateExternalShareController(context: context, params: params)
}

/// An empty controller the caller presents as it would the share screen: once on screen it dismisses itself
/// and hands the subject to the system's share sheet (`presentExternalShare`, which presents globally and
/// fetches media that is not downloaded yet behind its own cancellable indicator).
private final class GGImmediateExternalShareController: ViewController {
    private let context: AccountContext
    private let params: ShareControllerParams
    private var didStart = false

    init(context: AccountContext, params: ShareControllerParams) {
        self.context = context
        self.params = params
        super.init(navigationBarPresentationData: nil)
        self.statusBar.statusBarStyle = .Ignore
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        self.displayNode.backgroundColor = .clear
        self.displayNode.isUserInteractionEnabled = false
        self.displayNodeDidLoad()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if self.didStart {
            return
        }
        self.didStart = true
        let context = self.context
        let params = self.params
        params.externalShareStarted?()
        self.dismiss(completion: {
            presentExternalShare(context: context, subject: params.subject, shareAsLink: params.shareAsLink, completion: { activityType, completed in
                params.dismissed?(completed && activityType != nil)
            })
        })
    }
}
