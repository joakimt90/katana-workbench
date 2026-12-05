import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

func drawIcon(size: Int) -> CGImage {
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let canvas = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                           bytesPerRow: size * 4, space: colorSpace,
                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(size) / 1024
    canvas.scaleBy(x: scale, y: scale)

    let tile = CGRect(x: 56, y: 56, width: 912, height: 912)
    canvas.setFillColor(red: 0.052, green: 0.058, blue: 0.072, alpha: 1)
    canvas.addPath(CGPath(roundedRect: tile, cornerWidth: 200, cornerHeight: 200, transform: nil))
    canvas.fillPath()

    // The katana is drawn horizontally, then tilted as a single silhouette.
    canvas.translateBy(x: 512, y: 512)
    canvas.rotate(by: .pi / 6)
    canvas.setFillColor(red: 0.975, green: 0.978, blue: 0.986, alpha: 1)
    let blade = CGMutablePath()
    blade.move(to: CGPoint(x: -139, y: -24))
    blade.addQuadCurve(to: CGPoint(x: 336, y: -3), control: CGPoint(x: 148, y: -59))
    blade.addQuadCurve(to: CGPoint(x: 371, y: 58), control: CGPoint(x: 366, y: 19))
    blade.addQuadCurve(to: CGPoint(x: -139, y: 29), control: CGPoint(x: 188, y: 9))
    blade.closeSubpath()
    canvas.addPath(blade)
    canvas.fillPath()
    canvas.addPath(CGPath(roundedRect: CGRect(x: -185, y: -62, width: 28, height: 124),
                          cornerWidth: 10, cornerHeight: 10, transform: nil))
    canvas.fillPath()
    canvas.addPath(CGPath(roundedRect: CGRect(x: -367, y: -23, width: 163, height: 46),
                          cornerWidth: 17, cornerHeight: 17, transform: nil))
    canvas.fillPath()
    canvas.setStrokeColor(red: 0.052, green: 0.058, blue: 0.072, alpha: 1)
    canvas.setLineWidth(9)
    for x in [-332, -292, -252] {
        canvas.move(to: CGPoint(x: x - 10, y: -23))
        canvas.addLine(to: CGPoint(x: x + 10, y: 23))
    }
    canvas.strokePath()
    return canvas.makeImage()!
}

for size in [16, 32, 128, 256, 512] {
    for density in [1, 2] {
        let suffix = density == 2 ? "@2x" : ""
        let url = directory.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, drawIcon(size: size * density), nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }
}
