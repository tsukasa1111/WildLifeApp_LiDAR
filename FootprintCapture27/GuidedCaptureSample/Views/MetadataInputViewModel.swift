import SwiftUI
import CoreLocation
import os

@MainActor
final class MetadataInputViewModel: ObservableObject {
    // Footprint presence
    @Published var hasFootprint: Bool = true

    // Common fields
    @Published var weather: String = "晴れ"
    @Published var softness: Int = 2
    @Published var notes: String = ""

    // Footprint-specific
    @Published var animalType: String = "イノシシ"
    @Published var otherAnimal: String = ""
    @Published var showingFootprintAnnotation = false
    @Published var selectedImageIndex = 2
    @Published private(set) var availableImages: [URL] = []
    @Published private(set) var isLoadingImages = false
    @Published private(set) var markedImageName: String?
    @Published var showImageSelector = false

    var selectedImageURL: URL? {
        availableImages.indices.contains(selectedImageIndex) ? availableImages[selectedImageIndex] : nil
    }

    var hasCompletedAnnotation: Bool {
        guard let markedImageName else { return false }
        return selectedImageURL?.lastPathComponent == markedImageName
    }

    // Validation UI
    @Published var showValidationError: Bool = false
    @Published var validationMessage: String = ""
    @Published var isSaving: Bool = false

    let animalTypes = [
        ("イノシシ", "🐗", "Sus scrofa"),
        ("シカ", "🦌", "Cervus nippon"),
        ("その他", "🐾", "不明な動物")
    ]
    let weatherOptions = [
        ("晴れ", "☀️", "sun.max.fill"),
        ("曇り", "☁️", "cloud.fill"),
        ("雨", "🌧️", "cloud.rain.fill"),
        ("雪", "❄️", "cloud.snow.fill"),
        ("霧", "🌫️", "cloud.fog.fill"),
        ("その他", "❓", "questionmark.circle.fill")
    ]
    let softnessOptions = [
        (1, "🪨", "硬い"),
        (2, "🟤", "普通"),
        (3, "🤎", "柔らかい")
    ]

    private let logger = Logger(subsystem: GuidedCaptureSampleApp.subsystem, category: "MetadataInputVM")

    // MARK: - Validation
    var isValidInput: Bool {
        if hasFootprint && animalType == "その他" {
            let trimmed = otherAnimal.trimmingCharacters(in: .whitespacesAndNewlines)
            return !trimmed.isEmpty && trimmed.count <= 20 && notes.count <= 200
        }
        return notes.count <= 200
    }

    var validationErrors: [String] {
        var errors: [String] = []
        if hasFootprint && animalType == "その他" {
            let trimmed = otherAnimal.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { errors.append("動物名を入力してください") }
            else if trimmed.count > 20 { errors.append("動物名は20文字以内で入力してください") }
        }
        if notes.count > 200 { errors.append("メモは200文字以内で入力してください") }
        return errors
    }

    // MARK: - Actions
    func loadAvailableImages(appModel: AppDataModel) async {
        availableImages = []
        markedImageName = nil
        isLoadingImages = false
        guard let manager = appModel.captureFolderManager else { return }
        isLoadingImages = true
        do {
            let images = try await Self.listImages(in: manager.captureFolder)
            guard !Task.isCancelled else { return }
            availableImages = images
            refreshMarkup(in: manager)
            selectedImageIndex = images.firstIndex { $0.lastPathComponent == markedImageName }
                ?? max(0, min(2, images.count - 1))
        } catch {
            guard !Task.isCancelled else { return }
            logger.error("Failed to load available images: \(error.localizedDescription)")
        }
        isLoadingImages = false
    }

    private nonisolated static func listImages(in folder: URL) async throws -> [URL] {
        try GalleryRecord.imageURLs(in: folder)
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    func refreshMarkup(in manager: CaptureFolderManager) {
        guard manager.hasAnnotatedImage(), let metadata = manager.loadAnnotationMetadata(),
              !metadata.annotations.isEmpty else {
            markedImageName = nil
            return
        }
        markedImageName = metadata.sourceImageName ?? availableImages.prefix(3).last?.lastPathComponent
    }

    func saveMetadata(appModel: AppDataModel) async {
        guard !isSaving else { return }
        let errors = validationErrors
        if !errors.isEmpty {
            validationMessage = errors.joined(separator: "\n")
            showValidationError = true
            return
        }
        isSaving = true
        do {
            let metadata = TraceMetadata(
                hasFootprint: hasFootprint,
                animalType: hasFootprint ? (animalType == "その他" ? otherAnimal : animalType) : "",
                traceType: hasFootprint ? "足跡" : "調査地点",
                weather: weather,
                substrate: softnessOptions.first(where: { $0.0 == softness })?.2,
                notes: notes.isEmpty ? nil : notes,
                location: appModel.scanStartLocation,
                timestamp: Date()
            )
            guard let cfm = appModel.captureFolderManager else {
                throw NSError(domain: "MetadataInputView", code: 1, userInfo: [NSLocalizedDescriptionKey: "CaptureFolderManager not found"])
            }
            let url = cfm.captureFolder.appendingPathComponent("metadata.json")
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let json = try encoder.encode(metadata)
            try json.write(to: url, options: .atomic)
            logger.log("Saved metadata with timestamp: \(metadata.timestamp)")
            await MainActor.run {
                self.isSaving = false
                appModel.state = .metadataCompleted
            }
        } catch {
            logger.error("Failed to save metadata: \(error.localizedDescription)")
            await MainActor.run {
                self.isSaving = false
                self.validationMessage = "保存に失敗しました: \(error.localizedDescription)"
                self.showValidationError = true
            }
        }
    }
}
