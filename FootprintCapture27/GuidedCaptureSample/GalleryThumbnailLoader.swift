import Darwin
import Foundation
import ImageIO

/// One decode at a time bounds peak memory when scrolling through many large HEICs.
actor GalleryThumbnailLoader {
    static let shared = GalleryThumbnailLoader()

    private let cache = NSCache<NSString, CGImage>()

    init() {
        cache.totalCostLimit = 32 * 1024 * 1024
        cache.countLimit = 120
    }

    func thumbnail(for url: URL, maxPixelSize: Int) -> CGImage? {
        guard !Task.isCancelled, url.isFileURL, maxPixelSize > 0 else { return nil }
        // An atomic replacement can keep the path, byte count and modification time.
        // Use one filesystem lookup and include both identity and change time.
        var file = stat()
        let found = url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return false }
            return stat(path, &file) == 0
        }
        guard found, (file.st_mode & S_IFMT) == S_IFREG else { return nil }
        let modified = file.st_mtimespec
        let changed = file.st_ctimespec
        let identity = "\(file.st_dev):\(file.st_ino):\(file.st_size)"
        let version = "\(modified.tv_sec):\(modified.tv_nsec):\(changed.tv_sec):\(changed.tv_nsec)"
        let key = "\(identity):\(version):\(maxPixelSize)" as NSString
        if let cached = cache.object(forKey: key) { return cached }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard !Task.isCancelled,
              let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              !Task.isCancelled else { return nil }
        cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }
}
