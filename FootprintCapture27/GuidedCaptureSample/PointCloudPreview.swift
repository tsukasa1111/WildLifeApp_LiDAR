import Foundation

struct PointCloudPreview: Sendable {
    let fileSize: Int64
    let declaredCount: Int
    let validCount: Int
    let points: [SIMD3<Float>]
    let colors: [SIMD3<Float>]

    // Enough for a 400k reconstruction on all devices. Keep a separate
    // lightweight mode for thermal or memory pressure and very large inputs.
    static func detailedLimit(for memory: UInt64 = ProcessInfo.processInfo.physicalMemory) -> Int {
        memory >= 6_000_000_000 ? 1_000_000 : 500_000
    }

    static func displayLimit(for memory: UInt64 = ProcessInfo.processInfo.physicalMemory) -> Int {
        switch memory {
        case 8_000_000_000...: return 50_000
        case 4_000_000_000...: return 25_000
        case 3_000_000_000...: return 15_000
        default: return 10_000
        }
    }
}

enum PointCloudReadError: LocalizedError {
    case unsupportedFormat, invalidHeader, empty

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat: return "この点群の形式には対応していません。ASCII形式のPLYファイルを開けます。"
        case .invalidHeader: return "点群ファイルのヘッダーを読み取れません。"
        case .empty: return "表示できる点がありません。"
        }
    }
}

/// Read and sample outside the main actor. The original PLY is opened read-only.
actor PointCloudReader {
    func load(from url: URL, limit: Int = PointCloudPreview.displayLimit()) throws -> PointCloudPreview {
        try Task.checkCancellation()
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let size = try file.seekToEnd()
        try file.seek(toOffset: 0)

        var parser = PLYParser(limit: limit)
        var line = [UInt8]()
        var oversized = false
        while !parser.finished, let chunk = try file.read(upToCount: 128 * 1024), !chunk.isEmpty {
            try Task.checkCancellation()
            for byte in chunk {
                if byte == 10 || byte == 13 {
                    if !line.isEmpty {
                        try parser.consume(line, oversized: oversized)
                        line.removeAll(keepingCapacity: true)
                        oversized = false
                        if parser.finished { break }
                    }
                } else if line.count < 4096 {
                    line.append(byte)
                } else {
                    oversized = true
                }
            }
        }
        try Task.checkCancellation()
        if !line.isEmpty { try parser.consume(line, oversized: oversized) }
        return try parser.preview(fileSize: Int64(clamping: size))
    }
}

private struct PLYParser {
    let limit: Int
    private var header = PLYHeader()
    private var readHeader = false
    private var rowCount = 0
    private var validCount = 0
    private var points: [SIMD3<Float>] = []
    private var colors: [SIMD3<Float>] = []

    init(limit: Int) { self.limit = max(1, limit) }

    // Stop at the end of the vertex element. Later elements can contain faces, not points.
    var finished: Bool { readHeader && rowCount == header.count }

    mutating func consume(_ line: [UInt8], oversized: Bool) throws {
        if !readHeader {
            guard !oversized else { throw PointCloudReadError.invalidHeader }
            readHeader = try header.consume(String(decoding: line, as: UTF8.self))
            if readHeader {
                points.reserveCapacity(min(limit, header.count))
                colors.reserveCapacity(min(limit, header.count))
            }
            return
        }

        guard !oversized else { rowCount += 1; return }
        let fields = line.split(maxSplits: header.lastColumn + 1) { $0 == 32 || $0 == 9 }
        guard !fields.isEmpty else { return }
        rowCount += 1
        guard fields.count > header.lastColumn else { return }
        func field(_ index: Int) -> String { String(decoding: fields[index], as: UTF8.self) }
        guard let x = Float(field(header.x)), x.isFinite,
              let y = Float(field(header.y)), y.isFinite,
              let z = Float(field(header.z)), z.isFinite else { return }
        let color: SIMD3<Float>
        if let rgb = header.rgb {
            guard let r = UInt8(field(rgb.r)), let g = UInt8(field(rgb.g)), let b = UInt8(field(rgb.b)) else { return }
            color = SIMD3(Float(r), Float(g), Float(b)) / 255
        } else {
            color = SIMD3(repeating: 0.8)
        }

        validCount += 1
        if validCount <= limit {
            points.append(SIMD3(x, y, z))
            colors.append(color)
        } else {
            // Reservoir sampling with a fixed SplitMix64 sequence. The same valid rows
            // always produce the same preview, even if a file was truncated mid-write.
            let n = UInt64(validCount)
            var bits = n &* 0x9e3779b97f4a7c15
            bits = (bits ^ (bits >> 30)) &* 0xbf58476d1ce4e5b9
            bits = (bits ^ (bits >> 27)) &* 0x94d049bb133111eb
            let slot = Int((bits ^ (bits >> 31)).multipliedFullWidth(by: n).high)
            if slot < limit {
                points[slot] = SIMD3(x, y, z)
                colors[slot] = color
            }
        }
    }

    func preview(fileSize: Int64) throws -> PointCloudPreview {
        guard readHeader else { throw PointCloudReadError.invalidHeader }
        guard validCount > 0 else { throw PointCloudReadError.empty }
        return PointCloudPreview(fileSize: fileSize, declaredCount: header.count, validCount: validCount,
                                 points: points, colors: colors)
    }
}

private struct PLYHeader {
    private var sawMagic = false
    private var ascii = false
    private var currentElement: String?
    private var properties: [String] = []
    var count = -1
    var x = 0, y = 1, z = 2
    var rgb: (r: Int, g: Int, b: Int)?
    var lastColumn = 2

    mutating func consume(_ line: String) throws -> Bool {
        let fields = line.split(whereSeparator: \.isWhitespace)
        guard let key = fields.first else { return false }
        if !sawMagic {
            guard key == "ply" else { throw PointCloudReadError.invalidHeader }
            sawMagic = true
            return false
        }
        switch key {
        case "format":
            guard fields.count == 3, fields[1] == "ascii" else { throw PointCloudReadError.unsupportedFormat }
            ascii = true
        case "element":
            guard fields.count == 3, let number = Int(fields[2]), number >= 0 else {
                throw PointCloudReadError.invalidHeader
            }
            currentElement = String(fields[1])
            if currentElement == "vertex" {
                guard count == -1 else { throw PointCloudReadError.invalidHeader }
                count = number
            } else if count == -1 && number > 0 {
                throw PointCloudReadError.unsupportedFormat
            }
        case "property" where currentElement == "vertex":
            guard fields.count == 3, properties.count < 64 else { throw PointCloudReadError.unsupportedFormat }
            properties.append(String(fields[2]))
        case "end_header":
            guard ascii, count >= 0, let x = properties.firstIndex(of: "x"),
                  let y = properties.firstIndex(of: "y"), let z = properties.firstIndex(of: "z") else {
                throw PointCloudReadError.invalidHeader
            }
            self.x = x
            self.y = y
            self.z = z
            lastColumn = max(x, y, z)
            let channels = ["red", "green", "blue"].compactMap { properties.firstIndex(of: $0) }
            if !channels.isEmpty {
                guard channels.count == 3 else { throw PointCloudReadError.invalidHeader }
                rgb = (channels[0], channels[1], channels[2])
                lastColumn = max(lastColumn, channels[0], channels[1], channels[2])
            }
            return true
        default: break
        }
        return false
    }
}
