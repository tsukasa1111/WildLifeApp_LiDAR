import Foundation
import ImageIO

@main @MainActor
struct LibraryChecks {
    static func main() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: root) }
        func capture(_ name: String, _ metadata: String?) throws -> URL {
            let folder = root.appendingPathComponent(name, isDirectory: true)
            let images = folder.appendingPathComponent("Images")
            try files.createDirectory(at: images, withIntermediateDirectories: true)
            for name in ["b.HEIC", "a.jpg", "thumb.txt", ".hidden.jpeg"] {
                try Data().write(to: images.appendingPathComponent(name))
            }
            try metadata?.write(to: folder.appendingPathComponent("metadata.json"), atomically: true, encoding: .utf8)
            return folder
        }

        let deer = #"{"animalType":"シカ","traceType":"足跡","notes":"林道 Test","timestamp":"2026-11-20T09:00:00Z"}"#
        let survey = #"{"animalType":"","traceType":"調査地点","hasFootprint":false,"timestamp":1794911460}"#
        let folder = try capture("2026-11-20T08:59:00Z-a", deer)
        let site = try capture("2026-11-17T09:00:00Z-b", survey)
        let draft = try capture("draft", nil)
        _ = try capture("damaged", "{")
        try files.createDirectory(at: root.appendingPathComponent("empty/Images"), withIntermediateDirectories: true)
        let models = site.appendingPathComponent("Models")
        try files.createDirectory(at: models, withIntermediateDirectories: false)
        for name in ["a.USDZ", "model-mobile.usdz"] { try Data([1]).write(to: models.appendingPathComponent(name)) }
        precondition(GalleryRecord.modelURL(in: site)?.lastPathComponent == "model-mobile.usdz")
        let library = GalleryLibrary()
        await library.reload(from: root)
        precondition(library.didLoad && !library.readFailed && library.count == 4)
        precondition(library.matches[0].id.lastPathComponent == folder.lastPathComponent && library.matches[0].imageCount == 2)
        precondition(library.matches[0].firstImage.lastPathComponent == "a.jpg")
        library.query = GalleryQuery(sort: .oldest)
        precondition(library.matches.first?.id.lastPathComponent == site.lastPathComponent)
        library.query = GalleryQuery(sort: .hasModel)
        precondition(library.matches.first?.id.lastPathComponent == site.lastPathComponent)
        library.query = GalleryQuery(animal: .other)
        precondition(library.matches.isEmpty)
        library.query = GalleryQuery(footprint: .withoutFootprint)
        precondition(library.matches.map(\.id.lastPathComponent) == [site.lastPathComponent])
        library.query = GalleryQuery(text: "しか　林道 TEST 2026/11", animal: .deer, footprint: .withFootprint)
        precondition(library.matches.map(\.id.lastPathComponent) == [folder.lastPathComponent])
        try survey.write(to: folder.appendingPathComponent("metadata.json"), atomically: true, encoding: .utf8)
        library.query.text = "ｼｶ"
        precondition(library.matches.count == 1)
        await library.refresh(folder)
        precondition(library.matches.isEmpty && library.count == 4)
        library.query = GalleryQuery()
        try files.removeItem(at: draft)
        await library.refresh(draft)
        await library.reload(from: draft)
        precondition(library.readFailed && library.count == 3)
        await library.reload(from: root)
        precondition(!library.readFailed && library.count == 3)

        func timestamp(_ value: String) throws -> Date {
            let json = deer.replacingOccurrences(of: "2026-11-20T09:00:00Z", with: value)
            return try JSONDecoder().decode(TraceMetadata.self, from: Data(json.utf8)).timestamp
        }
        let utc = try timestamp("2026-11-20T09:00:00Z")
        let snapshot = try await GalleryReader().scan(root)
        precondition(snapshot.first { $0.id.lastPathComponent == folder.lastPathComponent }?.date == Date(timeIntervalSince1970: 1794911460))
        for image in [CGSize(width: 1024, height: 1024), CGSize(width: 4032, height: 3024), CGSize(width: 3024, height: 4032)] {
            let fitted = ImageDisplayRect.aspectFitRect(imageSize: image, in: CGSize(width: 393, height: 580))
            let edit = ImageDisplayRect.markerSize(44.8, in: fitted.size)
            let export = ImageDisplayRect.markerSize(44.8, in: image)
            precondition(abs(edit / fitted.width - export / image.width) < 0.000001)
            precondition(abs(edit / fitted.height - export / image.height) < 0.000001)
        }
        let offset = try timestamp("2026-11-20T18:00:00+09:00")
        let fractional = try timestamp("2026-11-20T09:00:00.123Z")
        precondition(utc == offset && abs(fractional.timeIntervalSince(utc) - 0.123) < 0.001)
        for invalid in ["2026-02-30T12:00:00Z", "2026-11-20T09:00:00Zbad", "not-a-date"] {
            precondition((try? timestamp(invalid)) == nil)
        }

        let photo = folder.appendingPathComponent("annotated_footprints.jpg")
        let json = folder.appendingPathComponent("footprint_annotations.json")
        let old = Data([1, 2, 3])
        try FootprintAnnotationStore.write(jpeg: old, metadata: Data([4]), imageURL: photo, metadataURL: json)
        // Force the second rename to fail and verify the original JPEG survives.
        let badTarget = folder.appendingPathComponent("Images", isDirectory: true)
        for alreadySaved in [true, false] {
            if !alreadySaved { try files.removeItem(at: photo) }
            do {
                try FootprintAnnotationStore.write(jpeg: Data([9]), metadata: Data([8]), imageURL: photo, metadataURL: badTarget)
                preconditionFailure("Expected failed metadata rename")
            } catch {
                precondition((try? Data(contentsOf: photo)) == (alreadySaved ? old : nil))
                precondition((try? Data(contentsOf: json)) == Data([4]))
            }
        }
        let icon = URL(fileURLWithPath: "GuidedCaptureSample/Assets.xcassets/AppIcon.appiconset/appstore.png")
        try files.copyItem(at: icon, to: photo)
        let preservedDate = Date(timeIntervalSince1970: 1794911460)
        try files.setAttributes([.modificationDate: preservedDate], ofItemAtPath: photo.path)
        let loader = GalleryThumbnailLoader()
        let image = await loader.thumbnail(for: photo, maxPixelSize: 80)
        let cached = await loader.thumbnail(for: photo, maxPixelSize: 80)
        precondition(image?.width == 80 && cached === image)
        let smaller = await loader.thumbnail(for: photo, maxPixelSize: 40)
        precondition(smaller?.width == 40)
        // Replacing an image can preserve its path, timestamp and byte count.
        // Corrupt content must never show the previous observation.
        let original = try Data(contentsOf: photo)
        try Data(repeating: 0, count: original.count).write(to: photo, options: .atomic)
        try files.setAttributes([.modificationDate: preservedDate], ofItemAtPath: photo.path)
        let stale = await loader.thumbnail(for: photo, maxPixelSize: 80)
        precondition(stale == nil)
        try original.write(to: photo, options: .atomic)
        let restored = await loader.thumbnail(for: photo, maxPixelSize: 80)
        precondition(restored?.width == 80)
        try old.write(to: photo, options: .atomic)
        let invalid = await loader.thumbnail(for: photo, maxPixelSize: 80)
        precondition(invalid == nil)
        print("Gallery, dates, thumbnail cache and annotation rollback checks passed")
    }
}
