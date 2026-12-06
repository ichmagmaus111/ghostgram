import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import GGCore
import GGHooks
import GGSettingsUI
import GGExtrasHooks

enum GGTikTokSettings {
    /// «Скачивать видео из TikTok»: a TikTok link sent to a chat downloads the post without the
    /// watermark; a link in any message gets «Скачать без водяного знака» in its menu.
    static let isEnabled = GGSetting<Bool>("tikTok.isEnabled", default: false)
    /// A link sent from the composer is followed by the video itself, sent to the same chat as soon as it
    /// is downloaded (owner 2026-11-09: «скачивались сразу видео и отправлялись»).
    static let autoSend = GGSetting<Bool>("tikTok.autoSend", default: true)
    /// The downloaded post is also added to Photos (owner 2026-11-09: «и не отправлялись в фото»: off by
    /// default). «Скачать без водяного знака» from a link's menu always adds it: that is what it is for.
    static let saveToPhotos = GGSetting<Bool>("tikTok.saveToPhotos", default: false)

    static func declare() {
        let _ = GGTikTokSettings.isEnabled
        let _ = GGTikTokSettings.autoSend
        let _ = GGTikTokSettings.saveToPhotos
    }
}

/// Entry point of the GGTikTok feature module: downloading TikTok posts by link.
public enum GGTikTokModule {
    /// Declares settings, menu rows and hook handlers. Called once on the main thread from
    /// `GGFeatures.registerAll()`, before `GGHookRegistry.freeze()`.
    public static func register() {
        assert(Thread.isMainThread)
        GGTikTokSettings.declare()
        GGTikTokMenu.register()
        GGTikTokDownloads.shared.removeStaleFiles()

        // A link sent from the composer. With «Отправлять видео в чат» the send is taken over (owner
        // 2026-11-09: «ссылка должна перехватываться и сразу отправляться видео»): the composer is cleared and
        // the video goes in the message's place, with the rest of its text as the caption and its reply; if
        // the post cannot be downloaded, the message goes as written. Without it the link is sent as usual and
        // the post only downloads. Edits are never touched. Early, so a feature that rewrites the text first
        // (translation) does not hide the link.
        GGChatScreenHooks.willSendText.register({ request, _ in
            guard GGTikTokSettings.isEnabled.value, !request.isEditing else {
                return false
            }
            let text = request.state.inputText.string
            if text.range(of: "tiktok", options: .caseInsensitive) == nil {
                return false
            }
            let links = GGTikTokLinks.links(in: text)
            if links.isEmpty {
                return false
            }
            guard GGTikTokSettings.autoSend.value, let peerId = request.chatLocation.peerId else {
                GGTikTokDownloads.shared.start(text: text, context: request.context, peerId: request.chatLocation.peerId, threadId: request.chatLocation.threadId)
                return false
            }
            let caption = GGTikTokLinks.removingLinks(from: text)
            request.replace(ChatTextInputState())
            request.clearReply()
            GGTikTokDownloads.shared.startInPlaceOfMessage(links: links, text: text, caption: caption, context: request.context, peerId: peerId, threadId: request.chatLocation.threadId, replyToMessageId: request.replyToMessageId)
            return true
        }, order: -1000)

        // Any link's long-press menu.
        GGExtrasUIHooks.linkActions.register({ link in
            guard GGTikTokSettings.isEnabled.value, let tikTokLink = GGTikTokLinks.link(fromString: link.url) else {
                return []
            }
            let context = link.context
            return [
                GGExtrasLinkAction(title: GGStrings.TikTok.Link.download, iconName: "Chat/Context Menu/Download", action: {
                    let chat = ggTikTokTopChat(context: context)
                    GGTikTokDownloads.shared.start(link: tikTokLink, context: context, peerId: chat?.peerId, threadId: chat?.threadId)
                })
            ]
        })

        // The strip under the chat's pinned panel.
        GGChatScreenHooks.overlays.register({ screen in
            guard GGTikTokSettings.isEnabled.value, !screen.isPreview, screen.chatLocation.peerId != nil else {
                return []
            }
            return [GGTikTokStrip(screen: screen)]
        }, order: 600)
    }
}

/// The chat on top of the account's stack (a link menu does not say which chat it was opened in).
func ggTikTokTopChat(context: AccountContext) -> ChatLocation? {
    guard let navigationController = context.sharedContext.mainWindow?.viewController as? NavigationController else {
        return nil
    }
    for controller in navigationController.viewControllers.reversed() {
        if let chat = controller as? ChatController {
            return chat.chatLocation
        }
    }
    return nil
}

enum GGTikTokMenu {
    static let section = GGMenuSectionID("tikTok.main")

    static func register() {
        GGMenuRegistry.register(section: GGMenuSectionDescriptor(id: GGTikTokMenu.section, screen: .tab(.mediaDownloads), order: 350, header: { GGStrings.TikTok.Menu.header }, footer: { _ in GGStrings.TikTok.Menu.footer }))
        GGMenuRegistry.register(GGMenuRow(
            id: "tikTok.isEnabled",
            section: GGTikTokMenu.section,
            order: 100,
            title: { GGStrings.TikTok.Menu.enable },
            subtitle: { GGStrings.TikTok.Menu.enableInfo },
            kind: .toggle(.global(GGTikTokSettings.isEnabled)),
            searchKeywords: { [GGStrings.TikTok.Menu.keywords] }
        ))
        let isEnabled: (GGMenuContext) -> Bool = { _ in GGTikTokSettings.isEnabled.value }
        GGMenuRegistry.register(GGMenuRow(
            id: "tikTok.autoSend",
            section: GGTikTokMenu.section,
            order: 200,
            title: { GGStrings.TikTok.Menu.autoSend },
            subtitle: { GGStrings.TikTok.Menu.autoSendInfo },
            kind: .toggle(.global(GGTikTokSettings.autoSend)),
            isVisible: isEnabled
        ))
        GGMenuRegistry.register(GGMenuRow(
            id: "tikTok.saveToPhotos",
            section: GGTikTokMenu.section,
            order: 300,
            title: { GGStrings.TikTok.Menu.saveToPhotos },
            subtitle: { GGStrings.TikTok.Menu.saveToPhotosInfo },
            kind: .toggle(.global(GGTikTokSettings.saveToPhotos)),
            isVisible: isEnabled
        ))
    }
}
