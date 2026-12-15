import SwiftUI

/// The editor and exported JPEG share the same glyph. Selection rings and
/// the larger touch target belong to the editor only.
struct FootprintSymbol: View {
    let index: Int
    let size: CGFloat

    static func color(at index: Int) -> Color {
        let palette: [Color] = [.red, .blue, .green, .orange, .purple, .pink, .cyan, .yellow, .indigo, .mint]
        return palette[min(index, palette.count - 1)]
    }

    var body: some View {
        let color = Self.color(at: index)
        ZStack {
            Image(systemName: "pawprint.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(LinearGradient(colors: [color, color.opacity(0.7)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(systemName: "pawprint")
                .resizable()
                .scaledToFit()
                .foregroundStyle(.white.opacity(0.9))
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.4), radius: size / 40, y: size / 40)
    }
}
