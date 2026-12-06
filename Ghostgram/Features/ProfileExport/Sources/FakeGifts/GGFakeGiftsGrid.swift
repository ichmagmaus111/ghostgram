import Foundation
import UIKit
import Display
import ComponentFlow
import TelegramCore
import TelegramPresentationData
import AccountContext
import GiftItemComponent

// Gift tiles as the profile's «Gifts» tab draws them (GiftItemComponent, glass style, profile mode,
// three in a row on a phone), in a plain scroll view. Only the visible tiles have views.

struct GGGiftGridItem {
    let id: String
    let subject: GiftItemComponent.Subject
    let peer: GiftItemComponent.Peer?
    let ribbon: GiftItemComponent.Ribbon?
    let isHidden: Bool
    let isPinned: Bool
    let action: () -> Void
}

final class GGGiftGridView: UIView, UIScrollViewDelegate {
    let scrollView = UIScrollView()
    private let emptyLabel = UILabel()
    private var items: [GGGiftGridItem] = []
    private var visible: [String: ComponentView<Empty>] = [:]
    private var context: AccountContext?
    private var presentationData: PresentationData?
    private var insets = UIEdgeInsets()
    private var footerHeight: CGFloat = 0.0
    /// Below the tiles (a button of the screen); laid out by the grid.
    var footerView: UIView? {
        didSet {
            oldValue?.removeFromSuperview()
            if let footerView = self.footerView {
                self.scrollView.addSubview(footerView)
            }
        }
    }
    /// The user scrolled close to the end (load the next page).
    var nearBottom: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.scrollView.alwaysBounceVertical = true
        self.scrollView.contentInsetAdjustmentBehavior = .never
        self.scrollView.delegate = self
        self.addSubview(self.scrollView)
        self.emptyLabel.numberOfLines = 0
        self.emptyLabel.textAlignment = .center
        self.emptyLabel.isHidden = true
        self.scrollView.addSubview(self.emptyLabel)
    }

    required init?(coder: NSCoder) {
        preconditionFailure()
    }

    func update(context: AccountContext, presentationData: PresentationData, items: [GGGiftGridItem], emptyText: String?, insets: UIEdgeInsets, footerHeight: CGFloat) {
        self.context = context
        self.presentationData = presentationData
        self.items = items
        self.insets = insets
        self.footerHeight = footerHeight
        self.emptyLabel.attributedText = NSAttributedString(string: emptyText ?? "", font: Font.regular(15.0), textColor: presentationData.theme.list.freeTextColor)
        self.emptyLabel.isHidden = !items.isEmpty || emptyText == nil
        self.layoutTiles()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if self.scrollView.frame != self.bounds {
            self.scrollView.frame = self.bounds
            self.layoutTiles()
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        self.updateVisibleTiles()
        let offset = scrollView.contentOffset.y + scrollView.bounds.height
        if scrollView.contentSize.height > 0.0 && offset > scrollView.contentSize.height - 600.0 {
            self.nearBottom?()
        }
    }

    private var itemsInRow: Int {
        let size = self.bounds.size
        if size.width > size.height || size.width > 480.0 {
            return 5
        }
        return 3
    }

    private func itemFrame(index: Int, itemSize: CGSize, spacing: CGFloat, sideInset: CGFloat) -> CGRect {
        let row = index / self.itemsInRow
        let column = index % self.itemsInRow
        return CGRect(x: sideInset + CGFloat(column) * (itemSize.width + spacing), y: self.insets.top + CGFloat(row) * (itemSize.height + spacing), width: itemSize.width, height: itemSize.height)
    }

    private var layoutMetrics: (itemSize: CGSize, spacing: CGFloat, sideInset: CGFloat) {
        let spacing: CGFloat = 10.0
        let sideInset: CGFloat = 16.0 + max(self.insets.left, self.insets.right)
        let count = CGFloat(self.itemsInRow)
        let width = max(10.0, floor((self.bounds.width - sideInset * 2.0 - spacing * (count - 1.0)) / count))
        return (CGSize(width: width, height: width), spacing, sideInset)
    }

    private func layoutTiles() {
        let bounds = self.bounds
        if bounds.width <= 0.0 {
            return
        }
        let metrics = self.layoutMetrics
        let rows = (self.items.count + self.itemsInRow - 1) / self.itemsInRow
        var contentHeight = self.insets.top + CGFloat(rows) * (metrics.itemSize.height + metrics.spacing)
        if !self.emptyLabel.isHidden {
            let size = self.emptyLabel.sizeThatFits(CGSize(width: bounds.width - 64.0, height: 400.0))
            self.emptyLabel.frame = CGRect(x: floor((bounds.width - size.width) / 2.0), y: self.insets.top + 40.0, width: size.width, height: size.height)
            contentHeight = self.emptyLabel.frame.maxY + 24.0
        }
        if let footerView = self.footerView {
            footerView.frame = CGRect(x: metrics.sideInset, y: contentHeight + 8.0, width: bounds.width - metrics.sideInset * 2.0, height: self.footerHeight)
            contentHeight = footerView.frame.maxY + 8.0
        }
        contentHeight += self.insets.bottom
        self.scrollView.contentSize = CGSize(width: bounds.width, height: contentHeight)
        self.scrollView.scrollIndicatorInsets = UIEdgeInsets(top: self.insets.top, left: 0.0, bottom: self.insets.bottom, right: 0.0)
        self.updateVisibleTiles(force: true)
    }

    private func updateVisibleTiles(force: Bool = false) {
        guard let context = self.context, let presentationData = self.presentationData else {
            return
        }
        let metrics = self.layoutMetrics
        let visibleBounds = self.scrollView.bounds.insetBy(dx: 0.0, dy: -200.0)
        var validIds = Set<String>()
        for (index, item) in self.items.enumerated() {
            let frame = self.itemFrame(index: index, itemSize: metrics.itemSize, spacing: metrics.spacing, sideInset: metrics.sideInset)
            if !visibleBounds.intersects(frame) {
                continue
            }
            validIds.insert(item.id)
            let componentView: ComponentView<Empty>
            var isNew = false
            if let current = self.visible[item.id] {
                componentView = current
            } else {
                componentView = ComponentView<Empty>()
                self.visible[item.id] = componentView
                isNew = true
            }
            if !isNew && !force {
                if let view = componentView.view, view.frame != frame {
                    view.frame = frame
                }
                continue
            }
            let action = item.action
            let _ = componentView.update(
                transition: .immediate,
                component: AnyComponent(GiftItemComponent(
                    context: context,
                    style: .glass,
                    theme: presentationData.theme,
                    strings: presentationData.strings,
                    peer: item.peer,
                    subject: item.subject,
                    ribbon: item.ribbon,
                    isHidden: item.isHidden,
                    isPinned: item.isPinned,
                    mode: .profile,
                    action: {
                        action()
                    }
                )),
                environment: {},
                containerSize: metrics.itemSize
            )
            if let view = componentView.view {
                if view.superview == nil {
                    self.scrollView.addSubview(view)
                }
                view.frame = frame
            }
        }
        for (id, componentView) in self.visible where !validIds.contains(id) {
            componentView.view?.removeFromSuperview()
            self.visible.removeValue(forKey: id)
        }
    }
}

