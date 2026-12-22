import Foundation
import GGCore

// The network side of «Скачать из TikTok»: TikTok's own public web pages and its media CDN, nothing
// else (no third-party "downloaders"). One ephemeral URLSession per job: its cookie store lives in
// memory and only for this job, so the app's cookies never reach TikTok and TikTok's (the page hands
// out `tt_chain_token`, without which its CDN answers 403) never outlive the download. The user's
// SOCKS5 proxy from Telegram is used when one is on.

struct GGTikTokPhoto {
    let urls: [URL]
    let width: Int
    let height: Int
}

struct GGTikTokItem {
    enum Media {
        case video(urls: [URL], width: Int, height: Int, duration: Double)
        case photos([GGTikTokPhoto])
    }

    let id: String
    let author: String?
    let media: Media
}

enum GGTikTokError: Error, Equatable {
    case badLink
    case unavailable
    case parse
    case http(Int)
    case network
    case proxy
    case tooLarge
    case cancelled
}

final class GGTikTokClient: NSObject, URLSessionDataDelegate, URLSessionDownloadDelegate {
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
    static let referer = "https://www.tiktok.com/"
    private static let maxPageBytes = 8 * 1024 * 1024
    private static let maxMediaBytes: Int64 = 1024 * 1024 * 1024

    private final class DownloadHandlers {
        let destination: URL
        let progress: (Int64, Int64) -> Void
        let completion: (Result<URL, GGTikTokError>) -> Void
        var finished = false

        init(destination: URL, progress: @escaping (Int64, Int64) -> Void, completion: @escaping (Result<URL, GGTikTokError>) -> Void) {
            self.destination = destination
            self.progress = progress
            self.completion = completion
        }
    }

    private let delegateQueue: OperationQueue
    private var session: URLSession?
    private let lock = NSLock()
    private var downloads: [Int: DownloadHandlers] = [:]
    private var tasks: [URLSessionTask] = []
    private var isCancelled = false

    /// nil when a proxy that can not carry HTTP (MTProxy, WEB) is on: the job fails with `.proxy`.
    static func make() -> GGTikTokClient? {
        let proxy = GGNetwork.shared.proxyProvider?()
        if proxy == nil, let isDirectAllowed = GGNetwork.shared.isDirectConnectionAllowedProvider, !isDirectAllowed() {
            return nil
        }
        return GGTikTokClient(proxy: proxy)
    }

    private init(proxy: GGProxy?) {
        self.delegateQueue = OperationQueue()
        self.delegateQueue.maxConcurrentOperationCount = 1
        self.delegateQueue.name = "org.princegram.tikTok.network"
        super.init()

        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        // The ephemeral configuration's own in-memory store: not the app's, gone with the session.
        configuration.httpCookieAcceptPolicy = .always
        configuration.httpShouldSetCookies = true
        configuration.timeoutIntervalForRequest = 30.0
        configuration.timeoutIntervalForResource = 30.0 * 60.0
        configuration.httpAdditionalHeaders = [
            "User-Agent": GGTikTokClient.userAgent,
            "Accept-Language": "en-US,en;q=0.9"
        ]
        if let proxy = proxy {
            configuration.connectionProxyDictionary = GGTikTokClient.proxyDictionary(proxy)
        }
        self.session = URLSession(configuration: configuration, delegate: self, delegateQueue: self.delegateQueue)
    }

    /// `URLSession` SOCKS keys (the `kCFNetworkProxiesSOCKS*` constants are macOS only).
    private static func proxyDictionary(_ proxy: GGProxy) -> [AnyHashable: Any] {
        switch proxy {
        case let .socks5(host, port, username, password):
            var dictionary: [AnyHashable: Any] = [
                "SOCKSEnable": 1,
                "SOCKSProxy": host,
                "SOCKSPort": port,
                kCFStreamPropertySOCKSVersion as String: kCFStreamSocketSOCKSVersion5 as String
            ]
            if let username = username, !username.isEmpty {
                dictionary[kCFStreamPropertySOCKSUser as String] = username
            }
            if let password = password, !password.isEmpty {
                dictionary[kCFStreamPropertySOCKSPassword as String] = password
            }
            return dictionary
        }
    }

    func cancel() {
        self.lock.lock()
        self.isCancelled = true
        let tasks = self.tasks
        let handlers = Array(self.downloads.values)
        self.downloads.removeAll()
        self.tasks.removeAll()
        self.lock.unlock()
        for task in tasks {
            task.cancel()
        }
        for handler in handlers where !handler.finished {
            handler.finished = true
            handler.completion(.failure(.cancelled))
        }
        self.session?.invalidateAndCancel()
        self.session = nil
    }

    /// Releases the session after the last task (the delegate keeps it alive until then).
    func finish() {
        self.session?.finishTasksAndInvalidate()
        self.session = nil
    }

    // MARK: - Requests

    /// The final address of a short link after its redirects.
    func resolveShortLink(_ url: URL, completion: @escaping (Result<URL, GGTikTokError>) -> Void) {
        self.fetchText(url, completion: { result in
            switch result {
            case let .success((_, finalURL)):
                completion(.success(finalURL))
            case let .failure(error):
                completion(.failure(error))
            }
        })
    }

