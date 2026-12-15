/*
Footprint Annotation View
Allows users to mark footprint locations on captured images
*/

import SwiftUI
import os

private let logger = Logger(subsystem: GuidedCaptureSampleApp.subsystem, category: "FootprintAnnotationView")

/// Only the editor needs the original dimensions, orientation and pixels for export.
/// The confirmation screen and image picker hold bounded previews instead.
struct FootprintEditorSheet: View {
    let sourceURL: URL
    let captureFolderManager: CaptureFolderManager
    let legacySourceImageName: String?
    let onSaveComplete: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var original: UIImage?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        if let original {
            FootprintAnnotationView(
                captureImage: original,
                captureFolderManager: captureFolderManager,
                sourceImageName: sourceURL.lastPathComponent,
                legacySourceImageName: legacySourceImageName,
                onSaveComplete: onSaveComplete
            )
        } else {
            VStack(spacing: 16) {
                if failed {
                    Label("写真を開けませんでした", systemImage: "photo.badge.exclamationmark")
                    Button("再試行") { attempt += 1 }
                        .buttonStyle(.borderedProminent)
                } else {
                    ProgressView("写真を読み込んでいます…")
                }
                Button("キャンセル", role: .cancel) { dismiss() }
            }
            .task(id: attempt) {
                failed = false
                let image = await Self.loadOriginal(at: sourceURL)
                guard !Task.isCancelled else { return }
                original = image
                failed = image == nil
            }
        }
    }

    private nonisolated static func loadOriginal(at url: URL) async -> UIImage? {
        guard !Task.isCancelled, let image = UIImage(contentsOfFile: url.path),
              !Task.isCancelled else { return nil }
        return image.preparingForDisplay() ?? image
    }
}

struct FootprintAnnotationView: View {
    @EnvironmentObject var appModel: AppDataModel
    @Environment(\.dismiss) private var dismiss
    
    @State private var annotations: [FootprintAnnotation] = []
    @State private var initialAnnotations: [FootprintAnnotation] = []
    @State private var confirmDiscard = false
    @State private var confirmReplace = false
    @State private var showingSaveConfirmation = false
    @State private var showingSaveError = false
    @State private var unreadableAnnotations = false
    @State private var isSaving = false
    @State private var dragOffset: CGSize = .zero
    @State private var dragAnnotation: FootprintAnnotation?
    @State private var scaleAnnotation: FootprintAnnotation?
    @State private var currentScale: CGFloat = 1.0
    @State private var showScaleIndicator = false
    @State private var scaleIndicatorValue: CGFloat = 1.0
    @State private var isImageLoading = true
    @State private var processedImage: UIImage?
    @State private var selectedFootprintSize: FootprintScaleSize = .medium
    @State private var selectedAnnotation: FootprintAnnotation?
    @State private var showDeleteConfirmation = false
    
    let captureImage: UIImage
    let captureFolderManager: CaptureFolderManager
    var sourceImageName: String? = nil
    let legacySourceImageName: String?
    let onSaveComplete: (() -> Void)?
    
