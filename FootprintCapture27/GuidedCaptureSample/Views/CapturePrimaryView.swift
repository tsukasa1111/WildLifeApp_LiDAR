/*
See the LICENSE.txt file for this sample’s licensing information.

Abstract:
Top-level View for the Object Capture portion where shots are taken.
*/

import RealityKit
import SwiftUI
import os

private let logger = Logger(subsystem: GuidedCaptureSampleApp.subsystem, category: "CapturePrimaryView")

struct CapturePrimaryView: View {
    @EnvironmentObject var appModel: AppDataModel
    var session: ObjectCaptureSession
    
    @State private var isFinishing = false

    var body: some View {
        ZStack {
            ObjectCaptureView(session: session,
                              cameraFeedOverlay: { GradientBackground() })
            .hideObjectReticle(appModel.captureMode == .area)
            .blur(radius: appModel.showOverlaySheets ? 45 : 0)
            .transition(.opacity)

            if isFinishing {
                CompletionMessageView(count: session.numberOfShotsTaken)
            } else {
                CaptureOverlayView(session: session)
            }
        }
        .onAppear(perform: {
            UIApplication.shared.isIdleTimerDisabled = true
        })
        .onDisappear(perform: {
            UIApplication.shared.isIdleTimerDisabled = false
        })
        .id(session.id)
        // SwiftUI may coalesce several shot updates. Stop immediately, even if
        // the displayed count jumps past the target between renders.
        .onChange(of: CaptureShotPolicy.shouldFinish(session), initial: true) { _, shouldFinish in
            guard shouldFinish, !isFinishing else { return }
            isFinishing = true
            logger.log("Capture target reached. Finishing session.")
            session.finish()
        }
    }
    
}

// MARK: - 50枚達成時の完了メッセージ
private struct CompletionMessageView: View {
    let count: Int
    @Environment(\.colorScheme) private var colorScheme
    
    var body: some View {
        VStack(spacing: 20) {
            // 完了アイコン
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.green.opacity(0.2), Color.blue.opacity(0.1)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 120, height: 120)
                
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 60, weight: .medium))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.green, .blue],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
            .scaleEffect(1.0)
            .animation(.spring(response: 0.6, dampingFraction: 0.8), value: true)
            
            VStack(spacing: 12) {
                Text("🎉 撮影完了！")
                    .font(.largeTitle)
                    .fontWeight(.bold)
                    .foregroundColor(.primary)
                
                Text("\(count)枚の撮影が完了しました")
                    .font(.title2)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(40)
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(.ultraThinMaterial)
                .shadow(color: .black.opacity(0.2), radius: 20, x: 0, y: 10)
        )
        .padding(.horizontal, 40)
    }
}

private struct GradientBackground: View {
    private let gradient = LinearGradient(
        colors: [.black.opacity(0.4), .clear],
        startPoint: .top,
        endPoint: .bottom
    )
    private let frameHeight: CGFloat = 300

    var body: some View {
        VStack {
            gradient
                .frame(height: frameHeight)

            Spacer()

            gradient
                .rotation3DEffect(Angle(degrees: 180), axis: (x: 1, y: 0, z: 0))
                .frame(height: frameHeight)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}



// The examples use local presentation state. A real capture session is only
// created on supported hardware through AppDataModel.
struct CaptureScreenPreview: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage: Stage = .ready
    @State private var exampleCount = CaptureShotPolicy.targetCount - 3

    private enum Stage: String, CaseIterable {
        case ready = "開始前"
        case scanning = "撮影中"
        case complete = "完了"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Picker("撮影の段階", selection: $stage) {
                    ForEach(Stage.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .onChange(of: stage) { _, next in
                    if next == .scanning { exampleCount = CaptureShotPolicy.targetCount - 3 }
                }

                ZStack {
                    Color.black
                    if stage == .complete {
                        CompletionMessageView(count: CaptureShotPolicy.targetCount)
                    } else {
                        VStack(spacing: 12) {
                            if stage == .scanning {
                                CaptureProgressBar(currentCount: exampleCount)
                                    .accessibilityIdentifier("preview.progress")
                            }
                            Spacer(minLength: 0)
                            if !reduceMotion, let url = Bundle.main.url(forResource: "ScanTutorial-iPhone-Area", withExtension: "mp4") {
                                PlayerView(url: url, isInverted: false)
                                    .aspectRatio(1.2, contentMode: .fit)
                                    .accessibilityHidden(true)
                            } else {
                                Image(systemName: "viewfinder")
                                    .font(.largeTitle)
                                    .accessibilityHidden(true)
                            }
                            Spacer(minLength: 0)
                            if stage == .ready {
                                Button { stage = .scanning } label: { CaptureStartLabel(title: "撮影開始") }
                            } else {
                                HStack {
                                    Spacer()
                                    ManualShotButton(isEnabled: true) {
                                        exampleCount += 1
                                        if exampleCount >= CaptureShotPolicy.targetCount { stage = .complete }
                                    }
                                    .accessibilityHint("見本の枚数が1枚増えます")
                                }
                            }
                        }
                        .padding()
                    }
                }
                .foregroundStyle(.white)
                .environment(\.colorScheme, .dark)
                .clipShape(RoundedRectangle(cornerRadius: 16))

                Text("撮影画面の表示例です。写真や位置情報は記録されません。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .navigationTitle("撮影画面の見本")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
    }
}