    /// The post behind an id: its page, read as a signed-out desktop browser sees it.
    func fetchItem(id: String, completion: @escaping (Result<GGTikTokItem, GGTikTokError>) -> Void) {
        guard let url = GGTikTokLinks.pageURL(itemId: id) else {
            completion(.failure(.badLink))
            return
        }
        self.fetchText(url, completion: { result in
            switch result {
            case let .success((html, _)):
                completion(GGTikTokPage.item(fromHTML: html, id: id))
            case let .failure(error):
                completion(.failure(error))
            }
        })
    }

    private func fetchText(_ url: URL, completion: @escaping (Result<(String, URL), GGTikTokError>) -> Void) {
        guard GGTikTokLinks.isAllowedHost(url.host), url.scheme?.lowercased() == "https" else {
            completion(.failure(.badLink))
            return
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30.0)
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        self.lock.lock()
        guard !self.isCancelled, let session = self.session else {
            self.lock.unlock()
            completion(.failure(.cancelled))
            return
        }
        let task = session.dataTask(with: request, completionHandler: { data, response, error in
            if let error = error as NSError? {
                completion(.failure(error.code == NSURLErrorCancelled ? .cancelled : .network))
                return
            }
            guard let response = response as? HTTPURLResponse else {
                completion(.failure(.network))
                return
            }
            guard (200 ..< 300).contains(response.statusCode) else {
                completion(.failure(.http(response.statusCode)))
                return
            }
            guard let data = data, data.count <= GGTikTokClient.maxPageBytes, let text = String(data: data, encoding: .utf8) else {
                completion(.failure(.parse))
                return
            }
            completion(.success((text, response.url ?? url)))
        })
        self.tasks.append(task)
        self.lock.unlock()
        task.resume()
    }

    /// Downloads one file to `destination` (replaced if it exists). `progress` and `completion` on the
    /// client's own queue.
    func download(_ url: URL, to destination: URL, progress: @escaping (Int64, Int64) -> Void, completion: @escaping (Result<URL, GGTikTokError>) -> Void) {
        guard GGTikTokLinks.isAllowedHost(url.host), url.scheme?.lowercased() == "https" else {
            completion(.failure(.badLink))
            return
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30.0)
        request.setValue(GGTikTokClient.referer, forHTTPHeaderField: "Referer")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        self.lock.lock()
        guard !self.isCancelled, let session = self.session else {
            self.lock.unlock()
            completion(.failure(.cancelled))
            return
        }
        let task = session.downloadTask(with: request)
        self.downloads[task.taskIdentifier] = DownloadHandlers(destination: destination, progress: progress, completion: completion)
        self.tasks.append(task)
        self.lock.unlock()
        task.resume()
    }

    private func takeHandlers(_ task: URLSessionTask) -> DownloadHandlers? {
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        guard let handlers = self.downloads[task.taskIdentifier], !handlers.finished else {
            return nil
        }
        handlers.finished = true
        self.downloads.removeValue(forKey: task.taskIdentifier)
        return handlers
    }

