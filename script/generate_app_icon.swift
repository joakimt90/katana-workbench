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

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
for pointSize in [16, 32, 128, 256, 512] {
    for density in [1, 2] {
        let pixelsWide = pointSize * density
        let target = CGContext(data: nil, width: pixelsWide, height: pixelsWide, bitsPerComponent: 8,
                               bytesPerRow: pixelsWide * 4, space: colorSpace, bitmapInfo: bitmapInfo)!
        target.interpolationQuality = .high
        target.draw(source, in: CGRect(x: 0, y: 0, width: pixelsWide, height: pixelsWide))
        let suffix = density == 2 ? "@2x" : ""
        let url = directory.appendingPathComponent("icon_\(pointSize)x\(pointSize)\(suffix).png")
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, target.makeImage()!, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }
}
