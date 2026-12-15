import SwiftUI
import ImageIO

struct GC_GalleryView: View {
    @EnvironmentObject var appModel: AppDataModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var gridLayout: GridLayout = UIDevice.current.userInterfaceIdiom == .pad ? .three : .two

    @State private var library = GalleryLibrary()
    @State private var searchPresented = false
    @Environment(\.scenePhase) private var scenePhase

    enum GridLayout: CaseIterable {
        case two, three, four

        var columnCount: Int {
            switch self {
            case .two: return 2
            case .three: return 3
            case .four: return UIDevice.current.userInterfaceIdiom == .pad ? 5 : 4
            }
        }

        var displayName: String {
            switch self {
            case .two: return "2列"
            case .three: return "3列"
            case .four: return UIDevice.current.userInterfaceIdiom == .pad ? "5列" : "4列"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if appModel.batchProcessingStatus != .idle {
                BatchProcessingStatusBanner().padding(.horizontal)
            }
            if !library.didLoad {
                ProgressView("記録を読み込み中")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if library.readFailed && library.count == 0 {
                ContentUnavailableView {
                    Label("記録を読み込めませんでした", systemImage: "folder.badge.questionmark")
                } actions: {
                    Button("再試行") { Task { await library.reload() } }
                }
            } else if library.count == 0 {
                ContentUnavailableView {
                    Label("まだ記録がありません", systemImage: "pawprint")
                } description: {
                    Text("撮影した足跡や調査地点がここに並びます。")
                }
            } else {
                results
                    .searchable(text: $library.query.text, isPresented: $searchPresented,
                                placement: .navigationBarDrawer(displayMode: .always),
                                prompt: "動物名・メモ・日付で検索")
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .task { await library.reload() }
        .onChange(of: scenePhase) { _, new in
            if new == .active && library.readFailed { Task { await library.reload() } }
        }
        .onChange(of: appModel.lastModelGeneratedURL) { _, folder in
            if let folder { Task { await library.refresh(folder) } }
        }
    }

    private var results: some View {
        VStack(spacing: 0) {
            HStack {
                Text(library.query.isFiltering ? "全\(library.count)件中 \(library.matches.count)件" : "全\(library.count)件")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                displayOptions
            }
            .padding(.horizontal)
            if library.readFailed {
                Button("更新できませんでした。再試行") { Task { await library.reload() } }
                    .frame(minHeight: 44)
            }
            if !library.query.filterLabels.isEmpty && !library.matches.isEmpty {
                HStack {
                    Text(library.query.filterLabels.joined(separator: "・"))
                    Spacer()
                    Button("絞り込みを解除") {
                        library.query.animal = .all
                        library.query.footprint = .all
                    }
                    .frame(minHeight: 44)
                }
                .font(.subheadline)
                .padding(.horizontal)
            }
            Divider()
            if library.matches.isEmpty {
                ContentUnavailableView {
                    Label("条件に合う記録がありません", systemImage: "magnifyingglass")
                } actions: {
                    Button("絞り込みを解除") {
                        searchPresented = false
                        library.query = GalleryQuery(sort: library.query.sort)
                    }
                    .buttonStyle(.bordered)
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                        ForEach(library.matches) { record in
                            ThumbnailView(record: record) {
                                Task { await library.refresh(record.id) }
                            }
                        }
                    }
                    .padding(16)
                }
                .scrollDismissesKeyboard(.immediately)
                .refreshable { await library.reload() }
            }
        }
    }

    private var displayOptions: some View {
        Menu {
            Menu("動物の種類") {
                Picker("動物の種類", selection: $library.query.animal) {
                    ForEach(GalleryQuery.Animal.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.inline)
            }
            Menu("足跡の有無") {
                Picker("足跡の有無", selection: $library.query.footprint) {
                    ForEach(GalleryQuery.Footprint.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.inline)
            }
            Menu("並べ替え") {
                Picker("並べ替え", selection: $library.query.sort) {
                    ForEach(GalleryQuery.Sort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.inline)
            }
            if !dynamicTypeSize.isAccessibilitySize {
                Menu("列数") {
                    Picker("列数", selection: $gridLayout) {
                        ForEach(GridLayout.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.inline)
                }
            }
        } label: {
            Label("表示設定", systemImage: !library.query.filterLabels.isEmpty
                  ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                .font(.subheadline.weight(.medium))
                .frame(minHeight: 44)
        }
        .accessibilityIdentifier("gallery.options")
    }

    private var columns: [GridItem] {
        let count = dynamicTypeSize.isAccessibilitySize ? 1 : gridLayout.columnCount
        return Array(repeating: GridItem(.flexible(minimum: 0), spacing: 12, alignment: .top), count: count)
    }

}

private struct ThumbnailView: View {
    @EnvironmentObject var appModel: AppDataModel
    let record: GalleryRecord
    let onDismiss: () -> Void
    @State private var thumbnail: CGImage?
    @State private var showSessionDetail = false

    var body: some View {
        Button {
            showSessionDetail = true
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Rectangle()
                    .fill(.quaternary)
                    .aspectRatio(1.25, contentMode: .fit)
                    .overlay { thumbnailImage }
                    .clipped()
                    .overlay(alignment: .topTrailing) { statusBadge }

                VStack(alignment: .leading, spacing: 4) {
                    Text(record.title)
                        .font(.headline)
                    Text(record.displayDate)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("gallery.record.\(record.id.lastPathComponent)")
        .sheet(isPresented: $showSessionDetail, onDismiss: onDismiss) {
            SessionDetailView(captureFolderURL: record.id, imageCount: record.imageCount, onModelGenerated: onDismiss)
                .environmentObject(appModel)
        }
        .task(id: record.firstImage) {
            let image = await GalleryThumbnailLoader.shared.thumbnail(for: record.firstImage, maxPixelSize: 480)
            guard !Task.isCancelled else { return }
            thumbnail = image
        }
    }

    private var thumbnailImage: some View {
        return Group {
            if let thumbnail {
                Image(decorative: thumbnail, scale: 1.0).resizable().scaledToFill()
            } else {
                ZStack {
                    Color.gray.opacity(0.1)
                    Image(systemName: "photo").font(.system(size: 24)).foregroundColor(.secondary)
                }
            }
        }
    }

    private var statusBadge: some View {
        Text(record.hasModel ? "3D" : "\(record.imageCount)枚")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(.black.opacity(0.75), in: Capsule())
            .padding(6)
            .accessibilityLabel(record.hasModel ? "3Dモデルあり、写真\(record.imageCount)枚" : "写真\(record.imageCount)枚")
    }
}
