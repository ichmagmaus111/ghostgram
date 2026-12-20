import Foundation

/// Fit the scrubber between the actual glass groups. Leave room for two long timestamps,
/// the optional play button and a usable seek target even on narrow displays.
public func ggVideoTimeline(panel: CGRect, left: CGFloat, right: CGFloat) -> CGRect? {
    let start = panel.minX + (left > 0 ? left + 10 : 0)
    let end = panel.maxX - (right > 0 ? right + 10 : 0)
    guard end - start >= 288 else { return nil }
    return CGRect(x: start, y: panel.minY, width: end - start, height: panel.height)
}
