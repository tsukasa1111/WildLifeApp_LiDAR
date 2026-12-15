// From FootprintCapture27:
// swiftc -O GuidedCaptureSample/PointCloudPreview.swift QualityTests/PointCloudChecks.swift -o /tmp/cloud-checks
// /tmp/cloud-checks
// For isolated timing and peak RSS, generate a fresh fixture and run each mode separately:
// /tmp/cloud-checks --fixture /tmp/cloud-checks.ply
// /usr/bin/time -l /tmp/cloud-checks --legacy /tmp/cloud-checks.ply
// /usr/bin/time -l /tmp/cloud-checks --preview /tmp/cloud-checks.ply
// /usr/bin/time -l /tmp/cloud-checks --detail /tmp/cloud-checks.ply
import Foundation

@main
struct PointCloudChecks {
    private static func header(_ count: Int) -> String {
        """
        ply
        format ascii 1.0
        comment PhotogrammetrySession point cloud
        element vertex \(count)
        property float x
        property float y
        property float z
        property uchar red
        property uchar green
        property uchar blue
        property uchar alpha
        end_header

        """
    }

    static func main() async throws {
        if CommandLine.arguments.count == 3 {
            try await benchmark(mode: CommandLine.arguments[1], url: URL(fileURLWithPath: CommandLine.arguments[2]))
            return
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".ply")
        defer { try? FileManager.default.removeItem(at: file) }
        let reader = PointCloudReader()
        func load(_ text: String, limit: Int = 100) async throws -> PointCloudPreview {
            try Data(text.utf8).write(to: file)
            return try await reader.load(from: file, limit: limit)
        }

        do {
            _ = try await reader.load(from: file)
            preconditionFailure("Missing file accepted")
        } catch is CocoaError {}
        for invalid in ["", "ply\nformat binary_little_endian 1.0\n", "ply\nformat ascii 1.0",
                        header(0), header(1) + "nan 2 3 4 5 6", header(1) + "0 1 2 256 4 5"] {
            do {
                _ = try await load(invalid)
                preconditionFailure("Invalid PLY accepted")
            } catch is PointCloudReadError {}
        }

        let old = header(2).replacingOccurrences(of: "float", with: "double")
            .replacingOccurrences(of: "end_header", with: "property float nx\nproperty float confidence\nend_header")
            .replacingOccurrences(of: "\n", with: "\r\n")
        let legacy = try await load(old + "-3.25 1e-4 9 255 128 0 255 1 .8\r\n.1\t.5    .8  0 255 128 255 0 .6")
        precondition(legacy.validCount == 2 && legacy.points[0] == SIMD3(-3.25, 0.0001, 9))
        precondition(legacy.colors[0] == SIMD3(1, Float(128) / 255, 0))

        // Coordinate conversion must preserve even the sign of zero. Cover both
        // sides of the exact-integer and decimal-place limits and invalid tokens.
        let tokens = ["0", "-0", "-.0", "-0.0000000000", ".5", "1.", "00001.23",
                      "16777215", "16777216", "16777217", "1.6777216", "-1.6777217",
                      ".000000001", ".0000000001", "-.016777216", "0.123456789",
                      "+0.3", "0x1.4p-8", "-1.5e-6", "1e-45", "3.4028235e+38", "1e+80",
                      ".", "-", "-.", "..1", "2.3.4", "1-2", "nan", "inf",
                      String(repeating: "0", count: 4_000) + "2", String(repeating: "9", count: 4_000)]
        let decimals = try await load(header(tokens.count) + tokens.map { "\($0) 0 0 1 2 3\n" }.joined())
        let expected = tokens.compactMap { Float($0) }.filter(\.isFinite)
        precondition(decimals.points.map { $0.x.bitPattern } == expected.map(\.bitPattern))

        // Reused field ranges must not carry values from a previous row.
        let mixed = try await load(header(6) + """
           0  1  2  0000  0255  002
        3 4 5 23
        1 2 3 123 -1 30
        6 7 8 0 255 300
        4 5 6 invalid 123 120
        9 8 7 3 4 5 255
        """)
        precondition(mixed.validCount == 2 && mixed.points == [SIMD3(0, 1, 2), SIMD3(9, 8, 7)])
        precondition(mixed.colors == [SIMD3(0, 1, Float(2)/255), SIMD3<Float>(3, 4, 5)/255])

        let reordered = try await load("""
        ply
        format ascii 1.0
        element vertex 1
        property float cost
        property uchar blue
        property float z
        property uchar green
        property float y
        property uchar red
        property float x
        end_header
        0.5 33 3 22 2 11 1
        """)
        precondition(reordered.points == [SIMD3(1, 2, 3)] && reordered.colors == [SIMD3<Float>(11, 22, 33)/255])

        let xyz = """
        ply
        format ascii 1.0
        element vertex 1
        property float z
        property float y
        property float x
        element face 1
        property list uchar int vertex_indices
        end_header
        3 2 1
        3 0 1 2
        """
        let mono = try await load(xyz)
        precondition(mono.points == [SIMD3(1, 2, 3)] && mono.colors == [SIMD3(repeating: 0.8)])

        let truncated = header(7) + "0 1 2 3 4 5\ninvalid\n1 2 3 4 5 6\n" + String(repeating: "7", count: 150_000)
        let partial = try await load(truncated)
        precondition(partial.validCount == 2 && partial.declaredCount == 7)
        precondition(partial.fileSize == truncated.utf8.count)

        let count = 12_345
        let rows = (0..<count).map { "\($0) 0 1 \($0 % 256) 127 255 255\n" }.joined()
        let data = header(count) + rows
        let full = try await load(data, limit: count)
        let original = legacyParse(data)
        precondition(full.points == original.0 && full.colors == original.1)
        let first = try await load(data, limit: 100)
        let second = try await reader.load(from: file, limit: 100)
        precondition(first.validCount == count && first.points.count == first.colors.count && first.points.count == 100)
        precondition(first.points == second.points && first.colors == second.colors)
        precondition(first.points.contains { $0.x > Float(count) * 0.9 })
        for (point, color) in zip(first.points, first.colors) {
            precondition(color.x == Float(Int(point.x) % 256) / 255)
        }
        let unchanged = try Data(contentsOf: file)
        precondition(unchanged == Data(data.utf8))
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await reader.load(from: file)
        }
        do {
            _ = try await cancelled.value
            preconditionFailure("Cancellation ignored")
        } catch is CancellationError {}
        precondition([2, 3, 4, 8].map { PointCloudPreview.displayLimit(for: UInt64($0) * 1_000_000_000) }
                     == [10_000, 15_000, 25_000, 50_000])
        print("Point-cloud checks passed")
    }

    private static func benchmark(mode: String, url: URL) async throws {
        let count = 300_000
        let start = ContinuousClock.now
        switch mode {
        case "--fixture":
            try Data(header(count).utf8).write(to: url, options: .withoutOverwriting)
            let file = try FileHandle(forWritingTo: url)
            defer { try? file.close() }
            try file.seekToEnd()
            var chunk = Data()
            for i in 0..<count {
                chunk.append(contentsOf: "0.\(100000 + i) -0.021799 1.283921 \(i % 256) 128 255 255\n".utf8)
                if chunk.count >= 131_072 {
                    try file.write(contentsOf: chunk)
                    chunk.removeAll(keepingCapacity: true)
                }
            }
            try file.write(contentsOf: chunk)
        case "--legacy":
            let data = try String(contentsOf: url, encoding: .utf8)
            let parsed = legacyParse(data)
            precondition(parsed.0.count == count && parsed.1.count == count)
            print("legacy:", parsed.0.count, "points,", start.duration(to: .now))
        case "--preview", "--detail":
            let limit = mode == "--detail" ? PointCloudPreview.detailedLimit() : 50_000
            let result = try await PointCloudReader().load(from: url, limit: limit)
            precondition(result.validCount == count && result.points.count == min(count, limit))
            print(mode, result.validCount, "points,", result.points.count, "displayed,", start.duration(to: .now))
        default: preconditionFailure("Unknown mode")
        }
    }

    // Frozen pre-change parser for comparisons only. This file is outside the app target.
    private static func legacyParse(_ data: String) -> ([SIMD3<Float>], [SIMD3<Float>]) {
        let lines = data.components(separatedBy: .newlines)
        var points: [SIMD3<Float>] = []
        var colors: [SIMD3<Float>] = []
        var isDataSection = false
        for line in lines {
            if line == "end_header" { isDataSection = true; continue }
            if isDataSection && !line.isEmpty {
                let components = line.components(separatedBy: " ")
                if components.count >= 6,
                   let x = Float(components[0]),
                   let y = Float(components[1]),
                   let z = Float(components[2]),
                   let r = Int(components[3]),
                   let g = Int(components[4]),
                   let b = Int(components[5]) {
                    points.append(SIMD3<Float>(x, y, z))
                    colors.append(SIMD3<Float>(Float(r) / 255.0, Float(g) / 255.0, Float(b) / 255.0))
                }
            }
        }
        return (points, colors)
    }
}
