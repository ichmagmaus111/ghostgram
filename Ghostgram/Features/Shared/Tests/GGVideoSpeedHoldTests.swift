import Foundation
import XCTest

final class GGVideoSpeedHoldTests: XCTestCase {
    func testHorizontalThenDown() {
        var hold = GGVideoSpeedHold(rate: 1, allowsLock: true)
        XCTAssertEqual(hold.currentRate, 2)
        hold.move(horizontal: -40, down: 4)
        XCTAssertEqual(hold.currentRate, 1.6, accuracy: 0.001)
        hold.move(horizontal: -30, down: 38)
        XCTAssertEqual(hold.progress, 0.5)
        XCTAssertFalse(hold.locked)
        hold.move(horizontal: 20, down: 64)
        XCTAssertTrue(hold.locked)
        hold.move(horizontal: 90, down: 0)
        XCTAssertEqual(hold.currentRate, 1.6, accuracy: 0.001)
    }

    func testBackOutAndReadjust() {
        var hold = GGVideoSpeedHold(rate: 1.5, allowsLock: true)
        hold.move(horizontal: 0, down: 63)
        XCTAssertFalse(hold.locked)
        hold.move(horizontal: 50, down: 0)
        XCTAssertEqual(hold.currentRate, 2.75)
        XCTAssertEqual(hold.initialRate, 1.5)
        XCTAssertEqual(hold.progress, 0)
    }

    func testStandardHoldIgnoresVerticalMovement() {
        var hold = GGVideoSpeedHold(rate: 1, allowsLock: false)
        hold.move(horizontal: -50, down: 100)
        XCTAssertEqual(hold.currentRate, 1.5)
        XCTAssertEqual(hold.progress, 0)
        XCTAssertFalse(hold.locked)
        hold.move(horizontal: 50, down: 200)
        XCTAssertEqual(hold.currentRate, 2.5)
    }
}
