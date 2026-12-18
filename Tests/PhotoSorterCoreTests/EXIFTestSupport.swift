import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
@testable import PhotoSorterCore

/// Writes a tiny real JPEG with the supplied EXIF/TIFF dictionaries.
@discardableResult
func writeJPEGFixture(
    _ name: String,
    in directory: URL,
    exif: [CFString: Any] = [:],
    tiff: [CFString: Any] = [:]
) throws -> URL {
    let url = directory.appendingPathComponent(name)
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(
              data: nil,
              width: 8,
              height: 8,
              bitsPerComponent: 8,
              bytesPerRow: 0,
              space: colorSpace,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          ) else {
        throw NSError(
            domain: "ShixuTests",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Could not create a test bitmap context"]
        )
    }

    context.setFillColor(CGColor(red: 0.93, green: 0.48, blue: 0.22, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
    guard let image = context.makeImage() else {
        throw NSError(
            domain: "ShixuTests",
            code: 2,
            userInfo: [NSLocalizedDescriptionKey: "Could not create a test image"]
        )
    }

    guard let destination = CGImageDestinationCreateWithURL(
        url as CFURL,
        UTType.jpeg.identifier as CFString,
        1,
        nil
    ) else {
        throw NSError(
            domain: "ShixuTests",
            code: 3,
            userInfo: [NSLocalizedDescriptionKey: "Could not create a JPEG destination"]
        )
    }

    var properties: [CFString: Any] = [:]
    if !exif.isEmpty {
        properties[kCGImagePropertyExifDictionary] = exif
    }
    if !tiff.isEmpty {
        // ImageIO's JPEG writer drops a TIFF DateTime unless a basic TIFF
        // identity tag (Make) is present in the same dictionary.
        var tiffProperties = tiff
        if tiffProperties[kCGImagePropertyTIFFMake] == nil {
            tiffProperties[kCGImagePropertyTIFFMake] = "ShixuTests" as CFString
        }
        properties[kCGImagePropertyTIFFDictionary] = tiffProperties
    }
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    guard CGImageDestinationFinalize(destination) else {
        throw NSError(
            domain: "ShixuTests",
            code: 4,
            userInfo: [NSLocalizedDescriptionKey: "Could not finalize the test JPEG"]
        )
    }
    return url
}
