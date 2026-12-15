import Foundation
import Observation

/// Only values needed by the grid. Sorting, filtering and drawing a cell never open files.
struct GalleryRecord: Identifiable, Sendable {
    let id: URL
    let firstImage: URL
    let imageCount: Int
    let hasModel: Bool
    let hasFootprint: Bool?
    let title: String
    let displayDate: String
    let date: Date?
    let searchIndex: String

    static func imageURLs(in folder: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(
            at: folder.appendingPathComponent("Images", isDirectory: true),
            includingPropertiesForKeys: [], options: .skipsHiddenFiles
        ).filter { !$0.hasDirectoryPath && ["jpg", "jpeg", "heic", "png"].contains($0.pathExtension.lowercased()) }
    }

    static func modelURL(in folder: URL) -> URL? {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: folder.appendingPathComponent("Models", isDirectory: true),
            includingPropertiesForKeys: [], options: .skipsHiddenFiles
        ) else { return nil }
        let models = files.filter { !$0.hasDirectoryPath && $0.pathExtension.lowercased() == "usdz" }
        return models.first { $0.lastPathComponent == "model-mobile.usdz" }
            ?? models.min { $0.lastPathComponent < $1.lastPathComponent }
    }
}

struct GalleryQuery: Equatable {
    enum Animal: String, CaseIterable {
        case all = "すべて", deer = "シカ", wildBoar = "イノシシ", other = "その他"
    }

    enum Footprint: String, CaseIterable {
        case all = "すべて", withFootprint = "足跡あり", withoutFootprint = "足跡なし"
    }

    enum Sort: String, CaseIterable {
        case newest = "新しい順", oldest = "古い順", animalType = "動物種別", hasModel = "3Dモデルを優先"
    }

    var text = ""
    var animal = Animal.all
    var footprint = Footprint.all
    var sort = Sort.newest

    var filterLabels: [String] {
        [animal == .all ? nil : animal.rawValue, footprint == .all ? nil : footprint.rawValue].compactMap { $0 }
    }

    var isFiltering: Bool {
        !filterLabels.isEmpty || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func normalized(_ value: String) -> String {
        let folded = value.folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "ja_JP"))
        return folded.applyingTransform(.hiraganaToKatakana, reverse: false) ?? folded
    }

    func results(in records: [GalleryRecord]) -> [GalleryRecord] {
        let terms = Self.normalized(text).split(whereSeparator: \.isWhitespace).map(String.init)
        let filtered = records.filter { record in
            switch footprint {
            case .withFootprint: guard record.hasFootprint == true else { return false }
            case .withoutFootprint: guard record.hasFootprint == false else { return false }
            case .all: break
            }
            if animal != .all {
                guard record.hasFootprint == true else { return false }
                switch animal {
                case .deer, .wildBoar: guard record.title.contains(animal.rawValue) else { return false }
                case .other:
                    if record.title.contains(Animal.deer.rawValue) || record.title.contains(Animal.wildBoar.rawValue) { return false }
                case .all: break
                }
            }
            return terms.allSatisfy { record.searchIndex.contains($0) }
        }
        return filtered.sorted { a, b in
            if sort == .animalType, a.title != b.title { return a.title < b.title }
            if sort == .hasModel, a.hasModel != b.hasModel { return a.hasModel }
            if let lhs = a.date, let rhs = b.date, lhs != rhs {
                return sort == .oldest ? lhs < rhs : lhs > rhs
            }
            if (a.date == nil) != (b.date == nil) { return a.date != nil }
            return a.id.lastPathComponent > b.id.lastPathComponent
        }
    }
}

/// Serialize full scans and single-folder refreshes off the main actor.
actor GalleryReader {
    private let displayDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.dateFormat = "yyyy/MM/dd HH:mm"
        return formatter
    }()

    func scan(_ root: URL) throws -> [GalleryRecord] {
        let folders = try FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [], options: .skipsHiddenFiles
        )
        return try folders.compactMap { folder in
            try Task.checkCancellation()
            guard folder.hasDirectoryPath else { return nil }
            return autoreleasepool { record(in: folder) }
        }
    }

    static func folderTimestamp(_ folder: URL) -> Date? {
        let prefix = String(folder.lastPathComponent.prefix(20))
        guard let date = try? Date.ISO8601FormatStyle().parse(prefix), date.ISO8601Format() == prefix else { return nil }
        return date
    }

    func record(in folder: URL) -> GalleryRecord? {
        guard let images = try? GalleryRecord.imageURLs(in: folder),
              let first = images.min(by: { $0.lastPathComponent < $1.lastPathComponent }) else { return nil }
        let data = try? Data(contentsOf: folder.appendingPathComponent("metadata.json"))
        let metadata = data.flatMap { try? JSONDecoder().decode(TraceMetadata.self, from: $0) }
        let title: String
        if let metadata {
            title = !metadata.hasFootprint ? "足跡なし" : (metadata.animalType.isEmpty ? "動物未記録" : metadata.animalType)
        } else {
            title = data == nil ? "動物未記録" : "記録を読めません"
        }
        // The folder can predate the observation or be renamed on import.
        // Sort, display and search the timestamp used by the detail screen.
        let date = metadata?.timestamp ?? Self.folderTimestamp(folder)
        let label = date.map { displayDate.string(from: $0) } ?? "日時不明"
        let fields = [title, label, metadata?.notes, metadata?.weather, metadata?.substrate, metadata?.traceType]
        return GalleryRecord(id: folder, firstImage: first, imageCount: images.count,
                             hasModel: GalleryRecord.modelURL(in: folder) != nil,
                             hasFootprint: metadata?.hasFootprint, title: title, displayDate: label, date: date,
                             searchIndex: GalleryQuery.normalized(fields.compactMap { $0 }.joined(separator: " ")))
    }
}

@MainActor @Observable
final class GalleryLibrary {
    private let reader = GalleryReader()
    private var records: [GalleryRecord] = []
    private(set) var matches: [GalleryRecord] = []
    private(set) var didLoad = false
    private(set) var readFailed = false
    var count: Int { records.count }
    var query = GalleryQuery() {
        didSet { if oldValue != query { matches = query.results(in: records) } }
    }

    func reload(from root: URL = .documentsDirectory) async {
        do {
            let updated = try await reader.scan(root)
            try Task.checkCancellation()
            records = updated
            matches = query.results(in: records)
            readFailed = false
            didLoad = true
        } catch is CancellationError {
            return
        } catch {
            readFailed = true
            didLoad = true
        }
    }

    func refresh(_ folder: URL) async {
        let updated = await reader.record(in: folder)
        guard !Task.isCancelled else { return }
        // The file manager can return /private/var for a folder originally created
        // under /var. A capture has one unique directory name within Documents.
        records.removeAll { $0.id.lastPathComponent == folder.lastPathComponent }
        if let updated { records.append(updated) }
        matches = query.results(in: records)
    }
}
