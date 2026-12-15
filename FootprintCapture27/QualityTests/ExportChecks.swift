// Run after GalleryUITests with the simulator's square app-icon fixture.
// Compare decoded pixels so an empty JPEG or a correct JSON with oversized
// symbols cannot pass. Allow small compression and color-conversion differences.
import CoreGraphics
import Foundation
import ImageIO

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let side = 1024

func pixels(_ name: String) -> [UInt8] {
    let url = folder.appendingPathComponent(name)
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          image.width == side, image.height == side else { fatalError("Unexpected image: \(name)") }
    var bytes = [UInt8](repeating: 0, count: side * side * 4)
    bytes.withUnsafeMutableBytes { buffer in
        let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    }
    return bytes
}

let before = pixels("Images/IMG_0001.png")
let after = pixels("annotated_footprints.jpg")
for center in [side / 4, 3 * side / 4] {
    var inside = 0, outside = 0
    for y in (side / 2 - 205)..<(side / 2 + 205) {
        for x in (center - 205)..<(center + 205) {
            let offset = 4 * (y * side + x)
            let changed = (offset..<(offset + 3)).contains { abs(Int(after[$0]) - Int(before[$0])) > 75 }
            guard changed else { continue }
            // Large markers are about 118 px wide. Include the shadow and a
            // tolerance for differences between intended and actual UI taps.
            if max(abs(x - center), abs(y - side / 2)) <= 90 {
                inside += 1
            } else {
                outside += 1
            }
        }
    }
    print("Marker at \(center): \(inside) changed pixels inside, \(outside) outside")
    precondition(inside > 900 && outside < inside / 2, "Missing, displaced or oversized marker")
}
