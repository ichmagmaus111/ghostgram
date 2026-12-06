import Foundation

/// A TikTok link as it was found in text.
enum GGTikTokLink: Equatable {
    /// The post's id is in the link itself (`/@user/video/<id>`, `/@user/photo/<id>`, `m.tiktok.com/v/<id>.html`).
    case item(id: String)
    /// A short link (`vm.` / `vt.tiktok.com/…`, `tiktok.com/t/…`): the id is known after its redirect.
    case short(URL)

    /// The key a job is known by (one job per post).
    var key: String {
        switch self {
        case let .item(id):
            return "item:" + id
        case let .short(url):
            return "short:" + url.absoluteString
        }
    }
}

enum GGTikTokLinks {
    private static let finder: NSRegularExpression? = try? NSRegularExpression(pattern: "(?<![A-Za-z0-9_./@-])(?:https?://)?(?:[a-z0-9-]+\\.)?tiktok\\.com/[^\\s<>\"'«»]+", options: [.caseInsensitive])
    private static let itemIdPattern: NSRegularExpression? = try? NSRegularExpression(pattern: "/(?:video|photo|v)/([0-9]{6,25})(?:\\.html)?(?:[/?#]|$)", options: [.caseInsensitive])

    /// Hosts the feature may talk to: the site and its media CDNs. Everything else (a redirect to a
    /// third party included) is refused.
    static func isAllowedHost(_ host: String?) -> Bool {
        guard let host = host?.lowercased(), !host.isEmpty else {
            return false
        }
        if host == "tiktok.com" || host.hasSuffix(".tiktok.com") {
            return true
        }
        if host == "tiktokcdn.com" || host.hasSuffix(".tiktokcdn.com") {
            return true
        }
        // Regional CDNs: tiktokcdn-eu.com, tiktokcdn-us.com…
        let labels = host.split(separator: ".")
        if labels.count >= 2 {
            let domain = labels[labels.count - 2]
            if domain.hasPrefix("tiktokcdn") && labels[labels.count - 1] == "com" {
                return true
            }
        }
        if host == "tiktokv.com" || host.hasSuffix(".tiktokv.com") {
            return true
        }
        return false
    }

    /// The post id in a full link, if it has one.
    static func itemId(in url: URL) -> String? {
        guard let pattern = GGTikTokLinks.itemIdPattern else {
            return nil
        }
        let path = url.path
        let range = NSRange(path.startIndex..<path.endIndex, in: path)
        guard let match = pattern.firstMatch(in: path, options: [], range: range), match.numberOfRanges > 1, let idRange = Range(match.range(at: 1), in: path) else {
            return nil
        }
        return String(path[idRange])
    }

    static func link(from url: URL) -> GGTikTokLink? {
        guard let host = url.host?.lowercased(), host == "tiktok.com" || host.hasSuffix(".tiktok.com") else {
            return nil
        }
        if let id = GGTikTokLinks.itemId(in: url) {
            return .item(id: id)
        }
        if host == "vm.tiktok.com" || host == "vt.tiktok.com" {
            if url.path.count > 1 {
                return .short(url)
            }
            return nil
        }
        if url.path.lowercased().hasPrefix("/t/") && url.path.count > 3 {
            return .short(url)
        }
        return nil
    }

    static func link(fromString string: String) -> GGTikTokLink? {
        var value = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.lowercased().hasPrefix("http://") && !value.lowercased().hasPrefix("https://") {
            value = "https://" + value
        }
        guard let url = URL(string: value) else {
            return nil
        }
        return GGTikTokLinks.link(from: url)
    }

    /// Every TikTok post linked in a text, in order, without repeats.
    static func links(in text: String) -> [GGTikTokLink] {
        guard let finder = GGTikTokLinks.finder, text.range(of: "tiktok", options: .caseInsensitive) != nil else {
            return []
        }
        var result: [GGTikTokLink] = []
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        for match in finder.matches(in: text, options: [], range: range) {
            guard let matchRange = Range(match.range, in: text) else {
                continue
            }
            var candidate = String(text[matchRange])
            while let last = candidate.last, ".,;:!?)]}".contains(last) {
                candidate.removeLast()
            }
            if let link = GGTikTokLinks.link(fromString: candidate), !result.contains(link) {
                result.append(link)
            }
        }
        return result
    }

    /// `text` without its TikTok links: the caption of the video sent in the message's place. Spaces left
    /// around a link collapse; nothing but the links → "".
    static func removingLinks(from text: String) -> String {
        guard let finder = GGTikTokLinks.finder else {
            return text
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        var result = finder.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: " ")
        while result.contains("  ") {
            result = result.replacingOccurrences(of: "  ", with: " ")
        }
        let lines = result.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The page that carries a post's data, whatever form the link had (a photo post's own page does
    /// not have it; the same id under `/video/` does).
    static func pageURL(itemId: String) -> URL? {
        return URL(string: "https://www.tiktok.com/@_/video/" + itemId)
    }
}
