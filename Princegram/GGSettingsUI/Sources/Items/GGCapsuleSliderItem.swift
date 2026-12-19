import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramPresentationData
import TelegramUIPreferences
import UIKitRuntimeUtils
import ItemListUI

/// A `.slider` row drawn as a capsule with an icon at each end (`GGMenuRowStyle.CapsuleSlider`,
/// OWN1108): the system slider inside it, with tick marks on iOS 26+ for short scales. Above the
/// capsule — the title and the value, unless the style hides them; a row that is alone in its section
/// with no title is the capsule itself, without a card around it (as on the owner's reference).
/// `updated` fires on every tick (previews only), `committed` once on release (the write); while the
/// finger is down, values coming back from the list are ignored, so the thumb never jumps back.
///
/// The slider only draws: the capsule takes the touches itself (a horizontal pan and a tap, 2026-11-09).
/// On 13.2 the sliders stopped moving at all: the list's scroller cancels the touches of any view
/// (`ListViewScroller.touchesShouldCancel` is always true) and lets a control keep them only while it
/// reports `isTracking` from its hit view, which the iOS 26+ `UISlider` (gesture-driven, its hit view is
/// not the control) does not. The capsule's pan goes first: the list's pans wait for it to fail, and it
/// fails at once on a vertical swipe, so the list still scrolls from the capsule.
final class GGCapsuleSliderItem: ListViewItem, ItemListItem {
    let theme: PresentationTheme
    let fontSize: PresentationFontSize
    let title: String
    let value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: (Double) -> String
    let style: GGMenuRowStyle.CapsuleSlider
    let enabled: Bool
    let sectionId: ItemListSectionId
    let tag: ItemListItemTag?
    let updated: (Double) -> Void
    let committed: (Double) -> Void

    init(theme: PresentationTheme, fontSize: PresentationFontSize, title: String, value: Double, range: ClosedRange<Double>, step: Double, format: @escaping (Double) -> String, style: GGMenuRowStyle.CapsuleSlider, enabled: Bool, sectionId: ItemListSectionId, tag: ItemListItemTag?, updated: @escaping (Double) -> Void, committed: @escaping (Double) -> Void) {
        self.theme = theme
        self.fontSize = fontSize
        self.title = title
        self.value = value
        self.range = range
        self.step = step
        self.format = format
        self.style = style
        self.enabled = enabled
        self.sectionId = sectionId
        self.tag = tag
        self.updated = updated
        self.committed = committed
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        async {
            let node = GGCapsuleSliderItemNode()
            let (layout, apply) = node.asyncLayout()(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))

            node.contentSize = layout.contentSize
            node.insets = layout.insets

            Queue.mainQueue().async {
                completion(node, {
                    return (nil, { _ in apply() })
                })
            }
        }
    }

    func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            guard let nodeValue = node() as? GGCapsuleSliderItemNode else {
                return
            }
            let makeLayout = nodeValue.asyncLayout()
            async {
                let (layout, apply) = makeLayout(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))
                Queue.mainQueue().async {
                    completion(layout, { _ in
                        apply()
                    })
                }
            }
        }
    }
}

/// The slider runs over 0…1; the row's range and step are applied here.
private struct GGCapsuleSliderMapping {
    let lower: Double
    let upper: Double
    let step: Double

    func sliderValue(_ value: Double) -> Float {
        let span = self.upper - self.lower
        if span <= 0.0 {
            return 0.0
        }
        return Float((min(self.upper, max(self.lower, value)) - self.lower) / span)
    }

    func value(_ sliderValue: Float) -> Double {
        var value = self.lower + Double(sliderValue) * (self.upper - self.lower)
        if self.step > 0.0 {
            value = self.lower + ((value - self.lower) / self.step).rounded() * self.step
        }
        return min(self.upper, max(self.lower, value))
    }

    /// Tick marks only for short scales (as the plain slider row); long scales snap in `value(_:)`.
    var ticksCount: Int {
        guard self.step > 0.0 else {
            return 0
        }
        let count = Int(((self.upper - self.lower) / self.step).rounded()) + 1
        return count <= 11 ? count : 0
    }
}

private let ggCapsuleHeight: CGFloat = 48.0
private let ggCapsuleStandaloneHeight: CGFloat = 56.0
private let ggCapsuleSideInset: CGFloat = 16.0
private let ggCapsuleTitleTop: CGFloat = 11.0
private let ggCapsuleTopWithTitle: CGFloat = 41.0
private let ggCapsuleTopWithoutTitle: CGFloat = 8.0
private let ggCapsuleBottom: CGFloat = 10.0
private let ggCapsuleIconSize: CGFloat = 24.0
private let ggCapsuleIconInset: CGFloat = 14.0
private let ggCapsuleSliderSpacing: CGFloat = 10.0

