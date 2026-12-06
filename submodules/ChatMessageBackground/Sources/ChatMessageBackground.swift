import Foundation
import UIKit
import AsyncDisplayKit
import Display
import TelegramPresentationData
import WallpaperBackgroundNode
import GGAppearanceSettings // GHOST: bubble editor (fill opacity)
import ComponentFlow // GHOST: liquid-glass bubbles
import ComponentDisplayAdapters // GHOST: liquid-glass bubbles
import GlassBackgroundComponent // GHOST: liquid-glass bubbles — the system's glass, Telegram's below iOS 26

public enum ChatMessageBackgroundMergeType: Equatable {
    case None, Side, Top(side: Bool), Bottom, Both, Extracted
    
    public init(top: Bool, bottom: Bool, side: Bool) {
        if top && bottom {
            self = .Both
        } else if top {
            self = .Top(side: side)
        } else if bottom {
            if side {
                self = .Side
            } else {
                self = .Bottom
            }
        } else {
            if side {
                self = .Side
            } else {
                self = .None
            }
        }
    }
}

public enum ChatMessageBackgroundType: Equatable {
    case none
    case incoming(ChatMessageBackgroundMergeType)
    case outgoing(ChatMessageBackgroundMergeType)

    public static func ==(lhs: ChatMessageBackgroundType, rhs: ChatMessageBackgroundType) -> Bool {
        switch lhs {
            case .none:
                if case .none = rhs {
                    return true
                } else {
                    return false
                }
            case let .incoming(mergeType):
                if case .incoming(mergeType) = rhs {
                    return true
                } else {
                    return false
                }
            case let .outgoing(mergeType):
                if case .outgoing(mergeType) = rhs {
                    return true
                } else {
                    return false
                }
        }
    }
}

public class ChatMessageBackground: ASDisplayNode {
    public weak var backdropNode: ChatMessageBubbleBackdrop?
        
    public private(set) var type: ChatMessageBackgroundType?
    private var currentHighlighted: Bool?
    private var hasWallpaper: Bool?
    private var graphics: PrincipalThemeEssentialGraphics?
    private var maskMode: Bool?
    private let outlineImageNode: ASImageNode
    private weak var backgroundNode: WallpaperBackgroundNode?
    
    private var imageFrame: CGRect?
    private var imageView: UIImageView?
    private var imageViewImage: UIImage?
    // GHOST: bubble fill opacity of the bubble editor; 1 = upstream
    private var ggFillAlpha: CGFloat = 1.0
    // GHOST: liquid-glass bubbles (2026-11-09) — a real glass view in the bubble's body
    private var ggGlassView: GlassBackgroundView?
    private var ggLayoutSize: CGSize?

    private var tearBands: [BubbleTearBand] = []
    private var tearMaskView: BubbleTearMaskView?
    
    public var customHighlightColor: UIColor? {
        didSet {
            self.imageView?.tintColor = self.customHighlightColor
            self.ggUpdateGlass(size: nil, transition: .immediate) // GHOST: a highlight overlay has no glass
        }
    }
    
    public var backgroundFrame: CGRect = .zero
    
    public var hasImage: Bool {
        self.imageViewImage != nil
    }
    
    public override init() {
        self.outlineImageNode = ASImageNode()
        self.outlineImageNode.displaysAsynchronously = false
        self.outlineImageNode.displayWithoutProcessing = true
        
        super.init()
                
        self.isUserInteractionEnabled = false
        self.addSubnode(self.outlineImageNode)
    }
    
    override public func didLoad() {
        super.didLoad()
        
        let imageView = UIImageView()
        self.imageView = imageView
        self.view.addSubview(imageView)
        
        imageView.image = self.imageViewImage
        imageView.tintColor = self.customHighlightColor
        imageView.alpha = self.ggFillAlpha // GHOST: bubble fill opacity
        
        if let imageFrame = self.imageFrame {
            imageView.frame = imageFrame
        }
        self.ggUpdateGlass(size: nil, transition: .immediate) // GHOST: liquid-glass bubbles
    }
    
    public func updateLayout(size: CGSize, transition: ContainedViewLayoutTransition) {
        let imageFrame = CGRect(origin: CGPoint(), size: size).insetBy(dx: -1.0, dy: -1.0)
        self.imageFrame = imageFrame
        if let imageView = self.imageView {
            transition.updateFrame(view: imageView, frame: imageFrame)
        }
        transition.updateFrame(node: self.outlineImageNode, frame: CGRect(origin: CGPoint(), size: size).insetBy(dx: -1.0, dy: -1.0))
        self.updateTearMask(size: size, animation: .None)
        self.ggUpdateGlass(size: size, transition: ComponentTransition(transition)) // GHOST: liquid-glass bubbles
    }

    public func updateLayout(size: CGSize, transition: ListViewItemUpdateAnimation) {
        let imageFrame = CGRect(origin: CGPoint(), size: size).insetBy(dx: -1.0, dy: -1.0)
        self.imageFrame = imageFrame
        if let imageView = self.imageView {
            transition.animator.updateFrame(layer: imageView.layer, frame: imageFrame, completion: nil)
        }

        transition.animator.updateFrame(layer: self.outlineImageNode.layer, frame: CGRect(origin: CGPoint(), size: size).insetBy(dx: -1.0, dy: -1.0), completion: nil)
        self.updateTearMask(size: size, animation: transition)
        self.ggUpdateGlass(size: size, transition: transition.isAnimated ? .easeInOut(duration: 0.2) : .immediate) // GHOST: liquid-glass bubbles
    }

