import Foundation

// The macOS check target shadows the framework session to replay failure and
// cancellation events deterministically. The app target never links this file.
enum GuidedCaptureSampleApp { static let subsystem = "ReconstructionChecks" }

enum CaptureFolderManager {
    static let imagesFolderName = "Images/"
    static let pointCloudFileName = PointCloudType.enhanced.rawValue
}
enum PointCloudStorage {
    static func save(_ cloud: PhotogrammetrySession.PointCloud, to url: URL) throws {
        try cloud.data.write(to: url)
    }
}
final class PhotogrammetrySession {
    struct Configuration {
        enum Ordering { case unordered }
        enum Sensitivity { case high }
        var isObjectMaskingEnabled = false
        var sampleOrdering = Ordering.unordered
        var featureSensitivity = Sensitivity.high
        var checkpointDirectory: URL?
    }
    enum Request { case pointCloud, modelFile(url: URL) }
    struct PointCloud { var data = Data("ply".utf8) }
    enum Result { case pointCloud(PointCloud), modelFile(URL) }
    struct Stage { var processingStageString: String? }
    struct ProgressInfo {
        var estimatedRemainingTime: TimeInterval?
        var processingStage: Stage?
    }
    enum Output {
        case requestProgressInfo(Request, ProgressInfo)
        case processingComplete, processingCancelled
        case requestError(Request, Error)
        case requestProgress(Request, fractionComplete: Double)
        case requestComplete(Request, Result)
        case idle
    }
    let outputs: AsyncStream<Output>
    let continuation: AsyncStream<Output>.Continuation
    var cancellationRequested = false
    var modelURL: URL!
    var requestedCloud = false
    static var active: PhotogrammetrySession?
    init(input: URL, configuration: Configuration) throws {
        let (stream, sender) = AsyncStream.makeStream(of: Output.self)
        outputs = stream
        continuation = sender
        Self.active = self
    }
    func process(requests: [Request]) throws {
        for request in requests {
            switch request {
            case .pointCloud: requestedCloud = true
            case let .modelFile(url):
                modelURL = url
                try Data("partial".utf8).write(to: url)
            }
        }
    }
    func complete() throws {
        if requestedCloud {
            continuation.yield(.requestComplete(.pointCloud, .pointCloud(PointCloud())))
        }
        try Data("complete".utf8).write(to: modelURL)
        continuation.yield(.requestProgress(.modelFile(url: modelURL), fractionComplete: 1))
        continuation.yield(.requestComplete(.modelFile(url: modelURL), .modelFile(modelURL)))
        continuation.yield(.processingComplete)
    }
    func cancel() { cancellationRequested = true }
}

