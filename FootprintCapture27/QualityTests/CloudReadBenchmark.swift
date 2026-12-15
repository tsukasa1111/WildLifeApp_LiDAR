import Foundation

// Run via run-cloud-benchmark.sh with an optional local PLY. The elapsed times
// include reading and parsing, but exclude the comparison and SceneKit.
@main
struct CloudReadBenchmark {
    static func main() async throws {
        let file = URL(fileURLWithPath: CommandLine.arguments[1])
        let baseline = BaselineCloudReader()
        let current = PointCloudReader()
        let limit = PointCloudPreview.detailedLimit()
        var oldTimes = [Double](), newTimes = [Double]()
        var count = 0
        func millis() -> Double { ProcessInfo.processInfo.systemUptime * 1_000 }
        for run in 0..<9 {
            let old: BaselineCloudPreview
            let new: PointCloudPreview
            let before = millis()
            let split: Double
            if run.isMultiple(of: 2) {
                old = try await baseline.load(from: file, limit: limit)
                split = millis()
                new = try await current.load(from: file, limit: limit)
            } else {
                new = try await current.load(from: file, limit: limit)
                split = millis()
                old = try await baseline.load(from: file, limit: limit)
            }
            let end = millis()
            precondition(old.validCount == new.validCount && old.declaredCount == new.declaredCount)
            // Check each component, including the sign of zero. SIMD3 has a
            // padding lane that must not be compared as part of the point.
            func sameBits(_ lhs: SIMD3<Float>, _ rhs: SIMD3<Float>) -> Bool {
                lhs.x.bitPattern == rhs.x.bitPattern && lhs.y.bitPattern == rhs.y.bitPattern
                    && lhs.z.bitPattern == rhs.z.bitPattern
            }
            precondition(old.points.elementsEqual(new.points, by: sameBits))
            precondition(old.colors.elementsEqual(new.colors, by: sameBits))
            count = new.points.count
            if run >= 2 {
                oldTimes.append(run.isMultiple(of: 2) ? split - before : end - split)
                newTimes.append(run.isMultiple(of: 2) ? end - split : split - before)
            }
        }
        print("保持した全\(count)点の座標と色が一致。予熱2回後、7回の中央値（ms）")
        print(String(format: "%.3f → %.3f", oldTimes.sorted()[3], newTimes.sorted()[3]))
    }
}
