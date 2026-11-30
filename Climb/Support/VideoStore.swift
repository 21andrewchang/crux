import AVFoundation
import ImageIO
import UIKit

/// Owns the on-disk video and thumbnail files backing `Attempt`.
enum VideoStore {
    static let directory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Attempts", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// Moves a freshly captured recording into permanent storage and renders its poster
    /// frame, so inline rows can draw immediately without touching AVFoundation.
    ///
    /// The source extension is kept: recordings are always `.mov`, but a video picked
    /// out of Photos can just as easily be `.mp4`, and AVFoundation reads the container
    /// the name promises.
    static func ingest(recordingAt source: URL, attemptID: UUID) async
        -> (video: String, thumbnail: String?, duration: TimeInterval)
    {
        let ext = source.pathExtension.isEmpty ? "mov" : source.pathExtension
        let videoName = "\(attemptID.uuidString).\(ext)"
        let destination = directory.appendingPathComponent(videoName)
        try? FileManager.default.removeItem(at: destination)
        do {
            try FileManager.default.moveItem(at: source, to: destination)
        } catch {
            try? FileManager.default.copyItem(at: source, to: destination)
        }

        let asset = AVURLAsset(url: destination)
        let duration = (try? await asset.load(.duration).seconds) ?? 0
        let thumbnailName = await renderThumbnail(for: asset, attemptID: attemptID)
        return (videoName, thumbnailName, duration.isFinite ? duration : 0)
    }

    private static func renderThumbnail(for asset: AVURLAsset, attemptID: UUID) async -> String? {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 400, height: 400)
        let time = CMTime(seconds: 0.1, preferredTimescale: 600)
        guard let cgImage = try? await generator.image(at: time).image,
              let data = UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.8)
        else { return nil }

        let name = "\(attemptID.uuidString).jpg"
        try? data.write(to: directory.appendingPathComponent(name), options: .atomic)
        return name
    }

    /// Puts every recording back into the device's iCloud backup.
    ///
    /// Videos used to be left out of it because each one also went to the camera roll,
    /// and Photos was the backed-up copy. Nothing goes to Photos on its own any more,
    /// so the app's copy is the only one, and a restore without it would bring back
    /// every attempt with its video missing. Run once per launch: it only clears a flag
    /// older builds set, and is a no-op once they are all clear.
    static func includeVideosInBackup() {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isExcludedFromBackupKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        for var file in files {
            let excluded = try? file.resourceValues(forKeys: [.isExcludedFromBackupKey])
                .isExcludedFromBackup
            guard excluded == true else { continue }
            var values = URLResourceValues()
            values.isExcludedFromBackup = false
            try? file.setResourceValues(values)
        }
    }

    static func delete(_ attempt: Attempt) {
        if let name = attempt.thumbnailFilename { thumbnails.removeObject(forKey: name as NSString) }
        for url in [attempt.videoURL, attempt.thumbnailURL].compactMap({ $0 }) {
            try? FileManager.default.removeItem(at: url)
        }
        // Its bookmarks' posters too.
        let prefix = "\(attempt.id.uuidString)-mark-"
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for file in files where file.hasPrefix(prefix) {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(file))
        }
    }

    /// The poster frame for a go, read off disk once and kept.
    ///
    /// Every card that draws one asks for it from inside its own body, and a body runs
    /// far more often than a file changes — so `UIImage(contentsOfFile:)` there meant a
    /// read and a JPEG decode on the main thread every time a row was rebuilt, which is
    /// every row the page passes on its way to somewhere. Decoded eagerly rather than
    /// lazily for the same reason: `UIImage` otherwise defers the work to the first
    /// draw, which puts it back on the frame it was taken off.
    ///
    /// An `NSCache` rather than a dictionary because these are images and the system is
    /// allowed to want the memory back — a dropped one costs a re-read, not a wrong row.
    static func thumbnail(for attempt: Attempt) -> UIImage? {
        guard let name = attempt.thumbnailFilename else { return nil }
        let key = name as NSString
        if let cached = thumbnails.object(forKey: key) { return cached }
        guard let image = UIImage(contentsOfFile: directory.appendingPathComponent(name).path)?
            .preparingForDisplay() else { return nil }
        thumbnails.setObject(image, forKey: key, cost: cost(image))
        return image
    }

    /// Bounded, so a scroll through every video cannot hold every poster at once: a
    /// grid tile's poster is about 0.6 MB decoded, so this keeps a few hundred.
    private static let thumbnails: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 160 * 1024 * 1024
        return cache
    }()

    private static func cost(_ image: UIImage) -> Int {
        guard let cg = image.cgImage else { return 0 }
        return cg.bytesPerRow * cg.height
    }

    /// The poster if it is already decoded, without touching the disk — for a grid
    /// tile to draw it on its first frame when it can.
    static func cachedThumbnail(for attempt: Attempt) -> UIImage? {
        cachedThumbnail(named: attempt.thumbnailFilename)
    }

    static func cachedThumbnail(named name: String?) -> UIImage? {
        guard let name else { return nil }
        return thumbnails.object(forKey: name as NSString)
    }

    /// The poster, read and decoded off the main thread. For the Videos and Bookmarks
    /// grids, which pass hundreds of tiles in one flick: the synchronous read above is
    /// a few milliseconds a tile, and a row of three on one frame is a dropped frame.
    static func loadThumbnail(for attempt: Attempt) async -> UIImage? {
        await loadThumbnail(named: attempt.thumbnailFilename)
    }

    /// A bookmark's poster: the frame its clip starts on, kept beside the attempt's own
    /// and named after it, so deleting the attempt can find it.
    static func bookmarkThumbnailName(attemptID: UUID, start: TimeInterval) -> String {
        "\(attemptID.uuidString)-mark-\(Int((start * 1000).rounded())).jpg"
    }

    /// The poster by name, or — when that file is not there yet — the frame at `time`
    /// of the video, rendered and written under that name first. A bookmark's tile
    /// costs one frame grab the first time it is drawn, and a file read after.
    static func loadThumbnail(named name: String?, renderingFrom video: URL?,
                              at time: TimeInterval) async -> UIImage? {
        if let image = await loadThumbnail(named: name) { return image }
        guard let name, let video else { return nil }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 400, height: 400)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.1, preferredTimescale: 600)
        guard let cg = try? await generator.image(at: CMTime(seconds: max(time, 0.1),
                                                             preferredTimescale: 600)).image,
              let data = UIImage(cgImage: cg).jpegData(compressionQuality: 0.8)
        else { return nil }
        try? data.write(to: directory.appendingPathComponent(name), options: .atomic)
        return await loadThumbnail(named: name)
    }

    /// The same, from the file name alone — for tiles that hold no model.
    static func loadThumbnail(named name: String?) async -> UIImage? {
        guard let name else { return nil }
        let key = name as NSString
        if let cached = thumbnails.object(forKey: key) { return cached }
        let url = directory.appendingPathComponent(name)
        let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                      kCGImageSourceShouldCacheImmediately: true,
                      kCGImageSourceThumbnailMaxPixelSize: 400,
                  ] as CFDictionary)
            else { return nil }
            return UIImage(cgImage: cg)
        }.value
        if let image { thumbnails.setObject(image, forKey: key, cost: cost(image)) }
        return image
    }
}
