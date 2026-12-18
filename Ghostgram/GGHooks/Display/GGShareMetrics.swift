import UIKit

// The avatar occupies the first 68 points. Reserve two full lines for names
// and use the same stride for positioning, scrolling and visible-range queries.
public struct GGShareMetrics {
    public init() {}

    public let titleFont = UIFontMetrics(forTextStyle: .caption2).scaledFont(for: Font.medium(11.0))

    public var rowHeight: CGFloat {
        return max(100.0, 72.0 + 2.0 * ceil(self.titleFont.lineHeight))
    }

    public var cellWidth: CGFloat {
        return max(72.0, ceil(72.0 * self.titleFont.pointSize / 11.0))
    }

    public func columns(for width: CGFloat) -> Int {
        return max(self.cellWidth > 72.0 ? 1 : 3, Int(floor(width / self.cellWidth)))
    }

    public static var listRowHeight: CGFloat {
        let title = UIFont.preferredFont(forTextStyle: .body)
        let subtitle = UIFont.preferredFont(forTextStyle: .subheadline)
        return max(60.0, ceil(title.lineHeight) + ceil(subtitle.lineHeight) + 18.0)
    }

    public static var headerTitle: UIFont {
        UIFontMetrics(forTextStyle: .headline).scaledFont(for: Font.semibold(17.0), maximumPointSize: 22.0)
    }

    public static var headerSubtitle: UIFont {
        UIFontMetrics(forTextStyle: .caption1).scaledFont(for: Font.regular(12.0), maximumPointSize: 16.0)
    }

    public static var action: UIFont {
        UIFontMetrics(forTextStyle: .headline).scaledFont(for: Font.semibold(17.0), maximumPointSize: 24.0)
    }

    public static var search: UIFont {
        UIFontMetrics(forTextStyle: .body).scaledFont(for: Font.regular(17.0), maximumPointSize: 24.0)
    }

    public static var option: UIFont {
        UIFontMetrics(forTextStyle: .footnote).scaledFont(for: Font.regular(13.0), maximumPointSize: 18.0)
    }
}