    // GHOST: liquid-glass bubbles (owner 2026-11-09: «жидким системным стеклом … либо тгшный, если у юзера нету
    // ликвид гласа»). With «Свои пузыри › Вид: Жидкое стекло» the bubble's body is a `GlassBackgroundView`: the
    // system's Liquid Glass on iOS 26+, Telegram's own glass below it (or with «Стекло: Telegram»). Under the glass
    // the bubble's own fill stays (as much as «Прозрачность стекла» allows): live glass draws nothing where it is moved,
    // masked or faded (the message's context menu, previews, transitions — «пропадает бабл»), and the bubble must
    // still be there; where the glass draws, it takes that colour in. The outline goes above the glass. Glass
    // bubbles have no tails (`GGAppearanceTheme.transformBubbleShape`), so the body is a rounded rectangle: the
    // image's body without the tail column (6 pt on the tail side) and its 1 pt stroke inset.
    private func ggUpdateGlass(size: CGSize?, transition: ComponentTransition) {
        if let size {
            self.ggLayoutSize = size
        }
        let bubbles = GGAppearanceSnapshot.current.bubbles
        var incomingValue: Bool?
        var neighbors: MessageBubbleImageNeighbors = .none
        if let type = self.type {
            switch type {
            case .none:
                break
            case let .incoming(mergeType):
                incomingValue = true
                neighbors = ggBubbleNeighbors(mergeType)
            case let .outgoing(mergeType):
                incomingValue = false
                neighbors = ggBubbleNeighbors(mergeType)
            }
        }
        guard let bubbles, bubbles.isGlass, self.customHighlightColor == nil, self.isNodeLoaded, let incoming = incomingValue, let graphics = self.graphics, let size = self.ggLayoutSize, size.width > 10.0, size.height > 4.0 else {
            if let glassView = self.ggGlassView {
                self.ggGlassView = nil
                glassView.removeFromSuperview()
            }
            self.imageView?.alpha = self.ggFillAlpha
            self.outlineImageNode.isHidden = false
            return
        }

        let glassView: GlassBackgroundView
        var glassTransition = transition
        if let current = self.ggGlassView {
            glassView = current
        } else {
            glassView = GlassBackgroundView()
            glassView.ggKeepsOwnLook = true
            glassView.isUserInteractionEnabled = false
            if let imageView = self.imageView {
                self.view.insertSubview(glassView, aboveSubview: imageView)
            } else {
                self.view.addSubview(glassView)
            }
            self.ggGlassView = glassView
            glassTransition = .immediate
        }
        if self.outlineImageNode.view.superview === self.view {
            self.view.bringSubviewToFront(self.outlineImageNode.view)
        }
        // «Прозрачность стекла»: 0 — frosted and coloured, 1 — clear glass with a trace of the colour (the clear
        // material from 0.7). A trace of the fill always stays under the glass, for where it draws nothing.
        let transparency = min(1.0, max(0.0, CGFloat(bubbles.glassTransparency)))
        let opacity = 1.0 - transparency
        // The fill under the glass (all of it while highlighted: a press); the outline only when the editor draws one.
        self.imageView?.alpha = self.currentHighlighted == true ? 1.0 : 0.08 + 0.6 * opacity
        self.outlineImageNode.isHidden = bubbles.outlineAlpha <= 0.0

        let maxRadius = CGFloat(incoming ? bubbles.incomingRadius : bubbles.outgoingRadius)
        let corners = messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: min(maxRadius, maxRadius * 0.5), incoming: incoming, neighbors: neighbors)
        let tailColumn: CGFloat = 6.0
        let bodyFrame = CGRect(x: incoming ? (1.0 + tailColumn) : 1.0, y: 1.0, width: max(1.0, size.width - 2.0 - tailColumn), height: max(1.0, size.height - 2.0))
        let fill = incoming ? graphics.ggIncomingFillColor : graphics.ggOutgoingFillColor
        let tint = fill.withAlphaComponent(0.35 * opacity)
        let tintStyle: GlassBackgroundView.TintColor.CustomStyle = transparency >= 0.7 ? .clear : .default
        glassTransition.setFrame(view: glassView, frame: bodyFrame)
        glassView.update(size: bodyFrame.size, cornerRadii: GlassBackgroundView.CornerRadii(topLeft: corners.topLeftRadius, topRight: corners.topRightRadius, bottomLeft: corners.bottomLeftRadius, bottomRight: corners.bottomRightRadius), isDark: graphics.ggIsDark, tintColor: GlassBackgroundView.TintColor(kind: .custom(style: tintStyle, color: tint)), isInteractive: false, transition: glassTransition)
    }

    public func setMaskMode(_ maskMode: Bool) {
        if let type = self.type, let hasWallpaper = self.hasWallpaper, let highlighted = self.currentHighlighted, let graphics = self.graphics, let backgroundNode = self.backgroundNode {
            self.setType(type: type, highlighted: highlighted, graphics: graphics, maskMode: maskMode, hasWallpaper: hasWallpaper, transition: .immediate, backgroundNode: backgroundNode)
        }
    }

    /// Cuts full-width bands out of the bubble. Bands are in this node's own coordinate space and
    /// must already have been through `resolveBubbleTearBands`.
    public func setTearBands(_ bands: [BubbleTearBand], animation: ListViewItemUpdateAnimation) {
        self.tearBands = bands
        self.updateTearMask(size: self.bounds.size, animation: animation)
    }

    /// `size` is passed rather than read from `bounds` because the layout passes above set the
    /// node's own frame afterwards — reading `bounds` here would mask against the previous size.
    private func updateTearMask(size: CGSize, animation: ListViewItemUpdateAnimation) {
        if self.tearBands.isEmpty {
            if let tearMaskView = self.tearMaskView {
                self.tearMaskView = nil
                self.view.mask = nil
                tearMaskView.removeFromSuperview()
            }
            return
        }

        let tearMaskView: BubbleTearMaskView
        if let current = self.tearMaskView {
            tearMaskView = current
        } else if let created = BubbleTearMaskView.make() {
            tearMaskView = created
            self.tearMaskView = created
            self.view.mask = created
        } else {
            // No `luminanceToAlpha` on this build: leave the bubble whole rather than mask it with
            // a surface that cannot punch holes.
            return
        }

        // The image view and the outline node are both inset by -1, and a mask layer clips to its
        // own bounds, so the mask has to cover more than `bounds`.
        let maskFrame = CGRect(origin: CGPoint(), size: size).insetBy(dx: -bubbleTearMaskInset, dy: -bubbleTearMaskInset)
        tearMaskView.frame = maskFrame
        tearMaskView.update(
            bands: self.tearBands.map { $0.offsetBy(dx: -maskFrame.minX, dy: -maskFrame.minY) },
            tailInsets: BubbleTearTailInsets(type: self.type ?? .none),
            animation: animation
        )
    }
    
    public func currentCorners(bubbleCorners: PresentationChatBubbleCorners) -> (topLeftRadius: CGFloat, topRightRadius: CGFloat, bottomLeftRadius: CGFloat, bottomRightRadius: CGFloat, drawTail: Bool)? {
        if !bubbleCorners.bubbleMode {
            // Bubble mode off draws bubbles without a tail (see PrincipalThemeEssentialGraphics).
            guard var corners = self.currentCornersWithTail(bubbleCorners: bubbleCorners) else {
                return nil
            }
            corners.drawTail = false
            return corners
        }
        return self.currentCornersWithTail(bubbleCorners: bubbleCorners)
    }
    
    private func currentCornersWithTail(bubbleCorners: PresentationChatBubbleCorners) -> (topLeftRadius: CGFloat, topRightRadius: CGFloat, bottomLeftRadius: CGFloat, bottomRightRadius: CGFloat, drawTail: Bool)? {
        guard let type = self.type else {
            return nil
        }
        
        let maxRadius = bubbleCorners.mainRadius
        let minRadius = bubbleCorners.auxiliaryRadius
        
        switch type {
        case .none:
            return nil
        case let .incoming(mergeType):
            switch mergeType {
            case .None:
                return messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: minRadius, incoming: true, neighbors: .none)
            case let .Top(side):
                return messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: minRadius, incoming: true, neighbors: .top(side: side))
            case .Bottom:
                return messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: minRadius, incoming: true, neighbors: .bottom)
            case .Both:
                return messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: minRadius, incoming: true, neighbors: .both)
            case .Side:
                return messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: minRadius, incoming: true, neighbors: .side)
            case .Extracted:
                return messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: minRadius, incoming: true, neighbors: .extracted)
            }
        case let .outgoing(mergeType):
            switch mergeType {
            case .None:
                return messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: minRadius, incoming: false, neighbors: .none)
            case let .Top(side):
                return messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: minRadius, incoming: false, neighbors: .top(side: side))
            case .Bottom:
                return messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: minRadius, incoming: false, neighbors: .bottom)
            case .Both:
                return messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: minRadius, incoming: false, neighbors: .both)
            case .Side:
                return messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: minRadius, incoming: false, neighbors: .side)
            case .Extracted:
                return messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: minRadius, incoming: false, neighbors: .extracted)
            }
        }
    }
    
    public func setType(type: ChatMessageBackgroundType, highlighted: Bool, graphics: PrincipalThemeEssentialGraphics, maskMode: Bool, hasWallpaper: Bool, transition: ContainedViewLayoutTransition, backgroundNode: WallpaperBackgroundNode?) {
        let previousType = self.type
        // `self.maskMode` is never stored, so this never returns and the image below follows the
        // wallpaper's `hasBubbleBackground` on every pass. `ChatMessageBubbleBackdrop.updateContent`
        // follows the same answer; a guard that returns here must also compare that answer, or a
        // flip leaves the bubble drawn by neither.
        if let currentType = previousType, currentType == type, self.currentHighlighted == highlighted, self.graphics === graphics, backgroundNode === self.backgroundNode, self.maskMode == maskMode, self.hasWallpaper == hasWallpaper {
            return
        }
        self.type = type
        self.currentHighlighted = highlighted
        self.graphics = graphics
        self.backgroundNode = backgroundNode
        self.hasWallpaper = hasWallpaper
        // GHOST: bubble fill opacity (appearance snapshot; a change rebuilds the theme, so `graphics` changes too)
        self.ggFillAlpha = CGFloat(GGAppearanceSnapshot.current.bubbles?.backgroundAlpha ?? 1.0)
        self.imageView?.alpha = self.ggFillAlpha
        
        var image: UIImage?
        
        switch type {
        case .none:
            image = nil
        case let .incoming(mergeType):
            if maskMode, let backgroundNode = backgroundNode, backgroundNode.hasBubbleBackground(for: .incoming), !highlighted {
                image = nil
            } else {
                switch mergeType {
                case .None:
                    image = highlighted ? graphics.chatMessageBackgroundIncomingHighlightedImage : graphics.chatMessageBackgroundIncomingImage
                case let .Top(side):
                    if side {
                        image = highlighted ? graphics.chatMessageBackgroundIncomingMergedTopSideHighlightedImage : graphics.chatMessageBackgroundIncomingMergedTopSideImage
                    } else {
                        image = highlighted ? graphics.chatMessageBackgroundIncomingMergedTopHighlightedImage : graphics.chatMessageBackgroundIncomingMergedTopImage
                    }
                case .Bottom:
                    image = highlighted ? graphics.chatMessageBackgroundIncomingMergedBottomHighlightedImage : graphics.chatMessageBackgroundIncomingMergedBottomImage
                case .Both:
                    image = highlighted ? graphics.chatMessageBackgroundIncomingMergedBothHighlightedImage : graphics.chatMessageBackgroundIncomingMergedBothImage
                case .Side:
                    image = highlighted ? graphics.chatMessageBackgroundIncomingMergedSideHighlightedImage : graphics.chatMessageBackgroundIncomingMergedSideImage
                case .Extracted:
                    image = graphics.chatMessageBackgroundIncomingExtractedImage
                }
            }
        case let .outgoing(mergeType):
            if maskMode, let backgroundNode = backgroundNode, backgroundNode.hasBubbleBackground(for: .outgoing), !highlighted {
                image = nil
            } else {
                switch mergeType {
                case .None:
                    image = highlighted ? graphics.chatMessageBackgroundOutgoingHighlightedImage : graphics.chatMessageBackgroundOutgoingImage
                case let .Top(side):
                    if side {
                        image = highlighted ? graphics.chatMessageBackgroundOutgoingMergedTopSideHighlightedImage : graphics.chatMessageBackgroundOutgoingMergedTopSideImage
                    } else {
                        image = highlighted ? graphics.chatMessageBackgroundOutgoingMergedTopHighlightedImage : graphics.chatMessageBackgroundOutgoingMergedTopImage
                    }
                case .Bottom:
                    image = highlighted ? graphics.chatMessageBackgroundOutgoingMergedBottomHighlightedImage : graphics.chatMessageBackgroundOutgoingMergedBottomImage
                case .Both:
                    image = highlighted ? graphics.chatMessageBackgroundOutgoingMergedBothHighlightedImage : graphics.chatMessageBackgroundOutgoingMergedBothImage
                case .Side:
                    image = highlighted ? graphics.chatMessageBackgroundOutgoingMergedSideHighlightedImage : graphics.chatMessageBackgroundOutgoingMergedSideImage
                case .Extracted:
                    image = graphics.chatMessageBackgroundOutgoingExtractedImage
                }
            }
        }
        
        let outlineImage: UIImage?
        // GHOST: the bubble editor's outline and the rim of glass bubbles show on a plain-color background too (upstream: only over a wallpaper)
        if hasWallpaper || GGAppearanceSnapshot.current.bubbles?.drawsOutline == true {
            switch type {
            case .none:
                outlineImage = nil
            case let .incoming(mergeType):
                switch mergeType {
                case .None:
                    outlineImage = graphics.chatMessageBackgroundIncomingOutlineImage
                case let .Top(side):
                    if side {
                        outlineImage = graphics.chatMessageBackgroundIncomingMergedTopSideOutlineImage
                    } else {
                        outlineImage = graphics.chatMessageBackgroundIncomingMergedTopOutlineImage
                    }
                case .Bottom:
                    outlineImage = graphics.chatMessageBackgroundIncomingMergedBottomOutlineImage
                case .Both:
                    outlineImage = graphics.chatMessageBackgroundIncomingMergedBothOutlineImage
                case .Side:
                    outlineImage = graphics.chatMessageBackgroundIncomingMergedSideOutlineImage
                case .Extracted:
                    outlineImage = graphics.chatMessageBackgroundIncomingExtractedOutlineImage
                }
            case let .outgoing(mergeType):
                switch mergeType {
                case .None:
                    outlineImage = graphics.chatMessageBackgroundOutgoingOutlineImage
                case let .Top(side):
                    if side {
                        outlineImage = graphics.chatMessageBackgroundOutgoingMergedTopSideOutlineImage
                    } else {
                        outlineImage = graphics.chatMessageBackgroundOutgoingMergedTopOutlineImage
                    }
                case .Bottom:
                    outlineImage = graphics.chatMessageBackgroundOutgoingMergedBottomOutlineImage
                case .Both:
                    outlineImage = graphics.chatMessageBackgroundOutgoingMergedBothOutlineImage
                case .Side:
                    outlineImage = graphics.chatMessageBackgroundOutgoingMergedSideOutlineImage
                case .Extracted:
                    outlineImage = graphics.chatMessageBackgroundOutgoingExtractedOutlineImage
                }
            }
        } else {
            outlineImage = nil
        }
        
        if let previousType = previousType, previousType != .none, type == .none {
            if transition.isAnimated, let imageView = self.imageView {
                let tempLayer = CALayer()
                tempLayer.contents = imageView.layer.contents
                tempLayer.contentsScale = imageView.layer.contentsScale
                tempLayer.rasterizationScale = imageView.layer.rasterizationScale
                tempLayer.contentsGravity = imageView.layer.contentsGravity
                tempLayer.contentsCenter = imageView.layer.contentsCenter
                
                tempLayer.frame = imageView.frame
                self.layer.insertSublayer(tempLayer, above: imageView.layer)
                transition.updateAlpha(layer: tempLayer, alpha: 0.0, completion: { [weak tempLayer] _ in
                    tempLayer?.removeFromSuperlayer()
                })
            }
        } else if transition.isAnimated, let imageView = self.imageView {
            if let previousContents = imageView.layer.contents {
                if let image = image {
                    if (previousContents as AnyObject) !== image.cgImage {
                        imageView.layer.animate(from: previousContents as AnyObject, to: image.cgImage! as AnyObject, keyPath: "contents", timingFunction: CAMediaTimingFunctionName.easeInEaseOut.rawValue, duration: 0.42)
                    }
                } else {
                    let tempLayer = CALayer()
                    tempLayer.contents = imageView.layer.contents
                    tempLayer.contentsScale = imageView.layer.contentsScale
                    tempLayer.rasterizationScale = imageView.layer.rasterizationScale
                    tempLayer.contentsGravity = imageView.layer.contentsGravity
                    tempLayer.contentsCenter = imageView.layer.contentsCenter
                    tempLayer.compositingFilter = imageView.layer.compositingFilter
                    
                    tempLayer.frame = imageView.frame
                    
                    imageView.superview?.layer.insertSublayer(tempLayer, above: imageView.layer)
                    transition.updateAlpha(layer: tempLayer, alpha: 0.0, completion: { [weak tempLayer] _ in
                        tempLayer?.removeFromSuperlayer()
                    })
                }
            }
        }
        
        self.imageViewImage = image
        if let imageView = self.imageView {
            imageView.image = image
        }
        
        self.outlineImageNode.image = outlineImage
        self.ggUpdateGlass(size: nil, transition: .immediate) // GHOST: liquid-glass bubbles
    }

    public func animateFrom(sourceView: UIView, transition: CombinedTransition) {
        if transition.isAnimated {
            self.imageView?.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.1)
            self.outlineImageNode.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.1)
            
            let sourceViewFrame = sourceView.frame

            self.view.addSubview(sourceView)

            sourceView.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.15, removeOnCompletion: false, completion: { [weak sourceView] _ in
                sourceView?.removeFromSuperview()
            })

            if let imageView = self.imageView {
                transition.animateFrame(layer: imageView.layer, from: sourceView.frame)
                transition.updateFrame(layer: sourceView.layer, frame: CGRect(origin: imageView.frame.origin, size: CGSize(width: imageView.frame.width - 7.0, height: imageView.frame.height)))
            }
            transition.animateFrame(layer: self.outlineImageNode.layer, from: sourceViewFrame)
        }
    }
}

