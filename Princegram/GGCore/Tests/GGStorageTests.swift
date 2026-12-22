import XCTest
@testable import GGCore

final class GGStorageTests: XCTestCase {
    private var directory: GGTestDirectory!

    override func setUp() {
        super.setUp()
        self.directory = GGTestDirectory()
    }

    override func tearDown() {
        try? FileManager.default.removeItem(atPath: self.directory.path)
        super.tearDown()
    }

    func testMovesPreviousDirectory() throws {
        let parent = self.directory.makeDirectory("moves")
        let previous = (parent as NSString).appendingPathComponent("ghostgram/settings")
        try FileManager.default.createDirectory(atPath: previous, withIntermediateDirectories: true, attributes: nil)
        try Data("{}".utf8).write(to: URL(fileURLWithPath: (previous as NSString).appendingPathComponent("global.json")))

        let result = GGStorage.directory(in: parent)

        XCTAssertEqual(result, (parent as NSString).appendingPathComponent("princegram"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: (result as NSString).appendingPathComponent("settings/global.json")))
        XCTAssertFalse(FileManager.default.fileExists(atPath: (parent as NSString).appendingPathComponent("ghostgram")))
    }

    func testMergesWhenBothExist() throws {
        let parent = self.directory.makeDirectory("merges")
        let fileManager = FileManager.default
        try fileManager.createDirectory(atPath: (parent as NSString).appendingPathComponent("ghostgram/a"), withIntermediateDirectories: true, attributes: nil)
        try fileManager.createDirectory(atPath: (parent as NSString).appendingPathComponent("princegram/a"), withIntermediateDirectories: true, attributes: nil)
        try Data("old".utf8).write(to: URL(fileURLWithPath: (parent as NSString).appendingPathComponent("ghostgram/a/old.json")))
        try Data("new".utf8).write(to: URL(fileURLWithPath: (parent as NSString).appendingPathComponent("princegram/a/new.json")))

        let result = GGStorage.directory(in: parent)

        XCTAssertTrue(fileManager.fileExists(atPath: (result as NSString).appendingPathComponent("a/old.json")))
        XCTAssertTrue(fileManager.fileExists(atPath: (result as NSString).appendingPathComponent("a/new.json")))
        XCTAssertFalse(fileManager.fileExists(atPath: (parent as NSString).appendingPathComponent("ghostgram")))
    }

    func testNothingToMove() {
        let parent = self.directory.makeDirectory("empty")
        XCTAssertEqual(GGStorage.directory(in: parent), (parent as NSString).appendingPathComponent("princegram"))
    }
}
