import Foundation
import Darwin

/// Stage both files in the capture folder so running out of space won't overwrite
/// the saved photo before the annotation data has been written.
enum FootprintAnnotationStore {
    static func write(jpeg: Data, metadata: Data, imageURL: URL, metadataURL: URL) throws {
        let files = FileManager.default
        let staging = imageURL.deletingLastPathComponent()
            .appendingPathComponent(".annotations-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: staging, withIntermediateDirectories: false)
        var keepBackup = false
        defer {
            if !keepBackup { try? files.removeItem(at: staging) }
        }
        let photo = staging.appendingPathComponent("new.jpg")
        let json = staging.appendingPathComponent("new.json")
        let backup = staging.appendingPathComponent("previous.jpg")
        try jpeg.write(to: photo)
        try metadata.write(to: json)

        var isDirectory: ObjCBool = false
        let hadPhoto = files.fileExists(atPath: imageURL.path, isDirectory: &isDirectory)
        if hadPhoto {
            guard !isDirectory.boolValue else { throw CocoaError(.fileWriteFileExists) }
            do {
                try files.linkItem(at: imageURL, to: backup)
            } catch {
                try files.copyItem(at: imageURL, to: backup)
            }
        }

        try replace(photo, at: imageURL)
        do {
            try replace(json, at: metadataURL)
        } catch {
            // rename leaves the old JSON untouched on failure. Restore its matching
            // JPEG, retaining the backup for recovery if even that operation fails.
            if hadPhoto {
                keepBackup = true
                try replace(backup, at: imageURL)
                keepBackup = false
            } else {
                try files.removeItem(at: imageURL)
            }
            throw error
        }
    }

    private static func replace(_ source: URL, at destination: URL) throws {
        guard Darwin.rename(source.path, destination.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}