public final class ChatMessageShadowNode: ASDisplayNode {
    private let contentNode: ASImageNode
    private var graphics: PrincipalThemeEssentialGraphics?
    
    public override init() {
        self.contentNode = ASImageNode()
        self.contentNode.isLayerBacked = true
        self.contentNode.displaysAsynchronously = false
        self.contentNode.displayWithoutProcessing = true
        
        super.init()
        
        self.transform = CATransform3DMakeRotation(CGFloat.pi, 0.0, 0.0, 1.0)
        
        self.isLayerBacked = true
        
        self.addSubnode(self.contentNode)
    }
    
    public func setType(type: ChatMessageBackgroundType, hasWallpaper: Bool, graphics: PrincipalThemeEssentialGraphics) {
        let shadowImage: UIImage?
        
        if hasWallpaper {
            switch type {
            case .none:
                shadowImage = nil
            case let .incoming(mergeType):
                switch mergeType {
                case .None:
                    shadowImage = graphics.chatMessageBackgroundIncomingShadowImage
                case let .Top(side):
                    if side {
                        shadowImage = graphics.chatMessageBackgroundIncomingMergedTopSideShadowImage
                    } else {
                        shadowImage = graphics.chatMessageBackgroundIncomingMergedTopShadowImage
                    }
                case .Bottom:
                    shadowImage = graphics.chatMessageBackgroundIncomingMergedBottomShadowImage
                case .Both:
                    shadowImage = graphics.chatMessageBackgroundIncomingMergedBothShadowImage
                case .Side:
                    shadowImage = graphics.chatMessageBackgroundIncomingMergedSideShadowImage
                case .Extracted:
                    shadowImage = nil
                }
            case let .outgoing(mergeType):
                switch mergeType {
                case .None:
                    shadowImage = graphics.chatMessageBackgroundOutgoingShadowImage
                case let .Top(side):
                    if side {
                        shadowImage = graphics.chatMessageBackgroundOutgoingMergedTopSideShadowImage
                    } else {
                        shadowImage = graphics.chatMessageBackgroundOutgoingMergedTopShadowImage
                    }
                case .Bottom:
                    shadowImage = graphics.chatMessageBackgroundOutgoingMergedBottomShadowImage
                case .Both:
                    shadowImage = graphics.chatMessageBackgroundOutgoingMergedBothShadowImage
                case .Side:
                    shadowImage = graphics.chatMessageBackgroundOutgoingMergedSideShadowImage
                case .Extracted:
                    shadowImage = nil
                }
            }
        } else {
            shadowImage = nil
        }
        
        self.contentNode.image = shadowImage
    }
    
