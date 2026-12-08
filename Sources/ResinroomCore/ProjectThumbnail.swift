import Foundation

/// Shared with the lightweight Finder extensions; never loads or decodes model geometry.
public enum ProjectThumbnail {
    public static let maximumBytes = 256 * 1024
    public static let maximumPrefixBytes = maximumBytes * 4 / 3 + 64
    public static func read(from url: URL) throws -> Data? {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        return decode(prefix: try file.read(upToCount: maximumPrefixBytes) ?? Data())
    }
    public static func decode(prefix: Data) -> Data? {
        let marker = Data("{\"_thumbnailPNG\":\"".utf8)
        guard prefix.starts(with: marker) else { return nil }
        let bytes = prefix.prefix(maximumPrefixBytes).dropFirst(marker.count)
        guard let end = bytes.firstIndex(of: 34),
              let image = Data(base64Encoded: Data(bytes[..<end])),
              image.count <= maximumBytes,
              image.starts(with: [137,80,78,71,13,10,26,10]) else { return nil }
        return image
    }
}
