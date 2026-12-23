import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Generate an opaque icon without external tools or image dependencies.
let size = 1024
let context = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
)!
context.setFillColor(CGColor(red: 0, green: 0.478, blue: 1, alpha: 1))
context.fill(CGRect(x: 0, y: 0, width: size, height: size))
context.setStrokeColor(CGColor(gray: 1, alpha: 1))
context.setLineWidth(34)
context.strokeEllipse(in: CGRect(x: 184, y: 184, width: 656, height: 656))
context.setLineWidth(58)
context.setLineCap(.round)
context.setLineJoin(.round)
context.move(to: CGPoint(x: 365, y: 365))
context.addLine(to: CGPoint(x: 650, y: 650))
context.move(to: CGPoint(x: 405, y: 650))
context.addLine(to: CGPoint(x: 650, y: 650))
context.addLine(to: CGPoint(x: 650, y: 405))
context.strokePath()
let path = CommandLine.arguments.dropFirst().first ?? "App/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
let destination = CGImageDestinationCreateWithURL(
    URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil
)!
CGImageDestinationAddImage(destination, context.makeImage()!, nil)
guard CGImageDestinationFinalize(destination) else { fatalError("Could not write the app icon.") }