    public func updateLayout(backgroundFrame: CGRect, animator: ControlledTransitionAnimator) {
        animator.updateFrame(layer: self.contentNode.layer, frame: CGRect(origin: CGPoint(x: backgroundFrame.minX - 10.0, y: backgroundFrame.minY - 10.0), size: CGSize(width: backgroundFrame.width + 20.0, height: backgroundFrame.height + 20.0)), completion: nil)
    }
    
    public func updateLayout(backgroundFrame: CGRect, transition: ContainedViewLayoutTransition) {
        transition.updateFrame(layer: self.contentNode.layer, frame: CGRect(origin: CGPoint(x: backgroundFrame.minX - 10.0, y: backgroundFrame.minY - 10.0), size: CGSize(width: backgroundFrame.width + 20.0, height: backgroundFrame.height + 20.0)), completion: nil)
    }
}


private let maskInset: CGFloat = 1.0

public func bubbleMaskForType(_ type: ChatMessageBackgroundType, graphics: PrincipalThemeEssentialGraphics) -> UIImage? {
    let image: UIImage?
    switch type {
    case .none:
        image = nil
    case let .incoming(mergeType):
        switch mergeType {
        case .None:
            image = graphics.chatMessageBackgroundIncomingMaskImage
        case let .Top(side):
            if side {
                image = graphics.chatMessageBackgroundIncomingMergedTopSideMaskImage
            } else {
                image = graphics.chatMessageBackgroundIncomingMergedTopMaskImage
            }
        case .Bottom:
            image = graphics.chatMessageBackgroundIncomingMergedBottomMaskImage
        case .Both:
            image = graphics.chatMessageBackgroundIncomingMergedBothMaskImage
        case .Side:
            image = graphics.chatMessageBackgroundIncomingMergedSideMaskImage
        case .Extracted:
            image = graphics.chatMessageBackgroundIncomingExtractedMaskImage
        }
    case let .outgoing(mergeType):
        switch mergeType {
        case .None:
            image = graphics.chatMessageBackgroundOutgoingMaskImage
        case let .Top(side):
            if side {
                image = graphics.chatMessageBackgroundOutgoingMergedTopSideMaskImage
            } else {
                image = graphics.chatMessageBackgroundOutgoingMergedTopMaskImage
            }
        case .Bottom:
            image = graphics.chatMessageBackgroundOutgoingMergedBottomMaskImage
        case .Both:
            image = graphics.chatMessageBackgroundOutgoingMergedBothMaskImage
        case .Side:
            image = graphics.chatMessageBackgroundOutgoingMergedSideMaskImage
        case .Extracted:
            image = graphics.chatMessageBackgroundOutgoingExtractedMaskImage
        }
    }
    return image
}

