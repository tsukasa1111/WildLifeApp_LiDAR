import Foundation

@main
struct CloudSourceChecks {
    static func main() async throws {
        if CommandLine.arguments.count == 2 {
            // Optional, read-only local check. No coordinates or record identifiers are logged.
            let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
            let model = folder.appendingPathComponent("Models/model-mobile.usdz")
            let sources = ReconstructionCloud.sources(in: folder, model: model)
            for source in sources {
                let start = ContinuousClock.now
                let preview = try await PointCloudReader().load(from: source.url, limit: PointCloudPreview.detailedLimit())
                print(source.origin, preview.declaredCount, "declared,", preview.validCount, "valid,",
                      preview.points.count, "displayed,", start.duration(to: .now))
            }
            return
        }

        let files = FileManager.default
        let folder = files.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString, isDirectory: true)
        let checkpoint = folder.appendingPathComponent("Checkpoint")
        let model = folder.appendingPathComponent("Models/model-mobile.usdz")
        let sparse = folder.appendingPathComponent("ultra_high_density_pointcloud.ply")
        let synthetic = folder.appendingPathComponent("preview_pointcloud.ply")
        defer { try? files.removeItem(at: folder) }
        func write(_ url: URL, _ bytes: Data = Data([1])) throws {
            try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try bytes.write(to: url)
        }
        func localHeader(_ name: String) -> Data {
            var data = Data([0x50, 0x4b, 0x03, 0x04] + Array(repeating: 0, count: 26))
            data[26] = UInt8(name.utf8.count)
            data.append(contentsOf: name.utf8)
            return data
        }
        func sources() -> [ReconstructionCloud] {
            ReconstructionCloud.sources(in: folder, model: model)
        }
        try write(synthetic)
        precondition(sources().isEmpty)
        try write(sparse)
        let run = checkpoint.appendingPathComponent("abcde012-1111-2222-3333-444444444444")
        let dense = run.appendingPathComponent("point_cloud.ply")
        let second = checkpoint.appendingPathComponent("01020304-1111-2222-3333-444444444444/point_cloud.ply")
        let bytes = Data("""
        ply
        format ascii 1.0
        comment Apple Inc.
        element vertex 1
        property float x
        property float y
        property float z
        property uchar red
        property uchar green
        property uchar blue
        property float cost
        end_header
        1 2 3 255 0 128 0.6
        """.utf8)
        try write(dense, bytes)
        try write(second, bytes)
        let valid = localHeader("baked_mesh_abcde012.usdc")
        try write(model, valid)
        precondition(sources().map { $0.url.resolvingSymlinksInPath().path }
                     == [dense, sparse, second].map { $0.resolvingSymlinksInPath().path })
        precondition(sources().map(\.origin) == [.model, .photoFeatures, .unmatched])
        let loaded = try await PointCloudReader().load(from: dense)
        precondition(loaded.points == [SIMD3(1, 2, 3)] && loaded.colors == [SIMD3(1, 0, Float(128) / 255)])
        let key = String(repeating: "F", count: 32)
        let scratch = checkpoint.appendingPathComponent("\(key)/\(key).bin")
        let unknown = run.appendingPathComponent("unknown.bin")
        try write(scratch)
        try write(unknown)
        let symlink = checkpoint.appendingPathComponent("eeeeeeee-1111-2222-3333-444444444444")
        try files.createSymbolicLink(at: symlink, withDestinationURL: run)
        try ReconstructionCloud.releaseCache(in: checkpoint)
        precondition(!files.fileExists(atPath: scratch.path) && files.fileExists(atPath: unknown.path))
        precondition(sources().map { $0.url.resolvingSymlinksInPath().path }
                     == [dense, sparse, second].map { $0.resolvingSymlinksInPath().path })
        for url in [dense, second] { precondition((try? Data(contentsOf: url)) == bytes) }
        for broken in [Data(valid.prefix(35)), localHeader("baked_mesh_deadbeef.usdc"),
                       localHeader("baked_mesh_../../ev.usdc"), Data([0])] {
            try write(model, broken)
            precondition(sources().first?.url == sparse && !sources().contains { $0.origin == .model })
        }
        try write(model, valid)
        let ambiguous = checkpoint.appendingPathComponent("abcde012-0000-0000-0000-000000000000/point_cloud.ply")
        try write(ambiguous, bytes)
        precondition(!sources().contains { $0.origin == .model })
        print("Cloud matching, ambiguity, RGB + cost and cache preservation checks passed")
    }
}
