import SceneKit

@main @MainActor
struct SceneChecks {
    static func main() throws {
        let view = PointCloudScene()
        let points = (0..<50_000).map { SIMD3<Float>(Float($0) / 500, 0, 0) }
        let colors = [SIMD3<Float>](repeating: SIMD3(1, 0.5, 0), count: points.count)
        let scene = view.update(points: points, colors: colors)!
        let clouds = scene.rootNode.childNodes.compactMap(\.geometry)
        precondition(clouds.count == 1 && scene.rootNode.childNodes.count == 2)
        precondition(clouds[0].elements.first?.primitiveCount == min(points.count, PointCloudPreview.displayLimit()))
        precondition(clouds[0].elements.first?.primitiveType == .point)
        for semantic in [SCNGeometrySource.Semantic.vertex, .color] {
            let source = clouds[0].sources(for: semantic)[0]
            precondition(source.dataStride == MemoryLayout<SIMD3<Float>>.stride)
            precondition(source.vectorCount == clouds[0].elements[0].primitiveCount)
        }
        precondition(view.update(points: points, colors: colors) == nil)
        let one = view.update(points: [SIMD3(0, 0, 0)], colors: [])!
        let camera = one.rootNode.childNode(withName: "camera", recursively: false)!
        precondition(camera.simdPosition.z > 0 && camera.camera!.zNear < Double(camera.simdPosition.z))
        precondition(view.update(points: [], colors: [])!.rootNode.childNodes.isEmpty)
        print("Scene checks passed")
    }
}
