// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let output = URL(fileURLWithPath: CommandLine.arguments[1])
let colors = CGColorSpace(name: CGColorSpace.sRGB)!
let cream = CGColor(srgbRed: 0.98, green: 0.98, blue: 0.94, alpha: 1)
let ink = CGColor(srgbRed: 0.10, green: 0.20, blue: 0.30, alpha: 1)
let mint = CGColor(srgbRed: 0.64, green: 0.94, blue: 0.81, alpha: 1)

func png(size: Int) throws -> Data {
    guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                              bytesPerRow: 0, space: colors,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw CocoaError(.fileWriteUnknown)
    }
    let scale = CGFloat(size) / 1024
    ctx.scaleBy(x: scale, y: scale)

    let tile = CGPath(roundedRect: CGRect(x: 64, y: 64, width: 896, height: 896),
                      cornerWidth: 206, cornerHeight: 206, transform: nil)
    let stops = [
        CGColor(srgbRed: 0.10, green: 0.16, blue: 0.32, alpha: 1),
        CGColor(srgbRed: 0.11, green: 0.39, blue: 0.40, alpha: 1)
    ]
    ctx.saveGState()
    ctx.addPath(tile)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: colors, colors: stops as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 120, y: 108),
                           end: CGPoint(x: 900, y: 950),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()

    func rounded(_ rect: CGRect, radius: CGFloat, color: CGColor) {
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.setFillColor(color)
        ctx.fillPath()
    }

    // Pocket player with a playlist on its screen.
    rounded(CGRect(x: 306, y: 171, width: 412, height: 662), radius: 78, color: ink)
    rounded(CGRect(x: 306, y: 191, width: 412, height: 662), radius: 78, color: cream)
    rounded(CGRect(x: 358, y: 543, width: 308, height: 252), radius: 36, color: ink)
    for (index, width) in [132.0, 156.0, 102.0].enumerated() {
        let y = CGFloat(717 - 55 * index)
        rounded(CGRect(x: 402, y: y, width: 24, height: 24), radius: 12, color: mint)
        rounded(CGRect(x: 453, y: y, width: width, height: 24), radius: 12, color: mint)
    }

    ctx.setFillColor(mint)
    ctx.fillEllipse(in: CGRect(x: 390, y: 247, width: 244, height: 244))
    ctx.setFillColor(ink)
    ctx.move(to: CGPoint(x: 483, y: 305))
    ctx.addLine(to: CGPoint(x: 573, y: 369))
    ctx.addLine(to: CGPoint(x: 483, y: 433))
    ctx.closePath()
    ctx.fillPath()

    let data = NSMutableData()
    guard let image = ctx.makeImage(),
          let png = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
        throw CocoaError(.fileWriteUnknown)
    }
    CGImageDestinationAddImage(png, image, nil)
    guard CGImageDestinationFinalize(png) else { throw CocoaError(.fileWriteUnknown) }
    return data as Data
}

// ICNS stores each PNG in a chunk with a four-byte type and a big-endian size.
func chunk(_ type: String, _ body: Data) -> Data {
    var result = Data(type.utf8)
    var length = UInt32(body.count + 8).bigEndian
    withUnsafeBytes(of: &length) { result.append(contentsOf: $0) }
    result.append(body)
    return result
}

let representations = [
    ("icp4", 16), ("icp5", 32), ("ic07", 128), ("ic08", 256), ("ic09", 512),
    ("ic11", 32), ("ic12", 64), ("ic13", 256), ("ic14", 512), ("ic10", 1024)
]
var body = Data()
for (type, size) in representations {
    body.append(try chunk(type, png(size: size)))
}
try chunk("icns", body).write(to: output, options: .atomic)
