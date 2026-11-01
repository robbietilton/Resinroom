// Draw the real native cell offscreen; never capture/open/control the app UI.
import Foundation
let source = try String(contentsOfFile:"App/PrinterSettingsView.swift",encoding:.utf8)
let cell = String(source[source.range(of:"enum HeaderControlMetrics")!.lowerBound...])
let checks = #"""
let target = NSObject(), id = UUID()
for (selected,disconnect) in [(true,false),(true,true),(false,false)] {
    let row = PrinterSelectorButton.printerItem(name:"Photon P1",status:"Offline",id:id,selected:selected,
        disconnect:disconnect,target:target,action:#selector(NSObject.description))
    precondition(row.title == "Photon P1 • Offline" && row.state == (selected ? .on : .off))
    let command = row.submenu!.items.last!
    precondition(command.title == (disconnect ? "Disconnect" : "Connect") && command.tag == (disconnect ? -2 : -1))
    precondition(command.representedObject as? String == id.uuidString && command.target === target)
    precondition(row.submenu!.items.count == (selected ? 1 : 3))
}
let connectingRow = PrinterSelectorButton.printerItem(name:"Photon P1",status:"Connecting…",id:id,selected:true,
    disconnect:true,target:target,action:#selector(NSObject.description))
precondition(connectingRow.toolTip == nil)
precondition(connectingRow.submenu!.items.count == 1)
let statusColor = connectingRow.attributedTitle!.attribute(.foregroundColor,at:"Photon P1 • ".utf16.count,effectiveRange:nil) as! NSColor
precondition(statusColor == .secondaryLabelColor)
precondition(connectingRow.attributedTitle!.attribute(.foregroundColor,at:0,effectiveRange:nil) == nil,"Name keeps native menu text color")
precondition(connectingRow.submenu!.items.last!.title == "Disconnect")
let liveButton = PrinterSelectorButton(frame:.zero,pullsDown:true)
func liveMenu(_ status:String,_ disconnect:Bool) -> NSMenu {
    let menu = PrinterSelectorButton.makeMenu(title:"Photon P1")
    menu.addItem(PrinterSelectorButton.printerItem(name:"Photon P1",status:status,id:id,selected:true,
        disconnect:disconnect,target:target,action:#selector(NSObject.description)))
    return menu
}
let offline = liveMenu("Offline",false)
liveButton.installMenu(offline); liveButton.menuWillOpen(offline)
let liveAction = offline.items[1].submenu!.items.last!
for status in ["Connecting…","Reconnecting…","Idle"] {
    liveButton.installMenu(liveMenu(status,true))
    precondition(liveButton.menu === offline && offline.items[1].submenu!.items.last === liveAction)
    precondition(offline.items[1].title == "Photon P1 • \(status)")
    precondition(offline.items[1].attributedTitle!.string == offline.items[1].title)
    precondition(offline.items[1].attributedTitle!.attribute(.foregroundColor,at:"Photon P1 • ".utf16.count,effectiveRange:nil) as? NSColor == .secondaryLabelColor)
    precondition(liveAction.title == "Disconnect" && liveAction.tag == -2)
}
liveButton.menuDidClose(offline)
RunLoop.main.run(until:Date(timeIntervalSinceNow:0.05))
let button = PrinterSelectorButton(frame:.zero,pullsDown:true)
let initial = PrinterSelectorButton.makeMenu(title:"Photon P1")
let printer = NSMenuItem(title:"Photon P1",action:nil,keyEquivalent:""); printer.tag = 1; printer.state = .on
initial.addItem(printer)
button.installMenu(initial)
precondition(initial.items.filter { !$0.isHidden }.count == 1,"Only the real printer row may appear")
precondition(initial.items[0].isHidden && !initial.items[0].isEnabled,"Title placeholder must stay hidden")
button.menuWillOpen(initial) // Exercise delegate lifecycle without opening any UI.
let connecting = PrinterSelectorButton.makeMenu(title:"Connecting")
let online = PrinterSelectorButton.makeMenu(title:"Online")
button.installMenu(connecting); button.installMenu(online)
precondition(button.menu === initial,"Status updates must not replace the menu while tracking")
button.selectItem(at:1)
button.menuDidClose(initial)
precondition(button.selectedItem?.tag == 1,"Keep action identity until native dispatch")
RunLoop.main.run(until:Date(timeIntervalSinceNow:0.05))
precondition(button.menu === online,"Latest queued status must apply after close")
precondition(button.selectedItem === online.items[0] && online.items[0].isHidden)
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

print("PASS: hidden title, deferred menu updates/action identity; compact name → status without chevron, clear at rest and matching hover shape for short/long names at 1×/2× (offscreen).")
"""#
let file = FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-printer-selector-check-\(UUID()).swift")
defer { try? FileManager.default.removeItem(at:file) }
try ("import AppKit\nimport SwiftUI\n"+cell+checks).write(to:file,atomically:true,encoding:.utf8)
let process = Process(); process.executableURL = URL(fileURLWithPath:"/usr/bin/swift"); process.arguments = [file.path]
try process.run(); process.waitUntilExit(); exit(process.terminationStatus)