/// A bubble background of one colour, in place of the wallpaper's: `ChatMessageBubbleBackdrop.solidFill`.
private final class SolidBubbleBackgroundNode: ASDisplayNode, WallpaperBubbleBackgroundNode {
    var implicitContentUpdate: Bool = true

    init(color: UIColor) {
        super.init()

        self.isLayerBacked = true
        self.backgroundColor = color
    }

    func reloadBindings() {
    }
}

public final class ChatMessageBubbleBackdrop: ASDisplayNode {
    public private(set) var backgroundContent: WallpaperBubbleBackgroundNode?

    /// One colour the bubble is painted in instead of the wallpaper's bubble background (its gradient, the wallpaper
    /// behind a translucent fill): the content's `ChatMessageBubbleContentProperties.bubbleFill`, sdk-v1 §5.1's rule
    /// for a message widget in a gradient bubble. Applied by the next `setType`; nil, the wallpaper's.
    public var solidFill: UIColor?
    
    private var currentType: ChatMessageBackgroundType?
    private var currentMaskMode: Bool?
    /// The wallpaper's `hasBubbleBackground` answer `backgroundContent` was built for.
    private var contentDrawsBubble: Bool?
    /// The `solidFill` `backgroundContent` was built for.
    private var contentSolidFill: UIColor?
    private var theme: ChatPresentationThemeData?
    private var essentialGraphics: PrincipalThemeEssentialGraphics?
    private weak var backgroundNode: WallpaperBackgroundNode?
    
