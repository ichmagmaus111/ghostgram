import Foundation

/// Name of the Princegram directory inside a container (App Group, account base path, Library/*).
///
/// Earlier builds stored the same data in a directory named `ghostgram`. `directory(in:)` moves
/// that directory to `princegram` the first time a parent is used in this process, so nothing the
/// user already has (settings, anti-delete archive, call recordings, masks, fonts, VPN
/// subscriptions) is lost by the rename.
public enum GGStorage {
    public static let directoryName = "princegram"
    static let previousDirectoryName = "ghostgram"

    private static let lock = NSLock()
    private static var migratedParents = Set<String>()

    /// `<parent>/princegram`, after the one-time move of `<parent>/ghostgram`.
    public static func directory(in parent: String) -> String {
        GGStorage.migrateIfNeeded(parent: parent)
        return (parent as NSString).appendingPathComponent(GGStorage.directoryName)
    }

    public static func directoryURL(in parent: URL) -> URL {
        GGStorage.migrateIfNeeded(parent: parent.path)
        return parent.appendingPathComponent(GGStorage.directoryName, isDirectory: true)
    }

    private static func migrateIfNeeded(parent: String) {
        GGStorage.lock.lock()
        defer { GGStorage.lock.unlock() }
        if GGStorage.migratedParents.contains(parent) {
            return
        }
        GGStorage.migratedParents.insert(parent)

        let fileManager = FileManager.default
        let previous = (parent as NSString).appendingPathComponent(GGStorage.previousDirectoryName)
        let current = (parent as NSString).appendingPathComponent(GGStorage.directoryName)
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: previous, isDirectory: &isDirectory), isDirectory.boolValue else {
            return
        }
        if !fileManager.fileExists(atPath: current) {
            if (try? fileManager.moveItem(atPath: previous, toPath: current)) != nil {
                return
            }
        }
        GGStorage.merge(from: previous, into: current, fileManager: fileManager)
        if let rest = try? fileManager.contentsOfDirectory(atPath: previous), rest.isEmpty {
            try? fileManager.removeItem(atPath: previous)
        }
    }

    /// Both directories exist (or the plain move failed): moves what the new one does not have yet.
    private static func merge(from source: String, into destination: String, fileManager: FileManager) {
        try? fileManager.createDirectory(atPath: destination, withIntermediateDirectories: true, attributes: nil)
        guard let names = try? fileManager.contentsOfDirectory(atPath: source) else {
            return
        }
        for name in names {
            let from = (source as NSString).appendingPathComponent(name)
            let to = (destination as NSString).appendingPathComponent(name)
            var fromIsDirectory: ObjCBool = false
            var toIsDirectory: ObjCBool = false
            let fromExists = fileManager.fileExists(atPath: from, isDirectory: &fromIsDirectory)
            let toExists = fileManager.fileExists(atPath: to, isDirectory: &toIsDirectory)
            if !fromExists {
                continue
            }
            if !toExists {
                try? fileManager.moveItem(atPath: from, toPath: to)
            } else if fromIsDirectory.boolValue && toIsDirectory.boolValue {
                GGStorage.merge(from: from, into: to, fileManager: fileManager)
                if let rest = try? fileManager.contentsOfDirectory(atPath: from), rest.isEmpty {
                    try? fileManager.removeItem(atPath: from)
                }
            }
        }
    }
}
