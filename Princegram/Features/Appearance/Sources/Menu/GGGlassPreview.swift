import Foundation
import UIKit
import Display
import ComponentFlow
import TelegramCore
import TelegramPresentationData
import WallpaperBackgroundNode
import GlassBackgroundComponent
import GGCore
import GGSettingsUI
import GGAppearanceSettings

/// Preview of «Жидкое стекло» (OWN1108), inside the card as on the owner's reference: the chat's
/// wallpaper with the glass a chat puts on it — the top bar's pills (back, title, avatar) and the input
/// panel (attach, the field, the microphone). Real `GlassBackgroundView`s: transparency, colour, rounding
/// and blur follow their sliders while dragged (the drafts become a snapshot the glass reads for the
/// duration of the layout), and the views are remade when «Стекло» changes, so the chosen kind shows
/// before the restart the app itself needs.
final class GGGlassPreviewView: UIView, GGMenuPreviewView {
    static let height: CGFloat = 150.0

    private static let pillSize: CGFloat = 40.0
    private static let sideInset: CGFloat = 10.0
    private static let spacing: CGFloat = 8.0

    private let wallpaperContainer = UIView()
    private var wallpaperNode: WallpaperBackgroundNode?
    private let glassContainer = UIView()
    private var backGlass: GlassBackgroundView?
    private var titleGlass: GlassBackgroundView?
    private var avatarGlass: GlassBackgroundView?
    private var attachGlass: GlassBackgroundView?
    private var fieldGlass: GlassBackgroundView?
    private var micGlass: GlassBackgroundView?
    private var madeWithTelegramGlass: Bool?

    private let backIconView = UIImageView()
    private let attachIconView = UIImageView()
    private let micIconView = UIImageView()
    private let titleLabel = UILabel()
    private let statusLabel = UILabel()
    private let avatarLabel = UILabel()
    private let placeholderLabel = UILabel()

    private var presentationData: PresentationData?
    private var snapshot = GGAppearanceSnapshot()
    private var lastWallpaperSize: CGSize?

    override init(frame: CGRect) {
        super.init(frame: frame)

        self.clipsToBounds = true
        self.isUserInteractionEnabled = false

        self.wallpaperContainer.clipsToBounds = true
        self.addSubview(self.wallpaperContainer)
        self.addSubview(self.glassContainer)

        for imageView in [self.backIconView, self.attachIconView, self.micIconView] {
            imageView.contentMode = .center
            self.addSubview(imageView)
        }
        self.titleLabel.textAlignment = .center
        self.statusLabel.textAlignment = .center
        self.avatarLabel.textAlignment = .center
        self.avatarLabel.clipsToBounds = true
        for label in [self.titleLabel, self.statusLabel, self.avatarLabel, self.placeholderLabel] {
            label.numberOfLines = 1
            self.addSubview(label)
        }
    }

    required init?(coder: NSCoder) {
        preconditionFailure()
    }

    func update(context: GGMenuContext) {
        let presentationData = context.presentationData
        let themeChanged = self.presentationData?.theme !== presentationData.theme || self.presentationData?.chatWallpaper != presentationData.chatWallpaper
        self.presentationData = presentationData

        // The sliders' drafts, if a finger is on one: the glass shows the value it is dragged to.
        var drafts: [String: Double] = [:]
        for setting in [GGAppearanceSettings.glassTransparency, GGAppearanceSettings.glassTintIntensity, GGAppearanceSettings.glassCornerRadius, GGAppearanceSettings.glassBlur] {
            if let draft = context.draftValue(forKey: setting.key) {
                drafts[setting.key] = draft
            }
        }
        self.snapshot = GGAppearanceSnapshot.make(overriding: drafts)

        if self.wallpaperNode == nil {
            let wallpaperNode = createWallpaperBackgroundNode(context: context.context, forChatDisplay: false)
            self.wallpaperContainer.addSubview(wallpaperNode.view)
            self.wallpaperNode = wallpaperNode
        }
        if themeChanged {
            self.wallpaperNode?.update(wallpaper: presentationData.chatWallpaper, animated: false)
            self.wallpaperNode?.updateBubbleTheme(bubbleTheme: presentationData.theme, bubbleCorners: presentationData.chatBubbleCorners)
            self.lastWallpaperSize = nil
            self.applyTexts(presentationData: presentationData)
        }

        let usesTelegramGlass = self.snapshot.glass.usesTelegramGlass
        if self.madeWithTelegramGlass != usesTelegramGlass {
            self.madeWithTelegramGlass = usesTelegramGlass
            self.remakeGlass(usesTelegramGlass: usesTelegramGlass)
        }

        self.setNeedsLayout()
        // Slider ticks: the glass follows the finger in the same frame.
        self.layoutIfNeeded()
    }

    /// New glass views of the chosen kind (a glass view picks its implementation when it is made).
    private func remakeGlass(usesTelegramGlass: Bool) {
        for view in self.glassContainer.subviews {
            view.removeFromSuperview()
        }
        var made: [GlassBackgroundView] = []
        GGGlassRuntime.withPreviewKind(usesTelegramGlass) {
            for _ in 0 ..< 6 {
                made.append(GlassBackgroundView())
            }
        }
        for view in made {
            view.isUserInteractionEnabled = false
            self.glassContainer.addSubview(view)
        }
        self.backGlass = made[0]
        self.titleGlass = made[1]
        self.avatarGlass = made[2]
        self.attachGlass = made[3]
        self.fieldGlass = made[4]
        self.micGlass = made[5]
    }