@main @MainActor
struct ReconstructionChecks {
    static func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(4))
        }
        throw CocoaError(.fileReadUnknown)
    }
    static func main() async throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let images = folder.appendingPathComponent("Images", isDirectory: true)
        let original = images.appendingPathComponent("mock.HEIC")
        let cloud = folder.appendingPathComponent(CaptureFolderManager.pointCloudFileName)
        let model = folder.appendingPathComponent("Models/model-mobile.usdz")
        let sidecar = folder.appendingPathComponent("scan_location.json")
        defer { try? files.removeItem(at: folder) }
        try files.createDirectory(at: images, withIntermediateDirectories: true)
        try Data("untouched".utf8).write(to: original)
        try Data(#"{"latitude":103,"longitude":181}"#.utf8).write(to: sidecar)
        let loaded = await SessionDetailData.load(from: folder)
        precondition(loaded.location == nil && !loaded.metadataReadFailed)
        try Data(#"{"latitude":36,"longitude":145}"#.utf8).write(to: sidecar)
        let checked = await SessionDetailData.load(from: folder)
        precondition(checked.location?.coordinate.latitude == 36)
        print("PASS valid coordinates and invalid sidecar")
        let a = DetailReconstruction()
        let b = DetailReconstruction()
        var successes = 0
        let onSuccess: (URL) -> Void = { _ in successes += 1 }
        func start(_ controller: DetailReconstruction) async throws -> PhotogrammetrySession {
            let previous = PhotogrammetrySession.active
            controller.start(in: folder, onSuccess: onSuccess)
            try await waitUntil {
                PhotogrammetrySession.active !== previous && PhotogrammetrySession.active?.modelURL != nil
            }
            return PhotogrammetrySession.active!
        }

        a.start(in: folder, onSuccess: onSuccess)
        a.cancel()
        try await waitUntil { !a.isRunning }
        precondition(PhotogrammetrySession.active == nil && successes == 0)
        a.start(in: folder, onSuccess: onSuccess)
        a.start(in: folder, onSuccess: onSuccess)
        b.start(in: folder, onSuccess: onSuccess)
        try await waitUntil { PhotogrammetrySession.active?.modelURL != nil && !b.isRunning }
        let first = PhotogrammetrySession.active!
        precondition(a.isRunning && !b.isRunning && b.errorMessage != nil)
        let competing = try PhotogrammetrySession(input: images, configuration: .init())
        do {
            _ = try await ReconstructionPipeline.run(competing, in: folder.appendingPathComponent("."),
                                                       isCancelling: { false }, onProgress: { _ in })
            preconditionFailure("second writer accepted")
        } catch is ReconstructionPipeline.Conflict {}
        precondition(competing.modelURL == nil)
        a.cancel()
        b.start(in: folder, onSuccess: onSuccess)
        precondition(first.cancellationRequested && a.isCancelling && !b.isRunning)
        first.continuation.yield(.processingCancelled)
        try await waitUntil { !a.isRunning }
        precondition(successes == 0 && a.errorMessage == nil)
        precondition(!files.fileExists(atPath: first.modelURL.path))
        precondition(!files.fileExists(atPath: model.path))
        print("PASS early cancel, double tap, second window and cancel acknowledgement")
        let second = try await start(b)
        second.continuation.yield(.requestError(.pointCloud, CocoaError(.fileWriteOutOfSpace)))
        try await waitUntil { second.cancellationRequested }
        precondition(b.isRunning && b.errorMessage == nil)
        second.continuation.yield(.processingComplete)
        try await waitUntil { !b.isRunning }
        precondition(successes == 0 && b.errorMessage != nil)
        precondition(!files.fileExists(atPath: model.path) && !files.fileExists(atPath: cloud.path))
        print("PASS request error holds lock through terminal, temporary output cleanup")
        let third = try await start(b)
        third.continuation.finish()
        try await waitUntil { !b.isRunning }
        precondition(b.errorMessage != nil && !files.fileExists(atPath: model.path))
        print("PASS stream interrupted before completion")
        let fourth = try await start(b)
        try files.createDirectory(at: model.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("existing".utf8).write(to: model)
        try fourth.complete()
        try await waitUntil { !b.isRunning }
        precondition(b.errorMessage != nil && successes == 0)
        let untouched = try Data(contentsOf: model)
        precondition(untouched == Data("existing".utf8) && !files.fileExists(atPath: cloud.path))
        try files.removeItem(at: model)
        print("PASS destination conflict preserves existing model, rolls back new point cloud")
        let fifth = try await start(b)
        try fifth.complete()
        try await waitUntil { !b.isRunning }
        let modelOutput = try Data(contentsOf: model)
        let cloudOutput = try Data(contentsOf: cloud)
        precondition(b.errorMessage == nil && successes == 1 && modelOutput == Data("complete".utf8) && cloudOutput == Data("ply".utf8))
        try files.removeItem(at: model)
        try Data("original point cloud".utf8).write(to: cloud)
        let sixth = try await start(a)
        precondition(!sixth.requestedCloud)
        try sixth.complete()
        try await waitUntil { !a.isRunning }
        let kept = try Data(contentsOf: cloud)
        let keptImage = try Data(contentsOf: original)
        precondition(kept == Data("original point cloud".utf8) && keptImage == Data("untouched".utf8) && successes == 2)
        print("PASS retry success, preserve preexisting point cloud and image")

        try files.removeItem(at: model)
        let interrupted = try await start(a)
        interrupted.continuation.yield(.processingComplete)
        try await waitUntil { !a.isRunning }
        precondition(a.errorMessage != nil && !files.fileExists(atPath: model.path))
        let late = try await start(a)
        a.cancel()
        try late.complete()
        try await waitUntil { !a.isRunning }
        precondition(a.errorMessage == nil && successes == 2 && !files.fileExists(atPath: model.path))
        print("PASS missing model result and late success after cancellation")
    }
}