    // Not a bare `UIImageView` any more: when the bubble is torn this view also carries the
    // `luminanceToAlpha` filter and the black bands. See `BubbleBackdropMaskView`.
    //
    // Still public — `ChatMessageInstantVideoBubbleContentNode` sets `overrideMask` and adds its
    // own round `BubbleMaskLayer` as a sublayer here. That keeps working: the extra layer lands
    // above the (now empty) shape image, and an instant-video bubble never carries unsupported
    // content, so it is never torn and never filtered.
    public var maskView: BubbleBackdropMaskView?
    private var fixedMaskMode: Bool?
    private var tearBands: [BubbleTearBand] = []

    
    public var overrideMask: Bool = false {
        didSet {
            self.maskView?.image = nil
        }
    }
    
    public var hasImage: Bool {
        return self.backgroundContent != nil
    }
    
    public override var frame: CGRect {
        didSet {
            if let maskView = self.maskView {
                let maskFrame = self.bounds.insetBy(dx: -maskInset, dy: -maskInset)
                if maskView.frame != maskFrame {
                    maskView.frame = maskFrame
                }
            }
            if let backgroundContent = self.backgroundContent {
                backgroundContent.frame = self.bounds
            }
        }
    }
    
    public override init() {
        super.init()
        
        self.clipsToBounds = true
    }
    
