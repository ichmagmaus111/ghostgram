import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import HeaderPanelContainerComponent
import ComponentFlow
import GlassBackgroundComponent
import RadialStatusNode
import GGCore
import GGHooks

/// A container that only takes touches inside its subviews.
private final class GGTikTokPassThroughNode: ASDisplayNode {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let result = super.hitTest(point, with: event)
        if result === self.view {
            return nil
        }
        return result
    }
}

/// The panel under the chat's pinned panel, in Telegram's download look (owner 2026-11-09: «статус загрузки
/// ближе к тг»): a glass capsule with Telegram's own round status (`RadialStatusNode`: the progress ring with
/// ✕ — a tap cancels —, a check when done, the download arrow to try again), «TikTok · @author» and what is
/// happening («Скачивание · 2,3 МБ из 5,1 МБ»); «Отправить» when the post is downloaded but not sent,
/// «Повторить» when it failed; × removes it. The newest job of this chat.
final class GGTikTokStrip: GGChatOverlay {
    let node: ASDisplayNode
    let placement: GGChatOverlayPlacement = .aboveHistory

    private let context: AccountContext
    private let peerId: EnginePeer.Id?
    private let threadId: Int64?
    private let stripView = GGTikTokStripView()
    private let disposable = MetaDisposable()
    private var snapshots: [GGTikTokJobSnapshot] = []
    private var lastLayout: (bounds: CGRect, insets: UIEdgeInsets)?
    private var isRepositionScheduled = false

    init(screen: GGChatScreen) {
        self.context = screen.context
        self.peerId = screen.chatLocation.peerId
        self.threadId = screen.chatLocation.threadId
        self.node = GGTikTokPassThroughNode()
        self.node.view.addSubview(self.stripView)
        // Never `alpha` on the strip itself: an ancestor of live glass faded through `alpha` (and brought back
        // through its layer) leaves the glass off for good — the first build of this panel had no background.
        self.stripView.isHidden = true
        self.stripView.actionPressed = { [weak self] in
            self?.performAction()
        }
        self.stripView.closePressed = { [weak self] in
            guard let self, let job = self.current else {
                return
            }
            GGTikTokDownloads.shared.dismiss(id: job.id)
        }
        self.stripView.statusPressed = { [weak self] in
            guard let self, let job = self.current else {
                return
            }
            switch job.state {
            case .resolving, .downloading, .saving:
                GGTikTokDownloads.shared.cancel(id: job.id)
            case .failed:
                GGTikTokDownloads.shared.retry(id: job.id)
            case .done:
                break
            }
        }

        self.disposable.set((combineLatest(GGTikTokDownloads.shared.snapshots, GGTikTokSettings.isEnabled.signal)
        |> deliverOnMainQueue).start(next: { [weak self] snapshots, enabled in
            guard let self else {
                return
            }
            self.snapshots = enabled ? snapshots : []
            self.refresh(animated: true)
        }))
    }

    deinit {
        self.disposable.dispose()
    }

    /// The newest job of this chat; jobs that know no chat show in any chat.
    private var current: GGTikTokJobSnapshot? {
        let own = self.snapshots.filter { $0.peerId == nil || $0.peerId == self.peerId }
        return own.last
    }