    init(captureImage: UIImage, captureFolderManager: CaptureFolderManager, sourceImageName: String? = nil, legacySourceImageName: String? = nil, onSaveComplete: (() -> Void)? = nil) {
        self.captureImage = captureImage
        self.captureFolderManager = captureFolderManager
        self.sourceImageName = sourceImageName
        self.legacySourceImageName = legacySourceImageName
        self.onSaveComplete = onSaveComplete
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                annotationView
                
                // スケールインジケーター（中央表示）
                if showScaleIndicator {
                    VStack {
                        Spacer()
                        
                        // 中央に大きく表示
                        VStack(spacing: 12) {
                            Image(systemName: "pawprint.fill")
                                .font(.system(size: 40))
                                .foregroundStyle(
                                    LinearGradient(
                                        colors: [.orange, .red],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .scaleEffect(scaleIndicatorValue / 1.0)
                                .animation(.easeInOut(duration: 0.1), value: scaleIndicatorValue)
                            
                            VStack(spacing: 4) {
                                Text("足跡サイズ")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                
                                Text(String(format: "%.1f×", scaleIndicatorValue))
                                    .font(.largeTitle)
                                    .fontWeight(.bold)
                                    .foregroundStyle(
                                        LinearGradient(
                                            colors: [.primary, .secondary],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                            }
                        }
                        .padding(24)
                        .background(
                            RoundedRectangle(cornerRadius: 20)
                                .fill(.ultraThinMaterial)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 20)
                                        .stroke(
                                            LinearGradient(
                                                colors: [.white.opacity(0.3), .clear],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            ),
                                            lineWidth: 1
                                        )
                                )
                                .shadow(color: .black.opacity(0.2), radius: 20, x: 0, y: 10)
                        )
                        
                        Spacer()
                            .frame(height: 80) // コントロールパネルの高さ分
                    }
                    .transition(.scale.combined(with: .opacity))
                    .animation(.spring(response: 0.3, dampingFraction: 0.7), value: showScaleIndicator)
                }
            }
            .navigationTitle("足跡マーキング")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                AnnotationToolbarContent(
                    annotationsCount: annotations.count,
                    onCancel: {
                        if initialAnnotations == annotations { dismiss() }
                        else { confirmDiscard = true }
                    },
                    onSave: {
                        let saved = captureFolderManager.loadAnnotationMetadata()
                        if saved == nil && (captureFolderManager.hasAnnotationMetadata() || captureFolderManager.hasAnnotatedImage()) {
                            unreadableAnnotations = true
                            return
                        }
                        if let oldName = saved?.sourceImageName ?? legacySourceImageName, let sourceImageName,
                           oldName != sourceImageName, saved?.annotations.isEmpty == false {
                            confirmReplace = true
                        } else {
                            saveChanges()
                        }
                    }
                )
            }
                .safeAreaInset(edge: .bottom) {
                    AnnotationControlPanel(
                        annotationCount: annotations.count,
                        onClearAll: clearAllAnnotations,
                        selectedSize: $selectedFootprintSize
                    )
                }
        }
        .disabled(isSaving)
        .overlay {
            if isSaving {
                ProgressView("印を保存しています…")
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .interactiveDismissDisabled(isSaving || initialAnnotations != annotations)
        .alert("変更を破棄しますか？", isPresented: $confirmDiscard) {
            Button("編集を続ける", role: .cancel) {}
            Button("破棄", role: .destructive) { dismiss() }
        }
        .alert("別の写真の印を置き換えますか？", isPresented: $confirmReplace) {
            Button("キャンセル", role: .cancel) {}
            Button("置き換えて保存", role: .destructive) { saveChanges() }
        } message: {
            Text("この記録でマーキングを保存できる写真は1枚です。")
        }
        .alert("保存完了", isPresented: $showingSaveConfirmation) {
            Button("OK") {
                onSaveComplete?()
                dismiss()
            }
        } message: {
            Text("\(annotations.count)個の足跡マーカーと共に画像が保存されました。")
        }
        .alert("保存済みの印を読み込めません", isPresented: $unreadableAnnotations) {
            Button("閉じる", role: .cancel) { dismiss() }
        } message: {
            Text("元の記録を保護するため編集できません。写真の確認は引き続き利用できます。")
        }
        .alert("保存できませんでした", isPresented: $showingSaveError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("空き容量とキャプチャフォルダを確認して、もう一度保存してください。")
        }
        .alert("足跡を削除", isPresented: $showDeleteConfirmation) {
            Button("削除", role: .destructive) {
                if let annotation = selectedAnnotation {
                    removeAnnotation(annotation)
                    selectedAnnotation = nil
                }
            }
            Button("キャンセル", role: .cancel) {
                selectedAnnotation = nil
            }
        } message: {
            Text("この足跡マーカーを削除しますか？")
        }
    }
    
    private var annotationView: some View {
        GeometryReader { geometry in
            ZStack {
                if isImageLoading {
                    loadingView
                } else {
                    AnnotationBackgroundImage(
                        image: processedImage,
                        onTapAdd: { location, imageViewSize in
                            addAnnotation(at: location, imageViewSize: imageViewSize)
                        }
                    )
                    annotationMarkersView(geometry: geometry)
                }
            }
        }
        .onAppear {
            // captureImageが既に渡されているので、それを使用
            processedImage = captureImage
            isImageLoading = false
            
            // 既存のアノテーションを読み込む
            loadExistingAnnotations()
            initialAnnotations = annotations
            
            logger.log("FootprintAnnotationView appeared with image: \(String(describing: captureImage.size)), existing annotations: \(annotations.count)")
        }
    }
    
    private var loadingView: some View {
        VStack(spacing: 16) {
            ProgressView()
                .scaleEffect(1.5)
                .tint(.blue)
            
            Text("画像を読み込んでいます...")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }
    
    // backgroundImageView extracted to Components/AnnotationBackgroundImage.swift
    
    private func annotationMarkersView(geometry: GeometryProxy) -> some View {
        AnnotationMarkersOverlay(
            annotations: annotations,
            imageSize: ImageDisplayRect.aspectFitRect(imageSize: captureImage.size, in: geometry.size).size,
            selectedId: selectedAnnotation?.id,
            scalingId: scaleAnnotation?.id,
            draggingId: dragAnnotation?.id,
            dragOffset: dragOffset,
            currentScale: currentScale,
            positionFor: { annotation in
                actualImagePosition(for: annotation, in: geometry)
            },
            gestureFor: { annotation in
                createCombinedGesture(for: annotation, geometry: geometry)
            },
            onRemove: { annotation in
                selectedAnnotation = annotation
                showDeleteConfirmation = true
            },
            onDoubleTap: { annotation in
                cycleAnnotationSize(annotation)
            },
            onTap: { annotation in
                selectedAnnotation = selectedAnnotation?.id == annotation.id ? nil : annotation
            }
        )
    }
    
    private func createCombinedGesture(for annotation: FootprintAnnotation, geometry: GeometryProxy) -> some Gesture {
        let dragGesture = DragGesture(coordinateSpace: .local)
            .onChanged { value in
                if dragAnnotation == nil {
                    dragAnnotation = annotation
                    scaleAnnotation = nil // ドラッグ中はスケール無効
                }
                // 指とアノテーションの位置を正確に同期
                dragOffset = value.translation
            }
            .onEnded { value in
                if let dragAnnotation = dragAnnotation {
                    updateAnnotationPosition(
                        dragAnnotation, 
                        offset: value.translation,
                        in: geometry
                    )
                }
                dragAnnotation = nil
                dragOffset = .zero
            }
        
        let scaleGesture = MagnificationGesture(minimumScaleDelta: 0.01)
            .onChanged { value in
                if scaleAnnotation == nil {
                    scaleAnnotation = annotation
                    dragAnnotation = nil // スケール中はドラッグ無効
                    showScaleIndicator = true
                }
                currentScale = value
                
                // スケールインジケーターの更新
                if let currentAnnotation = scaleAnnotation {
                    scaleIndicatorValue = currentAnnotation.scaleMultiplier * value
                }
            }
            .onEnded { value in
                if let scaleAnnotation = scaleAnnotation {
                    updateAnnotationScale(scaleAnnotation, scale: value)
                }
                scaleAnnotation = nil
                currentScale = 1.0
                showScaleIndicator = false
            }
        
        return dragGesture.simultaneously(with: scaleGesture)
    }
    
    private func addAnnotation(at location: CGPoint, imageViewSize: CGSize) {
        // 最大10個の制限
        guard annotations.count < 10 else {
            logger.log("Maximum 10 annotations reached")
            return
        }
        
        // onTapGestureのlocationは既にImage view内の座標（.fitが適用済み）
        guard let image = processedImage else { return }
        
        // onTapGestureのlocationはGeometryReader内のImage view座標
        // imageGeometryは実際のImage viewのサイズを表す
        
        // 実際の画像表示領域を計算
        let displayRect = ImageDisplayRect.aspectFitRect(imageSize: image.size, in: imageViewSize)
        
        // タップ位置が実際の画像表示領域内かチェック
        guard displayRect.contains(location) else {
            logger.log("Tap outside image display area - ignored")
            return
        }
        
        // 表示領域内での相対位置を計算
        let relativePosition = CGPoint(
            x: (location.x - displayRect.minX) / displayRect.width,
            y: (location.y - displayRect.minY) / displayRect.height
        )
        
        let annotation = FootprintAnnotation(
            position: relativePosition,
            size: .medium,
            scaleMultiplier: selectedFootprintSize.scale
        )
        
        annotations.append(annotation)
        logger.log("Added footprint annotation \(annotations.count) at (\(String(format: "%.3f", relativePosition.x)), \(String(format: "%.3f", relativePosition.y))) - tap: (\(String(format: "%.1f", location.x)), \(String(format: "%.1f", location.y))) in display rect: (\(String(format: "%.1f", displayRect.origin.x)), \(String(format: "%.1f", displayRect.origin.y)), \(String(format: "%.1f", displayRect.size.width)), \(String(format: "%.1f", displayRect.size.height)))")
    }
    
    // 正規化された座標から実際の画面位置を計算
    private func actualImagePosition(for annotation: FootprintAnnotation, in geometry: GeometryProxy) -> CGPoint {
        guard let image = processedImage else { 
            return CGPoint(x: 0, y: 0)
        }
        
        // 実際の画像表示領域を計算（addAnnotationと同じロジック）
        let displayRect = ImageDisplayRect.aspectFitRect(imageSize: image.size, in: geometry.size)
        
        // 相対位置から実際の画面位置を計算
        return CGPoint(
            x: displayRect.minX + annotation.position.x * displayRect.width,
            y: displayRect.minY + annotation.position.y * displayRect.height
        )
    }
    
    private func removeAnnotation(_ annotation: FootprintAnnotation) {
        annotations.removeAll { $0.id == annotation.id }
        logger.log("Removed footprint annotation")
    }
    
    private func updateAnnotationPosition(_ annotation: FootprintAnnotation, offset: CGSize, in geometry: GeometryProxy) {
        if let index = annotations.firstIndex(where: { $0.id == annotation.id }) {
            // 実際の画像領域を取得
            guard let image = processedImage else { return }
            let actualImageRect = ImageDisplayRect.aspectFitRect(imageSize: image.size, in: geometry.size)
            guard !actualImageRect.isEmpty else { return }
            let currentPosition = annotations[index].position
            
            // オフセットを画像座標系に変換
            let offsetX = offset.width / actualImageRect.width
            let offsetY = offset.height / actualImageRect.height
            
            let newX = max(0, min(1, currentPosition.x + offsetX))
            let newY = max(0, min(1, currentPosition.y + offsetY))
            
            annotations[index].position = CGPoint(x: newX, y: newY)
            logger.log("Updated annotation position to (\(String(format: "%.3f", newX)), \(String(format: "%.3f", newY)))")
        }
    }
    
    private func updateAnnotationScale(_ annotation: FootprintAnnotation, scale: CGFloat) {
        if let index = annotations.firstIndex(where: { $0.id == annotation.id }) {
            let currentScale = annotations[index].scaleMultiplier
            let newScale = currentScale * scale
            let clampedScale = max(0.3, min(5.0, newScale))
            annotations[index].scaleMultiplier = clampedScale
            logger.log("Updated annotation scale from \(String(format: "%.1f", currentScale))x to \(String(format: "%.1f", clampedScale))x")
        }
    }
    
    private func cycleAnnotationSize(_ annotation: FootprintAnnotation) {
        if let index = annotations.firstIndex(where: { $0.id == annotation.id }) {
            let currentScale = annotations[index].scaleMultiplier
            let newScale: CGFloat
            
            if currentScale < 0.8 {
                newScale = 1.0  // 標準サイズ
            } else if currentScale < 1.5 {
                newScale = 2.0  // 大サイズ
            } else if currentScale < 2.5 {
                newScale = 3.0  // 特大サイズ
            } else {
                newScale = 0.5  // 小サイズ
            }
            
            annotations[index].scaleMultiplier = newScale
            logger.log("Cycled annotation size to \(newScale)x")
        }
    }
    
    private func clearAllAnnotations() {
        selectedAnnotation = nil
        annotations.removeAll()
        logger.log("Cleared all annotations")
    }
    
    private func saveChanges() {
        guard !isSaving else { return }
        isSaving = true
        let metadata = AnnotationMetadata(
            annotations: annotations, imageSize: captureImage.size,
            timestamp: Date(), sourceImageName: sourceImageName
        )
        Task { @MainActor in
            defer { isSaving = false }
            let renderer = ImageRenderer(content: createAnnotatedImageView())
            renderer.proposedSize = ProposedViewSize(captureImage.size)
            renderer.scale = 1
            guard let image = renderer.uiImage else {
                showingSaveError = true
                return
            }
            do {
                try await Self.save(
                    image: OrientationTransform.correctImageOrientation(image),
                    metadata: metadata,
                    imageURL: captureFolderManager.annotatedImageURL,
                    metadataURL: captureFolderManager.annotationMetadataURL
                )
                initialAnnotations = metadata.annotations
                showingSaveConfirmation = true
            } catch {
                logger.error("Failed to save footprint annotations: \(error)")
                showingSaveError = true
            }
        }
    }

    private nonisolated static func save(image: UIImage, metadata: AnnotationMetadata,
                                         imageURL: URL, metadataURL: URL) async throws {
        guard let jpeg = image.jpegData(compressionQuality: 0.95) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try FootprintAnnotationStore.write(jpeg: jpeg, metadata: encoder.encode(metadata),
                                           imageURL: imageURL, metadataURL: metadataURL)
    }

    private func createAnnotatedImageView() -> some View {
        let imageToUse = processedImage ?? captureImage
        
        return ZStack {
            // 背景画像 - アスペクト比を維持して完全表示
            Image(uiImage: imageToUse)
                .resizable()
                .aspectRatio(contentMode: .fit)
            
            // アノテーションレイヤー
            ForEach(Array(annotations.enumerated()), id: \.element.id) { index, annotation in
                FootprintSymbol(index: index, size: ImageDisplayRect.markerSize(
                    annotation.actualSizeInPixels, in: imageToUse.size
                ))
                .position(
                    x: annotation.position.x * imageToUse.size.width,
                    y: annotation.position.y * imageToUse.size.height
                )
            }
        }
        .frame(width: imageToUse.size.width, height: imageToUse.size.height)
        .clipped()
    }
    
    private func loadExistingAnnotations() {
        guard let saved = captureFolderManager.loadAnnotationMetadata() else {
            unreadableAnnotations = captureFolderManager.hasAnnotationMetadata() || captureFolderManager.hasAnnotatedImage()
            annotations = []
            return
        }
        guard (saved.sourceImageName ?? legacySourceImageName) == sourceImageName else {
            annotations = []
            return
        }
        annotations = saved.annotations
    }
}
