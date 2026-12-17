import Foundation
import UIKit

/// Ghostgram: the play / pause button at the leading end of the video scrubber, used by the classic
/// player controls (GGGalleryHooks.classicPlayerControls) in place of the large centre buttons.
final class GGScrubberPlaybackButton: UIButton {
    static let width: CGFloat = 40.0

    var pressed: (() -> Void)?
    var playLabel: String?
    var pauseLabel: String?

    private(set) var isPlaying = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.tintColor = .white
        self.isAccessibilityElement = true
        self.accessibilityTraits = .button
        self.addTarget(self, action: #selector(self.onPressed), for: .touchUpInside)
        self.update(isPlaying: false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(isPlaying: Bool) {
        self.isPlaying = isPlaying
        let configuration = UIImage.SymbolConfiguration(pointSize: 17.0, weight: .semibold)
        self.setImage(UIImage(systemName: isPlaying ? "pause.fill" : "play.fill", withConfiguration: configuration), for: .normal)
        self.accessibilityLabel = isPlaying ? self.pauseLabel : self.playLabel
    }

    override var isHighlighted: Bool {
        didSet {
            self.alpha = self.isHighlighted ? 0.6 : 1.0
        }
    }

    @objc private func onPressed() {
        self.pressed?()
    }
}
