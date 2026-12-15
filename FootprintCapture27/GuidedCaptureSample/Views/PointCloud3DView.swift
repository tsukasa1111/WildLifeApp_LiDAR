import SceneKit
import simd
import SwiftUI

#if os(iOS)
struct PointCloud3DView: UIViewRepresentable {
    private let input: PointCloudScene.Input

    init(preview: PointCloudPreview) {
        input = .preview(preview)
    }

    init(points: [SIMD3<Float>], colors: [SIMD3<Float>]) {
        input = .legacy(points, colors)
    }

    func makeCoordinator() -> PointCloudScene { PointCloudScene() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = .black
        view.allowsCameraControl = true
        view.rendersContinuously = false
        view.autoenablesDefaultLighting = false
        view.defaultCameraController.maximumVerticalAngle = 89
        view.defaultCameraController.minimumVerticalAngle = -89
        view.accessibilityLabel = "点群の3Dプレビュー"
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        // SwiftUI also calls updateUIView immediately after makeUIView. Build only once
        // and keep the user's zoom and rotation across unrelated view updates.
        guard let scene = context.coordinator.update(input) else { return }
        view.scene = scene
        view.pointOfView = scene.rootNode.childNode(withName: "camera", recursively: false)
        view.defaultCameraController.target = context.coordinator.target
    }
}
#endif

@MainActor
final class PointCloudScene {
    enum Input: Equatable {
        case validated([SIMD3<Float>], [SIMD3<Float>])
        case legacy([SIMD3<Float>], [SIMD3<Float>])

        static func preview(_ preview: PointCloudPreview) -> Self {
            .validated(preview.points, preview.colors)
        }
    }

    private var previous: Input?
    private(set) var target = SCNVector3Zero

    func update(_ input: Input) -> SCNScene? {
        guard previous != input else { return nil }
        previous = input
        let scene = SCNScene()
        let positions: [SIMD3<Float>]
        let rgb: [SIMD3<Float>]
        switch input {
        case let .validated(points, colors):
            // The PLY reader already validated and sampled both arrays together.
            (positions, rgb) = (points, colors)
        case let .legacy(points, colors):
            (positions, rgb) = legacySample(points: points, colors: colors)
        }
        guard !positions.isEmpty, positions.count == rgb.count else { return scene }

        // nil index data draws each vertex once in order, without an index buffer.
        let element = SCNGeometryElement(data: nil, primitiveType: .point,
                                         primitiveCount: positions.count, bytesPerIndex: MemoryLayout<UInt32>.size)
        element.pointSize = 0.003
        element.minimumPointScreenSpaceRadius = 1
        element.maximumPointScreenSpaceRadius = 4
        let geometry = SCNGeometry(sources: [source(positions, .vertex), source(rgb, .color)], elements: [element])
        let material = SCNMaterial()
        material.lightingModel = .constant
        geometry.materials = [material]
        scene.rootNode.addChildNode(SCNNode(geometry: geometry))

        let bounds = geometry.boundingBox
        let lower = SIMD3<Float>(bounds.min)
        let upper = SIMD3<Float>(bounds.max)
        let center = lower / 2 + upper / 2
        let distance = max((upper - lower).max() * 2, 0.01)
        guard distance.isFinite else { return scene }
        target = SCNVector3(center)
        let camera = SCNCamera()
        camera.zNear = Double(distance) / 1_000
        camera.zFar = Double(distance) * 100
        let node = SCNNode()
        node.name = "camera"
        node.camera = camera
        // Ground scans are often very thin along Y. Looking straight down Z
        // would show only the edge. Keep a small tilt for the orbit controller.
        let extent = upper - lower
        let direction: SIMD3<Float>
        if extent.y < min(extent.x, extent.z) * 0.25 {
            direction = simd_normalize(SIMD3(0, 1, 0.08))
        } else if extent.x < min(extent.y, extent.z) * 0.25 {
            direction = SIMD3(1, 0, 0)
        } else {
            direction = SIMD3(0, 0, 1)
        }
        node.simdPosition = center + direction * distance
        node.look(at: target)
        scene.rootNode.addChildNode(node)
        return scene
    }

    private func legacySample(points: [SIMD3<Float>], colors: [SIMD3<Float>]) -> ([SIMD3<Float>], [SIMD3<Float>]) {
        let count = min(points.count, PointCloudPreview.displayLimit())
        var positions = [SIMD3<Float>]()
        var rgb = [SIMD3<Float>]()
        positions.reserveCapacity(count)
        rgb.reserveCapacity(count)
        for sample in 0..<count {
            let index = sample * points.count / count
            let point = points[index]
            guard point.x.isFinite, point.y.isFinite, point.z.isFinite else { continue }
            positions.append(point)
            rgb.append(colors.indices.contains(index) ? colors[index] : SIMD3(repeating: 0.8))
        }
        return (positions, rgb)
    }

    private func source(_ vectors: [SIMD3<Float>], _ semantic: SCNGeometrySource.Semantic) -> SCNGeometrySource {
        let data = vectors.withUnsafeBytes { Data($0) }
        return SCNGeometrySource(data: data, semantic: semantic, vectorCount: vectors.count,
                                 usesFloatComponents: true, componentsPerVector: 3,
                                 bytesPerComponent: MemoryLayout<Float>.size, dataOffset: 0,
                                 dataStride: MemoryLayout<SIMD3<Float>>.stride)
    }
}
