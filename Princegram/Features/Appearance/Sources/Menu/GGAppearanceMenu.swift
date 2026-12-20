import Foundation
import UIKit
import Display
import ItemListUI
import TelegramPresentationData
import GGCore
import GGSettingsUI
import GGAppearanceSettings

/// The appearance rows of the Princegram menu (PLAN §2.4): tabs «Сообщения», «Тема и фон» and the
/// «Профиль» part of «Профиль и Настройки». Every setting has exactly one row; titles are computed
/// at display time; sliders write once, on release (the preview follows the finger).
enum GGAppearanceMenu {
    // «Свои пузыри» (OWN1108: its own screen, after the owner's reference; was a section of «Сообщения»).
    static let bubblesTab = GGMenuTabID("appearance.bubbles")
    static let bubblesCard = GGMenuSectionID("appearance.bubbles.card")
    static let bubblesShape = GGMenuSectionID("appearance.bubbles.shape")
    static let bubblesPaint = GGMenuSectionID("appearance.bubbles.paint")
    static let bubblesReset = GGMenuSectionID("appearance.bubbles.resetSection")
    // «Жидкое стекло» (OWN1108).
    static let glassTab = GGMenuTabID("appearance.liquidGlass")
    static let glassCard = GGMenuSectionID("appearance.liquidGlass.card")
    static let glassTransparency = GGMenuSectionID("appearance.liquidGlass.transparencySection")
    static let glassLook = GGMenuSectionID("appearance.liquidGlass.lookSection")
    static let glassColor = GGMenuSectionID("appearance.liquidGlass.colorSection")
    static let glassShape = GGMenuSectionID("appearance.liquidGlass.shapeSection")
    static let glassBlur = GGMenuSectionID("appearance.liquidGlass.blurSection")
    static let glassReset = GGMenuSectionID("appearance.liquidGlass.resetSection")
    // Sections of «Сообщения».
    static let messagesChecks = GGMenuSectionID("appearance.messages.checkmarks")
    static let messagesStickers = GGMenuSectionID("appearance.messages.stickers")
    static let messagesInterface = GGMenuSectionID("appearance.messages.interface")
    static let messagesTopBar = GGMenuSectionID("appearance.messages.topBar")
    // Sections of «Тема и фон».
    static let themeEdges = GGMenuSectionID("appearance.themeBackground.edges")
    static let themeBackground = GGMenuSectionID("appearance.themeBackground.chatBackground")
    static let themeSnow = GGMenuSectionID("appearance.themeBackground.snow")
    // Sections of «Профиль и Настройки» (the «Настройки» part belongs to the interface feature).
    static let profileInfo = GGMenuSectionID("appearance.profileSettings.profile")
    static let profileBackground = GGMenuSectionID("appearance.profileSettings.profileBackground")
    // The font tab.
    static let fontTab = GGMenuTabID("appearance.font")
    static let fontSystem = GGMenuSectionID("appearance.font.systemDesigns")
    static let fontFamilies = GGMenuSectionID("appearance.font.families")
    static let fontCustom = GGMenuSectionID("appearance.font.custom")

    static func register() {
        GGAppearanceMenu.registerMessages()
        GGAppearanceMenu.registerBubbles()
        GGAppearanceMenu.registerGlass()
        GGAppearanceMenu.registerFont()
        GGAppearanceMenu.registerTheme()
        GGAppearanceMenu.registerProfile()
    }

    // MARK: Formats

    static func percent(_ value: Double) -> String {
        return GGStrings.Appearance.Common.percent(value: "\(Int(value.rounded()))")
    }

    static func points(_ value: Double) -> String {
        return GGStrings.Appearance.Common.points(value: "\(Int(value.rounded()))")
    }

    static func colorLabel(_ setting: GGSetting<String>) -> String {
        if let rgb = ggAppearanceParseColor(setting.value) {
            return "#" + ggAppearanceColorString(rgb)
        }
        return GGStrings.Appearance.Common.automatic
    }

    // MARK: «Сообщения»

