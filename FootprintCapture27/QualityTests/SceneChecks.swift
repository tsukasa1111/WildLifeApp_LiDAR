import SceneKit

@main @MainActor
struct SceneChecks {
    static func main() async throws {
        let count = 400_000
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".ply")
        defer { try? FileManager.default.removeItem(at: file) }
        var ply = """
        ply
        format ascii 1.0
        element vertex \(count)
        property float x
        property float y
        property float z
        property uchar red
        property uchar green
        property uchar blue
        end_header

        """
        for i in 0..<count {
            ply += "\(i % 1000) \(i / 1000) \(i == count - 1 ? 4 : -2) \(i % 256) 127 255\n"
        }
        try Data(ply.utf8).write(to: file)
        let preview = try await PointCloudReader().load(from: file, limit: PointCloudPreview.detailedLimit(for: 0))
        precondition(preview.validCount == count && preview.points.count == count && preview.colors.count == count)
        let view = PointCloudScene()
        let scene = view.update(.preview(preview))!
        let clouds = scene.rootNode.childNodes.compactMap(\.geometry)
        precondition(clouds.count == 1 && scene.rootNode.childNodes.count == 2)
        precondition(clouds[0].elements.first?.primitiveCount == count)
        precondition(clouds[0].elements.first?.primitiveType == .point)
        for semantic in [SCNGeometrySource.Semantic.vertex, .color] {
            let source = clouds[0].sources(for: semantic)[0]
            precondition(source.dataStride == MemoryLayout<SIMD3<Float>>.stride)
            precondition(source.vectorCount == count)
            let expected = semantic == .vertex ? preview.points : preview.colors
            source.data.withUnsafeBytes { bytes in
                for i in 0..<count {
                    let offset = source.dataOffset + i * source.dataStride
                    precondition(bytes.loadUnaligned(fromByteOffset: offset, as: SIMD3<Float>.self) == expected[i])
                }
            }
        }
        precondition(SIMD3<Float>(view.target) == SIMD3(499.5, 199.5, 1))
        let cameraNode = scene.rootNode.childNode(withName: "camera", recursively: false)!
        precondition(cameraNode.simdPosition == SIMD3(499.5, 199.5, 1999))

        // The lightweight prefix must match a fresh sampled read, and restoring
        // detail must still visit each original vertex and its color exactly once.
        let limit = PointCloudPreview.displayLimit()
        let light = try await PointCloudReader().load(from: file, limit: limit)
        let element = clouds[0].elements[0]
        precondition(element.primitiveRange == NSRange(location: 0, length: count))
        precondition(element.bytesPerIndex == MemoryLayout<UInt32>.stride)
        element.data.withUnsafeBytes { data in
            var seen = [Bool](repeating: false, count: count)
            for i in 0..<count {
                let index = Int(data.loadUnaligned(fromByteOffset: i * element.bytesPerIndex, as: UInt32.self))
                precondition(index < count && !seen[index])
                seen[index] = true
                if i < limit {
                    precondition(preview.points[index] == light.points[i])
                    precondition(preview.colors[index] == light.colors[i])
                }
            }
        }
        cameraNode.simdPosition = SIMD3(33, 20, 36)
        cameraNode.eulerAngles = SCNVector3(0.3, 0.4, 0.1)
        cameraNode.camera!.fieldOfView = 24
        let orientation = cameraNode.simdOrientation
        for enabled in [true, false, true, false] {
            precondition(view.update(.preview(preview)) == nil)
            precondition(view.setLightweight(enabled))
            precondition(!view.setLightweight(enabled))
            precondition(element.primitiveRange == NSRange(location: 0, length: enabled ? limit : count))
            precondition(scene.rootNode.childNodes.compactMap(\.geometry)[0] === clouds[0])
            precondition(cameraNode.simdPosition == SIMD3(33, 20, 36) && cameraNode.simdOrientation == orientation)
            precondition(cameraNode.camera!.fieldOfView == 24)
        }

        let ground = view.update(.legacy([SIMD3(-0.4, 0, -0.4), SIMD3(0.4, 0.03, 0.4)],
                                            [SIMD3(repeating: 1), SIMD3(repeating: 1)]))!
        let above = ground.rootNode.childNode(withName: "camera", recursively: false)!
        precondition(above.simdWorldFront.y < -0.99 && above.simdWorldFront.z < 0)
        precondition(!view.setLightweight(true))
        let legacy = view.update(.legacy(preview.points, preview.colors))!
        let sampled = legacy.rootNode.childNodes.compactMap(\.geometry)[0]
        precondition(sampled.elements[0].primitiveCount == PointCloudPreview.displayLimit())
        let one = view.update(.legacy([SIMD3(.nan, 0, 0), SIMD3(0, 0, 0)], []))!
        precondition(one.rootNode.childNodes.compactMap(\.geometry)[0].elements[0].primitiveCount == 1)
        let camera = one.rootNode.childNode(withName: "camera", recursively: false)!
        precondition(camera.simdPosition.z > 0 && camera.camera!.zNear < Double(camera.simdPosition.z))
        precondition(view.update(.legacy([], []))!.rootNode.childNodes.isEmpty)
        precondition(!view.setLightweight(true))
        print("Scene checks passed (\(count) PLY vertices and colors, \(limit) lightweight, camera preserved)")
    }
}
