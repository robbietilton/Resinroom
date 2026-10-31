// Deterministic macOS icon packaging: preserve the artwork, add rounded corners and transparent margins.
// Run from the repository root: swift Scripts/generate-app-icon.swift
import AppKit
import SwiftUI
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
    // Use a continuous macOS-style outline with normal optical margins, rather than circular corners
    // over an already rounded source. Slight bleed keeps the source's own edges inside the clip.
    let rect = CGRect(x: 100, y: 100, width: 824, height: 824)
    context.addPath(RoundedRectangle(cornerRadius: 185, style: .continuous).path(in: rect).cgPath)
    context.clip()
    context.interpolationQuality = .high
    context.draw(image, in: rect.insetBy(dx: -rect.width*0.025, dy: -rect.height*0.025))
    guard let result = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(output.appendingPathComponent("icon_\(size).png") as CFURL,
                                                            UTType.png.identifier as CFString, 1, nil) else { fatalError("Cannot write icon") }
    CGImageDestinationAddImage(destination, result, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("Cannot finish icon") }
}
print("Generated all macOS icon sizes with rounded corners and transparent padding.")
