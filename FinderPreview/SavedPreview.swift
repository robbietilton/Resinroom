import Foundation
import ImageIO

/// Decode only the embedded, bounded PNG, never untrusted model geometry in Finder.
enum SavedPreview {
    static let missing = NSError(domain: "ResinroomPreview",code: 1,userInfo: [NSLocalizedDescriptionKey:"Save this project in Resinroom to create its preview."])
    static func image(at url: URL) throws -> CGImage? {
        guard let data = try ProjectThumbnail.read(from: url) else { return nil }
        return image(data: data)
    }
    static func image(data: Data) -> CGImage? {
        guard data.count <= ProjectThumbnail.maximumBytes,
              let source = CGImageSourceCreateWithData(data as CFData,nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 512, height <= 512 else { return nil }
        return CGImageSourceCreateImageAtIndex(source,0,nil)
    }
}