    // MARK: - URLSessionDelegate

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        // Redirects stay on TikTok: a link that leads elsewhere is not followed.
        if GGTikTokLinks.isAllowedHost(request.url?.host), request.url?.scheme?.lowercased() == "https" {
            completionHandler(request)
        } else {
            GGLog.info("tikTok", "redirect outside TikTok refused")
            completionHandler(nil)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten > GGTikTokClient.maxMediaBytes {
            if let handlers = self.takeHandlers(downloadTask) {
                downloadTask.cancel()
                handlers.completion(.failure(.tooLarge))
            }
            return
        }
        self.lock.lock()
        let handlers = self.downloads[downloadTask.taskIdentifier]
        self.lock.unlock()
        handlers?.progress(totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let handlers = self.takeHandlers(downloadTask) else {
            return
        }
        if let response = downloadTask.response as? HTTPURLResponse, !(200 ..< 300).contains(response.statusCode) {
            handlers.completion(.failure(.http(response.statusCode)))
            return
        }
        // The file at `location` is removed when this method returns: move it now.
        do {
            try? FileManager.default.removeItem(at: handlers.destination)
            try FileManager.default.createDirectory(at: handlers.destination.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: nil)
            try FileManager.default.moveItem(at: location, to: handlers.destination)
            handlers.completion(.success(handlers.destination))
        } catch {
            handlers.completion(.failure(.network))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error = error as NSError?, let handlers = self.takeHandlers(task) else {
            return
        }
        handlers.completion(.failure(error.code == NSURLErrorCancelled ? .cancelled : .network))
    }
}

/// Reading a post page: `__UNIVERSAL_DATA_FOR_REHYDRATION__` → `webapp.video-detail.itemInfo.itemStruct`.
enum GGTikTokPage {
    private static let scriptMarker = "id=\"__UNIVERSAL_DATA_FOR_REHYDRATION__\""

    static func item(fromHTML html: String, id: String) -> Result<GGTikTokItem, GGTikTokError> {
        guard let markerRange = html.range(of: GGTikTokPage.scriptMarker) else {
            return .failure(.parse)
        }
        guard let openEnd = html.range(of: ">", range: markerRange.upperBound..<html.endIndex) else {
            return .failure(.parse)
        }
        guard let closeRange = html.range(of: "</script>", range: openEnd.upperBound..<html.endIndex) else {
            return .failure(.parse)
        }
        let json = String(html[openEnd.upperBound..<closeRange.lowerBound])
        guard let data = json.data(using: .utf8), let root = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any] else {
            return .failure(.parse)
        }
        guard let scope = root["__DEFAULT_SCOPE__"] as? [String: Any], let detail = scope["webapp.video-detail"] as? [String: Any] else {
            return .failure(.parse)
        }
        if let statusCode = GGTikTokPage.int(detail["statusCode"]), statusCode != 0 {
            return .failure(.unavailable)
        }
        guard let itemInfo = detail["itemInfo"] as? [String: Any], let itemStruct = itemInfo["itemStruct"] as? [String: Any] else {
            return .failure(.unavailable)
        }
        let author = (itemStruct["author"] as? [String: Any])?["uniqueId"] as? String

        if let imagePost = itemStruct["imagePost"] as? [String: Any], let images = imagePost["images"] as? [[String: Any]], !images.isEmpty {
            var photos: [GGTikTokPhoto] = []
            for image in images {
                let urls = GGTikTokPage.urls((image["imageURL"] as? [String: Any])?["urlList"])
                if urls.isEmpty {
                    continue
                }
                photos.append(GGTikTokPhoto(urls: urls, width: GGTikTokPage.int(image["imageWidth"]) ?? 0, height: GGTikTokPage.int(image["imageHeight"]) ?? 0))
            }
            if photos.isEmpty {
                return .failure(.parse)
            }
            return .success(GGTikTokItem(id: id, author: author, media: .photos(photos)))
        }

        guard let video = itemStruct["video"] as? [String: Any] else {
            return .failure(.parse)
        }
        let urls = GGTikTokPage.videoURLs(video)
        if urls.isEmpty {
            return .failure(.unavailable)
        }
        let width = GGTikTokPage.int(video["width"]) ?? 0
        let height = GGTikTokPage.int(video["height"]) ?? 0
        let duration = GGTikTokPage.double(video["duration"]) ?? 0.0
        return .success(GGTikTokItem(id: id, author: author, media: .video(urls: urls, width: width, height: height, duration: duration)))
    }

    /// The watermark-free addresses, best first: H.264 gears by bitrate (Photos and every client play
    /// it), then the others, then `playAddr`. `downloadAddr` carries the watermark and is never used;
    /// `www.tiktok.com/aweme/v1/play/` answers a signed-out client with a 404 page.
    private static func videoURLs(_ video: [String: Any]) -> [URL] {
        struct Gear {
            let urls: [URL]
            let bitrate: Int
            let isH264: Bool
        }
        var gears: [Gear] = []
        if let bitrateInfo = video["bitrateInfo"] as? [[String: Any]] {
            for info in bitrateInfo {
                let urls = GGTikTokPage.urls((info["PlayAddr"] as? [String: Any])?["UrlList"])
                if urls.isEmpty {
                    continue
                }
                let codec = (info["CodecType"] as? String)?.lowercased() ?? ""
                gears.append(Gear(urls: urls, bitrate: GGTikTokPage.int(info["Bitrate"]) ?? 0, isH264: codec.hasPrefix("h264")))
            }
        }
        gears.sort(by: { lhs, rhs in
            if lhs.isH264 != rhs.isH264 {
                return lhs.isH264
            }
            return lhs.bitrate > rhs.bitrate
        })
        var result: [URL] = []
        for gear in gears {
            for url in gear.urls where !result.contains(url) {
                result.append(url)
            }
        }
        if let playAddr = video["playAddr"] as? String, let url = URL(string: playAddr), !result.contains(url) {
            result.append(url)
        }
        return result.filter { url in
            if !GGTikTokLinks.isAllowedHost(url.host) || url.scheme?.lowercased() != "https" {
                return false
            }
            return !url.path.hasPrefix("/aweme/v1/play")
        }
    }

    private static func urls(_ value: Any?) -> [URL] {
        guard let list = value as? [Any] else {
            return []
        }
        var result: [URL] = []
        for item in list {
            if let string = item as? String, let url = URL(string: string), url.scheme?.lowercased() == "https", GGTikTokLinks.isAllowedHost(url.host) {
                result.append(url)
            }
        }
        return result
    }

    private static func int(_ value: Any?) -> Int? {
        if let number = value as? NSNumber {
            return number.intValue
        }
        if let string = value as? String {
            return Int(string)
        }
        return nil
    }

    private static func double(_ value: Any?) -> Double? {
        if let number = value as? NSNumber {
            return number.doubleValue
        }
        if let string = value as? String {
            return Double(string)
        }
        return nil
    }
}
