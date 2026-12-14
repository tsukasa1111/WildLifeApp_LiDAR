import SwiftUI

struct LocalImageThumbnail: View {
    let url: URL
    let size: CGFloat
    @Environment(\.displayScale) private var displayScale
    @State private var thumbnail: CGImage?
    @State private var loadedURL: URL?

    private struct Request: Equatable {
        let url: URL
        let pixels: Int
    }

    var body: some View {
        ZStack {
            Color.gray.opacity(0.2)
            if loadedURL == url, let thumbnail {
                Image(decorative: thumbnail, scale: 1.0)
                    .resizable()
                    .scaledToFill()
            } else if loadedURL == url {
                Image(systemName: "photo")
                    .foregroundColor(.secondary)
            } else {
                ProgressView()
            }
        }
        .frame(width: size, height: size)
        .clipped()
        .task(id: Request(url: url, pixels: Int(size * displayScale))) {
            let image = await GalleryThumbnailLoader.shared.thumbnail(for: url, maxPixelSize: Int(size * displayScale))
            guard !Task.isCancelled else { return }
            thumbnail = image
            loadedURL = url
        }
    }
}

struct ImageSelectorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let availableImages: [URL]
    @Binding var selectedIndex: Int
    var markedImageName: String? = nil

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 160 : 96))], spacing: 16) {
                        ForEach(Array(availableImages.enumerated()), id: \.element) { index, url in
                            let marked = url.lastPathComponent == markedImageName
                            Button {
                                selectedIndex = index
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    LocalImageThumbnail(url: url, size: typeSize.isAccessibilitySize ? 144 : 92)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                        .overlay(alignment: .topTrailing) {
                                            if index == selectedIndex {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .symbolRenderingMode(.palette)
                                                    .foregroundStyle(.white, .blue)
                                                    .padding(4)
                                            }
                                        }
                                        .overlay(alignment: .bottomLeading) {
                                            if marked {
                                                Label("印つき", systemImage: "pawprint.fill")
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(.white)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 3)
                                                    .background(.black.opacity(0.75), in: Capsule())
                                                    .padding(4)
                                            }
                                        }
                                    Text("写真 \(index + 1)").font(.subheadline)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("写真 \(index + 1)")
                            .accessibilityValue(marked ? "印つき" : "")
                            .accessibilityAddTraits(index == selectedIndex ? .isSelected : [])
                            .id(url)
                        }
                    }
                    .padding()
                }
                .onAppear {
                    if availableImages.indices.contains(selectedIndex) {
                        proxy.scrollTo(availableImages[selectedIndex], anchor: .center)
                    }
                }
            }
            .navigationTitle("画像を選択")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
            }
        }
    }
}
