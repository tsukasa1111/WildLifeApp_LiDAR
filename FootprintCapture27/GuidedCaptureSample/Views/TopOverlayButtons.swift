/*
See the LICENSE.txt file for this sample’s licensing information.

Abstract:
Top overlay button implementation for the capture overlay view.
*/

import RealityKit
import SwiftUI

struct TopOverlayButtons: View, OverlayButtons {
    @EnvironmentObject var appModel: AppDataModel
    var session: ObjectCaptureSession
    var showCaptureModeGuidance: Bool
    @State private var showCaptureFolders: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TopOverlayActionBarLeft(
                session: session,
                showCaptureFolders: $showCaptureFolders,
                showCaptureFolderButton: !isCapturingStarted(state: session.state)
            )
            .foregroundColor(.white)
            .frame(maxWidth: .infinity, alignment: .top)

            if session.state == .ready, showCaptureModeGuidance {
                CaptureModeGuidanceView()
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .sheet(isPresented: $showCaptureFolders) {
            GalleryStandaloneView()
                .environmentObject(appModel)
        }
        .onChange(of: showCaptureFolders) { _, showing in
            appModel.setShowOverlaySheets(to: showing)
        }
    }
}