extension GGGiftGridItem {
    /// A tile for a gift as the profile shows it: «#number» on the backdrop's colours for a
    /// collectible, «one of N» for a limited plain gift.
    static func ribbon(for gift: StarGift, presentationData: PresentationData) -> GiftItemComponent.Ribbon? {
        switch gift {
        case let .generic(generic):
            if let availability = generic.availability {
                return GiftItemComponent.Ribbon(text: presentationData.strings.PeerInfo_Gifts_OneOf(compactNumericCountString(Int(availability.total), decimalSeparator: presentationData.dateTimeFormat.decimalSeparator)).string, color: .blue)
            }
            return nil
        case let .unique(unique):
            var color: GiftItemComponent.Ribbon.Color = .blue
            for attribute in unique.attributes {
                if case let .backdrop(_, _, innerColor, outerColor, _, _, _) = attribute {
                    color = .custom(outerColor, innerColor)
                    break
                }
            }
            return GiftItemComponent.Ribbon(text: "#\(unique.number)", font: .monospaced, color: color)
        }
    }

    static func subject(for gift: StarGift) -> GiftItemComponent.Subject {
        switch gift {
        case let .generic(generic):
            return .starGift(gift: generic, price: "# \(generic.price)")
        case let .unique(unique):
            return .uniqueGift(gift: unique, price: nil)
        }
    }
}
