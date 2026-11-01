// Draw the real native cell offscreen; never capture/open/control the app UI.
import Foundation
let source = try String(contentsOfFile:"App/PrinterSettingsView.swift",encoding:.utf8)
let cell = String(source[source.range(of:"enum HeaderControlMetrics")!.lowerBound...])
let checks = #"""
for scale in [1,2] {
    for name in ["Photon P1",String(repeating:"Long printer name ",count:8)] {
    for hovered in [false,true] {
        let width = 222*scale, height = Int(HeaderControlMetrics.height)*scale
        let context = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,
            space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGBitmapInfo.byteOrder32Big.rawValue|CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.scaleBy(x:CGFloat(scale),y:CGFloat(scale))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext:context,flipped:false)
        let cell = PrinterSelectorCell(textCell:"",pullsDown:true); cell.printerName = name; cell.isHovered = hovered; cell.dotColor = .systemGreen
        cell.draw(withFrame:NSRect(x:0,y:0,width:222,height:HeaderControlMetrics.height),in:NSView())
        NSGraphicsContext.restoreGraphicsState()
        let bytes = context.data!.assumingMemoryBound(to:UInt8.self)
        let nameWidth = min(ceil((name as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:16,weight:.medium)]).width),181)
        for y in 13*scale..<27*scale {
            for x in Int(17+nameWidth+17)*scale..<width {
                let at = (y*width+x)*4
                precondition(bytes[at]<100 && bytes[at+1]<100 && bytes[at+2]<100,"No chevron after the status dot")
            }
        }
        let empty = (20*scale*width+4*scale)*4
        precondition(hovered ? bytes[empty+3]>200 : bytes[empty+3] == 0,"Background must appear only on hover/press")
        let dot = (20*scale*width+Int(17+nameWidth+11)*scale)*4
        precondition(Int(bytes[dot+1]) > Int(bytes[dot])*13/10 && Int(bytes[dot+1]) > Int(bytes[dot+2]),"Status dot must be after the name")
        if name == "Photon P1" {
            precondition(PrinterSelectorCell.controlWidth(for:name) < 222,"Short name should have compact click area")
        }
    }
    }
}

print("PASS: compact name → status without chevron, clear at rest and matching hover shape for short/long names at 1×/2× (offscreen).")
"""#
let file = FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-printer-selector-check-\(UUID()).swift")
defer { try? FileManager.default.removeItem(at:file) }
try ("import AppKit\nimport SwiftUI\n"+cell+checks).write(to:file,atomically:true,encoding:.utf8)
let process = Process(); process.executableURL = URL(fileURLWithPath:"/usr/bin/swift"); process.arguments = [file.path]
try process.run(); process.waitUntilExit(); exit(process.terminationStatus)
