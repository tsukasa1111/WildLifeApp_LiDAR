import Foundation
import RealityKit
import SwiftUI
import os

private let logger = Logger(subsystem: GuidedCaptureSampleApp.subsystem, category: "ReconstructionPrimaryView")

struct ReconstructionPrimaryView: View {
    @EnvironmentObject var appModel: AppDataModel
    @State private var modelURL: URL?

    var body: some View {
        if let modelURL {
            ModelView(modelFile: modelURL, endCaptureCallback: { [weak appModel] in
                appModel?.endCapture()
            })
            .onAppear { UIApplication.shared.isIdleTimerDisabled = false }
        } else {
            ReconstructionProgressView(modelURL: $modelURL)
        }
    }
}

struct ReconstructionProgressView: View {
    @EnvironmentObject var appModel: AppDataModel
    @Binding var modelURL: URL?

    @State private var progress: Float = 0
    @State private var imageCount: Int?
    @State private var estimatedRemainingTime: TimeInterval?
    @State private var processingStageDescription: String?
    @State private var errorMessage = ""
    @State private var showingError = false
    @State private var isCancelling = false

    var body: some View {
        VStack(spacing: 0) {
            if !showingError {
                HStack {
                    Button(isCancelling ? "中止しています…" : "キャンセル") {
                        isCancelling = true
                        appModel.photogrammetrySession?.cancel()
                    }
                    .disabled(isCancelling)
                    .font(.headline)
                    .padding(30)
                    Spacer()
                }
            }

            Spacer()
            Text("3Dモデルを生成中")
                .font(.largeTitle)
                .fontWeight(.bold)
            Spacer()
            ProgressBarView(
                progress: progress,
                imageCount: imageCount,
                estimatedRemainingTime: estimatedRemainingTime,
                processingStageDescription: processingStageDescription
            )
            .padding(.horizontal, 24)
            .task(id: appModel.captureFolderManager?.captureFolder) {
                // Capture has finished. Count its files once, independently of model generation.
                imageCount = nil
                guard let folder = appModel.captureFolderManager?.captureFolder else { return }
                let count = await Self.countImages(in: folder)
                guard !Task.isCancelled, folder == appModel.captureFolderManager?.captureFolder else { return }
                imageCount = count
            }
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .alert("3Dモデルを生成できませんでした", isPresented: $showingError) {
            Button("撮影へ戻る") { appModel.state = .restart }
        } message: {
            Text(errorMessage)
        }
        .onDisappear {
            if modelURL == nil { appModel.photogrammetrySession?.cancel() }
        }
        .task {
            guard let session = appModel.photogrammetrySession,
                  let folder = appModel.captureFolderManager else {
                showError("再構成セッションまたはキャプチャフォルダが見つかりません。")
                return
            }

            do {
                let model = try await ReconstructionPipeline.run(
                    session, in: folder.captureFolder, isCancelling: { isCancelling },
                    onProgress: { progress = Float($0) },
                    onStage: { remaining, description in
                        estimatedRemainingTime = remaining
                        processingStageDescription = description
                    }
                )
                guard !Task.isCancelled else { return }
                if isCancelling { throw CancellationError() }
                modelURL = model
                appModel.state = .viewing
            } catch is CancellationError {
                guard !Task.isCancelled else { return }
                appModel.state = .restart
            } catch {
                guard !Task.isCancelled else { return }
                showError(error.localizedDescription)
            }
        }
    }

    private nonisolated static func countImages(in folder: URL) async -> Int? {
        try? GalleryRecord.imageURLs(in: folder).count
    }

    private func showError(_ message: String) {
        logger.error("Reconstruction failed: \(message)")
        errorMessage = message
        showingError = true
    }
}

// A single PLY preserves the points returned by PhotogrammetrySession.
// Write in chunks so large captures do not require another full copy in memory.
enum PointCloudStorage {
    static func save(_ pointCloud: PhotogrammetrySession.PointCloud, to url: URL) throws {
        let temporaryURL = url.deletingLastPathComponent()
            .appendingPathComponent(".\(UUID().uuidString).ply")
        let header = """
        ply
        format ascii 1.0
        comment PhotogrammetrySession point cloud
        element vertex \(pointCloud.points.count)
        property float x
        property float y
        property float z
        property uchar red
        property uchar green
        property uchar blue
        property uchar alpha
        end_header

        """

        try Data().write(to: temporaryURL)
        let handle = try FileHandle(forWritingTo: temporaryURL)
        do {
            try handle.write(contentsOf: Data(header.utf8))
            var buffer = Data()
            buffer.reserveCapacity(1_048_576)
            for point in pointCloud.points {
                let position = point.position
                let color = point.color
                let line = String(
                    format: "%.6f %.6f %.6f %d %d %d %d\n",
                    Double(position.x), Double(position.y), Double(position.z),
                    Int(color.x), Int(color.y), Int(color.z), Int(color.w)
                )
                buffer.append(contentsOf: line.utf8)
                if buffer.count >= 1_048_576 {
                    try handle.write(contentsOf: buffer)
                    buffer.removeAll(keepingCapacity: true)
                }
            }
            if !buffer.isEmpty {
                try handle.write(contentsOf: buffer)
            }
            try handle.close()

            if FileManager.default.fileExists(atPath: url.path) {
                _ = try FileManager.default.replaceItemAt(url, withItemAt: temporaryURL)
            } else {
                try FileManager.default.moveItem(at: temporaryURL, to: url)
            }
        } catch {
            try? handle.close()
            try? FileManager.default.removeItem(at: temporaryURL)
            throw error
        }
    }
}

extension PhotogrammetrySession.Output.ProcessingStage {
    var processingStageString: String? {
        switch self {
        case .preProcessing: return "前処理中…"
        case .imageAlignment: return "画像を整列中…"
        case .pointCloudGeneration: return "点群を生成中…"
        case .meshGeneration: return "メッシュを生成中…"
        case .textureMapping: return "テクスチャをマッピング中…"
        case .optimization: return "最適化中…"
        default: return nil
        }
    }
}
