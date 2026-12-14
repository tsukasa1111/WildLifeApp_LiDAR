/*
See the LICENSE.txt file for this sample’s licensing information.

Abstract:
Top overlay button implementation for the capture overlay view.
*/

import CoreLocation
import SwiftUI

struct SessionDetailView: View {
    private struct PhotoSession: Identifiable {
        let manager: CaptureFolderManager
        var id: URL { manager.captureFolder }
    }

    @Environment(\.dismiss) private var dismiss
    let captureFolderURL: URL
    let imageCount: Int
    let onModelGenerated: (() -> Void)?

    @State private var detail: SessionDetailData?
    @StateObject private var reconstruction = DetailReconstruction()
    @State private var editDraft: TraceMetadata?
    @State private var showModel = false
    @State private var thumbnailImage: CGImage?
    @State private var photoSession: PhotoSession?
    @State private var photoFolderError = false

    init(captureFolderURL: URL, imageCount: Int, onModelGenerated: (() -> Void)? = nil) {
        self.captureFolderURL = captureFolderURL
        self.imageCount = imageCount
        self.onModelGenerated = onModelGenerated
    }

    var body: some View {
        NavigationStack {
            Group {
                if let detail, detail.folder == captureFolderURL {
                    ScrollView {
                        VStack(spacing: 0) {
                            SessionHeroSection(thumbnailImage: thumbnailImage, hasModel: detail.modelURL != nil,
                                               isReconstructing: reconstruction.isRunning)
                            contentSections(detail)
                        }
                    }
                } else {
                    ProgressView("記録を読み込み中…")
                }
            }
            .navigationTitle("キャプチャ詳細")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("編集") { beginEditing() }
                        .disabled(reconstruction.isRunning || detail?.folder != captureFolderURL || detail?.metadataReadFailed == true)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("閉じる") { dismiss() }
                        .disabled(reconstruction.isRunning)
                }
            }
            .sheet(item: $editDraft) { draft in
                MetadataEditor(metadata: draft, onSave: { updated in
                    try saveMetadata(updated)
                    editDraft = nil
                }, onCancel: { editDraft = nil })
            }
            .task(id: captureFolderURL) {
                if detail?.folder != captureFolderURL {
                    thumbnailImage = nil
                    let loaded = await SessionDetailData.load(from: captureFolderURL)
                    guard !Task.isCancelled else { return }
                    detail = loaded
                }
                guard thumbnailImage == nil, let firstImage = detail?.images.first else { return }
                let thumbnail = await GalleryThumbnailLoader.shared.thumbnail(for: firstImage, maxPixelSize: 1200)
                guard !Task.isCancelled else { return }
                thumbnailImage = thumbnail
            }
        }
        .interactiveDismissDisabled(reconstruction.isRunning)
        .onDisappear { reconstruction.cancel() }
    }

    private func contentSections(_ detail: SessionDetailData) -> some View {
        VStack(spacing: 24) {
            if let metadata = detail.metadata {
                MetadataCard(metadata: metadata)
                    .padding(.horizontal)
                if metadata.hasFootprint && !detail.images.isEmpty {
                    Button("足跡画像を確認") {
                        do {
                            let manager = try CaptureFolderManager(existingFolder: captureFolderURL)
                            photoSession = PhotoSession(manager: manager)
                        } catch {
                            photoFolderError = true
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(reconstruction.isRunning)
                }
            } else if detail.metadataReadFailed {
                Label("記録を読み込めませんでした。元のデータを保護するため、編集できません。", systemImage: "exclamationmark.triangle")
                    .font(.subheadline)
                    .padding(.horizontal)
            } else {
                Button("詳細情報を追加") { beginEditing() }
                    .buttonStyle(.bordered)
                    .disabled(reconstruction.isRunning)
            }
            if reconstruction.isRunning || reconstruction.errorMessage != nil {
                StatusCard(
                    hasModel: detail.modelURL != nil,
                    isReconstructing: reconstruction.isRunning,
                    isCancelling: reconstruction.isCancelling,
                    reconstructionProgress: reconstruction.progress,
                    reconstructionError: reconstruction.errorMessage
                )
                .padding(.horizontal)
            }

            ActionButtonsSection(
                hasModel: detail.modelURL != nil,
                isReconstructing: reconstruction.isRunning,
                modelURL: detail.modelURL,
                pointCloudType: detail.pointCloudType,
                captureFolderURL: captureFolderURL,
                showModel: $showModel,
                onGenerateModel: startReconstruction,
                isCancelling: reconstruction.isCancelling,
                onCancel: reconstruction.cancel
            )
            .padding(.horizontal)

            locationInfoSection(detail.location)
                .padding(.horizontal)

            Spacer(minLength: 20)
        }
        .sheet(item: $photoSession) { session in
            GC_FootprintConfirmationView(
                availableImages: detail.images,
                initialSelectedIndex: min(2, max(0, detail.images.count - 1)),
                captureFolderManager: session.manager,
                onDismiss: { photoSession = nil }
            )
        }
        .alert("キャプチャフォルダを開けませんでした", isPresented: $photoFolderError) {
            Button("閉じる", role: .cancel) {}
        }
    }

    private func startReconstruction() {
        guard detail?.folder == captureFolderURL, detail?.modelURL == nil else { return }
        reconstruction.start(in: captureFolderURL) { modelURL in
            self.detail?.modelURL = modelURL
            let cloudURL = captureFolderURL.appendingPathComponent(CaptureFolderManager.pointCloudFileName)
            if self.detail?.pointCloudType != .research, FileManager.default.fileExists(atPath: cloudURL.path) {
                self.detail?.pointCloudType = .enhanced
            }
            onModelGenerated?()
        }
    }

    private func beginEditing() {
        guard let detail, !detail.metadataReadFailed else { return }
        if let metadata = detail.metadata {
            editDraft = metadata
        } else {
            let timestamp = ISO8601DateFormatter().date(from: String(captureFolderURL.lastPathComponent.prefix(20)))
            editDraft = TraceMetadata(hasFootprint: true, animalType: "", traceType: "足跡",
                                      location: detail.location, timestamp: timestamp ?? Date())
        }
    }

    private func saveMetadata(_ metadata: TraceMetadata) throws {
        let url = captureFolderURL.appendingPathComponent("metadata.json")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .prettyPrinted
        try encoder.encode(metadata).write(to: url, options: .atomic)
        detail?.metadata = metadata
    }

    // MARK: - Location Info Section

    private func locationInfoSection(_ location: CLLocation?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("位置情報", systemImage: "location.fill")
                    .font(.headline)
                    .fontWeight(.semibold)
                    .foregroundColor(.red)
                Text("(自動取得)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
            }

            if let location = location {
                VStack(alignment: .leading, spacing: 12) {
                    // Coordinates Info
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("緯度:")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .frame(width: 40, alignment: .leading)
                            Text("\(location.coordinate.latitude, specifier: "%.6f")")
                                .font(.system(.caption, design: .monospaced))
                                .foregroundColor(.primary)
                            Spacer()
                        }

                        HStack {
                            Text("経度:")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .frame(width: 40, alignment: .leading)
                            Text("\(location.coordinate.longitude, specifier: "%.6f")")
                                .font(.system(.caption, design: .monospaced))
                                .foregroundColor(.primary)
                            Spacer()
                        }

                        if location.horizontalAccuracy >= 0, location.horizontalAccuracy < Double(Int.max) {
                            HStack {
                                Text("精度:")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .frame(width: 40, alignment: .leading)
                                Text("±\(Int(location.horizontalAccuracy))m")
                                    .font(.caption)
                                    .foregroundColor(location.horizontalAccuracy < 10 ? .green : location.horizontalAccuracy < 50 ? .orange : .red)
                                    .fontWeight(.medium)
                                Spacer()
                            }
                        }
                    }

                    // Embedded Map
                    LocationMapView(location: location)
                        .frame(height: 150)
                        .cornerRadius(8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color(UIColor.separator), lineWidth: 1)
                        )
                }
                .padding(12)
                .background(Color(UIColor.systemBackground))
                .cornerRadius(8)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.green.opacity(0.3), lineWidth: 1)
                )
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Image(systemName: "location.slash.fill")
                            .foregroundColor(.orange)
                        Text("位置情報が取得できませんでした")
                            .font(.subheadline)
                            .foregroundColor(.orange)
                            .fontWeight(.medium)
                        Spacer()
                    }
                    Text("スキャン開始時に位置情報サービスをONにしてください")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(12)
                .background(Color.orange.opacity(0.1))
                .cornerRadius(8)
            }
        }
        .padding(16)
        .background(Color(UIColor.secondarySystemBackground))
        .cornerRadius(16)
    }
}
