// Run via run-gallery-benchmark.sh. Times list data and cache hits, excluding UI and image decoding.
import CoreLocation
import Foundation

@main @MainActor
enum GalleryBenchmark {
    static let count = 150
    static let shots = 50
    static let warmups = 2
    static let runs = 11

    static func createFixtures(in root: URL) throws {
        let names = ["シカ", "イノシシ", "タヌキ", "キツネ", "アライグマ"]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        for i in 0..<count {
            let date = Date(timeIntervalSince1970: 1_785_550_500 + Double(i * 1800))
            let id = UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", i))!
            let folder = root.appendingPathComponent("\(date.ISO8601Format())-\(id.uuidString)", isDirectory: true)
            let images = folder.appendingPathComponent("Images", isDirectory: true)
            let models = folder.appendingPathComponent("Models", isDirectory: true)
            try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: models, withIntermediateDirectories: true)
            if i.isMultiple(of: 3) { try Data().write(to: models.appendingPathComponent("model-mobile.usdz")) }
            for n in 1...shots {
                try Data().write(to: images.appendingPathComponent(String(format: "IMG_%04d.HEIC", n)))
            }
            let metadata = BaselineMetadata(
                hasFootprint: true, animalType: names[i % names.count], traceType: "足跡",
                weather: "晴れ", substrate: "普通", notes: "林道沿い ぬかるみ付近 試験地点 \(i)",
                location: CLLocation(latitude: 35 + Double(i) / 1000, longitude: 140),
                timestamp: date, id: id
            )
            try encoder.encode(metadata).write(to: folder.appendingPathComponent("metadata.json"))
        }
    }

    typealias Sample = (newest: [URL], animal: [URL], loadMS: Double, sortMS: Double)
    static var nowMS: Double { ProcessInfo.processInfo.systemUptime * 1000 }

    static func baseline(_ root: URL) -> Sample {
        // The old view re-enumerated the gallery whenever the sort order changed.
        let start = nowMS
        let newest = BaselineGallery(root: root).results()
        let split = nowMS
        let animal = BaselineGallery(root: root, sortOrder: .animalType).results()
        return (newest, animal, split - start, nowMS - split)
    }

    static func current(_ root: URL) async throws -> Sample {
        let start = nowMS
        let records = try await GalleryReader().scan(root)
        let newest = GalleryQuery().results(in: records)
        let split = nowMS
        let animal = GalleryQuery(sort: .animalType).results(in: records)
        let end = nowMS
        precondition(records.allSatisfy { $0.imageCount == shots && $0.firstImage.lastPathComponent == "IMG_0001.HEIC" })
        precondition(records.filter(\.hasModel).count == count / 3)
        return (newest.map(\.id), animal.map(\.id), split - start, end - split)
    }

    // Include the same actor hop as a SwiftUI caller. Only time cache hits.
    static func thumbnails(_ url: URL) async -> ([Double], [Double]) {
        let old = BaselineThumbnailLoader(), current = GalleryThumbnailLoader()
        let first = await old.thumbnail(for: url, maxPixelSize: 80)
        let second = await current.thumbnail(for: url, maxPixelSize: 80)
        precondition(first?.width == 80 && second?.width == 80)
        func measure(baseline: Bool) async -> Double {
            let start = nowMS
            for _ in 0..<1_000 {
                if baseline {
                    let image = await old.thumbnail(for: url, maxPixelSize: 80)
                    precondition(image === first)
                } else {
                    let image = await current.thumbnail(for: url, maxPixelSize: 80)
                    precondition(image === second)
                }
            }
            return nowMS - start
        }
        var before = [Double](), after = [Double]()
        for run in 0..<(warmups + runs) {
            let oldFirst = run.isMultiple(of: 2)
            let a = await measure(baseline: oldFirst)
            let b = await measure(baseline: !oldFirst)
            if run >= warmups {
                before.append(oldFirst ? a : b)
                after.append(oldFirst ? b : a)
            }
        }
        return (before, after)
    }

    static func main() async throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("fixtures", isDirectory: true)
        try createFixtures(in: root)
        var before = [Sample](), after = [Sample]()
        for i in 0..<(warmups + runs) {
            let old, new: Sample
            if i.isMultiple(of: 2) {
                old = autoreleasepool { baseline(root) }
                new = try await current(root)
            } else {
                new = try await current(root)
                old = autoreleasepool { baseline(root) }
            }
            precondition(old.newest.count == count && old.animal.count == count)
            precondition(old.newest == new.newest && old.animal == new.animal, "一覧の順序が異なります")
            if i >= warmups { before.append(old); after.append(new) }
        }
        func median(_ values: [Double]) -> String { String(format: "%.3f", values.sorted()[runs / 2]) }
        print("合成 \(count)件 × \(shots)枚。予熱\(warmups)回後の\(runs)回の中央値（ms）。描画・画像デコードを除く")
        print("一覧データ作成  \(median(before.map(\.loadMS))) → \(median(after.map(\.loadMS)))")
        print("動物種別に変更  \(median(before.map(\.sortMS))) → \(median(after.map(\.sortMS)))")
        let (oldCache, newCache) = await thumbnails(URL(fileURLWithPath: "thumbnail.png"))
        print("サムネイルのキャッシュ照合1,000回  \(median(oldCache)) → \(median(newCache))")
    }
}
