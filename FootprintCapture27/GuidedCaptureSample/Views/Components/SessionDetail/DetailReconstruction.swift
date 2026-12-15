import Combine
import Foundation
import RealityKit

/// Keep a session alive until RealityKit acknowledges completion or cancellation.
/// A second window cannot start another writer for this capture in the meantime.
@MainActor
final class DetailReconstruction: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var isCancelling = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var errorMessage: String?
    private var session: PhotogrammetrySession?

    func start(in folder: URL, onSuccess: @escaping (URL) -> Void) {
        guard !isRunning else { return }
        guard !ReconstructionPipeline.isActive(in: folder) else {
            errorMessage = ReconstructionPipeline.Conflict().localizedDescription
            return
        }

        isRunning = true
        isCancelling = false
        progress = 0
        errorMessage = nil

        Task {
            defer {
                session = nil
                isRunning = false
                isCancelling = false
            }
            do {
                guard !isCancelling else { return }
                if ReconstructionPipeline.isActive(in: folder) { throw ReconstructionPipeline.Conflict() }
                if let existing = GalleryRecord.modelURL(in: folder) {
                    onSuccess(existing)
                    return
                }
                let result = try await reconstruct(in: folder)
                guard !isCancelling else { return }
                progress = 1
                onSuccess(result)
            } catch is CancellationError {
                // Discard only the temporary output. The user can retry immediately.
            } catch {
                if !isCancelling {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    func cancel() {
        guard isRunning, !isCancelling else { return }
        isCancelling = true
        session?.cancel()
    }

    private func reconstruct(in folder: URL) async throws -> URL {
        let files = FileManager.default
        let checkpoint = folder.appendingPathComponent("Checkpoint", isDirectory: true)
        try files.createDirectory(at: checkpoint, withIntermediateDirectories: true)
        var configuration = PhotogrammetrySession.Configuration()
        configuration.isObjectMaskingEnabled = false
        configuration.sampleOrdering = .unordered
        configuration.featureSensitivity = .high
        configuration.checkpointDirectory = checkpoint

        let worker = try PhotogrammetrySession(
            input: folder.appendingPathComponent(CaptureFolderManager.imagesFolderName),
            configuration: configuration
        )
        session = worker
        return try await ReconstructionPipeline.run(worker, in: folder, isCancelling: { isCancelling },
                                                    onProgress: { progress = $0 })
    }
}

/// All capture paths use the same staging and terminal-event handling.
@MainActor
enum ReconstructionPipeline {
    struct Conflict: LocalizedError {
        var errorDescription: String? { "この記録ではすでに3Dモデルを生成しています。" }
    }

    private static var activeFolders = Set<String>()

    static func isActive(in folder: URL) -> Bool {
        activeFolders.contains(folder.resolvingSymlinksInPath().path)
    }

    static func run(_ worker: PhotogrammetrySession, in folder: URL,
                    isCancelling: () -> Bool, onProgress: (Double) -> Void,
                    onStage: (TimeInterval?, String?) -> Void = { _, _ in }) async throws -> URL {
        guard !isCancelling(), !Task.isCancelled else { throw CancellationError() }
        let key = folder.resolvingSymlinksInPath().path
        guard activeFolders.insert(key).inserted else { throw Conflict() }
        defer { activeFolders.remove(key) }
        let files = FileManager.default
        let staging = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: staging) }

        let model = staging.appendingPathComponent("model-mobile.usdz")
        let cloud = staging.appendingPathComponent(CaptureFolderManager.pointCloudFileName)
        let savedCloud = folder.appendingPathComponent(CaptureFolderManager.pointCloudFileName)
        let needsCloud = !files.fileExists(atPath: savedCloud.path)
        var requests: [PhotogrammetrySession.Request] = [.modelFile(url: model)]
        if needsCloud { requests.insert(.pointCloud, at: 0) }
        try worker.process(requests: requests)

        var finished = false
        var modelCompleted = false
        var failure: Error?
        for await output in UntilProcessingCompleteFilter(input: worker.outputs) {
            // A request error is not a terminal session event. Drain the stream
            // before releasing the folder or allowing another attempt.
            guard !isCancelling(), !Task.isCancelled, failure == nil else { continue }
            switch output {
            case .requestProgress(let request, fractionComplete: let fraction):
                if case .modelFile = request, fraction.isFinite {
                    onProgress(min(1, max(0, fraction)))
                }
            case .requestProgressInfo(let request, let info):
                if case .modelFile = request {
                    onStage(info.estimatedRemainingTime, info.processingStage?.processingStageString)
                }
            case .requestComplete(.modelFile, _):
                modelCompleted = true
            case .requestComplete(.pointCloud, .pointCloud(let points)):
                do {
                    try await Self.saveCloud(points, to: cloud)
                } catch {
                    failure = error
                    worker.cancel()
                }
            case .requestError(_, let error):
                failure = error
                worker.cancel()
            case .processingComplete:
                finished = true
            case .processingCancelled:
                throw CancellationError()
            default:
                break
            }
        }

        if Task.isCancelled { worker.cancel() }
        guard !isCancelling(), !Task.isCancelled else { throw CancellationError() }
        if let failure { throw failure }
        guard finished, modelCompleted else { throw CocoaError(.fileWriteUnknown) }
        return try publish(model: model, cloud: needsCloud ? cloud : nil, in: folder)
    }

    private nonisolated static func saveCloud(_ points: PhotogrammetrySession.PointCloud, to url: URL) async throws {
        try PointCloudStorage.save(points, to: url)
    }

    /// Only move complete outputs. moveItem refuses to overwrite existing files.
    private static func publish(model: URL, cloud: URL?, in folder: URL) throws -> URL {
        let files = FileManager.default
        for url in [model, cloud].compactMap({ $0 }) {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true, (values.fileSize ?? 0) > 0 else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
        let models = folder.appendingPathComponent("Models", isDirectory: true)
        try files.createDirectory(at: models, withIntermediateDirectories: true)
        let destination = models.appendingPathComponent(model.lastPathComponent)
        let cloudDestination = folder.appendingPathComponent(CaptureFolderManager.pointCloudFileName)
        if let cloud { try files.moveItem(at: cloud, to: cloudDestination) }
        do {
            try files.moveItem(at: model, to: destination)
        } catch {
            if let cloud { try? files.moveItem(at: cloudDestination, to: cloud) }
            throw error
        }
        return destination
    }
}