    private static func registerMessages() {
        let tab = GGMenuTabID.appearanceMessages

        GGMenuRegistry.register(GGMenuRow(
            id: "appearance.messages.preview",
            section: .preview(of: tab),
            order: 100,
            title: { "" },
            // Live: bubbles follow the sliders of the bubble editor while dragged (U6); the top bar
            // follows «Скрыть в шапке чата» (U7).
            kind: .preview(.miniChat(GGAppearancePreview.configuration(scope: "appearance.messages", overlays: false, content: { _ in
                var content = GGAppearancePreview.sampleContent()
                if content.messages.count > 1 {
                    // Shows the «edited» label, the time and the checkmarks the options change.
                    content.messages[1].isEdited = true
                }
                return content
            })))
        ))

        // Font: its own tab with samples.
        GGMenuRegistry.register(tab: GGMenuTabDescriptor(
            id: GGAppearanceMenu.fontTab,
            parent: .tab(tab),
            title: { GGStrings.Appearance.Font.title },
            topView: GGMenuTopView(content: .emoji("🔤"), text: { GGStrings.Appearance.Font.info }),
            searchKeywords: { [GGStrings.Appearance.Font.keywords] }
        ), linkIn: .main(of: tab), order: 100, subtitle: { GGStrings.Appearance.Font.subtitle }, icon: .bundle("Chat/Context Menu/FormatText"), label: { _ in
            return GGFonts.selectedDisplayName
        })

        // Bubbles: their own screen «Свои пузыри» (`registerBubbles`, OWN1108), linked from this tab.

        // Checkmarks.
        GGMenuRegistry.register(section: GGMenuSectionDescriptor(id: GGAppearanceMenu.messagesChecks, screen: .tab(tab), order: 400, header: { GGStrings.Appearance.Checkmarks.header }))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.checkmarks.readColor", section: GGAppearanceMenu.messagesChecks, order: 100, title: { GGStrings.Appearance.Checkmarks.readColor }, kind: .action({ context in
            GGColorPicker.present(context: context, setting: GGAppearanceSettings.readCheckColor, fallback: UIColor(rgb: 0x19c700))
        }), searchKeywords: { [GGStrings.Appearance.Checkmarks.keywords] }, label: { _ in GGAppearanceMenu.colorLabel(GGAppearanceSettings.readCheckColor) }))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.checkmarks.unreadSameAsRead", section: GGAppearanceMenu.messagesChecks, order: 200, title: { GGStrings.Appearance.Checkmarks.unreadSameAsRead }, kind: .toggle(.global(GGAppearanceSettings.unreadCheckSameAsRead)), isVisible: { _ in !GGAppearanceSettings.readCheckColor.value.isEmpty }))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.checkmarks.unreadColor", section: GGAppearanceMenu.messagesChecks, order: 300, title: { GGStrings.Appearance.Checkmarks.unreadColor }, kind: .action({ context in
            GGColorPicker.present(context: context, setting: GGAppearanceSettings.unreadCheckColor, fallback: UIColor(rgb: 0xa3a3a3))
        }), isVisible: { _ in !GGAppearanceSettings.unreadCheckSameAsRead.value || GGAppearanceSettings.readCheckColor.value.isEmpty }, label: { _ in GGAppearanceMenu.colorLabel(GGAppearanceSettings.unreadCheckColor) }))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.checkmarks.inChatList", section: GGAppearanceMenu.messagesChecks, order: 400, title: { GGStrings.Appearance.Checkmarks.inChatList }, kind: .toggle(.global(GGAppearanceSettings.checkColorsInChatList)), isVisible: { _ in !GGAppearanceSettings.readCheckColor.value.isEmpty }))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.checkmarks.reset", section: GGAppearanceMenu.messagesChecks, order: 500, title: { GGStrings.Appearance.Checkmarks.reset }, kind: .action({ _ in
            GGAppearanceSettings.readCheckColor.reset()
            GGAppearanceSettings.unreadCheckColor.reset()
        }), isVisible: { _ in !GGAppearanceSettings.readCheckColor.value.isEmpty || !GGAppearanceSettings.unreadCheckColor.value.isEmpty }, isDestructive: true))

        // Stickers.
        GGMenuRegistry.register(section: GGMenuSectionDescriptor(id: GGAppearanceMenu.messagesStickers, screen: .tab(tab), order: 500, header: { GGStrings.Appearance.Stickers.header }))
        // Live: the emoji and the sticker follow the size slider while it is dragged (2026-11-02).
        GGMenuRegistry.register(GGMenuRow(id: "appearance.stickers.preview", section: GGAppearanceMenu.messagesStickers, order: 50, title: { "" }, kind: .preview(.custom(height: GGStickerSizePreviewView.height, make: { _ in
            return GGStickerSizePreviewView(frame: .zero)
        }))))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.stickers.size", section: GGAppearanceMenu.messagesStickers, order: 100, title: { GGStrings.Appearance.Stickers.size }, kind: .slider(.global(GGAppearanceSettings.stickerSize), range: 50.0 ... 200.0, step: 5.0, format: GGAppearanceMenu.percent)))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.stickers.hideTime", section: GGAppearanceMenu.messagesStickers, order: 200, title: { GGStrings.Appearance.Stickers.hideTime }, kind: .toggle(.global(GGAppearanceSettings.stickerHideTime))))

        // Message interface.
        GGMenuRegistry.register(section: GGMenuSectionDescriptor(id: GGAppearanceMenu.messagesInterface, screen: .tab(tab), order: 600, header: { GGStrings.Appearance.Messages.header }))
        // «Скрыть в сообщениях» (2026-10-27): four switches in one row that opens in place.
        let hiddenInMessages: [(String, () -> String, GGSetting<Bool>)] = [
            ("appearance.messages.hideEdited", { GGStrings.Appearance.Messages.hiddenEdited }, GGAppearanceSettings.hideEdited),
            ("appearance.messages.hideTime", { GGStrings.Appearance.Messages.hiddenTime }, GGAppearanceSettings.hideTime),
            ("appearance.messages.hideViewCounts", { GGStrings.Appearance.Messages.hiddenViewCounts }, GGAppearanceSettings.hideViewCounts),
            ("appearance.messages.hideChannelComments", { GGStrings.Appearance.Messages.hiddenChannelComments }, GGAppearanceSettings.hideChannelComments)
        ]
        GGMenuRegistry.register(GGMenuRow(id: "appearance.messages.hidden", section: GGAppearanceMenu.messagesInterface, order: 100, title: { GGStrings.Appearance.Messages.hidden }, kind: .expandableList(children: GGAppearanceMenu.hiddenChildren(hiddenInMessages, section: GGAppearanceMenu.messagesInterface), summary: GGAppearanceMenu.hiddenSummary)))
        let toggles: [(String, Int, () -> String, (() -> String)?, GGSetting<Bool>)] = [
            ("appearance.messages.secondsInTime", 300, { GGStrings.Appearance.Messages.secondsInTime }, { GGStrings.Appearance.Messages.secondsInTimeInfo }, GGAppearanceSettings.secondsInTime),
            ("appearance.messages.exactLastSeen", 400, { GGStrings.Appearance.Messages.exactLastSeen }, { GGStrings.Appearance.Messages.exactLastSeenInfo }, GGAppearanceSettings.exactLastSeen),
            ("appearance.messages.wideChannelPosts", 900, { GGStrings.Appearance.Messages.wideChannelPosts }, nil, GGAppearanceSettings.wideChannelPosts),
            ("appearance.messages.authorOnline", 1000, { GGStrings.Appearance.Messages.authorOnline }, { GGStrings.Appearance.Messages.authorOnlineInfo }, GGAppearanceSettings.authorOnlineIndicator),
            ("appearance.messages.colorSwatches", 1100, { GGStrings.Appearance.Messages.colorSwatches }, { GGStrings.Appearance.Messages.colorSwatchesInfo }, GGAppearanceSettings.colorSwatches),
            ("appearance.messages.noSelectionBlur", 1200, { GGStrings.Appearance.Messages.noSelectionBlur }, nil, GGAppearanceSettings.noSelectionBlur)
        ]
        for (id, order, title, subtitle, setting) in toggles {
            GGMenuRegistry.register(GGMenuRow(id: id, section: GGAppearanceMenu.messagesInterface, order: order, title: title, subtitle: subtitle, kind: .toggle(.global(setting))))
        }
        // Two choices instead of four switches (2026-10-27): where reactions and formatting are hidden.
        GGMenuRegistry.register(GGMenuRow(id: "appearance.messages.hideReactions", section: GGAppearanceMenu.messagesInterface, order: 500, title: { GGStrings.Appearance.Messages.hideReactions }, kind: .choice(.global(GGAppearanceSettings.hideReactions), options: [
            GGMenuChoiceOption(value: GGHiddenReactions.off.rawValue, title: { GGStrings.Appearance.Messages.hiddenNowhere }),
            GGMenuChoiceOption(value: GGHiddenReactions.chats.rawValue, title: { GGStrings.Appearance.Messages.hideReactionsChats }),
            GGMenuChoiceOption(value: GGHiddenReactions.channels.rawValue, title: { GGStrings.Appearance.Messages.hideReactionsChannels }),
            GGMenuChoiceOption(value: GGHiddenReactions.all.rawValue, title: { GGStrings.Appearance.Messages.hiddenEverywhere })
        ])))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.messages.hideFormatting", section: GGAppearanceMenu.messagesInterface, order: 800, title: { GGStrings.Appearance.Messages.hideFormatting }, subtitle: { GGStrings.Appearance.Messages.hideFormattingInfo }, kind: .choice(.global(GGAppearanceSettings.hideFormatting), options: [
            GGMenuChoiceOption(value: GGHiddenFormatting.off.rawValue, title: { GGStrings.Appearance.Messages.hiddenNowhere }),
            GGMenuChoiceOption(value: GGHiddenFormatting.incoming.rawValue, title: { GGStrings.Appearance.Messages.hideFormattingIncoming }),
            GGMenuChoiceOption(value: GGHiddenFormatting.outgoing.rawValue, title: { GGStrings.Appearance.Messages.hideFormattingOutgoing }),
            GGMenuChoiceOption(value: GGHiddenFormatting.all.rawValue, title: { GGStrings.Appearance.Messages.hiddenEverywhere })
        ])))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.messages.tripleTapDelete", section: GGAppearanceMenu.messagesInterface, order: 1300, title: { GGStrings.Appearance.Messages.tripleTapDelete }, kind: .choice(.global(GGAppearanceSettings.tripleTapDelete), options: [
            GGMenuChoiceOption(value: GGTripleTapDelete.off.rawValue, title: { GGStrings.Appearance.Messages.tripleTapOff }),
            GGMenuChoiceOption(value: GGTripleTapDelete.local.rawValue, title: { GGStrings.Appearance.Messages.tripleTapLocal }),
            GGMenuChoiceOption(value: GGTripleTapDelete.everyone.rawValue, title: { GGStrings.Appearance.Messages.tripleTapEveryone })
        ])))

        // «Скрыть в шапке чата» (2026-10-27): the chat's top bar, four switches in one row. The
        // section keeps only its footer: the row's title says what it is.
        GGMenuRegistry.register(section: GGMenuSectionDescriptor(id: GGAppearanceMenu.messagesTopBar, screen: .tab(tab), order: 700, footer: { _ in GGStrings.Appearance.TopBar.footer }))
        let hiddenInTopBar: [(String, () -> String, GGSetting<Bool>)] = [
            ("appearance.chatTopBar.hideBackButton", { GGStrings.Appearance.TopBar.backButton }, GGAppearanceSettings.hideBackButton),
            ("appearance.chatTopBar.hideTitle", { GGStrings.Appearance.TopBar.title }, GGAppearanceSettings.hideTitlePanel),
            ("appearance.chatTopBar.hideAvatar", { GGStrings.Appearance.TopBar.avatar }, GGAppearanceSettings.hideAvatar),
            ("appearance.chatTopBar.hidePinned", { GGStrings.Appearance.TopBar.pinned }, GGAppearanceSettings.hidePinnedMessages)
        ]
        GGMenuRegistry.register(GGMenuRow(id: "appearance.chatTopBar.hidden", section: GGAppearanceMenu.messagesTopBar, order: 100, title: { GGStrings.Appearance.TopBar.hidden }, kind: .expandableList(children: GGAppearanceMenu.hiddenChildren(hiddenInTopBar, section: GGAppearanceMenu.messagesTopBar), summary: GGAppearanceMenu.hiddenSummary), searchKeywords: { [GGStrings.Appearance.TopBar.keywords] }))
    }

    /// The switches of a «Скрыть в …» row, in the given order.
    private static func hiddenChildren(_ items: [(String, () -> String, GGSetting<Bool>)], section: GGMenuSectionID) -> [GGMenuRow] {
        var result: [GGMenuRow] = []
        var order = 100
        for (id, title, setting) in items {
            result.append(GGMenuRow(id: id, section: section, order: order, title: title, kind: .toggle(.global(setting))))
            order += 100
        }
        return result
    }

    /// «скрыто: 2 из 4» on the right of a «Скрыть в …» row (nothing while none is hidden).
    static func hiddenSummary(_ count: GGMenuGroupCount) -> String {
        return GGStrings.Appearance.Messages.hiddenCount(selected: "\(count.selected)", total: "\(count.total)")
    }

    // MARK: «Свои пузыри» (OWN1108)

    /// «0,5 pt», «1 pt»: the outline's width moves in halves.
    static func halfPoints(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 1
        let rounded = (value * 2.0).rounded() / 2.0
        let text = formatter.string(from: NSNumber(value: rounded)) ?? "\(rounded)"
        return GGStrings.Appearance.Common.points(value: text)
    }

    private static func bubbleStyleTitle() -> String {
        switch GGBubbleStyle(rawValue: GGAppearanceSettings.bubbleStyle.value) ?? .solid {
        case .solid:
            return GGStrings.Appearance.Bubbles.styleSolid
        case .glass:
            return GGStrings.Appearance.Bubbles.styleGlass
        }
    }

    /// A slider drawn in its own capsule with an icon at each end (the owner's reference, OWN1108).
    private static func registerCapsuleSlider(id: String, section: GGMenuSectionID, order: Int, title: @escaping () -> String, setting: GGSetting<Double>, range: ClosedRange<Double>, step: Double, format: @escaping (Double) -> String, icons: (left: GGMenuIcon, right: GGMenuIcon), hidesTitle: Bool = false, isVisible: ((GGMenuContext) -> Bool)? = nil) {
        GGMenuRegistry.register(GGMenuRow(id: id, section: section, order: order, title: title, kind: .slider(.global(setting), range: range, step: step, format: format), isVisible: isVisible))
        GGMenuRowStyle.register(capsuleSlider: GGMenuRowStyle.CapsuleSlider(leftIcon: icons.left, rightIcon: icons.right, hidesTitle: hidesTitle), forRow: id)
    }

    /// One screen for the bubbles, after the owner's reference: a card with the switch, the kind of
    /// bubble and the bubbles themselves on the wallpaper between the rows; below it the sliders, each
    /// in its capsule. The bubbles follow every slider while it is dragged; a slider writes on release.
    private static func registerBubbles() {
        let tab = GGAppearanceMenu.bubblesTab
        let editorOn: (GGMenuContext) -> Bool = { _ in GGAppearanceSettings.bubbleEditor.value }

        GGMenuRegistry.register(tab: GGMenuTabDescriptor(
            id: tab,
            parent: .tab(.appearanceMessages),
            title: { GGStrings.Appearance.Bubbles.title },
            searchKeywords: { [GGStrings.Appearance.Bubbles.keywords] }
        ), linkIn: .main(of: .appearanceMessages), order: 200, subtitle: { GGStrings.Appearance.Bubbles.subtitle }, icon: .bundle("Chat/Context Menu/MessageBubble"), label: { _ in
            return GGAppearanceSettings.bubbleEditor.value ? GGAppearanceMenu.bubbleStyleTitle() : nil
        })

        // The card: the switch, the kind of bubble, the bubbles themselves, the tails.
        GGMenuRegistry.register(section: GGMenuSectionDescriptor(id: GGAppearanceMenu.bubblesCard, screen: .tab(tab), order: 100, header: { GGStrings.Appearance.Bubbles.header }, footer: { _ in GGStrings.Appearance.Bubbles.footer }))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.bubbles.editor", section: GGAppearanceMenu.bubblesCard, order: 100, title: { GGStrings.Appearance.Bubbles.editor }, subtitle: { GGStrings.Appearance.Bubbles.editorInfo }, kind: .toggle(.global(GGAppearanceSettings.bubbleEditor)), searchKeywords: { [GGStrings.Appearance.Bubbles.keywords] }))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.bubbles.style", section: GGAppearanceMenu.bubblesCard, order: 200, title: { GGStrings.Appearance.Bubbles.style }, kind: .choice(.global(GGAppearanceSettings.bubbleStyle), options: [
            GGMenuChoiceOption(value: GGBubbleStyle.solid.rawValue, title: { GGStrings.Appearance.Bubbles.styleSolid }),
            GGMenuChoiceOption(value: GGBubbleStyle.glass.rawValue, title: { GGStrings.Appearance.Bubbles.styleGlass })
        ]), isVisible: editorOn, searchKeywords: { [GGStrings.Appearance.Bubbles.styleKeywords] }))
        GGMenuRowStyle.registerOptionArrows(forRow: "appearance.bubbles.style")
        // Live: the bubbles follow every slider of this screen while it is dragged (drafts → snapshot).
        GGMenuRegistry.register(GGMenuRow(id: "appearance.bubbles.preview", section: GGAppearanceMenu.bubblesCard, order: 300, title: { "" }, kind: .preview(.miniChat(GGAppearancePreview.configuration(scope: "appearance.bubbles", overlays: false, height: 132.0, content: { _ in
            return GGAppearancePreview.bubblesContent()
        })))))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.bubbles.hideTails", section: GGAppearanceMenu.bubblesCard, order: 400, title: { GGStrings.Appearance.Bubbles.hideTails }, subtitle: { GGStrings.Appearance.Bubbles.hideTailsInfo }, kind: .toggle(.global(GGAppearanceSettings.bubbleHideTails))))

        // Shape.
        GGMenuRegistry.register(section: GGMenuSectionDescriptor(id: GGAppearanceMenu.bubblesShape, screen: .tab(tab), order: 200, header: { GGStrings.Appearance.Bubbles.shapeHeader }, isVisible: editorOn))
        GGAppearanceMenu.registerCapsuleSlider(id: "appearance.bubbles.incomingRadius", section: GGAppearanceMenu.bubblesShape, order: 100, title: { GGStrings.Appearance.Bubbles.incomingRadius }, setting: GGAppearanceSettings.bubbleIncomingRadius, range: 0.0 ... 16.0, step: 1.0, format: GGAppearanceMenu.points, icons: (left: .system("square"), right: .system("circle")))
        GGAppearanceMenu.registerCapsuleSlider(id: "appearance.bubbles.outgoingRadius", section: GGAppearanceMenu.bubblesShape, order: 200, title: { GGStrings.Appearance.Bubbles.outgoingRadius }, setting: GGAppearanceSettings.bubbleOutgoingRadius, range: 0.0 ... 16.0, step: 1.0, format: GGAppearanceMenu.points, icons: (left: .system("square"), right: .system("circle")))
        GGAppearanceMenu.registerCapsuleSlider(id: "appearance.bubbles.padding", section: GGAppearanceMenu.bubblesShape, order: 300, title: { GGStrings.Appearance.Bubbles.padding }, setting: GGAppearanceSettings.bubblePadding, range: 0.0 ... 24.0, step: 1.0, format: GGAppearanceMenu.points, icons: (left: .system("arrow.down.right.and.arrow.up.left"), right: .system("arrow.up.left.and.arrow.down.right")))
        GGAppearanceMenu.registerCapsuleSlider(id: "appearance.bubbles.width", section: GGAppearanceMenu.bubblesShape, order: 400, title: { GGStrings.Appearance.Bubbles.width }, setting: GGAppearanceSettings.bubbleWidth, range: 40.0 ... 100.0, step: 5.0, format: GGAppearanceMenu.percent, icons: (left: .system("square"), right: .system("rectangle")))

        // Fill and outline.
        GGMenuRegistry.register(section: GGMenuSectionDescriptor(id: GGAppearanceMenu.bubblesPaint, screen: .tab(tab), order: 300, header: { GGStrings.Appearance.Bubbles.paintHeader }, footer: { _ in GGStrings.Appearance.Bubbles.paintFooter }, isVisible: editorOn))
        let isGlass: (GGMenuContext) -> Bool = { _ in GGBubbleStyle(rawValue: GGAppearanceSettings.bubbleStyle.value) == .glass }
        GGAppearanceMenu.registerCapsuleSlider(id: "appearance.bubbles.backgroundOpacity", section: GGAppearanceMenu.bubblesPaint, order: 100, title: { GGStrings.Appearance.Bubbles.backgroundOpacity }, setting: GGAppearanceSettings.bubbleBackgroundOpacity, range: 0.0 ... 100.0, step: 5.0, format: GGAppearanceMenu.percent, icons: (left: .system("circle"), right: .system("circle.fill")), isVisible: { context in !isGlass(context) })
        // Glass bubbles: their own transparency instead of the fill's opacity (2026-11-09).
        GGAppearanceMenu.registerCapsuleSlider(id: "appearance.bubbles.glassTransparency", section: GGAppearanceMenu.bubblesPaint, order: 150, title: { GGStrings.Appearance.Bubbles.glassTransparency }, setting: GGAppearanceSettings.bubbleGlassTransparency, range: 0.0 ... 100.0, step: 5.0, format: GGAppearanceMenu.percent, icons: (left: .system("square.fill.on.square.fill"), right: .system("square.on.square")), isVisible: isGlass)
        GGAppearanceMenu.registerCapsuleSlider(id: "appearance.bubbles.outlineOpacity", section: GGAppearanceMenu.bubblesPaint, order: 200, title: { GGStrings.Appearance.Bubbles.outlineOpacity }, setting: GGAppearanceSettings.bubbleOutlineOpacity, range: 0.0 ... 100.0, step: 5.0, format: GGAppearanceMenu.percent, icons: (left: .system("eye.slash"), right: .system("eye")))
        GGAppearanceMenu.registerCapsuleSlider(id: "appearance.bubbles.outlineWidth", section: GGAppearanceMenu.bubblesPaint, order: 300, title: { GGStrings.Appearance.Bubbles.outlineWidth }, setting: GGAppearanceSettings.bubbleOutlineWidth, range: 0.5 ... 3.0, step: 0.5, format: GGAppearanceMenu.halfPoints, icons: (left: .system("minus"), right: .system("plus")))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.bubbles.outlineColor", section: GGAppearanceMenu.bubblesPaint, order: 400, title: { GGStrings.Appearance.Bubbles.outlineColor }, kind: .action({ context in
            GGColorPicker.present(context: context, setting: GGAppearanceSettings.bubbleOutlineColor, fallback: context.presentationData.theme.chat.message.outgoing.primaryTextColor)
        }), label: { _ in
            if let rgb = ggAppearanceParseColor(GGAppearanceSettings.bubbleOutlineColor.value) {
                return "#" + ggAppearanceColorString(rgb)
            }
            return GGStrings.Appearance.Bubbles.outlineColorText
        }))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.bubbles.resetOutlineColor", section: GGAppearanceMenu.bubblesPaint, order: 450, title: { GGStrings.Appearance.Bubbles.resetOutlineColor }, kind: .action({ _ in
            GGAppearanceSettings.bubbleOutlineColor.reset()
        }), isVisible: { _ in !GGAppearanceSettings.bubbleOutlineColor.value.isEmpty }, isDestructive: true))

        // Reset (the switch stays as it is).
        GGMenuRegistry.register(section: GGMenuSectionDescriptor(id: GGAppearanceMenu.bubblesReset, screen: .tab(tab), order: 400, isVisible: editorOn))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.bubbles.reset", section: GGAppearanceMenu.bubblesReset, order: 100, title: { GGStrings.Appearance.Bubbles.reset }, kind: .action({ _ in
            GGAppearanceSettings.bubbleStyle.reset()
            GGAppearanceSettings.bubbleIncomingRadius.reset()
            GGAppearanceSettings.bubbleOutgoingRadius.reset()
            GGAppearanceSettings.bubblePadding.reset()
            GGAppearanceSettings.bubbleWidth.reset()
            GGAppearanceSettings.bubbleBackgroundOpacity.reset()
            GGAppearanceSettings.bubbleGlassTransparency.reset()
            GGAppearanceSettings.bubbleOutlineOpacity.reset()
            GGAppearanceSettings.bubbleOutlineWidth.reset()
            GGAppearanceSettings.bubbleOutlineColor.reset()
        }), isDestructive: true))
    }

    // MARK: «Жидкое стекло» (OWN1108)

    /// The glass of Telegram's bars, buttons, tab bar and message field: Telegram's or the system's
    /// (iOS 26+), as the system shows it or at a transparency of one's own; a preview in the card.
    private static func registerGlass() {
        let tab = GGAppearanceMenu.glassTab
        let followsSystem: (GGMenuContext) -> Bool = { _ in GGAppearanceSettings.glassFollowSystem.value }

        GGMenuRegistry.register(tab: GGMenuTabDescriptor(
            id: tab,
            parent: .category(.appearance),
            title: { GGStrings.Appearance.LiquidGlass.title },
            searchKeywords: { [GGStrings.Appearance.LiquidGlass.keywords] }
        ), linkIn: .appearanceTabs, order: 450, subtitle: { GGStrings.Appearance.LiquidGlass.subtitle }, icon: .system("drop"))

        GGMenuRegistry.register(section: GGMenuSectionDescriptor(id: GGAppearanceMenu.glassCard, screen: .tab(tab), order: 100, header: { GGStrings.Appearance.LiquidGlass.title }, footer: { context in
            var parts: [String] = []
            if GGGlassRuntime.systemGlassIsAvailable {
                parts.append(GGStrings.Appearance.LiquidGlass.kindInfo)
            }
            if followsSystem(context) {
                // With the slider shown, this text goes under it (as on the reference).
                parts.append(GGStrings.Appearance.LiquidGlass.footer)
            }
            return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
        }))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.liquidGlass.kind", section: GGAppearanceMenu.glassCard, order: 100, title: { GGStrings.Appearance.LiquidGlass.kind }, icon: .system("drop"), kind: .choice(.global(GGAppearanceSettings.glassKind), options: [
            GGMenuChoiceOption(value: GGGlassKind.system.rawValue, title: { GGStrings.Appearance.LiquidGlass.kindSystem }),
            GGMenuChoiceOption(value: GGGlassKind.telegram.rawValue, title: { GGStrings.Appearance.LiquidGlass.kindTelegram })
        ]), isVisible: { _ in GGGlassRuntime.systemGlassIsAvailable }, searchKeywords: { [GGStrings.Appearance.LiquidGlass.keywords] }))
        GGMenuRowStyle.registerOptionArrows(forRow: "appearance.liquidGlass.kind")
        // Live: real glass views over the wallpaper; the transparency follows the slider while dragged.
        GGMenuRegistry.register(GGMenuRow(id: "appearance.liquidGlass.preview", section: GGAppearanceMenu.glassCard, order: 200, title: { "" }, kind: .preview(.custom(height: GGGlassPreviewView.height, make: { _ in
            return GGGlassPreviewView(frame: .zero)
        }))))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.liquidGlass.followSystem", section: GGAppearanceMenu.glassCard, order: 300, title: { GGStrings.Appearance.LiquidGlass.followSystem }, kind: .toggle(.global(GGAppearanceSettings.glassFollowSystem))))

        let customizes: (GGMenuContext) -> Bool = { context in
            return !followsSystem(context)
        }

        // «Вид»: the material and the press (2026-11-09).
        GGMenuRegistry.register(section: GGMenuSectionDescriptor(id: GGAppearanceMenu.glassLook, screen: .tab(tab), order: 150, header: { GGStrings.Appearance.LiquidGlass.lookHeader }, footer: { _ in GGStrings.Appearance.LiquidGlass.lookFooter }, isVisible: customizes))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.liquidGlass.style", section: GGAppearanceMenu.glassLook, order: 100, title: { GGStrings.Appearance.LiquidGlass.style }, kind: .choice(.global(GGAppearanceSettings.glassStyle), options: [
            GGMenuChoiceOption(value: GGGlassStyle.regular.rawValue, title: { GGStrings.Appearance.LiquidGlass.styleRegular }),
            GGMenuChoiceOption(value: GGGlassStyle.clear.rawValue, title: { GGStrings.Appearance.LiquidGlass.styleClear })
        ]), searchKeywords: { [GGStrings.Appearance.LiquidGlass.keywords] }))
        GGMenuRowStyle.registerOptionArrows(forRow: "appearance.liquidGlass.style")
        GGMenuRegistry.register(GGMenuRow(id: "appearance.liquidGlass.interactive", section: GGAppearanceMenu.glassLook, order: 200, title: { GGStrings.Appearance.LiquidGlass.interactive }, subtitle: { GGStrings.Appearance.LiquidGlass.interactiveInfo }, kind: .toggle(.global(GGAppearanceSettings.glassInteractive))))

        // The transparency: a capsule of its own, as on the reference.
        GGMenuRegistry.register(section: GGMenuSectionDescriptor(id: GGAppearanceMenu.glassTransparency, screen: .tab(tab), order: 200, header: { GGStrings.Appearance.LiquidGlass.transparency }, footer: { _ in GGStrings.Appearance.LiquidGlass.transparencyFooter }, isVisible: customizes))
        GGAppearanceMenu.registerCapsuleSlider(id: "appearance.liquidGlass.transparency", section: GGAppearanceMenu.glassTransparency, order: 100, title: { GGStrings.Appearance.LiquidGlass.transparency }, setting: GGAppearanceSettings.glassTransparency, range: 0.0 ... 100.0, step: 5.0, format: GGAppearanceMenu.percent, icons: (left: .system("square.fill.on.square.fill"), right: .system("square.on.square")), hidesTitle: true)

        // «Цвет»: a colour of one's own and how strongly it tints.
        let hasColor: (GGMenuContext) -> Bool = { _ in ggAppearanceParseColor(GGAppearanceSettings.glassTintColor.value) != nil }
        GGMenuRegistry.register(section: GGMenuSectionDescriptor(id: GGAppearanceMenu.glassColor, screen: .tab(tab), order: 300, header: { GGStrings.Appearance.LiquidGlass.colorHeader }, footer: { _ in GGStrings.Appearance.LiquidGlass.colorFooter }, isVisible: customizes))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.liquidGlass.tintColor", section: GGAppearanceMenu.glassColor, order: 100, title: { GGStrings.Appearance.LiquidGlass.color }, kind: .action({ context in
            GGColorPicker.present(context: context, setting: GGAppearanceSettings.glassTintColor, fallback: context.presentationData.theme.list.itemAccentColor)
        }), searchKeywords: { [GGStrings.Appearance.LiquidGlass.keywords] }, label: { _ in
            if let rgb = ggAppearanceParseColor(GGAppearanceSettings.glassTintColor.value) {
                return "#" + ggAppearanceColorString(rgb)
            }
            return GGStrings.Appearance.LiquidGlass.colorNone
        }))
        GGAppearanceMenu.registerCapsuleSlider(id: "appearance.liquidGlass.tintIntensity", section: GGAppearanceMenu.glassColor, order: 200, title: { GGStrings.Appearance.LiquidGlass.colorIntensity }, setting: GGAppearanceSettings.glassTintIntensity, range: 0.0 ... 100.0, step: 5.0, format: GGAppearanceMenu.percent, icons: (left: .system("drop"), right: .system("drop.fill")), isVisible: hasColor)
        GGMenuRegistry.register(GGMenuRow(id: "appearance.liquidGlass.resetColor", section: GGAppearanceMenu.glassColor, order: 300, title: { GGStrings.Appearance.LiquidGlass.colorReset }, kind: .action({ _ in
            GGAppearanceSettings.glassTintColor.reset()
        }), isVisible: hasColor, isDestructive: true))

        // «Форма»: the rounding of every glass view.
        GGMenuRegistry.register(section: GGMenuSectionDescriptor(id: GGAppearanceMenu.glassShape, screen: .tab(tab), order: 400, header: { GGStrings.Appearance.LiquidGlass.cornerRadius }, footer: { _ in GGStrings.Appearance.LiquidGlass.cornerRadiusFooter }, isVisible: customizes))
        GGAppearanceMenu.registerCapsuleSlider(id: "appearance.liquidGlass.cornerRadius", section: GGAppearanceMenu.glassShape, order: 100, title: { GGStrings.Appearance.LiquidGlass.cornerRadius }, setting: GGAppearanceSettings.glassCornerRadius, range: 0.0 ... 100.0, step: 5.0, format: GGAppearanceMenu.percent, icons: (left: .system("square"), right: .system("capsule")), hidesTitle: true)

        // «Размытие»: only the system's glass has a blur radius to set.
        GGMenuRegistry.register(section: GGMenuSectionDescriptor(id: GGAppearanceMenu.glassBlur, screen: .tab(tab), order: 500, header: { GGStrings.Appearance.LiquidGlass.blur }, footer: { _ in GGStrings.Appearance.LiquidGlass.blurFooter }, isVisible: { context in
            return customizes(context) && GGGlassRuntime.systemGlassIsAvailable && GGGlassKind(rawValue: GGAppearanceSettings.glassKind.value) != .telegram
        }))
        GGAppearanceMenu.registerCapsuleSlider(id: "appearance.liquidGlass.blur", section: GGAppearanceMenu.glassBlur, order: 100, title: { GGStrings.Appearance.LiquidGlass.blur }, setting: GGAppearanceSettings.glassBlur, range: 0.0 ... 20.0, step: 1.0, format: { value in
            if value < 0.5 {
                return GGStrings.Appearance.LiquidGlass.blurSystem
            }
            return GGAppearanceMenu.points(value)
        }, icons: (left: .system("circle.dotted"), right: .system("circle.fill")), hidesTitle: true)

        // Reset (the kind and «Как в системе» stay).
        GGMenuRegistry.register(section: GGMenuSectionDescriptor(id: GGAppearanceMenu.glassReset, screen: .tab(tab), order: 600, isVisible: customizes))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.liquidGlass.reset", section: GGAppearanceMenu.glassReset, order: 100, title: { GGStrings.Appearance.LiquidGlass.reset }, kind: .action({ _ in
            GGAppearanceSettings.glassTransparency.reset()
            GGAppearanceSettings.glassStyle.reset()
            GGAppearanceSettings.glassTintColor.reset()
            GGAppearanceSettings.glassTintIntensity.reset()
            GGAppearanceSettings.glassCornerRadius.reset()
            GGAppearanceSettings.glassBlur.reset()
            GGAppearanceSettings.glassInteractive.reset()
        }), isDestructive: true))
    }

    // MARK: Font tab

    /// The user's own fonts (owner 2026-10-27), then the system font and its designs, then the
    /// families preinstalled in iOS. Nothing bundled, no font licenses to list.
    private static func registerFont() {
        GGAppearanceMenu.registerCustomFonts()

        GGMenuRegistry.register(section: GGMenuSectionDescriptor(id: GGAppearanceMenu.fontSystem, screen: .tab(GGAppearanceMenu.fontTab), order: 300, header: { GGStrings.Appearance.Font.systemHeader }, footer: { _ in
            if GGFonts.needsRestart {
                return GGStrings.Core.requiresRestartFooter
            }
            return GGStrings.Appearance.Font.systemFooter
        }))
        var order = 100
        for family in [GGFontFamily.system] + GGFonts.designFamilies {
            GGAppearanceMenu.registerFontRow(family: family, section: GGAppearanceMenu.fontSystem, order: order)
            order += 100
        }

        GGMenuRegistry.register(section: GGMenuSectionDescriptor(id: GGAppearanceMenu.fontFamilies, screen: .tab(GGAppearanceMenu.fontTab), order: 400, header: { GGStrings.Appearance.Font.familiesHeader }, footer: { _ in GGStrings.Appearance.Font.familiesFooter }))
        order = 100
        for family in GGFonts.installedFamilies {
            GGAppearanceMenu.registerFontRow(family: family, section: GGAppearanceMenu.fontFamilies, order: order)
            order += 100
        }
    }

    private static func registerFontRow(family: GGFontFamily, section: GGMenuSectionID, order: Int) {
        // «SF Mono», «New York» find the rows of the system designs too.
        let properName = GGFonts.properName(family)
        GGMenuRegistry.register(GGMenuRow(id: "appearance.font.\(family.rawValue)", section: section, order: order, title: { GGFonts.displayName(family) }, kind: .custom({ context in
            return GGAppearanceMenu.fontItem(family: family, context: context)
        }), isVisible: { _ in GGFonts.isAvailable(family) }, searchKeywords: { properName.map { [$0] } ?? [] }))
    }

    /// «Свои шрифты»: a row per added font (fixed slots: the registry is static, the list is a
    /// setting), «Добавить шрифт…» and «Удалить шрифт…».
    private static func registerCustomFonts() {
        GGMenuRegistry.register(section: GGMenuSectionDescriptor(id: GGAppearanceMenu.fontCustom, screen: .tab(GGAppearanceMenu.fontTab), order: 200, header: { GGStrings.Appearance.Font.customHeader }, footer: { _ in
            if GGFonts.needsRestart && GGFonts.selectedCustomFont != nil {
                return GGStrings.Core.requiresRestartFooter
            }
            return GGStrings.Appearance.Font.customFooter
        }))
        for index in 0 ..< GGCustomFonts.maximumCount {
            let font: () -> GGCustomFont? = {
                let fonts = GGCustomFonts.fonts
                return index < fonts.count ? fonts[index] : nil
            }
            GGMenuRegistry.register(GGMenuRow(id: "appearance.font.custom.\(index)", section: GGAppearanceMenu.fontCustom, order: 100 + index * 10, title: { font()?.familyName ?? "" }, kind: .custom({ context in
                guard let customFont = font() else {
                    return GGAppearanceMenu.fontItem(family: .system, context: context)
                }
                return GGAppearanceMenu.customFontItem(customFont, context: context)
            }), isVisible: { _ in font() != nil }))
        }
        GGMenuRegistry.register(GGMenuRow(id: "appearance.font.add", section: GGAppearanceMenu.fontCustom, order: 500, title: { GGStrings.Appearance.Font.add }, kind: .action({ context in
            GGPickers.pickFont(context: context)
        }), searchKeywords: { [GGStrings.Appearance.Font.keywords] }))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.font.remove", section: GGAppearanceMenu.fontCustom, order: 600, title: { GGStrings.Appearance.Font.remove }, kind: .action({ context in
            GGAppearanceMenu.presentRemoveFont(context: context)
        }), isVisible: { _ in !GGCustomFonts.fonts.isEmpty }, isDestructive: true))
    }

    private static func customFontItem(_ customFont: GGCustomFont, context: GGMenuContext) -> ListViewItem {
        let presentationData = context.itemListPresentationData
        let sample = GGFonts.sampleImage(customFont: customFont, color: presentationData.theme.list.itemPrimaryTextColor)
        let detail: String? = GGFonts.hasCyrillic(customFont) ? nil : GGStrings.Appearance.Font.noCyrillic
        return ItemListCheckboxItem(presentationData: presentationData, systemStyle: .glass, icon: sample, iconSize: sample?.size, title: customFont.familyName, subtitle: detail, style: .right, checked: GGFonts.selectedCustomFont == customFont, zeroSeparatorInsets: false, sectionId: context.sectionId, action: {
            GGMenuBinding.global(GGAppearanceSettings.fontFamily).set(GGCustomFonts.settingValue(customFont), in: context)
        })
    }

    private static func presentRemoveFont(context: GGMenuContext) {
        let sheet = UIAlertController(title: GGStrings.Appearance.Font.removeTitle, message: nil, preferredStyle: .actionSheet)
        for customFont in GGCustomFonts.fonts {
            sheet.addAction(UIAlertAction(title: customFont.familyName, style: .destructive, handler: { _ in
                GGCustomFonts.remove(customFont)
            }))
        }
        sheet.addAction(UIAlertAction(title: context.presentationData.strings.Common_Cancel, style: .cancel, handler: nil))
        context.presentNative(sheet)
    }

    private static func fontItem(family: GGFontFamily, context: GGMenuContext) -> ListViewItem {
        let presentationData = context.itemListPresentationData
        let isSelected = GGFonts.selectedCustomFont == nil && GGFonts.selectedFamily == family
        let sample = GGFonts.sampleImage(family: family, color: presentationData.theme.list.itemPrimaryTextColor)
        return ItemListCheckboxItem(presentationData: presentationData, systemStyle: .glass, icon: sample, iconSize: sample?.size, title: GGFonts.displayName(family), subtitle: GGFonts.detail(family), style: .right, checked: isSelected, zeroSeparatorInsets: false, sectionId: context.sectionId, action: {
            GGMenuBinding.global(GGAppearanceSettings.fontFamily).set(family.rawValue, in: context)
        })
    }

    // MARK: «Тема и фон»

    private static func registerTheme() {
        let tab = GGMenuTabID.appearanceThemeBackground

        GGMenuRegistry.register(GGMenuRow(
            id: "appearance.theme.preview",
            section: .preview(of: tab),
            order: 100,
            title: { "" },
            // Live: the theme follows its sliders while dragged; the animated background, the snow
            // and the edge bands are shown as in a chat (U6, U7).
            kind: .preview(.miniChat(GGAppearancePreview.configuration(scope: "appearance.theme", overlays: true, content: { _ in
                return GGAppearancePreview.sampleContent()
            })))
        ))

        let main = GGMenuSectionID.main(of: tab)
        GGMenuRegistry.register(GGMenuRow(id: "appearance.theme.amoled", section: main, order: 100, title: { GGStrings.Appearance.Theme.amoled }, subtitle: { GGStrings.Appearance.Theme.amoledInfo }, kind: .toggle(.global(GGAppearanceSettings.amoled)), searchKeywords: { [GGStrings.Appearance.Theme.amoledKeywords] }))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.theme.amoledKeyboard", section: main, order: 200, title: { GGStrings.Appearance.Theme.amoledKeyboard }, subtitle: { GGStrings.Appearance.Theme.amoledKeyboardInfo }, kind: .toggle(.global(GGAppearanceSettings.amoledKeyboard))))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.theme.hideSeparators", section: main, order: 300, title: { GGStrings.Appearance.Theme.hideSeparators }, kind: .toggle(.global(GGAppearanceSettings.hideSeparators))))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.theme.nameSaturation", section: main, order: 400, title: { GGStrings.Appearance.Theme.nameSaturation }, subtitle: { GGStrings.Appearance.Theme.nameSaturationInfo }, kind: .slider(.global(GGAppearanceSettings.nameColorSaturation), range: 0.0 ... 100.0, step: 5.0, format: GGAppearanceMenu.percent)))

        // «Затемнение краёв» (one group since 2026-10-27): the kind of band, then only what it uses.
        GGMenuRegistry.register(section: GGMenuSectionDescriptor(id: GGAppearanceMenu.themeEdges, screen: .tab(tab), order: 400, header: { GGStrings.Appearance.Edges.header }, footer: { _ in GGStrings.Appearance.Edges.footer }))
        let edgeStyle: () -> GGEdgeStyle = { GGEdgeStyle(rawValue: GGAppearanceSettings.edgeStyle.value) ?? .off }
        let edgesOn: (GGMenuContext) -> Bool = { _ in edgeStyle() != .off }
        GGMenuRegistry.register(GGMenuRow(id: "appearance.edges.style", section: GGAppearanceMenu.themeEdges, order: 100, title: { GGStrings.Appearance.Edges.header }, kind: .discreteChoice(.global(GGAppearanceSettings.edgeStyle), options: [
            GGMenuChoiceOption(value: GGEdgeStyle.off.rawValue, title: { GGStrings.Appearance.Edges.styleOff }),
            GGMenuChoiceOption(value: GGEdgeStyle.blur.rawValue, title: { GGStrings.Appearance.Edges.styleBlur }),
            GGMenuChoiceOption(value: GGEdgeStyle.gradient.rawValue, title: { GGStrings.Appearance.Edges.styleGradient })
        ]), searchKeywords: { [GGStrings.Appearance.Edges.keywords] }))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.edges.intensity", section: GGAppearanceMenu.themeEdges, order: 200, title: { GGStrings.Appearance.Edges.intensity }, kind: .slider(.global(GGAppearanceSettings.edgeIntensity), range: 0.0 ... 100.0, step: 5.0, format: GGAppearanceMenu.percent), isVisible: edgesOn))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.edges.size", section: GGAppearanceMenu.themeEdges, order: 300, title: { GGStrings.Appearance.Edges.size }, kind: .slider(.global(GGAppearanceSettings.edgeSize), range: GGEdgeStyle.sizeRange, step: 4.0, format: GGAppearanceMenu.points), isVisible: edgesOn))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.edges.color", section: GGAppearanceMenu.themeEdges, order: 400, title: { GGStrings.Appearance.Edges.color }, kind: .action({ context in
            // The picker starts where the old rows did: the bar's color for the blur, the accent for the gradient.
            let fallback = edgeStyle() == .gradient ? context.presentationData.theme.list.itemAccentColor : context.presentationData.theme.rootController.navigationBar.opaqueBackgroundColor
            GGColorPicker.present(context: context, setting: GGAppearanceSettings.edgeColor, fallback: fallback)
        }), isVisible: edgesOn, label: { _ in GGAppearanceMenu.colorLabel(GGAppearanceSettings.edgeColor) }))
        // Back to «Automatic» (the bar's color, following the theme) once a color was chosen.
        GGMenuRegistry.register(GGMenuRow(id: "appearance.edges.resetColor", section: GGAppearanceMenu.themeEdges, order: 450, title: { GGStrings.Appearance.Edges.resetColor }, kind: .action({ _ in
            GGAppearanceSettings.edgeColor.reset()
        }), isVisible: { context in edgesOn(context) && !GGAppearanceSettings.edgeColor.value.isEmpty }, isDestructive: true))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.edges.hideInChatList", section: GGAppearanceMenu.themeEdges, order: 500, title: { GGStrings.Appearance.Edges.hideInChatList }, kind: .toggle(.global(GGAppearanceSettings.edgeHideInChatList)), isVisible: { _ in edgeStyle() == .gradient }))

        // Animated chat background.
        GGMenuRegistry.register(section: GGMenuSectionDescriptor(id: GGAppearanceMenu.themeBackground, screen: .tab(tab), order: 500, header: { GGStrings.Appearance.Background.chatHeader }, footer: { _ in GGStrings.Appearance.Background.footer }))
        GGAppearanceMenu.registerBackgroundRows(kind: .chat, section: GGAppearanceMenu.themeBackground, idPrefix: "appearance.chatBackground")

        // Snowfall.
        GGMenuRegistry.register(section: GGMenuSectionDescriptor(id: GGAppearanceMenu.themeSnow, screen: .tab(tab), order: 600, header: { GGStrings.Appearance.Snow.header }, footer: { _ in
            // Says so when the system is what stops the snow right now (the switch alone looked broken).
            if GGAppearanceSettings.snow.value && GGSystemState.current {
                return GGStrings.Appearance.Snow.footer + "\n\n" + GGStrings.Appearance.Snow.pausedNow
            }
            return GGStrings.Appearance.Snow.footer
        }))
        let snowOn: (GGMenuContext) -> Bool = { _ in GGAppearanceSettings.snow.value }
        GGMenuRegistry.register(GGMenuRow(id: "appearance.snow.enabled", section: GGAppearanceMenu.themeSnow, order: 100, title: { GGStrings.Appearance.Snow.enabled }, kind: .toggle(.global(GGAppearanceSettings.snow)), searchKeywords: { [GGStrings.Appearance.Snow.keywords] }))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.snow.style", section: GGAppearanceMenu.themeSnow, order: 200, title: { GGStrings.Appearance.Snow.style }, kind: .choice(.global(GGAppearanceSettings.snowStyle), options: [
            GGMenuChoiceOption(value: GGSnowStyle.snow.rawValue, title: { GGStrings.Appearance.Snow.styleSnow }),
            GGMenuChoiceOption(value: GGSnowStyle.lightning.rawValue, title: { GGStrings.Appearance.Snow.styleLightning })
        ]), isVisible: snowOn))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.snow.intensity", section: GGAppearanceMenu.themeSnow, order: 300, title: { GGStrings.Appearance.Snow.intensity }, kind: .slider(.global(GGAppearanceSettings.snowIntensity), range: 10.0 ... 100.0, step: 5.0, format: GGAppearanceMenu.percent), isVisible: snowOn))
        GGMenuRegistry.register(GGMenuRow(id: "appearance.snow.hideInChats", section: GGAppearanceMenu.themeSnow, order: 400, title: { GGStrings.Appearance.Snow.hideInChats }, kind: .toggle(.global(GGAppearanceSettings.snowHideInChats)), isVisible: snowOn))
    }

    /// Rows of an animated background: on/off (once a file exists), pick, opacity, delete.
    private static func registerBackgroundRows(kind: GGAnimatedBackgroundKind, section: GGMenuSectionID, idPrefix: String) {
        let hasFile: (GGMenuContext) -> Bool = { _ in kind.versionSetting.value != 0 }
        GGMenuRegistry.register(GGMenuRow(id: "\(idPrefix).enabled", section: section, order: 100, title: { GGStrings.Appearance.Background.enabled }, kind: .toggle(.global(kind.enabledSetting)), isVisible: hasFile))
        GGMenuRegistry.register(GGMenuRow(id: "\(idPrefix).pick", section: section, order: 200, title: { GGStrings.Appearance.Background.pick }, subtitle: { GGStrings.Appearance.Background.pickInfo }, kind: .action({ context in
            GGPickers.pickBackground(context: context, kind: kind)
        }), searchKeywords: { [GGStrings.Appearance.Background.keywords] }, label: { _ in
            return kind.versionSetting.value != 0 ? GGStrings.Appearance.Background.isSet : GGStrings.Appearance.Background.notSet
        }))
        GGMenuRegistry.register(GGMenuRow(id: "\(idPrefix).opacity", section: section, order: 300, title: { GGStrings.Appearance.Background.opacity }, kind: .slider(.global(kind.opacitySetting), range: 5.0 ... 100.0, step: 5.0, format: GGAppearanceMenu.percent), isVisible: hasFile))
        GGMenuRegistry.register(GGMenuRow(id: "\(idPrefix).remove", section: section, order: 400, title: { GGStrings.Appearance.Background.remove }, kind: .action({ _ in
            GGAnimatedBackgrounds.remove(kind)
        }), isVisible: hasFile, isDestructive: true))
    }

    // MARK: «Профиль»

    private static func registerProfile() {
        let tab = GGMenuTabID.appearanceProfileSettings
        GGMenuRegistry.register(section: GGMenuSectionDescriptor(id: GGAppearanceMenu.profileInfo, screen: .tab(tab), order: 300, header: { GGStrings.Appearance.Profile.header }, footer: { _ in GGStrings.Appearance.Profile.footer }))
        let rows: [(String, () -> String, (() -> String)?, GGSetting<Bool>)] = [
            ("appearance.profile.showId", { GGStrings.Appearance.Profile.showId }, nil, GGAppearanceSettings.profileShowId),
            ("appearance.profile.showDataCenter", { GGStrings.Appearance.Profile.showDataCenter }, { GGStrings.Appearance.Profile.showDataCenterInfo }, GGAppearanceSettings.profileShowDataCenter),
            ("appearance.profile.showDates", { GGStrings.Appearance.Profile.showDates }, { GGStrings.Appearance.Profile.showDatesInfo }, GGAppearanceSettings.profileShowDates),
            ("appearance.profile.hideDescription", { GGStrings.Appearance.Profile.hideDescription }, nil, GGAppearanceSettings.profileHideDescription),
            ("appearance.profile.hideShareButton", { GGStrings.Appearance.Profile.hideShareButton }, nil, GGAppearanceSettings.profileHideShareButton),
            ("appearance.profile.hideStarRating", { GGStrings.Appearance.Profile.hideStarRating }, nil, GGAppearanceSettings.profileHideStarRating)
        ]
        var order = 100
        for (id, title, subtitle, setting) in rows {
            GGMenuRegistry.register(GGMenuRow(id: id, section: GGAppearanceMenu.profileInfo, order: order, title: title, subtitle: subtitle, kind: .toggle(.global(setting))))
            order += 100
        }

        GGMenuRegistry.register(section: GGMenuSectionDescriptor(id: GGAppearanceMenu.profileBackground, screen: .tab(tab), order: 400, header: { GGStrings.Appearance.Background.profileHeader }, footer: { _ in GGStrings.Appearance.Background.profileFooter }))
        GGAppearanceMenu.registerBackgroundRows(kind: .profile, section: GGAppearanceMenu.profileBackground, idPrefix: "appearance.profileBackground")
    }
}
