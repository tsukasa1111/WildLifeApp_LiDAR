import SwiftUI

struct SimplePointCloudView: View {
    let captureFolderURL: URL
    let pointCloudType: PointCloudType

    private struct Request: Hashable {
        let url: URL
        let attempt: Int
    }

    @State private var attempt = 0
    @State private var loadedRequest: Request?
    @State private var preview: PointCloudPreview?
    @State private var errorMessage: String?

    var body: some View {
        let request = Request(url: captureFolderURL.appendingPathComponent(pointCloudType.rawValue), attempt: attempt)
        Group {
            if loadedRequest != request {
                ProgressView("点群データを読み込み中…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let preview {
                VStack(spacing: 12) {
                    summary(preview)
                    PointCloud3DView(points: preview.points, colors: preview.colors)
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
            preview = nil
            errorMessage = nil
            do {
                let result = try await PointCloudReader().load(from: request.url)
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
            }
            if preview.validCount < preview.declaredCount {
                Label("欠損や形式の誤りで\((preview.declaredCount - preview.validCount).formatted())点を除外しました",
                      systemImage: "exclamationmark.triangle")
                    .font(.caption)
            }
            Text(ByteCountFormatter.string(fromByteCount: preview.fileSize, countStyle: .file))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding()
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }
}
