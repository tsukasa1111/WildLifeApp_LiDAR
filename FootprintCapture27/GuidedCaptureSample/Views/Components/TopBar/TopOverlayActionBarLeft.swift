import SwiftUI
import RealityKit
import UIKit

struct TopOverlayActionBarLeft: View {
    @EnvironmentObject var appModel: AppDataModel
    var session: ObjectCaptureSession
    @Binding var showCaptureFolders: Bool
    var showCaptureFolderButton: Bool
    @State private var confirmDiscard = false

    private var buttonHeight: CGFloat {
        44
    }

    private var buttonBorder: LinearGradient {
        LinearGradient(
            colors: [
                Color.white.opacity(0.6),
                Color.white.opacity(0.25),
                Color.white.opacity(0.1)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onCancel) {
                HStack(spacing: 6) {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .heavy))
                    Text("キャンセル")
                        .font(.callout.weight(.semibold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .frame(minHeight: buttonHeight)
                .background(
                    Capsule()
                        .fill(.thinMaterial.opacity(0.85))
                        .environment(\.colorScheme, .dark)
                )
                .overlay(
                    Capsule()
                        .stroke(buttonBorder, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.25), radius: 8, x: 0, y: 4)
            }
            .buttonStyle(.plain)
            .disabled(!canCancel)
            .alert("撮影を中止しますか？", isPresented: $confirmDiscard) {
                Button("撮影を続ける", role: .cancel) {
                    if canCancel && session.state == .capturing { session.resume() }
                }
                Button("破棄する", role: .destructive) { discardCapture() }
            } message: {
                Text("今回撮影した写真（\(session.numberOfShotsTaken)枚）は削除されます。")
            }

            Spacer()

            if showCaptureFolderButton {
                Button(action: { showCaptureFolders = true }) {
                    Image(systemName: "folder")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: buttonHeight, height: buttonHeight)
                        .background(
                            RoundedRectangle(cornerRadius: buttonHeight / 2)
                                .fill(.thinMaterial.opacity(0.65))
                                .environment(\.colorScheme, .dark)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: buttonHeight / 2)
                                .stroke(buttonBorder, lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.35), radius: 8, x: 0, y: 4)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("キャプチャ一覧")
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private var canCancel: Bool {
        guard appModel.objectCaptureSession === session else { return false }
        switch session.state {
        case .ready, .detecting: return true
        case .capturing: return !CaptureShotPolicy.shouldFinish(session)
        default: return false
        }
    }

    private func onCancel() {
        guard canCancel else { return }
        if session.state == .capturing {
            session.pause()
            confirmDiscard = true
        } else {
            discardCapture()
        }
    }

    private func discardCapture() {
        guard canCancel else { return }
        session.cancel()
        appModel.removeCaptureFolder()
    }
}
