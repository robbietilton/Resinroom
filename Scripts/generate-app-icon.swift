// Deterministic macOS icon packaging: preserve the artwork, add rounded corners and transparent margins.
// Run from the repository root: swift Scripts/generate-app-icon.swift
import AppKit
import ImageIO
import UniformTypeIdentifiers

let source = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "Artwork/AppIcon-source.png")
guard let imageSource = CGImageSourceCreateWithURL(source as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(imageSource, 0, nil) else {
    fatalError("Cannot read icon artwork: \(source.path)")
}
let output = URL(fileURLWithPath: "App/Assets.xcassets/AppIcon.appiconset", isDirectory: true)
for size in [16, 32, 64, 128, 256, 512, 1024] {
    guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { fatalError("Cannot create icon context") }
    context.scaleBy(x: CGFloat(size)/1024, y: CGFloat(size)/1024)
    let rect = CGRect(x: 64, y: 64, width: 896, height: 896)
    context.addPath(CGPath(roundedRect: rect, cornerWidth: 200, cornerHeight: 200, transform: nil))
    context.clip()
    context.interpolationQuality = .high
    context.draw(image, in: rect)
    guard let result = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(output.appendingPathComponent("icon_\(size).png") as CFURL,
                                                            UTType.png.identifier as CFString, 1, nil) else { fatalError("Cannot write icon") }
    CGImageDestinationAddImage(destination, result, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("Cannot finish icon") }
}
print("Generated all macOS icon sizes with rounded corners and transparent padding.")