    private func refresh(animated: Bool) {
        let presentationData = self.context.sharedContext.currentPresentationData.with { $0 }
        guard let job = self.current else {
            self.stripView.setShown(false, animated: animated, completion: { [weak self] in
                if self?.current == nil {
                    self?.stripView.isHidden = true
                }
            })
            return
        }
        let otherCount = self.snapshots.filter { $0.peerId == nil || $0.peerId == self.peerId }.count - 1
        var title = GGStrings.TikTok.Strip.title
        if let author = job.author, !author.isEmpty {
            title += " · " + (author.hasPrefix("@") ? author : "@" + author)
        }
        if otherCount > 0 {
            title += " · +\(otherCount)"
        }
        let subtitle: String
        let status: GGTikTokStripView.Status
        var action: String?
        var isError = false
        switch job.state {
        case .resolving:
            subtitle = GGStrings.TikTok.Strip.resolving
            status = .progress(nil)
        case let .downloading(value):
            if job.isPhotos && job.fileCount > 1 {
                subtitle = GGStrings.TikTok.Strip.downloadingPhotos(current: "\(max(1, job.currentPhoto))", total: "\(job.fileCount)")
            } else if job.totalBytes > 0 {
                subtitle = GGStrings.TikTok.Strip.downloadingBytes(done: GGTikTokStrip.bytes(job.downloadedBytes), total: GGTikTokStrip.bytes(job.totalBytes))
            } else if job.downloadedBytes > 0 {
                subtitle = GGStrings.TikTok.Strip.downloadingSize(done: GGTikTokStrip.bytes(job.downloadedBytes))
            } else {
                subtitle = GGStrings.TikTok.Strip.downloading(percent: "\(Int((value * 100.0).rounded()))")
            }
            status = .progress(value)
        case .saving:
            subtitle = GGStrings.TikTok.Strip.saving
            status = .progress(nil)
        case let .done(savedToPhotos):
            status = .done
            if job.isSent {
                subtitle = savedToPhotos ? GGStrings.TikTok.Strip.sentAndSaved : GGStrings.TikTok.Strip.sent
            } else {
                if savedToPhotos {
                    subtitle = GGStrings.TikTok.Strip.saved
                } else {
                    subtitle = job.savesToPhotos ? GGStrings.TikTok.Strip.photosUnavailable : GGStrings.TikTok.Strip.downloaded
                }
                if self.peerId != nil {
                    action = GGStrings.TikTok.Strip.sendHere
                }
            }
        case let .failed(error):
            subtitle = job.sentLinkInstead ? GGStrings.TikTok.Strip.sentLinkInstead(error: GGTikTokStrip.errorText(error)) : GGTikTokStrip.errorText(error)
            status = .failed
            action = GGStrings.TikTok.Strip.retry
            isError = true
        }
        self.stripView.update(title: title, subtitle: subtitle, status: status, action: action, isError: isError, theme: presentationData.theme)
        if self.stripView.isHidden {
            self.stripView.isHidden = false
        }
        self.stripView.setShown(true, animated: animated, completion: {})
        if let lastLayout = self.lastLayout {
            self.updateLayout(bounds: lastLayout.bounds, insets: lastLayout.insets, transition: .immediate)
        }
    }

    /// «2,3 МБ», as the system writes file sizes in the user's locale.
    static func bytes(_ value: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        return formatter.string(fromByteCount: max(0, value))
    }

    static func errorText(_ error: GGTikTokError) -> String {
        switch error {
        case .badLink:
            return GGStrings.TikTok.Error.badLink
        case .unavailable:
            return GGStrings.TikTok.Error.unavailable
        case .parse:
            return GGStrings.TikTok.Error.parse
        case let .http(code):
            return GGStrings.TikTok.Error.http(code: "\(code)")
        case .network:
            return GGStrings.TikTok.Error.network
        case .proxy:
            return GGStrings.TikTok.Error.proxy
        case .tooLarge:
            return GGStrings.TikTok.Error.tooLarge
        case .cancelled:
            return GGStrings.TikTok.Error.cancelled
        }
    }

    private func performAction() {
        guard let job = self.current else {
            return
        }
        switch job.state {
        case .failed:
            GGTikTokDownloads.shared.retry(id: job.id)
        case .done:
            guard let peerId = self.peerId, !job.isSent else {
                return
            }
            GGTikTokDownloads.shared.send(id: job.id, context: self.context, peerId: peerId, threadId: self.threadId)
        default:
            break
        }
    }

