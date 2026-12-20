import Foundation
import XCTest

final class GGVideoControlsTests: XCTestCase {
    func testLandscapeGroups() throws {
        for width in [568, 667, 812, 956] {
            let panel = CGRect(x: 26, y: 2, width: width - 52, height: 44)
            let bar = try XCTUnwrap(ggVideoTimeline(panel: panel, left: 44, right: 132))
            XCTAssertEqual(bar.minX, panel.minX + 54)
            XCTAssertEqual(bar.maxX, panel.maxX - 142)
            XCTAssertEqual(bar.midY, panel.midY)
        }
        XCTAssertNil(ggVideoTimeline(panel: CGRect(x: 0, y: 0, width: 420, height: 44), left: 44, right: 132))
    }
}
