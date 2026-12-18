import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Writes a real, tiny JPEG with an EXIF DateTimeOriginal tag for UI-model tests.
func writeJPEGWithOriginalDate(_ name: String, in directory: URL, value: String) throws {
    let url = directory.appendingPathComponent(name)
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(
        data: nil,
        width: 8,
        height: 8,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(CGColor(red: 0.93, green: 0.48, blue: 0.22, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
    let destination = CGImageDestinationCreateWithURL(
        url as CFURL,
        UTType.jpeg.identifier as CFString,
        1,
        nil
    )!
    let properties: [CFString: Any] = [
        kCGImagePropertyExifDictionary: [
            kCGImagePropertyExifDateTimeOriginal: value
        ]
    ]
    CGImageDestinationAddImage(destination, context.makeImage()!, properties as CFDictionary)
    guard CGImageDestinationFinalize(destination) else {
        throw NSError(
            domain: "ShixuUITests",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Could not finalize JPEG fixture"]
        )
    }
}
