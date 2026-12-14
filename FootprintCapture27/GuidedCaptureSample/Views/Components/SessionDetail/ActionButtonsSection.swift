import SwiftUI
import RealityKit

struct ActionButtonsSection: View {
    let hasModel: Bool
    let isReconstructing: Bool
    let modelURL: URL?
    let pointCloudType: PointCloudType?
    let captureFolderURL: URL
    @Binding var showModel: Bool
    let onGenerateModel: () -> Void
    let isCancelling: Bool
    let onCancel: () -> Void
    @State private var showPointCloud = false

    var body: some View {
        VStack(spacing: 12) {
            if isReconstructing {
                Button(role: .destructive, action: onCancel) {
                    Label(isCancelling ? "中止しています…" : "生成を中止", systemImage: "stop.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(isCancelling)
            } else {
                if hasModel {
                    Button { showModel = true } label: {
                        Label("3Dモデルを表示", systemImage: "cube.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(modelURL == nil)
                } else {
                    Button(action: onGenerateModel) {
                        Label("3Dモデルを生成", systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }

                if pointCloudType != nil {
                    Button { showPointCloud = true } label: {
                        Label("点群データを表示", systemImage: "cube.transparent.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }

                ShareLink(item: captureFolderURL) {
                    Label(hasModel ? "すべてのファイルを共有" : "キャプチャを共有", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                Text("共有するファイルには、撮影地点やメモ、写真の位置情報が含まれる場合があります。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .controlSize(.large)
        .sheet(isPresented: $showModel) {
            if let modelURL = modelURL {
                ModelView(modelFile: modelURL) { showModel = false }
            }
        }
        .sheet(isPresented: $showPointCloud) {
            if let pointCloudType {
                NavigationStack {
                    SimplePointCloudView(captureFolderURL: captureFolderURL, pointCloudType: pointCloudType)
                        .navigationTitle("点群データ")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .navigationBarTrailing) {
                                Button("閉じる") { showPointCloud = false }
                                    .foregroundColor(.blue)
                                    .fontWeight(.semibold)
                            }
                        }
                }
            }
        }
    }
}
