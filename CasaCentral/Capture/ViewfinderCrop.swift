import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// A shutter-time snapshot in the unrotated camera's normalized coordinates.
/// The preview layer accounts for aspect fill, rotation and the view's actual bounds.
struct ViewfinderCrop: Sendable {
    let region: CGRect

    init(region: CGRect) throws {
        let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
        let visible = unit.intersection(region)
        guard !region.isInfinite, !visible.isEmpty else {
            throw InventoryError("The viewfinder is not ready. Try again.")
        }
        self.region = visible
    }

    func original(from photo: AVCapturePhoto) throws -> Original {
        guard let image = photo.cgImageRepresentation() else {
            throw InventoryError("The camera image could not be read. Retake the photo.")
        }
        return try original(from: image, metadata: photo.metadata)
    }

    func original(from image: CGImage, metadata: [String: Any] = [:]) throws -> Original {
        // Crop the source pixels before applying EXIF orientation. Never scale to screen resolution.
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let rect = CGRect(
            x: (region.minX * width).rounded(), y: (region.minY * height).rounded(),
            width: (region.width * width).rounded(), height: (region.height * height).rounded())
        let data = NSMutableData()
        guard !rect.isEmpty, let framed = image.cropping(to: rect),
            let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw InventoryError("Unable to frame the photo. Try again.") }

        var properties = metadata
        properties[kCGImagePropertyPixelWidth as String] = framed.width
        properties[kCGImagePropertyPixelHeight as String] = framed.height
        if var exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any] {
            exif[kCGImagePropertyExifPixelXDimension as String] = framed.width
            exif[kCGImagePropertyExifPixelYDimension as String] = framed.height
            properties[kCGImagePropertyExifDictionary as String] = exif
        }
        properties[kCGImageDestinationLossyCompressionQuality as String] = 0.96
        CGImageDestinationAddImage(destination, framed, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw InventoryError("Unable to encode the photo. Try again.")
        }
        return try Original(data as Data)
    }
}
