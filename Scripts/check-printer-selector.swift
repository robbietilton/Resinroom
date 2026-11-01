// Draw the real native cell offscreen; never capture/open/control the app UI.
import Foundation
let source = try String(contentsOfFile:"App/PrinterSettingsView.swift",encoding:.utf8)
let cell = String(source[source.range(of:"final class PrinterSelectorCell:")!.lowerBound...])
let checks = #"""
for scale in [1,2] {
    for name in ["Photon P1",String(repeating:"Long printer name ",count:8)] {
        let width = 222*scale, height = 40*scale
        let context = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,
            space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGBitmapInfo.byteOrder32Big.rawValue|CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.scaleBy(x:CGFloat(scale),y:CGFloat(scale))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext:context,flipped:false)
        let cell = PrinterSelectorCell(textCell:"",pullsDown:true); cell.printerName = name
        cell.draw(withFrame:NSRect(x:0,y:0,width:222,height:40),in:NSView())
        NSGraphicsContext.restoreGraphicsState()
        let bytes = context.data!.assumingMemoryBound(to:UInt8.self)
        var whites = 0
        for y in 13*scale..<27*scale {
            for x in 193*scale..<208*scale {
                let at = (y*width+x)*4
                if bytes[at]>160 && bytes[at+1]>160 && bytes[at+2]>160 && bytes[at+3]>160 { whites += 1 }
            }
        }
        precondition(whites>8*scale,"White arrow must remain at right edge for short/long printer names")
    }
}
print("PASS: actual white printer chevron stays at trailing edge for short/long names at 1×/2× (offscreen).")
"""#
let file = FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-printer-selector-check-\(UUID()).swift")
defer { try? FileManager.default.removeItem(at:file) }
try ("import AppKit\n"+cell+checks).write(to:file,atomically:true,encoding:.utf8)
let process = Process(); process.executableURL = URL(fileURLWithPath:"/usr/bin/swift"); process.arguments = [file.path]
try process.run(); process.waitUntilExit(); exit(process.terminationStatus)
