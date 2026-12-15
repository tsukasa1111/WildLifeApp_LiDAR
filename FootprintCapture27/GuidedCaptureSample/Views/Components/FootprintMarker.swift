import SwiftUI

struct FootprintMarker: View {
    let scaledIconSize: CGFloat
    let annotationIndex: Int
    let isSelected: Bool
    let onRemove: () -> Void
    let onDoubleTap: () -> Void
    let onTap: () -> Void
    
    private var annotationColor: Color {
        FootprintSymbol.color(at: annotationIndex)
    }

    private var touchAreaSize: CGFloat {
        let baseSize = scaledIconSize + 16
        return max(44, min(80, baseSize))
    }
    
    var body: some View {
        ZStack {
            Circle()
                .fill(Color.clear)
                .frame(width: touchAreaSize, height: touchAreaSize)
            
            if isSelected {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [annotationColor.opacity(0.3), annotationColor.opacity(0.1), Color.clear],
                            center: .center,
                            startRadius: 0,
                            endRadius: touchAreaSize / 2
                        )
                    )
                    .frame(width: touchAreaSize * 1.5, height: touchAreaSize * 1.5)
                    .scaleEffect(isSelected ? 1.2 : 1.0)
                    .animation(.easeInOut(duration: 0.3), value: isSelected)
            }
            
            FootprintSymbol(index: annotationIndex, size: scaledIconSize)

            if isSelected {
                Circle()
                    .stroke(
                        LinearGradient(
                            colors: [annotationColor, annotationColor.opacity(0.5)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ), 
                        lineWidth: 4
                    )
                    .frame(width: touchAreaSize + 8, height: touchAreaSize + 8)
                    .scaleEffect(isSelected ? 1.0 : 0.8)
                    .animation(.easeInOut(duration: 0.2), value: isSelected)
            }
        }
        .contentShape(Circle())
        .onTapGesture(count: 2, perform: onDoubleTap)
        .onTapGesture(perform: onTap)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("足跡 \(annotationIndex + 1)")
        .accessibilityAction(named: "サイズを変更") { onDoubleTap() }
        .accessibilityAction(named: "削除") { onRemove() }
        .onLongPressGesture { onRemove() }
    }
}

