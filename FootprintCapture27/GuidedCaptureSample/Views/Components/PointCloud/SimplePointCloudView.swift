import SwiftUI

struct SimplePointCloudView: View {
    let sources: [ReconstructionCloud]
    @State private var source: ReconstructionCloud
    @State private var lightweight = false
    @State private var attempt = 0
    @State private var loadedRequest: Request?
    @State private var preview: PointCloudPreview?
    @State private var errorMessage: String?

    init(sources: [ReconstructionCloud], initialSource: ReconstructionCloud) {
        self.sources = sources
        _source = State(initialValue: initialSource)
    }

    private struct Request: Hashable {
        let url: URL
        let lightweight: Bool
        let attempt: Int
    }

    var body: some View {
        let request = Request(url: source.url, lightweight: lightweight, attempt: attempt)
        VStack(spacing: 12) {
            HStack {
                if sources.count > 1 {
                    Picker("点群の種類", selection: $source) {
                        ForEach(sources) { item in
                            Text(item.label).tag(item)
                        }
                    }
                    .accessibilityIdentifier("cloud.source")
                    .pickerStyle(.menu)
                } else {
                    Text(source.label).font(.headline)
                }
                Spacer()
                ShareLink(item: source.url) {
                    Label("PLY", systemImage: "square.and.arrow.up")
                }
                .accessibilityLabel("表示中の点群の元ファイルを共有")
            }
            if source.origin == .unmatched {
                Label("この点群と3Dモデルの対応は確認できません。", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
            } else if source.origin == .photoFeatures && !sources.contains(where: { $0.origin == .model }) {
                Text("3Dモデルに対応する高密度点群が見つかりません。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if loadedRequest != request {
                ProgressView("点群データを読み込み中…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let preview {
                summary(preview)
                PointCloud3DView(preview: preview)
                    .id(request)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(alignment: .bottomTrailing) {
                        Text("ピンチでズーム・ドラッグで回転")
                            .font(.caption)
                            .foregroundStyle(.white)
                            .padding(8)
                            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                            .padding()
                            .allowsHitTesting(false)
                    }
            } else {
                ContentUnavailableView {
                    Label("点群を開けませんでした", systemImage: "cube.transparent")
                } description: {
                    Text(errorMessage ?? "ファイルの保存場所を確認してください。")
                } actions: {
                    Button("再読み込み") { attempt += 1 }
                        .buttonStyle(.bordered)
                }
            }
        }
        .padding()
        .task(id: request) {
            guard loadedRequest != request else { return }
            loadedRequest = nil
            preview = nil
            errorMessage = nil
            do {
                let limit = request.lightweight ? PointCloudPreview.displayLimit() : PointCloudPreview.detailedLimit()
                let result = try await PointCloudReader().load(from: request.url, limit: limit)
                try Task.checkCancellation()
                preview = result
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
            }
            loadedRequest = request
        }
    }

    private func summary(_ preview: PointCloudPreview) -> some View {
        VStack(spacing: 6) {
            Text("\(preview.validCount.formatted())点")
                .font(.title2.bold())
            if preview.points.count < preview.validCount {
                Text("全体から\(preview.points.count.formatted())点を抽出して表示")
                    .font(.subheadline)
            } else if preview.validCount == preview.declaredCount {
                Text("全点を表示中").font(.subheadline)
            }
            if preview.validCount < preview.declaredCount {
                Label("欠損や形式の誤りで\((preview.declaredCount - preview.validCount).formatted())点を除外しました",
                      systemImage: "exclamationmark.triangle")
                    .font(.caption)
            }
            Text(ByteCountFormatter.string(fromByteCount: preview.fileSize, countStyle: .file))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if preview.validCount > PointCloudPreview.displayLimit() {
                Picker("表示する点の数", selection: $lightweight) {
                    Text("詳細").tag(false)
                    Text("軽量").tag(true)
                }
                .pickerStyle(.segmented)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(12)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }
}