    public func setMaskMode(_ maskMode: Bool) {
        if let currentType = self.currentType, let theme = self.theme, let essentialGraphics = self.essentialGraphics, let backgroundNode = self.backgroundNode {
            self.setType(type: currentType, theme: theme, essentialGraphics: essentialGraphics, maskMode: maskMode, backgroundNode: backgroundNode)
        }
    }

    /// Cuts full-width bands out of the wallpaper backdrop. Bands are in this node's own
    /// coordinate space and must already have been through `resolveBubbleTearBands`.
    public func setTearBands(_ bands: [BubbleTearBand], animation: ListViewItemUpdateAnimation) {
        self.tearBands = bands
        self.updateTearBands(animation: animation)
    }

    private func updateTearBands(animation: ListViewItemUpdateAnimation) {
        guard let maskView = self.maskView else {
            return
        }
        // The mask sits at `bounds.insetBy(-maskInset, -maskInset)`, so its origin is a constant
        // (-1, -1) offset from the node's own space regardless of size.
        let maskOrigin = maskView.frame.origin
        maskView.update(
            bands: self.tearBands.map { $0.offsetBy(dx: -maskOrigin.x, dy: -maskOrigin.y) },
            tailInsets: BubbleTearTailInsets(type: self.currentType ?? .none),
            animation: animation
        )
    }
        
    public func setType(type: ChatMessageBackgroundType, theme: ChatPresentationThemeData, essentialGraphics: PrincipalThemeEssentialGraphics, maskMode inputMaskMode: Bool, backgroundNode: WallpaperBackgroundNode?) {
        let maskMode = self.fixedMaskMode ?? inputMaskMode

        var typeUpdated = false
        if self.currentType != type || self.theme != theme || self.currentMaskMode != maskMode || self.essentialGraphics !== essentialGraphics || self.backgroundNode !== backgroundNode {
            typeUpdated = self.currentType != type || self.theme != theme || self.currentMaskMode != maskMode || self.backgroundNode !== backgroundNode

            self.currentType = type
            self.theme = theme
            self.essentialGraphics = essentialGraphics
            self.backgroundNode = backgroundNode
            
            if maskMode != self.currentMaskMode {
                self.currentMaskMode = maskMode
                
                if maskMode {
                    let maskView: BubbleBackdropMaskView
                    if let current = self.maskView {
                        maskView = current
                    } else {
                        maskView = BubbleBackdropMaskView()
                        maskView.frame = self.bounds.insetBy(dx: -maskInset, dy: -maskInset)
                        self.maskView = maskView
                        self.view.mask = maskView
                    }
                } else {
                    if let _ = self.maskView {
                        self.view.mask = nil
                        self.maskView = nil
                    }
                }
            }

            if let backgroundContent = self.backgroundContent {
                backgroundContent.frame = self.bounds
            }

            if let maskView = self.maskView {
                maskView.image = self.overrideMask ? nil : bubbleMaskForType(type, graphics: essentialGraphics)
            }
            // A mask created or re-imaged just now has no bands yet.
            self.updateTearBands(animation: .None)
        }

        // Outside the block above on purpose: see `updateContent`.
        self.updateContent(type: type, backgroundNode: backgroundNode, typeUpdated: typeUpdated)
        // GHOST: bubble fill opacity of the bubble editor (appearance snapshot), after `updateContent` so a content
        // made just now gets it too; liquid-glass bubbles draw their body with real glass, not a wallpaper copy
        let ggBubbles = GGAppearanceSnapshot.current.bubbles
        self.backgroundContent?.alpha = ggBubbles?.isGlass == true ? 0.0 : CGFloat(ggBubbles?.backgroundAlpha ?? 1.0)
    }