    func updateLayout(bounds: CGRect, insets: UIEdgeInsets, transition: ContainedViewLayoutTransition) {
        self.lastLayout = (bounds, insets)
        self.place(transition: transition)
        // The pinned panel is laid out later in the same pass: look again once it has its frame.
        if !self.isRepositionScheduled {
            self.isRepositionScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else {
                    return
                }
                self.isRepositionScheduled = false
                self.place(transition: .immediate)
            }
        }
    }

    private func place(transition: ContainedViewLayoutTransition) {
        guard let (bounds, insets) = self.lastLayout else {
            return
        }
        if self.stripView.isHidden {
            return
        }
        var top = insets.top + 6.0
        if let panelsBottom = self.headerPanelsBottom() {
            top = max(top, panelsBottom + 6.0)
        }
        let width = min(bounds.width - 16.0 - insets.left - insets.right, 480.0)
        let height = self.stripView.preferredHeight
        let frame = CGRect(x: floor((bounds.width - width) / 2.0), y: top, width: width, height: height)
        transition.updateFrame(view: self.stripView, frame: frame)
        self.stripView.layoutContent()
    }

    /// The bottom of the panels under the navigation bar (pinned message, translation, fee…), in this
    /// node's coordinates. They live in a sibling container of the history (ChatControllerNode's
    /// `floatingTopicsPanelContainer`), so only two levels are looked at.
    private func headerPanelsBottom() -> CGFloat? {
        guard let container = self.node.view.superview else {
            return nil
        }
        var bottom: CGFloat?
        for sibling in container.subviews where sibling !== self.node.view {
            for view in sibling.subviews {
                guard let panels = view as? HeaderPanelContainerComponent.View, !panels.isHidden, panels.alpha > 0.01, panels.bounds.height > 1.0 else {
                    continue
                }
                let frame = panels.convert(panels.bounds, to: self.node.view)
                bottom = max(bottom ?? frame.maxY, frame.maxY)
            }
        }
        return bottom
    }
}

private final class GGTikTokStripView: UIView {
    enum Status: Equatable {
        /// nil: not known yet (the ring spins).
        case progress(Double?)
        case done
        case failed
    }

    /// Telegram's glass (the system's on iOS 26+): shown and hidden through its own `isVisible`, never alpha.
    private let backgroundView = GlassBackgroundView()
    /// Everything on the glass; this fades, the glass does not.
    private let contentView = UIView()
    private var statusNode: RadialStatusNode?
    private var statusColors: (UIColor, UIColor)?
    private let statusButton = UIButton(type: .custom)
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let actionButton = UIButton(type: .system)
    private let closeButton = UIButton(type: .system)
    private var isDark = false
    private var isShown = false
    var actionPressed: (() -> Void)?
    var closePressed: (() -> Void)?
    var statusPressed: (() -> Void)?

