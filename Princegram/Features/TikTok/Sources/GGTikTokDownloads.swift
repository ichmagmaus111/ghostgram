import Foundation
import UIKit
import Photos
import SwiftSignalKit
import Postbox
import TelegramCore
import AccountContext
import GGCore

// The jobs of «Скачать из TikTok». One job per post: resolve the link, read the post's page, download
// the watermark-free video (or every photo of a photo post). Then (owner 2026-11-09): a link sent from the
// composer sends the video itself to that chat at once («Отправлять видео в чат») and adds it to Photos only
// with «Сохранять в «Фото»»; «Скачать без водяного знака» from a link's menu always adds it to Photos and
// offers «Отправить». The status is shown by the chat strip (GGTikTokStrip), in Telegram's own download look.
//
// Background: the job runs under `UIApplication.beginBackgroundTask`, so a download started in a chat
// goes on after the user leaves the app (iOS gives it roughly half a minute, usually enough for a
// TikTok clip). A background URLSession is not used: it can not carry the job's own cookie store (the
// CDN needs the page's cookies) or Telegram's SOCKS5 proxy, and waking the app for it needs
// `handleEventsForBackgroundURLSession` in the frozen AppDelegate. A download the system stopped ends
// with an error and «Повторить».

struct GGTikTokJobSnapshot: Equatable {
    enum State: Equatable {
        case resolving
        case downloading(progress: Double)
        case saving
        case done(savedToPhotos: Bool)
        case failed(GGTikTokError)
    }

    let id: Int64
    let peerId: EnginePeer.Id?
    let state: State
    let author: String?
    let isPhotos: Bool
    let fileCount: Int
    /// The post went to the chat.
    let isSent: Bool
    /// The post was to be added to Photos (so `.done(savedToPhotos: false)` means Photos refused).
    let savesToPhotos: Bool
    /// The post could not be downloaded and the user's own message (the link) was sent instead.
    let sentLinkInstead: Bool
    /// Bytes of the file being downloaded; `totalBytes` is 0 while the server has not said.
    let downloadedBytes: Int64
    let totalBytes: Int64
    /// The photo being downloaded, from 1 (photo posts).
    let currentPhoto: Int
}

final class GGTikTokDownloads {
    static let shared = GGTikTokDownloads()

    private final class Job {
        let id: Int64
        let link: GGTikTokLink
        let accountPeerId: EnginePeer.Id
        var peerId: EnginePeer.Id?
        var threadId: Int64?
        var state: GGTikTokJobSnapshot.State = .resolving
        var item: GGTikTokItem?
        var files: [URL] = []
        var client: GGTikTokClient?
        /// Sent to `peerId` as soon as it is downloaded (a link the user sent from the composer).
        let autoSend: Bool
        /// Added to Photos once downloaded.
        let saveToPhotos: Bool
        weak var context: AccountContext?
        var isSent = false
        /// The video goes in place of the user's message (the link was taken out of the send): its text
        /// without the links is the caption, the reply it had goes with it, and if the post cannot be
        /// downloaded the message itself is sent, so nothing the user wrote is lost.
        var caption: String = ""
        var replyToMessageId: EngineMessage.Id?
        var replacedText: String?
        var sentLinkInstead = false
        var downloadedBytes: Int64 = 0
        var totalBytes: Int64 = 0
        var currentPhoto = 0

        init(id: Int64, link: GGTikTokLink, accountPeerId: EnginePeer.Id, peerId: EnginePeer.Id?, threadId: Int64?, autoSend: Bool, saveToPhotos: Bool, context: AccountContext) {
            self.id = id
            self.link = link
            self.accountPeerId = accountPeerId
            self.peerId = peerId
            self.threadId = threadId
            self.autoSend = autoSend
            self.saveToPhotos = saveToPhotos
            self.context = context
        }

        var directory: URL {
            return GGTikTokDownloads.rootDirectory.appendingPathComponent("\(self.id)", isDirectory: true)
        }

        var isActive: Bool {
            switch self.state {
            case .resolving, .downloading, .saving:
                return true
            case .done, .failed:
                return false
            }
        }
    }