/// The capsule's recognizers ask the node through this (an `ASDisplayNode` answers
/// `gestureRecognizerShouldBegin:` for its own view itself, so the node is not the delegate).
private final class GGCapsuleGestureDelegate: NSObject, UIGestureRecognizerDelegate {
    var shouldBegin: ((UIGestureRecognizer) -> Bool)?
    var shouldBeRequiredToFail: ((UIGestureRecognizer, UIGestureRecognizer) -> Bool)?

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        return self.shouldBegin?(gestureRecognizer) ?? true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        return self.shouldBeRequiredToFail?(gestureRecognizer, otherGestureRecognizer) ?? false
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        return false
    }
}

private final class GGCapsuleSliderItemNode: ListViewItemNode, ItemListItemNode {
    private let chrome = GGBlockChrome()
    private let titleNode: TextNode
    private let valueNode: ImmediateTextNode
    // UIKit views are made on the main thread (`didLoad`): the node itself may be made off main.
    private var capsuleView: UIView?
    private var leftIconView: UIImageView?
    private var rightIconView: UIImageView?
    private var slider: UISlider?
    private var panRecognizer: UIPanGestureRecognizer?
    private var tapRecognizer: UITapGestureRecognizer?
    private let gestureDelegate = GGCapsuleGestureDelegate()

    private var item: GGCapsuleSliderItem?
    private var layoutParams: ListViewItemLayoutParams?
    private var capsuleFrame = CGRect()
    private var isStandalone = false
    private var isInteracting = false
    private var currentValue: Double = 0.0
    private var appliedTicksCount: Int?

    var tag: ItemListItemTag? {
        return self.item?.tag
    }

    init() {
        self.titleNode = TextNode()
        self.titleNode.isUserInteractionEnabled = false
        self.titleNode.displaysAsynchronously = false

        self.valueNode = ImmediateTextNode()
        self.valueNode.isUserInteractionEnabled = false
        self.valueNode.displaysAsynchronously = false

        super.init(layerBacked: false)

        self.addSubnode(self.titleNode)
        self.addSubnode(self.valueNode)
    }

