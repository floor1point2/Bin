import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The front cover from the Cover Art Archive (MD7, MD8): saved at the size
/// it is published, up to 3,000 pixels on its long side, as JPEG.
public enum CoverArt {
    public static let maxLongSide = 3000

    public struct Result: Sendable {
        public var jpeg: Data
        public var width: Int
        public var height: Int
        public var resized: Bool
        public var source: URL
    }

    static let http = HTTPClient(minInterval: 0.2, timeout: 60)

    /// nil when the release has no front cover in the archive.
    public static func front(releaseID: String) throws -> Result? {
        let index = URL(string: "https://coverartarchive.org/release/\(releaseID)")!
        let (data, resp) = try http.get(index, accept: "application/json")
        if resp.statusCode == 404 { return nil }
        guard resp.statusCode == 200 else { throw HTTPError(status: resp.statusCode, url: index) }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let images = root["images"] as? [[String: Any]],
              let front = images.first(where: { ($0["front"] as? Bool) == true }),
              let s = front["image"] as? String,
              let url = URL(string: s.replacingOccurrences(of: "http://", with: "https://")) else { return nil }
        let (img, r2) = try http.get(url)
        guard r2.statusCode == 200 else { throw HTTPError(status: r2.statusCode, url: url) }
        guard var result = try prepare(img) else { return nil }
        result.source = url
        return result
    }

    /// Keeps a JPEG within the limit byte for byte; anything else is
    /// re-encoded, and anything larger is scaled down to the limit.
    public static func prepare(_ data: Data, maxLongSide: Int = maxLongSide) throws -> Result? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
        let isJPEG = (CGImageSourceGetType(src) as String?) == UTType.jpeg.identifier
        if isJPEG && max(w, h) <= maxLongSide {
            return Result(jpeg: data, width: w, height: h, resized: false, source: URL(fileURLWithPath: "/"))
        }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(max(w, h), maxLongSide),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return Result(jpeg: out as Data, width: image.width, height: image.height, resized: true, source: URL(fileURLWithPath: "/"))
    }
}
