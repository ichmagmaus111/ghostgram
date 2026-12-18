import CoreGraphics

public enum GGReactionGeometry {
    // The bounds AsyncDisplayKit accepts in `-[ASDisplayNode setFrame:]` (ASIsCGRectValidForLayout): finite, under
    // 1e7 points, non-negative size. The effect frames grow the target by a few multiples of its size, so the margin
    // keeps them inside that range too.
    public static func isValidTarget(_ rect: CGRect) -> Bool {
        let limit: CGFloat = 1_000_000.0
        let values = [rect.origin.x, rect.origin.y, rect.size.width, rect.size.height]
        if !values.allSatisfy({ $0.isFinite && abs($0) < limit }) {
            return false
        }
        return rect.size.width >= 0.0 && rect.size.height >= 0.0
    }
}