    override func didLoad() {
        super.didLoad()

        let capsuleView = UIView()
        capsuleView.clipsToBounds = true
        self.view.addSubview(capsuleView)
        self.capsuleView = capsuleView

        let leftIconView = UIImageView()
        leftIconView.contentMode = .center
        capsuleView.addSubview(leftIconView)
        self.leftIconView = leftIconView

        let rightIconView = UIImageView()
        rightIconView.contentMode = .center
        capsuleView.addSubview(rightIconView)
        self.rightIconView = rightIconView

        let slider = UISlider()
        slider.minimumValue = 0.0
        slider.maximumValue = 1.0
        slider.isContinuous = true
        // Drawn only: the capsule's recognizers move it. VoiceOver still adjusts it (`.valueChanged`).
        slider.isUserInteractionEnabled = false
        slider.addTarget(self, action: #selector(self.sliderValueChanged), for: .valueChanged)
        capsuleView.addSubview(slider)
        self.slider = slider

        capsuleView.disablesInteractiveTransitionGestureRecognizer = true
        self.gestureDelegate.shouldBegin = { [weak self] recognizer in
            return self?.capsuleRecognizerShouldBegin(recognizer) ?? false
        }
        self.gestureDelegate.shouldBeRequiredToFail = { [weak self] recognizer, other in
            return self?.capsuleRecognizer(recognizer, isRequiredToFailBy: other) ?? false
        }
        let panRecognizer = UIPanGestureRecognizer(target: self, action: #selector(self.capsulePan(_:)))
        panRecognizer.delegate = self.gestureDelegate
        panRecognizer.maximumNumberOfTouches = 1
        capsuleView.addGestureRecognizer(panRecognizer)
        self.panRecognizer = panRecognizer
        let tapRecognizer = UITapGestureRecognizer(target: self, action: #selector(self.capsuleTap(_:)))
        tapRecognizer.delegate = self.gestureDelegate
        capsuleView.addGestureRecognizer(tapRecognizer)
        self.tapRecognizer = tapRecognizer

        if let item = self.item, let params = self.layoutParams {
            self.applyViews(item: item, params: params)
        }
    }

    func asyncLayout() -> (_ item: GGCapsuleSliderItem, _ params: ListViewItemLayoutParams, _ neighbors: ItemListNeighbors) -> (ListViewItemNodeLayout, () -> Void) {
        let makeTitleLayout = TextNode.asyncLayout(self.titleNode)

        return { [weak self] item, params, neighbors in
            // Rows of the same card (a header or a footer of the section is `alwaysPlain`: not a card row).
            var hasNeighborsInSection = false
            if case .sameSection(false) = neighbors.top {
                hasNeighborsInSection = true
            }
            if case .sameSection(false) = neighbors.bottom {
                hasNeighborsInSection = true
            }
            let isStandalone = item.style.hidesTitle && !hasNeighborsInSection

            let titleFont = Font.regular(item.fontSize.itemListBaseFontSize)
            let titleColor = item.enabled ? item.theme.list.itemPrimaryTextColor : item.theme.list.itemDisabledTextColor
            let (titleLayout, titleApply) = makeTitleLayout(TextNodeLayoutArguments(attributedString: NSAttributedString(string: item.style.hidesTitle ? "" : item.title, font: titleFont, textColor: titleColor), backgroundColor: nil, maximumNumberOfLines: 1, truncationType: .end, constrainedSize: CGSize(width: max(1.0, params.width - params.leftInset - params.rightInset - 120.0), height: CGFloat.greatestFiniteMagnitude), alignment: .natural, cutout: nil, insets: UIEdgeInsets()))

            let capsuleTop: CGFloat
            let capsuleHeight: CGFloat
            let contentHeight: CGFloat
            if isStandalone {
                capsuleTop = 0.0
                capsuleHeight = ggCapsuleStandaloneHeight
                contentHeight = ggCapsuleStandaloneHeight
            } else {
                capsuleTop = item.style.hidesTitle ? ggCapsuleTopWithoutTitle : ggCapsuleTopWithTitle
                capsuleHeight = ggCapsuleHeight
                contentHeight = capsuleTop + ggCapsuleHeight + ggCapsuleBottom
            }
            let capsuleFrame = CGRect(x: params.leftInset + ggCapsuleSideInset, y: capsuleTop, width: max(1.0, params.width - params.leftInset - params.rightInset - ggCapsuleSideInset * 2.0), height: capsuleHeight)

            let contentSize = CGSize(width: params.width, height: contentHeight)
            let insets = itemListNeighborsGroupedInsets(neighbors, params)
            let layout = ListViewItemNodeLayout(contentSize: contentSize, insets: insets)

            return (layout, {
                guard let strongSelf = self else {
                    return
                }
                strongSelf.item = item
                strongSelf.layoutParams = params
                strongSelf.capsuleFrame = capsuleFrame
                strongSelf.isStandalone = isStandalone
                if !strongSelf.isInteracting {
                    strongSelf.currentValue = item.value
                }

                if isStandalone {
                    // The capsule is the block: no card, no separators around it.
                    strongSelf.chrome.backgroundNode.removeFromSupernode()
                    strongSelf.chrome.topStripeNode.removeFromSupernode()
                    strongSelf.chrome.bottomStripeNode.removeFromSupernode()
                    strongSelf.chrome.maskNode.removeFromSupernode()
                } else {
                    strongSelf.chrome.apply(to: strongSelf, theme: item.theme, params: params, neighbors: neighbors, contentSize: contentSize, insets: insets, drawsBackground: true)
                }

                let _ = titleApply()
                strongSelf.titleNode.isHidden = item.style.hidesTitle
                strongSelf.titleNode.frame = CGRect(origin: CGPoint(x: params.leftInset + 16.0, y: ggCapsuleTitleTop), size: titleLayout.size)

                strongSelf.updateValueText(item: item, params: params)
                strongSelf.applyViews(item: item, params: params)
            })
        }
    }

    private func updateValueText(item: GGCapsuleSliderItem, params: ListViewItemLayoutParams) {
        self.valueNode.isHidden = item.style.hidesTitle
        if item.style.hidesTitle {
            return
        }
        let font = Font.regular(item.fontSize.itemListBaseFontSize)
        self.valueNode.attributedText = NSAttributedString(string: item.format(self.currentValue), font: font, textColor: item.theme.list.itemSecondaryTextColor)
        let size = self.valueNode.updateLayout(CGSize(width: params.width / 2.0, height: 40.0))
        self.valueNode.frame = CGRect(origin: CGPoint(x: params.width - params.rightInset - 16.0 - size.width, y: ggCapsuleTitleTop), size: size)
    }

    /// The capsule, the icons and the slider (main thread, once the views exist).
    private func applyViews(item: GGCapsuleSliderItem, params: ListViewItemLayoutParams) {
        guard let capsuleView = self.capsuleView, let leftIconView = self.leftIconView, let rightIconView = self.rightIconView, let slider = self.slider else {
            return
        }
        let theme = item.theme
        capsuleView.frame = self.capsuleFrame
        capsuleView.layer.cornerRadius = self.capsuleFrame.height / 2.0
        if self.isStandalone {
            capsuleView.backgroundColor = theme.list.itemBlocksBackgroundColor
        } else {
            capsuleView.backgroundColor = ggPreviewBackgroundColor(theme: theme)
        }

        let iconColor = item.enabled ? theme.list.itemSecondaryTextColor : theme.list.itemDisabledTextColor
        leftIconView.image = ggMenuIcon(item.style.leftIcon, color: iconColor)
        rightIconView.image = ggMenuIcon(item.style.rightIcon, color: iconColor)
        let iconY = floor((self.capsuleFrame.height - ggCapsuleIconSize) / 2.0)
        leftIconView.frame = CGRect(x: ggCapsuleIconInset, y: iconY, width: ggCapsuleIconSize, height: ggCapsuleIconSize)
        rightIconView.frame = CGRect(x: self.capsuleFrame.width - ggCapsuleIconInset - ggCapsuleIconSize, y: iconY, width: ggCapsuleIconSize, height: ggCapsuleIconSize)

        let sliderMinX = leftIconView.frame.maxX + ggCapsuleSliderSpacing
        let sliderWidth = max(1.0, rightIconView.frame.minX - ggCapsuleSliderSpacing - sliderMinX)
        slider.frame = CGRect(x: sliderMinX, y: floor((self.capsuleFrame.height - 44.0) / 2.0), width: sliderWidth, height: 44.0)
        slider.minimumTrackTintColor = theme.list.itemAccentColor
        slider.maximumTrackTintColor = theme.list.itemSwitchColors.frameColor
        slider.isEnabled = item.enabled
        slider.accessibilityLabel = item.title
        self.panRecognizer?.isEnabled = item.enabled
        self.tapRecognizer?.isEnabled = item.enabled

        let mapping = GGCapsuleSliderMapping(lower: item.range.lowerBound, upper: item.range.upperBound, step: item.step)
        let ticksCount = mapping.ticksCount
        if self.appliedTicksCount != ticksCount {
            self.appliedTicksCount = ticksCount
            if #available(iOS 26.0, *) {
                if ticksCount >= 2 {
                    slider.trackConfiguration = UISlider.TrackConfiguration(allowsTickValuesOnly: true, numberOfTicks: ticksCount)
                } else {
                    slider.trackConfiguration = nil
                }
            }
        }
        if !self.isInteracting {
            slider.value = mapping.sliderValue(item.value)
        }
    }

    // MARK: Touches (the capsule's own recognizers)

    /// The slider's 0…1 value under `point` (capsule coordinates): the thumb's centre follows the finger.
    private func sliderFraction(at point: CGPoint) -> Float? {
        guard let slider = self.slider, let capsuleView = self.capsuleView else {
            return nil
        }
        let local = capsuleView.convert(point, to: slider)
        let trackRect = slider.trackRect(forBounds: slider.bounds)
        let minThumb = slider.thumbRect(forBounds: slider.bounds, trackRect: trackRect, value: 0.0)
        let maxThumb = slider.thumbRect(forBounds: slider.bounds, trackRect: trackRect, value: 1.0)
        let span = maxThumb.midX - minThumb.midX
        if span <= 1.0 {
            return nil
        }
        return Float(min(1.0, max(0.0, (local.x - minThumb.midX) / span)))
    }

    /// Moves the thumb to `fraction` (snapped to the row's step) and tells the previews; `commit` writes it.
    private func setSliderFraction(_ fraction: Float, commit: Bool, animated: Bool) {
        guard let slider = self.slider, let item = self.item, let params = self.layoutParams else {
            return
        }
        let mapping = GGCapsuleSliderMapping(lower: item.range.lowerBound, upper: item.range.upperBound, step: item.step)
        let value = mapping.value(fraction)
        let snapped = mapping.sliderValue(value)
        if animated {
            UIView.animate(withDuration: 0.2, animations: {
                slider.setValue(snapped, animated: true)
            })
        } else {
            // Long scales follow the finger smoothly; short ones (with ticks) jump from tick to tick.
            slider.value = mapping.ticksCount >= 2 ? snapped : fraction
        }
        if value != self.currentValue {
            self.currentValue = value
            self.updateValueText(item: item, params: params)
            item.updated(value)
        }
        if commit {
            slider.value = snapped
            item.committed(value)
        }
    }

    @objc private func capsulePan(_ recognizer: UIPanGestureRecognizer) {
        guard let capsuleView = self.capsuleView else {
            return
        }
        switch recognizer.state {
        case .began:
            self.isInteracting = true
            if let fraction = self.sliderFraction(at: recognizer.location(in: capsuleView)) {
                self.setSliderFraction(fraction, commit: false, animated: false)
            }
        case .changed:
            if let fraction = self.sliderFraction(at: recognizer.location(in: capsuleView)) {
                self.setSliderFraction(fraction, commit: false, animated: false)
            }
        case .ended, .cancelled, .failed:
            guard self.isInteracting else {
                return
            }
            self.isInteracting = false
            let fraction = self.sliderFraction(at: recognizer.location(in: capsuleView)) ?? self.slider?.value ?? 0.0
            // A cancelled drag keeps where the thumb is; it is written either way (as UISlider does).
            self.setSliderFraction(recognizer.state == .ended ? fraction : (self.slider?.value ?? fraction), commit: true, animated: false)
        default:
            break
        }
    }

    @objc private func capsuleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended, let capsuleView = self.capsuleView, !self.isInteracting else {
            return
        }
        let point = recognizer.location(in: capsuleView)
        if let leftIconView = self.leftIconView, leftIconView.frame.insetBy(dx: -8.0, dy: -8.0).contains(point), let item = self.item {
            // The icons step the value, as on the reference.
            let mapping = GGCapsuleSliderMapping(lower: item.range.lowerBound, upper: item.range.upperBound, step: item.step)
            let step = item.step > 0.0 ? item.step : (item.range.upperBound - item.range.lowerBound) / 20.0
            self.setSliderFraction(mapping.sliderValue(self.currentValue - step), commit: true, animated: true)
            return
        }
        if let rightIconView = self.rightIconView, rightIconView.frame.insetBy(dx: -8.0, dy: -8.0).contains(point), let item = self.item {
            let mapping = GGCapsuleSliderMapping(lower: item.range.lowerBound, upper: item.range.upperBound, step: item.step)
            let step = item.step > 0.0 ? item.step : (item.range.upperBound - item.range.lowerBound) / 20.0
            self.setSliderFraction(mapping.sliderValue(self.currentValue + step), commit: true, animated: true)
            return
        }
        if let fraction = self.sliderFraction(at: point) {
            self.setSliderFraction(fraction, commit: true, animated: true)
        }
    }

    private func capsuleRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let item = self.item, item.enabled else {
            return false
        }
        if let pan = gestureRecognizer as? UIPanGestureRecognizer, pan === self.panRecognizer {
            // Sideways is the slider's; up and down is the list's.
            let velocity = pan.velocity(in: pan.view)
            let translation = pan.translation(in: pan.view)
            let dx = abs(translation.x) > 0.5 ? abs(translation.x) : abs(velocity.x)
            let dy = abs(translation.x) > 0.5 ? abs(translation.y) : abs(velocity.y)
            return dx >= dy
        }
        return true
    }

