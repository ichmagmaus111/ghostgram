import Foundation

/// One press. Keep the horizontal selection stable during the downward stroke.
public struct GGVideoSpeedHold {
    public let initialRate: Double
    public private(set) var currentRate: Double
    public private(set) var progress: CGFloat = 0
    public var locked: Bool { progress == 1 }

    public let allowsLock: Bool

    public init(rate: Double, allowsLock: Bool) {
        self.allowsLock = allowsLock
        initialRate = rate
        currentRate = min(4, rate + 1)
    }

    public mutating func move(horizontal: CGFloat, down: CGFloat) {
        guard !locked else { return }
        progress = allowsLock ? min(1, max(0, (down - 12) / 52)) : 0
        guard progress == 0 else { return }
        // Telegram's original horizontal interpolation, including the 4x ceiling.
        let fraction = min(1, abs(Double(horizontal)) / 100)
        currentRate = max(1, min(4, (initialRate + 1) * (1 - fraction) + (horizontal < 0 ? 1 : 3) * fraction))
    }
}
