import SceneKit
import simd
import SwiftUI

#if os(iOS)
struct PointCloud3DView: UIViewRepresentable {
    let points: [SIMD3<Float>]
    let colors: [SIMD3<Float>]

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
        guard let scene = context.coordinator.update(points: points, colors: colors) else { return }
        view.scene = scene
        view.pointOfView = scene.rootNode.childNode(withName: "camera", recursively: false)
        view.defaultCameraController.target = context.coordinator.target
    }
}
#endif

@MainActor
final class PointCloudScene {
    private var previousPoints: [SIMD3<Float>]?
    private var previousColors: [SIMD3<Float>]?
    private(set) var target = SCNVector3Zero

    func update(points: [SIMD3<Float>], colors: [SIMD3<Float>]) -> SCNScene? {
        guard previousPoints != points || previousColors != colors else { return nil }
        previousPoints = points
        previousColors = colors
        let scene = SCNScene()
        // The normal path is already sampled by the PLY reader. Bound older callers too.
        let count = min(points.count, PointCloudPreview.displayLimit())
        guard count > 0 else { return scene }
        var positions = [SIMD3<Float>]()
        var rgb = [SIMD3<Float>]()
        positions.reserveCapacity(count)
        rgb.reserveCapacity(count)
        var lower = SIMD3<Float>(repeating: .infinity)
        var upper = -lower
        for sample in 0..<count {
            let index = sample * points.count / count
            let point = points[index]
            guard point.x.isFinite, point.y.isFinite, point.z.isFinite else { continue }
            positions.append(point)
            rgb.append(colors.indices.contains(index) ? colors[index] : SIMD3(repeating: 0.8))
            lower = simd_min(lower, point)
            upper = simd_max(upper, point)
        }
        guard !positions.isEmpty else { return scene }

        let element = SCNGeometryElement(indices: (0..<positions.count).map(UInt32.init), primitiveType: .point)
        element.pointSize = 0.003
        element.minimumPointScreenSpaceRadius = 1
        element.maximumPointScreenSpaceRadius = 4
        let geometry = SCNGeometry(sources: [source(positions, .vertex), source(rgb, .color)], elements: [element])
        let material = SCNMaterial()
        material.lightingModel = .constant
        geometry.materials = [material]
        scene.rootNode.addChildNode(SCNNode(geometry: geometry))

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
        node.simdPosition = center + SIMD3(0, 0, distance)
        node.look(at: target)
        scene.rootNode.addChildNode(node)
        return scene
    }

    private func source(_ vectors: [SIMD3<Float>], _ semantic: SCNGeometrySource.Semantic) -> SCNGeometrySource {
        let data = vectors.withUnsafeBytes { Data($0) }
        return SCNGeometrySource(data: data, semantic: semantic, vectorCount: vectors.count,
                                 usesFloatComponents: true, componentsPerVector: 3,
                                 bytesPerComponent: MemoryLayout<Float>.size, dataOffset: 0,
                                 dataStride: MemoryLayout<SIMD3<Float>>.stride)
    }
}
