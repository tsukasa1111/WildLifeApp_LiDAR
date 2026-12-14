import SwiftUI

struct GC_FootprintConfirmationView: View {
    let availableImages: [URL]
    let captureFolderManager: CaptureFolderManager
    let onDismiss: () -> Void

    private let initialImageName: String?
    @State private var selectedImageIndex: Int
    @State private var markedSourceName: String?
    @State private var didLoadMarkup = false
    @State private var showOriginal = false
    @State private var showImageSelector = false
    @State private var showFootprintEditor = false
    @State private var preview: CGImage?
    @State private var loadedRequest: PreviewRequest?
    @State private var revision = 0

    // The marked JPEG is overwritten at the same URL on every save.
    private struct PreviewRequest: Equatable {
        let source: URL
        let display: URL
        let revision: Int
    }

    init(availableImages: [URL], initialSelectedIndex: Int, captureFolderManager: CaptureFolderManager, onDismiss: @escaping () -> Void) {
        self.availableImages = availableImages
        self.captureFolderManager = captureFolderManager
        self.onDismiss = onDismiss
        let index = max(0, min(initialSelectedIndex, availableImages.count - 1))
        _selectedImageIndex = State(initialValue: index)
        initialImageName = availableImages.indices.contains(index) ? availableImages[index].lastPathComponent : nil
    }

    private var selectedURL: URL? {
        availableImages.indices.contains(selectedImageIndex) ? availableImages[selectedImageIndex] : nil
    }

    private var hasMarkupForSelection: Bool {
        guard let markedSourceName else { return false }
        return selectedURL?.lastPathComponent == markedSourceName
    }

    private var showsMarkedImage: Bool { hasMarkupForSelection && !showOriginal }

    private var previewRequest: PreviewRequest? {
        guard didLoadMarkup, let selectedURL else { return nil }
        return PreviewRequest(
            source: selectedURL,
            display: showsMarkedImage ? captureFolderManager.annotatedImageURL : selectedURL,
            revision: revision
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                photo
                VStack(alignment: .leading, spacing: 12) {
                    ViewThatFits(in: .horizontal) {
                        HStack {
                            photoNavigation
                            Spacer()
                            displayMode
                        }
                        VStack(alignment: .leading) {
                            photoNavigation
                            displayMode
                        }
                    }
                    HStack {
                        Button("画像を選択") { showImageSelector = true }
                            .buttonStyle(.bordered)
                            .disabled(availableImages.isEmpty)
                        Spacer()
                        Button("足跡を編集") { showFootprintEditor = true }
                            .buttonStyle(.borderedProminent)
                            .disabled(selectedURL == nil)
                    }
                    .controlSize(.large)
                }
                .padding(.horizontal)
                .padding(.bottom, 8)
            }
            .navigationTitle("足跡画像確認")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる", action: onDismiss)
                }
            }
            .sheet(isPresented: $showImageSelector) {
                ImageSelectorView(availableImages: availableImages, selectedIndex: $selectedImageIndex,
                                  markedImageName: markedSourceName)
            }
            .sheet(isPresented: $showFootprintEditor) {
                if let selectedURL {
                    FootprintEditorSheet(sourceURL: selectedURL, captureFolderManager: captureFolderManager,
                                         legacySourceImageName: initialImageName, onSaveComplete: reloadMarkup)
                        .id(selectedURL)
                }
            }
        }
        .onAppear {
            guard !didLoadMarkup else { return }
            reloadMarkup()
            if let index = availableImages.firstIndex(where: { $0.lastPathComponent == markedSourceName }) {
                selectedImageIndex = index
            }
            didLoadMarkup = true
        }
        .onChange(of: selectedURL) { _, _ in showOriginal = false }
    }

    private var photo: some View {
        ZStack {
            Color.black
            if let preview, loadedRequest == previewRequest {
                Image(uiImage: UIImage(cgImage: preview))
                    .resizable()
                    .scaledToFit()
                    .accessibilityLabel(showsMarkedImage ? "印を保存した写真" : "撮影した写真")
                    .accessibilityIdentifier(showsMarkedImage ? "photo.marked" : "photo.original")
            } else if loadedRequest != previewRequest || !didLoadMarkup {
                ProgressView().tint(.white)
            } else {
                ContentUnavailableView {
                    Label("写真を開けませんでした", systemImage: "photo")
                } actions: {
                    if selectedURL != nil {
                        Button("再試行") { revision += 1 }
                    }
                }
                .environment(\.colorScheme, .dark)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 36).onEnded { value in
            let offset = value.translation
            guard abs(offset.width) > abs(offset.height) else { return }
            let next = selectedImageIndex + (offset.width < 0 ? 1 : -1)
            if availableImages.indices.contains(next) { selectedImageIndex = next }
        })
        .task(id: previewRequest) {
            guard let request = previewRequest else { return }
            let image = await GalleryThumbnailLoader.shared.thumbnail(for: request.display, maxPixelSize: 1920)
            guard !Task.isCancelled, request == previewRequest else { return }
            if image == nil, showsMarkedImage {
                // The JPEG may be missing or damaged. Keep the original and editor available.
                showOriginal = true
                return
            }
            preview = image
            loadedRequest = request
        }
    }

    private var photoNavigation: some View {
        HStack(spacing: 0) {
            Button {
                selectedImageIndex -= 1
            } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44)
            }
            .accessibilityLabel("前の写真")
            .disabled(selectedImageIndex <= 0)
            Text("写真 \(availableImages.isEmpty ? 0 : selectedImageIndex + 1) / \(availableImages.count)")
                .font(.headline.monospacedDigit())
            Button {
                selectedImageIndex += 1
            } label: {
                Image(systemName: "chevron.right").frame(width: 44, height: 44)
            }
            .accessibilityLabel("次の写真")
            .disabled(selectedImageIndex + 1 >= availableImages.count)
        }
    }

    @ViewBuilder
    private var displayMode: some View {
        if hasMarkupForSelection {
            Picker("写真の表示", selection: $showOriginal) {
                Text("印つき").tag(false)
                Text("元の写真").tag(true)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 180)
        } else {
            Text("元の写真")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private func reloadMarkup() {
        let metadata = captureFolderManager.loadAnnotationMetadata()
        // Legacy recordings without a source name belong to the initial photo.
        guard metadata != nil || !captureFolderManager.hasAnnotationMetadata() else {
            markedSourceName = nil
            showOriginal = true
            return
        }
        markedSourceName = captureFolderManager.hasAnnotatedImage() && metadata?.annotations.isEmpty != true
            ? metadata?.sourceImageName ?? initialImageName : nil
        showOriginal = false
        revision += 1
    }
}
