import Foundation

/// Raw files remain separate. Even two point clouds with the same number of
/// vertices can describe different coordinate systems or reconstruction runs.
struct ReconstructionCloud: Identifiable, Hashable, Sendable {
    enum Origin: Hashable, Sendable {
        case model
        case photoFeatures
        case unmatched
    }

    let url: URL
    let origin: Origin
    var id: URL { url }
    var runName: String { url.deletingLastPathComponent().lastPathComponent }

    var label: String {
        switch origin {
        case .model: return "3D生成時の点群"
        case .photoFeatures: return "写真の特徴点"
        case .unmatched: return "対応未確認 · " + String(runName.prefix(8))
        }
    }

    /// This layout is observed in saved captures, not guaranteed by RealityKit.
    /// Never match by timestamp or vertex count, and never select synthetic previews.
    static func sources(in folder: URL, model: URL?) -> [Self] {
        let files = FileManager.default
        let checkpoint = folder.appendingPathComponent("Checkpoint", isDirectory: true)
        let children = isDirectory(checkpoint)
            ? (try? files.contentsOfDirectory(at: checkpoint, includingPropertiesForKeys: [.isDirectoryKey],
                                              options: .skipsHiddenFiles)) ?? [] : []
        let candidates = children.filter {
            UUID(uuidString: $0.lastPathComponent) != nil && isDirectory($0)
        }.map { $0.appendingPathComponent("point_cloud.ply") }
            .filter(isFile)
            .sorted { $0.path < $1.path }

        // The model's first USD layer identifies its bake. Accept only a unique
        // prefix match. Never interpret an archive entry as a filesystem path.
        let prefix = candidates.isEmpty ? nil : model.flatMap(bakePrefix)
        let matches = candidates.filter { file in
            guard let prefix else { return false }
            return file.deletingLastPathComponent().lastPathComponent.lowercased().hasPrefix(prefix + "-")
        }
        let matched = matches.count == 1 ? matches.first : nil
        var result: [Self] = []
        if let matched { result.append(Self(url: matched, origin: .model)) }

        let names = ["ultra_high_density_pointcloud.ply", "research_grade_pointcloud.ply",
                     "standard_pointcloud.ply", "traditional_pointcloud.ply", "pointcloud.ply"]
        if let url = names.lazy.map({ folder.appendingPathComponent($0) }).first(where: isFile) {
            result.append(Self(url: url, origin: .photoFeatures))
        }
        for file in candidates where file != matched {
            result.append(Self(url: file, origin: .unmatched))
        }
        return result
    }

    /// Called only after a successful foreground reconstruction, where the app
    /// used to discard the entire checkpoint. Leave the PLYs and their original
    /// paths intact. Restrict cleanup to recognized binary cache files.
    static func releaseCache(in checkpoint: URL) throws {
        guard checkpoint.lastPathComponent == "Checkpoint", isDirectory(checkpoint) else { return }
        let files = FileManager.default
        func isCacheKey(_ name: String) -> Bool {
            (name.count == 32 || name.count == 64) && name.allSatisfy { $0.isHexDigit }
        }
        func removeCacheFiles(_ directory: URL, includeSubdirectories: Bool) throws {
            let children = try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isSymbolicLinkKey])
            for url in children {
                if includeSubdirectories && isCacheKey(url.lastPathComponent) && isDirectory(url) {
                    try removeCacheFiles(url, includeSubdirectories: false)
                } else if url.pathExtension == "bin", isCacheKey(url.deletingPathExtension().lastPathComponent),
                          isFile(url) {
                    try files.removeItem(at: url)
                }
            }
        }
        try removeCacheFiles(checkpoint, includeSubdirectories: true)
    }

    private static func isDirectory(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else { return false }
        return values.isDirectory == true && values.isSymbolicLink == false
    }

    private static func isFile(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]) else { return false }
        return values.isRegularFile == true && values.isSymbolicLink == false && (values.fileSize ?? 0) > 0
    }

    private static func bakePrefix(_ model: URL) -> String? {
        guard isDirectory(model.deletingLastPathComponent()), isFile(model),
              let file = try? FileHandle(forReadingFrom: model) else { return nil }
        defer { try? file.close() }
        // A USDZ default layer is the first uncompressed ZIP entry. Read only
        // its fixed local header and the exact filename pattern we recognize.
        guard let header = try? file.read(upToCount: 30), header.count == 30,
              header.starts(with: [0x50, 0x4b, 0x03, 0x04]), header[6] & 1 == 0,
              header[8] == 0, header[9] == 0,
              header[26] == 24, header[27] == 0,
              let name = try? file.read(upToCount: 24), name.count == 24,
              name.starts(with: "baked_mesh_".utf8), name.suffix(5).elementsEqual(".usdc".utf8) else { return nil }
        let prefix = String(decoding: name[11..<19], as: UTF8.self)
        guard prefix.count == 8, prefix.allSatisfy({ $0.isHexDigit }) else { return nil }
        return prefix.lowercased()
    }
}