    /// Runs on every pass, not only when the type changes, because `ChatMessageBackground.setType`
    /// re-asks `hasBubbleBackground` on every pass and drops its own image when the wallpaper says
    /// yes. If the answer flips after a bubble's first layout and only one of the two follows it,
    /// neither draws: the bubble's contents sit on the bare wallpaper.
    ///
    /// Internal for the tests; everything else goes through `setType`.
    func updateContent(type: ChatMessageBackgroundType, backgroundNode: WallpaperBackgroundNode?, typeUpdated: Bool) {
        let drawsBubble: Bool
        switch type {
        case .none:
            drawsBubble = false
        case .incoming:
            drawsBubble = backgroundNode?.hasBubbleBackground(for: .incoming) ?? false
        case .outgoing:
            drawsBubble = backgroundNode?.hasBubbleBackground(for: .outgoing) ?? false
        }
        let solidFill = self.solidFill
        if !typeUpdated && self.contentDrawsBubble == drawsBubble && self.contentSolidFill == solidFill {
            return
        }
        self.contentDrawsBubble = drawsBubble
        self.contentSolidFill = solidFill

        if let backgroundContent = self.backgroundContent {
            self.backgroundContent = nil
            backgroundContent.removeFromSupernode()
        }

        if let solidFill, type != .none {
            // In mask mode the bubble's mask shapes it, and `ChatMessageBackground` draws no image over it when the
            // wallpaper draws the bubble (a gradient fill's images are knocked out anyway); without mask mode (a plain
            // colour wallpaper) the knocked-out image frames it, as it frames the gradient.
            let backgroundContent = SolidBubbleBackgroundNode(color: solidFill)
            backgroundContent.frame = self.bounds
            self.backgroundContent = backgroundContent
            self.insertSubnode(backgroundContent, at: 0)
            return
        }

        switch type {
        case .none:
            break
        case .incoming:
            if let backgroundContent = backgroundNode?.makeBubbleBackground(for: .incoming) {
                backgroundContent.frame = self.bounds
                self.backgroundContent = backgroundContent
                self.insertSubnode(backgroundContent, at: 0)
            }
        case .outgoing:
            if let backgroundContent = backgroundNode?.makeBubbleBackground(for: .outgoing) {
                backgroundContent.frame = self.bounds
                self.backgroundContent = backgroundContent
                self.insertSubnode(backgroundContent, at: 0)
            }
        }
    }
        
    
    public func updateFrame(_ value: CGRect, animator: ControlledTransitionAnimator, completion: @escaping () -> Void = {}) {
        if let maskView = self.maskView {
            maskView.updateFrame(CGRect(origin: CGPoint(x: 0.0, y: 0.0), size: CGSize(width: value.size.width, height: value.size.height)).insetBy(dx: -maskInset, dy: -maskInset), animator: animator)
        }
        if let backgroundContent = self.backgroundContent {
            animator.updateFrame(layer: backgroundContent.layer, frame: CGRect(origin: CGPoint(x: 0.0, y: 0.0), size: CGSize(width: value.size.width, height: value.size.height)), completion: nil)
        }
        animator.updateFrame(layer: self.layer, frame: value, completion: { _ in
            completion()
        })
    }
    
    public func updateFrame(_ value: CGRect, transition: ContainedViewLayoutTransition, completion: @escaping () -> Void = {}) {
        if let maskView = self.maskView {
            maskView.updateFrame(CGRect(origin: CGPoint(x: 0.0, y: 0.0), size: CGSize(width: value.size.width, height: value.size.height)).insetBy(dx: -maskInset, dy: -maskInset), transition: transition)
        }
        if let backgroundContent = self.backgroundContent {
            transition.updateFrame(layer: backgroundContent.layer, frame: CGRect(origin: CGPoint(x: 0.0, y: 0.0), size: CGSize(width: value.size.width, height: value.size.height)))
        }
        transition.updateFrame(node: self, frame: value, completion: { _ in
            completion()
        })
    }

    public func updateFrame(_ value: CGRect, transition: CombinedTransition, completion: @escaping () -> Void = {}) {
        if let maskView = self.maskView {
            maskView.updateFrame(CGRect(origin: CGPoint(x: 0.0, y: 0.0), size: CGSize(width: value.size.width, height: value.size.height)).insetBy(dx: -maskInset, dy: -maskInset), transition: transition)
        }
        if let backgroundContent = self.backgroundContent {
            transition.updateFrame(layer: backgroundContent.layer, frame: CGRect(origin: CGPoint(x: 0.0, y: 0.0), size: CGSize(width: value.size.width, height: value.size.height)))
        }
        transition.updateFrame(layer: self.layer, frame: value, completion: { _ in
            completion()
        })
    }

    public func animateFrom(sourceView: UIView, transition: CombinedTransition) {
        if transition.isAnimated {
            let previousFrame = self.frame
            self.updateFrame(CGRect(origin: CGPoint(x: previousFrame.minX, y: sourceView.frame.minY), size: sourceView.frame.size), transition: .immediate)
            self.updateFrame(previousFrame, transition: transition)

            self.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.1)
        }
    }
}

// GHOST: liquid-glass bubbles — the merge type as the bubble images name their neighbours
private func ggBubbleNeighbors(_ mergeType: ChatMessageBackgroundMergeType) -> MessageBubbleImageNeighbors {
    switch mergeType {
    case .None:
        return .none
    case let .Top(side):
        return .top(side: side)
    case .Bottom:
        return .bottom
    case .Both:
        return .both
    case .Side:
        return .side
    case .Extracted:
        return .extracted
    }
}