    private func applyTexts(presentationData: PresentationData) {
        let theme = presentationData.theme
        let controlColor = theme.chat.inputPanel.panelControlColor
        let configuration = UIImage.SymbolConfiguration(pointSize: 17.0, weight: .medium)
        self.backIconView.image = UIImage(systemName: "chevron.left", withConfiguration: configuration)?.withRenderingMode(.alwaysTemplate)
        self.attachIconView.image = UIImage(systemName: "paperclip", withConfiguration: configuration)?.withRenderingMode(.alwaysTemplate)
        self.micIconView.image = UIImage(systemName: "mic", withConfiguration: configuration)?.withRenderingMode(.alwaysTemplate)
        for imageView in [self.backIconView, self.attachIconView, self.micIconView] {
            imageView.tintColor = controlColor
        }

        let peerName = GGStrings.Menu.Preview.peerName
        self.titleLabel.font = Font.semibold(15.0)
        self.titleLabel.textColor = theme.rootController.navigationBar.primaryTextColor
        self.titleLabel.text = peerName
        self.statusLabel.font = Font.regular(12.0)
        self.statusLabel.textColor = theme.rootController.navigationBar.accentTextColor
        self.statusLabel.text = GGStrings.Menu.Preview.statusOnline
        self.avatarLabel.font = Font.semibold(15.0)
        self.avatarLabel.textColor = .white
        self.avatarLabel.backgroundColor = theme.list.itemAccentColor
        self.avatarLabel.text = peerName.first.flatMap { String($0) } ?? ""
        self.placeholderLabel.font = Font.regular(17.0)
        self.placeholderLabel.textColor = theme.chat.inputPanel.inputPlaceholderColor
        self.placeholderLabel.text = presentationData.strings.Conversation_InputTextPlaceholder
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let size = self.bounds.size
        guard size.width > 1.0, size.height > 1.0, let presentationData = self.presentationData else {
            return
        }
        self.wallpaperContainer.frame = self.bounds
        self.glassContainer.frame = self.bounds
        if let wallpaperNode = self.wallpaperNode, self.lastWallpaperSize != size {
            self.lastWallpaperSize = size
            // Taller than the block, as the mini chat lays it out, so the pattern has the chat's scale.
            let wallpaperFrame = CGRect(x: 0.0, y: -100.0, width: size.width, height: size.height + 200.0)
            wallpaperNode.frame = wallpaperFrame
            wallpaperNode.updateLayout(size: wallpaperFrame.size, displayMode: .aspectFill, transition: .immediate)
        }

        let pill = GGGlassPreviewView.pillSize
        let side = GGGlassPreviewView.sideInset
        let spacing = GGGlassPreviewView.spacing
        let topY: CGFloat = side
        let bottomY = size.height - side - pill

        let backFrame = CGRect(x: side, y: topY, width: pill, height: pill)
        let avatarFrame = CGRect(x: size.width - side - pill, y: topY, width: pill, height: pill)
        let titleSize = self.titleLabel.sizeThatFits(CGSize(width: size.width, height: pill))
        let statusSize = self.statusLabel.sizeThatFits(CGSize(width: size.width, height: pill))
        let titleWidth = min(size.width - 2.0 * (side + pill + spacing), max(titleSize.width, statusSize.width) + 32.0)
        let titleFrame = CGRect(x: floor((size.width - titleWidth) / 2.0), y: topY, width: titleWidth, height: pill)

        let attachFrame = CGRect(x: side, y: bottomY, width: pill, height: pill)
        let micFrame = CGRect(x: size.width - side - pill, y: bottomY, width: pill, height: pill)
        let fieldFrame = CGRect(x: attachFrame.maxX + spacing, y: bottomY, width: max(1.0, micFrame.minX - spacing - attachFrame.maxX - spacing), height: pill)

        let isDark = presentationData.theme.overallDarkAppearance
        let glassFrames: [(GlassBackgroundView?, CGRect)] = [
            (self.backGlass, backFrame),
            (self.titleGlass, titleFrame),
            (self.avatarGlass, avatarFrame),
            (self.attachGlass, attachFrame),
            (self.fieldGlass, fieldFrame),
            (self.micGlass, micFrame)
        ]
        // The glass reads the panels' transparency from the snapshot: here, the preview's.
        GGAppearanceSnapshot.withPreview(self.snapshot) {
            for (glassView, frame) in glassFrames {
                guard let glassView else {
                    continue
                }
                glassView.frame = frame
                glassView.update(size: frame.size, cornerRadius: frame.height / 2.0, isDark: isDark, tintColor: .init(kind: .panel), isInteractive: false, transition: .immediate)
            }
        }

        self.backIconView.frame = backFrame
        self.attachIconView.frame = attachFrame
        self.micIconView.frame = micFrame

        let textHeight = titleSize.height + statusSize.height
        let textY = floor(titleFrame.midY - textHeight / 2.0)
        self.titleLabel.frame = CGRect(x: titleFrame.minX + 8.0, y: textY, width: titleFrame.width - 16.0, height: titleSize.height)
        self.statusLabel.frame = CGRect(x: titleFrame.minX + 8.0, y: textY + titleSize.height, width: titleFrame.width - 16.0, height: statusSize.height)

        let avatarInset: CGFloat = 3.0
        let avatarCircle = avatarFrame.insetBy(dx: avatarInset, dy: avatarInset)
        self.avatarLabel.frame = avatarCircle
        self.avatarLabel.layer.cornerRadius = avatarCircle.height / 2.0

        let placeholderSize = self.placeholderLabel.sizeThatFits(CGSize(width: fieldFrame.width - 28.0, height: pill))
        self.placeholderLabel.frame = CGRect(x: fieldFrame.minX + 14.0, y: floor(fieldFrame.midY - placeholderSize.height / 2.0), width: min(placeholderSize.width, fieldFrame.width - 28.0), height: placeholderSize.height)
    }
}