    private func capsuleRecognizer(_ gestureRecognizer: UIGestureRecognizer, isRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        // The list's scroll pan, its tracking pan and the back swipe wait until the capsule's pan has failed.
        guard gestureRecognizer === self.panRecognizer, otherGestureRecognizer is UIPanGestureRecognizer, let otherView = otherGestureRecognizer.view, let capsuleView = self.capsuleView else {
            return false
        }
        return otherView !== capsuleView && capsuleView.isDescendant(of: otherView)
    }

    /// VoiceOver's increment / decrement (the slider is not touched directly any more).
    @objc private func sliderValueChanged() {
        guard let slider = self.slider, let item = self.item, let params = self.layoutParams, !self.isInteracting else {
            return
        }
        let mapping = GGCapsuleSliderMapping(lower: item.range.lowerBound, upper: item.range.upperBound, step: item.step)
        let value = mapping.value(slider.value)
        if value == self.currentValue {
            return
        }
        self.currentValue = value
        self.updateValueText(item: item, params: params)
        item.updated(value)
        item.committed(value)
    }

    override func animateInsertion(_ currentTimestamp: Double, duration: Double, options: ListViewItemAnimationOptions) {
        self.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.4)
    }

    override func animateRemoved(_ currentTimestamp: Double, duration: Double) {
        self.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.15, removeOnCompletion: false)
    }
}
