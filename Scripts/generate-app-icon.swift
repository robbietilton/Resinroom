// Native macOS icon template: Apple's Icon Composer supplies the silhouette; no custom radii.
// Run from the repository root: swift Scripts/generate-app-icon.swift [source.png]
import AppKit
import ImageIO
import UniformTypeIdentifiers

func run(_ executable: URL,_ arguments: [String]) throws -> Data {
    let process = Process(), pipe = Pipe()
    process.executableURL = executable; process.arguments = arguments; process.standardOutput = pipe
    try process.run()
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { fatalError("Icon tool failed: \(String(decoding: output,as: UTF8.self))") }
    return output
}
func load(_ url: URL) -> CGImage {
    guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
          let image = CGImageSourceCreateImageAtIndex(source,0,nil) else { fatalError("Cannot read \(url.path)") }
    return image
}
func context(_ size: Int) -> CGContext {
    guard let context = CGContext(data: nil,width: size,height: size,bitsPerComponent: 8,bytesPerRow: size*4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue)
    else { fatalError("Cannot create icon context") }
    context.interpolationQuality = .high
    return context
}
func write(_ image: CGImage,_ url: URL) {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL,UTType.png.identifier as CFString,1,nil) else { fatalError("Cannot write icon") }
    CGImageDestinationAddImage(destination,image,nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("Cannot finish icon") }
}
func alpha(_ context: CGContext) -> [UInt8] {
    let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
    return (0..<(context.width*context.height)).map { bytes[$0*4+3] }
}
let source = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "Artwork/AppIcon-source.png")
let image = load(source)
let developer = String(decoding: try run(URL(fileURLWithPath: "/usr/bin/xcode-select"),["-p"]),as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
let tool = URL(fileURLWithPath: developer).deletingLastPathComponent()
    .appendingPathComponent("Applications/Icon Composer.app/Contents/Executables/ictool")
guard FileManager.default.isExecutableFile(atPath: tool.path) else { fatalError("Install Xcode with Icon Composer to regenerate icons.") }
let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-icon-\(UUID())",isDirectory: true)
try FileManager.default.createDirectory(at: temporary,withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: temporary) }
let maskURL = temporary.appendingPathComponent("native-mask.png")
_ = try run(tool,["Artwork/macOS-icon-mask.icon","--export-image","--output-file",maskURL.path,
                 "--platform","macOS","--rendition","Default","--width","1024","--height","1024","--scale","1"])
let nativeMask = load(maskURL)
let output = URL(fileURLWithPath: "App/Assets.xcassets/AppIcon.appiconset",isDirectory: true)
// Legacy ICNS canvas: 824 pt tile, centered on 1024 pt, leaving 100 pt transparent margins.
let tile = CGRect(x: 100,y: 100,width: 824,height: 824)
let maskContext = context(1024)
maskContext.draw(nativeMask,in: tile)
let coverage = alpha(maskContext)
let masterContext = context(1024)
masterContext.draw(nativeMask,in: tile)
masterContext.setBlendMode(.sourceIn)
// Bleed the already-rounded source under the native silhouette so two sets of corners don't compete.
masterContext.draw(image,in: tile.insetBy(dx: -tile.width*0.05,dy: -tile.height*0.05))
let masterAlpha = alpha(masterContext)
for i in coverage.indices {
    precondition(masterAlpha[i] <= coverage[i],"Artwork escaped Apple's icon silhouette")
    precondition(coverage[i] < 255 || masterAlpha[i] == 255,"Source transparency creates holes inside the icon template")
}
let master = masterContext.makeImage()!
for size in [16,32,64,128,256,512,1024] {
    let rendered = context(size)
    rendered.draw(master,in: CGRect(x: 0,y: 0,width: size,height: size))
    let bytes = alpha(rendered)
    for y in 0..<size { for x in 0..<size {
        // A two-pixel resampling allowance still leaves transparent outer bounds at every size.
        let edge = Int(floor(Double(size)*100/1024))-1
        if x < edge || y < edge || x >= size-edge || y >= size-edge {
            precondition(bytes[y*size+x] == 0,"Icon escaped the standard transparent margin")
        }
    } }
    precondition(bytes[0] == 0 && bytes[size-1] == 0 && bytes[(size-1)*size] == 0 && bytes[size*size-1] == 0,
                 "Icon canvas corners must be transparent")
    write(rendered.makeImage()!,output.appendingPathComponent("icon_\(size).png"))
}
print("Generated seven icon sizes using Apple's macOS mask; silhouette, opaque interior, margins and transparent corners verified.")