    static var rootDirectory: URL {
        return URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true).appendingPathComponent("princegram-tiktok", isDirectory: true)
    }

    /// Main thread only.
    private var jobs: [Job] = []
    private var nextId: Int64 = 1
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private let snapshotsPromise = ValuePromise<[GGTikTokJobSnapshot]>([], ignoreRepeated: true)

    private init() {
    }

    /// Current jobs first, then every change (main queue).
    var snapshots: Signal<[GGTikTokJobSnapshot], NoError> {
        return self.snapshotsPromise.get()
    }

    /// Files of earlier launches: nothing refers to them any more.
    func removeStaleFiles() {
        let directory = GGTikTokDownloads.rootDirectory
        DispatchQueue.global(qos: .utility).async {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    // MARK: - Jobs

    /// Starts a job for every post linked in `text` (a message the user sends from the composer, the link
    /// itself is sent as usual) that has no job yet (main thread). The post goes to Photos as the setting says;
    /// the strip offers «Отправить».
    func start(text: String, context: AccountContext, peerId: EnginePeer.Id?, threadId: Int64?) {
        let saveToPhotos = GGTikTokSettings.saveToPhotos.value
        for link in GGTikTokLinks.links(in: text) {
            self.start(link: link, context: context, peerId: peerId, threadId: threadId, autoSend: false, saveToPhotos: saveToPhotos)
        }
    }

    /// The user's message with TikTok links was taken out of the send («Отправлять видео в чат»): each post
    /// is downloaded and sent to the chat in its place (main thread). The first carries `caption` (the text
    /// without the links) and the reply; a post that cannot be downloaded sends `text` as it was.
    func startInPlaceOfMessage(links: [GGTikTokLink], text: String, caption: String, context: AccountContext, peerId: EnginePeer.Id, threadId: Int64?, replyToMessageId: EngineMessage.Id?) {
        assert(Thread.isMainThread)
        let saveToPhotos = GGTikTokSettings.saveToPhotos.value
        for (index, link) in links.enumerated() {
            // Always a job of its own: the same post sent again, or to another chat, goes again.
            let job = Job(id: self.nextId, link: link, accountPeerId: context.account.peerId, peerId: peerId, threadId: threadId, autoSend: true, saveToPhotos: saveToPhotos, context: context)
            self.nextId += 1
            if index == 0 {
                job.caption = caption
                job.replyToMessageId = replyToMessageId
                // One fallback for the message: the first post's job sends it if that post fails.
                job.replacedText = text
            }
            self.jobs.append(job)
            self.run(job)
        }
    }

    /// `autoSend`: sent to `peerId` once downloaded; `saveToPhotos`: added to Photos. «Скачать без водяного
    /// знака» in a link's menu is an explicit download: Photos, and «Отправить» in the strip.
    func start(link: GGTikTokLink, context: AccountContext, peerId: EnginePeer.Id?, threadId: Int64?, autoSend: Bool = false, saveToPhotos: Bool = true) {
        assert(Thread.isMainThread)
        guard GGTikTokSettings.isEnabled.value else {
            return
        }
        if let existing = self.jobs.first(where: { $0.link == link && $0.accountPeerId == context.account.peerId }) {
            if case .failed = existing.state {
                self.retry(id: existing.id)
            }
            return
        }
        let job = Job(id: self.nextId, link: link, accountPeerId: context.account.peerId, peerId: peerId, threadId: threadId, autoSend: autoSend, saveToPhotos: saveToPhotos, context: context)
        self.nextId += 1
        self.jobs.append(job)
        self.run(job)
    }

    func retry(id: Int64) {
        assert(Thread.isMainThread)
        guard let job = self.jobs.first(where: { $0.id == id }), !job.isActive else {
            return
        }
        job.state = .resolving
        job.files = []
        job.downloadedBytes = 0
        job.totalBytes = 0
        job.currentPhoto = 0
        self.run(job)
    }

    /// Stops a job that is still downloading and removes it (the ring's ✕, as on a file in Telegram).
    func cancel(id: Int64) {
        assert(Thread.isMainThread)
        guard let job = self.jobs.first(where: { $0.id == id }), job.isActive else {
            return
        }
        self.dismiss(id: id)
    }

    /// Removes the job from the strip and its files from the device (the copy in Photos stays).
    func dismiss(id: Int64) {
        assert(Thread.isMainThread)
        guard let index = self.jobs.firstIndex(where: { $0.id == id }) else {
            return
        }
        let job = self.jobs.remove(at: index)
        job.client?.cancel()
        job.client = nil
        let directory = job.directory
        // Later, not at once: a video just sent is still being copied into the account's media box.
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 30.0) {
            try? FileManager.default.removeItem(at: directory)
        }
        self.publish()
    }

    // MARK: - Sending

    /// Sends the downloaded post to `peerId` (main thread): a video, or the photos as albums of up to ten.
    /// Telegram's own upload progress then shows in the message.
    @discardableResult
    func send(id: Int64, context: AccountContext, peerId: EnginePeer.Id, threadId: Int64?) -> Bool {
        assert(Thread.isMainThread)
        guard let job = self.jobs.first(where: { $0.id == id }), case .done = job.state, !job.isSent, let item = job.item, !job.files.isEmpty else {
            return false
        }
        var messages: [EnqueueMessage] = []
        switch item.media {
        case let .video(_, width, height, duration):
            guard let file = job.files.first else {
                return false
            }
            let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.int64Value
            let randomId = Int64.random(in: Int64.min ... Int64.max)
            let resource = LocalFileMediaResource(fileId: randomId, size: size)
            context.engine.resources.copyResourceData(id: EngineMediaResource.Id(resource.id), fromTempPath: file.path)
            var attributes: [TelegramMediaFileAttribute] = [.FileName(fileName: "tiktok-\(item.id).mp4")]
            if width > 0 && height > 0 {
                attributes.insert(.Video(duration: duration, size: PixelDimensions(width: Int32(width), height: Int32(height)), flags: [], preloadSize: nil, coverTime: nil, videoCodec: nil), at: 0)
            }
            let media = TelegramMediaFile(fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: randomId), partialReference: nil, resource: resource, previewRepresentations: [], videoThumbnails: [], immediateThumbnailData: nil, mimeType: "video/mp4", size: size, attributes: attributes, alternativeRepresentations: [])
            messages.append(.message(text: job.caption, attributes: [], inlineStickers: [:], mediaReference: .standalone(media: media), threadId: threadId, replyToMessageId: job.replyToMessageId.map { EngineMessageReplySubject(messageId: $0, quote: nil, innerSubject: nil) }, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: []))
        case let .photos(photos):
            var groupingKey = Int64.random(in: Int64.min ... Int64.max)
            for (index, file) in job.files.enumerated() {
                guard let data = try? Data(contentsOf: file) else {
                    continue
                }
                if index > 0 && index % 10 == 0 {
                    groupingKey = Int64.random(in: Int64.min ... Int64.max)
                }
                // The file's own size first: a photo that failed to download shifts the indices.
                var dimensions = CGSize()
                if let image = UIImage(data: data) {
                    dimensions = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
                } else if index < photos.count, photos[index].width > 0, photos[index].height > 0 {
                    dimensions = CGSize(width: photos[index].width, height: photos[index].height)
                }
                if dimensions.width <= 0.0 || dimensions.height <= 0.0 {
                    continue
                }
                let randomId = Int64.random(in: Int64.min ... Int64.max)
                let resource = LocalFileMediaResource(fileId: randomId, size: Int64(data.count))
                context.engine.resources.storeResourceData(id: EngineMediaResource.Id(resource.id), data: data, synchronous: true)
                let representation = TelegramMediaImageRepresentation(dimensions: PixelDimensions(dimensions), resource: resource, progressiveSizes: [], immediateThumbnailData: nil)
                let media = TelegramMediaImage(imageId: EngineMedia.Id(namespace: Namespaces.Media.LocalImage, id: randomId), representations: [representation], immediateThumbnailData: nil, reference: nil, partialReference: nil, flags: [])
                // The caption and the reply go with the first photo, as Telegram sends an album.
                let isFirst = messages.isEmpty
                messages.append(.message(text: isFirst ? job.caption : "", attributes: [], inlineStickers: [:], mediaReference: .standalone(media: media), threadId: threadId, replyToMessageId: isFirst ? job.replyToMessageId.map { EngineMessageReplySubject(messageId: $0, quote: nil, innerSubject: nil) } : nil, replyToStoryId: nil, localGroupingKey: job.files.count > 1 ? groupingKey : nil, correlationId: nil, bubbleUpEmojiOrStickersets: []))
            }
        }
        if messages.isEmpty {
            return false
        }
        let _ = enqueueMessages(account: context.account, peerId: peerId, messages: messages).startStandalone()
        job.isSent = true
        self.publish()
        // The strip says «Отправлено» for a moment, then goes; the message shows the upload from here on.
        Queue.mainQueue().after(4.0, { [weak self] in
            guard let self, let job = self.job(id), job.isSent else {
                return
            }
            self.dismiss(id: job.id)
        })
        return true
    }

    // MARK: - Running

    private func run(_ job: Job) {
        guard let client = GGTikTokClient.make() else {
            job.state = .failed(.proxy)
            self.publish()
            return
        }
        job.client?.cancel()
        job.client = client
        job.state = .resolving
        self.publish()
        self.updateBackgroundTask()

        let jobId = job.id
        switch job.link {
        case let .item(id):
            self.fetchItem(jobId: jobId, client: client, itemId: id)
        case let .short(url):
            client.resolveShortLink(url, completion: { [weak self] result in
                Queue.mainQueue().async {
                    guard let self, self.isCurrent(jobId: jobId, client: client) else {
                        return
                    }
                    switch result {
                    case let .success(finalURL):
                        if let id = GGTikTokLinks.itemId(in: finalURL) {
                            self.fetchItem(jobId: jobId, client: client, itemId: id)
                        } else {
                            self.fail(jobId: jobId, error: .badLink)
                        }
                    case let .failure(error):
                        self.fail(jobId: jobId, error: error)
                    }
                }
            })
        }
    }

    private func isCurrent(jobId: Int64, client: GGTikTokClient) -> Bool {
        guard let job = self.jobs.first(where: { $0.id == jobId }) else {
            return false
        }
        return job.client === client
    }

    private func job(_ jobId: Int64) -> Job? {
        return self.jobs.first(where: { $0.id == jobId })
    }

    private func fetchItem(jobId: Int64, client: GGTikTokClient, itemId: String) {
        client.fetchItem(id: itemId, completion: { [weak self] result in
            Queue.mainQueue().async {
                guard let self, self.isCurrent(jobId: jobId, client: client), let job = self.job(jobId) else {
                    return
                }
                switch result {
                case let .success(item):
                    job.item = item
                    job.state = .downloading(progress: 0.0)
                    self.publish()
                    self.download(jobId: jobId, client: client, item: item)
                case let .failure(error):
                    self.fail(jobId: jobId, error: error)
                }
            }
        })
    }

    private func download(jobId: Int64, client: GGTikTokClient, item: GGTikTokItem) {
        guard let job = self.job(jobId) else {
            return
        }
        let directory = job.directory
        switch item.media {
        case let .video(urls, _, _, _):
            self.downloadFirst(of: urls, client: client, to: directory.appendingPathComponent("video.mp4"), progress: { [weak self] written, expected in
                Queue.mainQueue().async {
                    self?.updateProgress(jobId: jobId, client: client, progress: expected > 0 ? min(1.0, Double(written) / Double(expected)) : 0.0, written: written, expected: expected)
                }
            }, completion: { [weak self] result in
                Queue.mainQueue().async {
                    guard let self, self.isCurrent(jobId: jobId, client: client) else {
                        return
                    }
                    switch result {
                    case let .success(file):
                        if GGTikTokDownloads.looksLikeVideo(file) {
                            self.finishDownload(jobId: jobId, files: [file], isVideo: true)
                        } else {
                            self.fail(jobId: jobId, error: .unavailable)
                        }
                    case let .failure(error):
                        self.fail(jobId: jobId, error: error)
                    }
                }
            })
        case let .photos(photos):
            self.downloadPhotos(photos, index: 0, files: [], jobId: jobId, client: client, directory: directory)
        }
    }

    private func downloadPhotos(_ photos: [GGTikTokPhoto], index: Int, files: [URL], jobId: Int64, client: GGTikTokClient, directory: URL) {
        if index >= photos.count {
            if files.isEmpty {
                self.fail(jobId: jobId, error: .unavailable)
            } else {
                self.finishDownload(jobId: jobId, files: files, isVideo: false)
            }
            return
        }
        let total = Double(photos.count)
        let urls = photos[index].urls.sorted(by: { lhs, rhs in
            // JPEG first: Photos and every chat client take it.
            let lhsJpeg = lhs.absoluteString.lowercased().contains(".jpeg") || lhs.absoluteString.lowercased().contains(".jpg")
            let rhsJpeg = rhs.absoluteString.lowercased().contains(".jpeg") || rhs.absoluteString.lowercased().contains(".jpg")
            return lhsJpeg && !rhsJpeg
        })
        if let job = self.job(jobId) {
            job.currentPhoto = index + 1
        }
        self.downloadFirst(of: urls, client: client, to: directory.appendingPathComponent("photo-\(index + 1).jpg"), progress: { [weak self] written, expected in
            Queue.mainQueue().async {
                let fraction = expected > 0 ? min(1.0, Double(written) / Double(expected)) : 0.0
                self?.updateProgress(jobId: jobId, client: client, progress: (Double(index) + fraction) / total, written: 0, expected: 0)
            }
        }, completion: { [weak self] result in
            Queue.mainQueue().async {
                guard let self, self.isCurrent(jobId: jobId, client: client) else {
                    return
                }
                var files = files
                switch result {
                case let .success(file):
                    files.append(file)
                case let .failure(error):
                    if error == .cancelled {
                        self.fail(jobId: jobId, error: error)
                        return
                    }
                    // One photo that failed does not lose the others.
                    GGLog.warning("tikTok", "a photo of a post failed")
                }
                self.downloadPhotos(photos, index: index + 1, files: files, jobId: jobId, client: client, directory: directory)
            }
        })
    }

    /// Tries the mirrors in order; the first that answers wins.
    private func downloadFirst(of urls: [URL], client: GGTikTokClient, to destination: URL, progress: @escaping (Int64, Int64) -> Void, completion: @escaping (Result<URL, GGTikTokError>) -> Void) {
        guard let url = urls.first else {
            completion(.failure(.unavailable))
            return
        }
        let rest = Array(urls.dropFirst())
        client.download(url, to: destination, progress: { written, expected in
            progress(written, expected)
        }, completion: { [weak self] result in
            switch result {
            case .success:
                completion(result)
            case let .failure(error):
                if error == .cancelled || error == .tooLarge || rest.isEmpty {
                    completion(result)
                } else {
                    self?.downloadFirst(of: rest, client: client, to: destination, progress: progress, completion: completion)
                }
            }
        })
    }

    private static func looksLikeVideo(_ file: URL) -> Bool {
        guard let data = try? Data(contentsOf: file, options: .alwaysMapped), data.count >= 8 else {
            return false
        }
        // ISO media: «ftyp» at offset 4.
        return data.subdata(in: 4 ..< 8) == Data([0x66, 0x74, 0x79, 0x70])
    }

    private func updateProgress(jobId: Int64, client: GGTikTokClient, progress: Double, written: Int64, expected: Int64) {
        guard self.isCurrent(jobId: jobId, client: client), let job = self.job(jobId), case let .downloading(current) = job.state else {
            return
        }
        // About a hundred updates per job, not one per network packet.
        if progress < 1.0 && abs(progress - current) < 0.01 && (expected > 0 || written - job.downloadedBytes < 256 * 1024) {
            return
        }
        job.downloadedBytes = written
        job.totalBytes = expected
        job.state = .downloading(progress: progress)
        self.publish()
    }

    private func finishDownload(jobId: Int64, files: [URL], isVideo: Bool) {
        guard let job = self.job(jobId) else {
            return
        }
        job.files = files
        job.client?.finish()
        job.client = nil
        if !job.saveToPhotos {
            job.state = .done(savedToPhotos: false)
            self.publish()
            self.sendIfAsked(jobId: jobId)
            self.updateBackgroundTask()
            return
        }
        job.state = .saving
        self.publish()
        GGTikTokDownloads.saveToPhotos(files: files, isVideo: isVideo, completion: { [weak self] saved in
            guard let self, let job = self.job(jobId) else {
                return
            }
            job.state = .done(savedToPhotos: saved)
            self.publish()
            self.sendIfAsked(jobId: jobId)
            self.updateBackgroundTask()
        })
    }

    /// «Отправлять видео в чат»: the post goes to the chat its link was sent to, once downloaded.
    private func sendIfAsked(jobId: Int64) {
        // After a failure that already sent the link, a retry that succeeds waits for «Отправить».
        guard let job = self.job(jobId), job.autoSend, !job.sentLinkInstead, let peerId = job.peerId, let context = job.context else {
            return
        }
        self.send(id: jobId, context: context, peerId: peerId, threadId: job.threadId)
    }

    private func fail(jobId: Int64, error: GGTikTokError) {
        guard let job = self.job(jobId) else {
            return
        }
        job.client?.cancel()
        job.client = nil
        job.state = .failed(error)
        self.sendReplacedTextIfNeeded(job)
        self.publish()
        self.updateBackgroundTask()
    }

    /// The post could not be downloaded: the user's message goes as they wrote it (the link included), once.
    private func sendReplacedTextIfNeeded(_ job: Job) {
        guard let text = job.replacedText, !job.sentLinkInstead, !job.isSent, let peerId = job.peerId, let context = job.context else {
            return
        }
        job.sentLinkInstead = true
        let message: EnqueueMessage = .message(text: text, attributes: [], inlineStickers: [:], mediaReference: nil, threadId: job.threadId, replyToMessageId: job.replyToMessageId.map { EngineMessageReplySubject(messageId: $0, quote: nil, innerSubject: nil) }, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])
        let _ = enqueueMessages(account: context.account, peerId: peerId, messages: [message]).startStandalone()
    }

    /// Photos with the add-only permission (no access to the library itself). `completion` on main.
    private static func saveToPhotos(files: [URL], isVideo: Bool, completion: @escaping (Bool) -> Void) {
        let save: () -> Void = {
            PHPhotoLibrary.shared().performChanges({
                for file in files {
                    if isVideo {
                        let _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: file)
                    } else {
                        let _ = PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: file)
                    }
                }
            }, completionHandler: { success, _ in
                DispatchQueue.main.async {
                    completion(success)
                }
            })
        }
        switch PHPhotoLibrary.authorizationStatus(for: .addOnly) {
        case .authorized, .limited:
            save()
        case .notDetermined:
            PHPhotoLibrary.requestAuthorization(for: .addOnly, handler: { status in
                if status == .authorized || status == .limited {
                    save()
                } else {
                    DispatchQueue.main.async {
                        completion(false)
                    }
                }
            })
        default:
            completion(false)
        }
    }

    private func publish() {
        self.snapshotsPromise.set(self.jobs.map { job -> GGTikTokJobSnapshot in
            var isPhotos = false
            var count = 0
            if let item = job.item {
                switch item.media {
                case .video:
                    count = 1
                case let .photos(photos):
                    isPhotos = true
                    count = photos.count
                }
            }
            return GGTikTokJobSnapshot(id: job.id, peerId: job.peerId, state: job.state, author: job.item?.author, isPhotos: isPhotos, fileCount: count, isSent: job.isSent, savesToPhotos: job.saveToPhotos, sentLinkInstead: job.sentLinkInstead, downloadedBytes: job.downloadedBytes, totalBytes: job.totalBytes, currentPhoto: job.currentPhoto)
        })
    }

    private func updateBackgroundTask() {
        let hasActive = self.jobs.contains(where: { $0.isActive })
        if hasActive {
            if self.backgroundTask == .invalid {
                self.backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "princegram.tikTok", expirationHandler: { [weak self] in
                    // The system suspends the app now: the download stops with a network error
                    // and the strip offers «Повторить».
                    self?.endBackgroundTask()
                })
            }
        } else {
            self.endBackgroundTask()
        }
    }

    private func endBackgroundTask() {
        if self.backgroundTask != .invalid {
            UIApplication.shared.endBackgroundTask(self.backgroundTask)
            self.backgroundTask = .invalid
        }
    }
}
