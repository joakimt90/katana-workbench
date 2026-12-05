import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count == 3 else {
    throw CocoaError(.fileReadInvalidFileName)
}

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let sourceURL = URL(fileURLWithPath: CommandLine.arguments[2])
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

guard let imageSource = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
      let source = CGImageSourceCreateImageAtIndex(imageSource, 0, nil),
      source.width == source.height else {
    throw CocoaError(.fileReadCorruptFile)
}

let size = source.width
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
let canvas = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                       bytesPerRow: size * 4, space: colorSpace, bitmapInfo: bitmapInfo)!
canvas.draw(source, in: CGRect(x: 0, y: 0, width: size, height: size))

let pixels = canvas.data!.assumingMemoryBound(to: UInt8.self)
func offset(_ row: Int, _ column: Int) -> Int { (row * size + column) * 4 }
func isTile(_ row: Int, _ column: Int) -> Bool {
    let i = offset(row, column)
    return pixels[i] < 180 && pixels[i + 1] < 180 && pixels[i + 2] < 180
}
func removeWhiteBackground(_ row: Int, _ column: Int, edge: Int) {
    let i = offset(row, column)
    let e = offset(row, edge)
    let brightness = (Int(pixels[i]) + Int(pixels[i + 1]) + Int(pixels[i + 2])) / 3
    let edgeBrightness = (Int(pixels[e]) + Int(pixels[e + 1]) + Int(pixels[e + 2])) / 3
    let alpha = max(0, min(255, (255 - brightness) * 255 / max(1, 255 - edgeBrightness)))
    for channel in 0..<3 { pixels[i + channel] = UInt8(Int(pixels[e + channel]) * alpha / 255) }
    pixels[i + 3] = UInt8(alpha)
}

for row in 0..<size {
    guard let left = (0..<size).first(where: { isTile(row, $0) }),
          let right = (0..<size).last(where: { isTile(row, $0) }) else {
        throw CocoaError(.fileReadCorruptFile)
    }
    for column in 0..<left { removeWhiteBackground(row, column, edge: left) }
    for column in (right + 1)..<size { removeWhiteBackground(row, column, edge: right) }
}

let transparentIcon = canvas.makeImage()!
for pointSize in [16, 32, 128, 256, 512] {
    for density in [1, 2] {
        let pixelsWide = pointSize * density
        let target = CGContext(data: nil, width: pixelsWide, height: pixelsWide, bitsPerComponent: 8,
                               bytesPerRow: pixelsWide * 4, space: colorSpace, bitmapInfo: bitmapInfo)!
        target.interpolationQuality = .high
        target.draw(transparentIcon, in: CGRect(x: 0, y: 0, width: pixelsWide, height: pixelsWide))
        let suffix = density == 2 ? "@2x" : ""
        let url = directory.appendingPathComponent("icon_\(pointSize)x\(pointSize)\(suffix).png")
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, target.makeImage()!, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }
}