    let preferredHeight: CGFloat = 52.0
    private let statusSize: CGFloat = 36.0

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.backgroundView.isUserInteractionEnabled = false
        self.addSubview(self.backgroundView)
        self.contentView.alpha = 0.0
        self.addSubview(self.contentView)
        self.titleLabel.font = Font.semibold(15.0)
        self.titleLabel.lineBreakMode = .byTruncatingTail
        self.contentView.addSubview(self.titleLabel)
        self.subtitleLabel.font = Font.regular(13.0)
        self.subtitleLabel.lineBreakMode = .byTruncatingTail
        self.contentView.addSubview(self.subtitleLabel)
        self.statusButton.addTarget(self, action: #selector(self.statusButtonPressed), for: .touchUpInside)
        self.contentView.addSubview(self.statusButton)
        self.actionButton.titleLabel?.font = Font.semibold(15.0)
        self.actionButton.addTarget(self, action: #selector(self.actionButtonPressed), for: .touchUpInside)
        self.contentView.addSubview(self.actionButton)
        self.closeButton.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13.0, weight: .semibold)), for: .normal)
        self.closeButton.addTarget(self, action: #selector(self.closeButtonPressed), for: .touchUpInside)
        self.contentView.addSubview(self.closeButton)
    }

    required init?(coder: NSCoder) {
        preconditionFailure()
    }

    @objc private func actionButtonPressed() {
        self.actionPressed?()
    }

    @objc private func closeButtonPressed() {
        self.closePressed?()
    }

    @objc private func statusButtonPressed() {
        self.statusPressed?()
    }

    /// Fades the panel in or out: the glass through `isVisible` (UIKit animates its material), the content
    /// through its alpha.
    func setShown(_ shown: Bool, animated: Bool, completion: @escaping () -> Void) {
        if self.isShown == shown {
            if !shown {
                completion()
            }
            return
        }
        self.isShown = shown
        self.updateGlass(transition: animated ? .easeInOut(duration: 0.2) : .immediate)
        if animated {
            UIView.animate(withDuration: 0.2, animations: {
                self.contentView.alpha = shown ? 1.0 : 0.0
            }, completion: { _ in
                if !shown && !self.isShown {
                    completion()
                }
            })
        } else {
            self.contentView.alpha = shown ? 1.0 : 0.0
            if !shown {
                completion()
            }
        }
    }

    func update(title: String, subtitle: String, status: Status, action: String?, isError: Bool, theme: PresentationTheme) {
        let navigationBar = theme.rootController.navigationBar
        self.isDark = theme.overallDarkAppearance
        self.titleLabel.text = title
        self.titleLabel.textColor = navigationBar.primaryTextColor
        self.subtitleLabel.text = subtitle
        self.subtitleLabel.textColor = isError ? theme.list.itemDestructiveColor : navigationBar.secondaryTextColor
        if let action = action {
            self.actionButton.isHidden = false
            self.actionButton.setTitle(action, for: .normal)
            self.actionButton.setTitleColor(navigationBar.accentTextColor, for: .normal)
        } else {
            self.actionButton.isHidden = true
        }
        self.closeButton.tintColor = navigationBar.secondaryTextColor

        // Telegram's file status: a filled circle with the ring, ✕, check or arrow on it, in the theme's pair of
        // colours for marks on the accent (a white accent gets a dark mark, not white on white).
        let fill = theme.list.itemCheckColors.fillColor
        let mark = theme.list.itemCheckColors.foregroundColor
        let statusNode: RadialStatusNode
        if let current = self.statusNode, let colors = self.statusColors, colors.0.isEqual(fill), colors.1.isEqual(mark) {
            statusNode = current
        } else {
            self.statusNode?.view.removeFromSuperview()
            statusNode = RadialStatusNode(backgroundNodeColor: fill)
            statusNode.isUserInteractionEnabled = false
            self.contentView.insertSubview(statusNode.view, belowSubview: self.statusButton)
            self.statusNode = statusNode
            self.statusColors = (fill, mark)
        }
        let state: RadialStatusNodeState
        switch status {
        case let .progress(value):
            state = .progress(color: mark, lineWidth: nil, value: value.map { CGFloat(max(0.027, min(1.0, $0))) }, cancelEnabled: true, animateRotation: true)
        case .done:
            state = .check(mark)
        case .failed:
            state = .download(mark)
        }
        statusNode.transitionToState(state, animated: true, completion: {})
        self.layoutContent()
    }

    private func updateGlass(transition: ComponentTransition) {
        let bounds = self.bounds
        if bounds.width <= 0.0 {
            return
        }
        self.backgroundView.frame = bounds
        self.backgroundView.update(size: bounds.size, cornerRadius: bounds.height / 2.0, isDark: self.isDark, tintColor: .init(kind: .panel), isInteractive: false, isVisible: self.isShown, transition: transition)
    }

    func layoutContent() {
        let bounds = self.bounds
        if bounds.width <= 0.0 {
            return
        }
        self.updateGlass(transition: .immediate)
        self.contentView.frame = bounds

        let statusFrame = CGRect(x: 8.0, y: floor((bounds.height - self.statusSize) / 2.0), width: self.statusSize, height: self.statusSize)
        self.statusNode?.frame = statusFrame
        self.statusButton.frame = statusFrame.insetBy(dx: -6.0, dy: -6.0)

        let closeSize: CGFloat = 36.0
        self.closeButton.frame = CGRect(x: bounds.width - closeSize - 6.0, y: floor((bounds.height - closeSize) / 2.0), width: closeSize, height: closeSize)
        var right = self.closeButton.frame.minX
        if !self.actionButton.isHidden {
            let size = self.actionButton.sizeThatFits(CGSize(width: 200.0, height: bounds.height))
            let width = ceil(size.width) + 12.0
            self.actionButton.frame = CGRect(x: right - width, y: 0.0, width: width, height: bounds.height)
            right = self.actionButton.frame.minX
        }
        let textX = statusFrame.maxX + 10.0
        let textWidth = max(0.0, right - textX - 4.0)
        let titleHeight = ceil(self.titleLabel.font.lineHeight)
        let subtitleHeight = ceil(self.subtitleLabel.font.lineHeight)
        let textTop = floor((bounds.height - titleHeight - subtitleHeight - 1.0) / 2.0)
        self.titleLabel.frame = CGRect(x: textX, y: textTop, width: textWidth, height: titleHeight)
        self.subtitleLabel.frame = CGRect(x: textX, y: textTop + titleHeight + 1.0, width: textWidth, height: subtitleHeight)
    }
}
