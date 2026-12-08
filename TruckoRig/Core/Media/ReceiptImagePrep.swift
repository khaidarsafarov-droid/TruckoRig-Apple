import ImageIO
import UIKit

/// Shrinks a receipt before it is stored.
///
/// The full camera frame is not decoded just to check that the file is a picture, and the
/// saved JPEG is capped near 1600 px on the long side so a 12–50 MP shot does not sit in
/// memory or on disk at full size.
enum ReceiptImagePrep {
    static let maxPixel: CGFloat = 1_600

    static func jpegData(from data: Data, quality: CGFloat = 0.82) -> Data? {
        guard !data.isEmpty, let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: image).jpegData(compressionQuality: quality)
    }
}
