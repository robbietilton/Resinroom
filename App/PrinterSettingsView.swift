import AppKit
import SwiftUI

struct PrinterSettingsView: View {
    @ObservedObject var store: PrinterStore
    @ObservedObject var printer: PrinterLink
    @State private var sheet: PrinterSheet.Mode?
    @State private var removing: PrinterConfig?
    @State private var confirmingRemoval = false
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                VStack(alignment:.leading,spacing:5) {
                    Text("Printers").font(.system(size:20,weight:.semibold))
                    Text("Saved printers and local connections").font(.system(size:12)).foregroundStyle(.secondary)
                }
                Spacer()
                Button { sheet = .add } label: { Label("Add printer…",systemImage:"plus") }
            }
            ScrollView {
                VStack(spacing:10) {
                    if store.printers.isEmpty {
                        VStack(spacing:12) {
                            Image(systemName:"printer").font(.system(size:32,weight:.light))
                            Text("No printers added").font(.system(size:14,weight:.semibold))
                            Text("Add a printer using its LAN IP address to get started.")
                                .font(.system(size:12)).foregroundStyle(.secondary)
                            Button("Add printer…") { sheet = .add }
                        }.frame(maxWidth:.infinity).padding(40)
                    }
                    ForEach(store.printers) { config in printerRow(config) }
                }
            }
            Text("The selected printer is shared across Prepare, Preview and Device.")
                .font(.system(size:11)).foregroundStyle(.secondary)
        }.padding(24).background(AppTheme.background)
            .sheet(item:$sheet) { mode in PrinterSheet(store:store,mode:mode,accent:AppTheme.accent) }
            .confirmationDialog(removing.map { "Remove \($0.name)?" } ?? "Remove printer?",
                                isPresented:$confirmingRemoval,titleVisibility:.visible) {
                Button("Remove printer",role:.destructive) {
                    if let config = removing { store.remove(config.id) }
                    removing = nil
                }
                Button("Cancel",role:.cancel) { removing = nil }
            } message: { Text("This removes the saved connection from Resinroom. It does not cancel a print or change the printer’s settings.") }
    }
    private func printerRow(_ config: PrinterConfig) -> some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(alignment:.top,spacing:12) {
                Image(systemName:"printer").font(.system(size:22)).foregroundStyle(.secondary)
                VStack(alignment:.leading,spacing:5) {
                    HStack(spacing:8) {
                        Text(config.name).font(.system(size:14,weight:.semibold))
                        if config.id == store.selectedID {
                            Text("Selected").font(.system(size:10,weight:.medium)).foregroundStyle(.secondary)
                                .padding(.horizontal,7).padding(.vertical,3)
                                .background(Color.white.opacity(0.07),in:Capsule())
                        }
                    }
                    Text(config.model.rawValue).font(.system(size:12)).foregroundStyle(.secondary)
                    Text(config.host).font(.system(size:12,design:.monospaced)).foregroundStyle(.secondary)
                }
                Spacer()
                if config.id == store.selectedID { PrinterStatusBadge(printer:printer) }
                else { Text("Not connected").font(.system(size:11)).foregroundStyle(.secondary) }
            }
            Divider().overlay(AppTheme.propertySeparator)
            HStack(spacing:8) {
                if config.id == store.selectedID {
                    if printer.phase == .off || { if case .failed = printer.phase { return true }; return false }() {
                        Button("Connect",action:store.connect)
                    } else { Button("Disconnect",action:store.disconnect) }
                } else {
                    Button("Use printer") { store.select(config.id,connect:config.autoConnect) }
                }
                Spacer()
                Button("Edit…") { sheet = .edit(config) }
                Button("Remove…") { removing = config; confirmingRemoval = true }
            }.font(.system(size:12))
        }.padding(16).background(AppTheme.panelBackground,in:RoundedRectangle(cornerRadius:12))
    }
}

/// Use a native popup cell so macOS cannot move the disclosure icon before the label.
struct NativePrinterSelector: NSViewRepresentable {
    let store: PrinterStore
    let printer: PrinterLink
    let add: () -> Void
    let manage: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSPopUpButton {
        let button = PrinterSelectorButton(frame:.zero,pullsDown:true)
        let cell = PrinterSelectorCell(textCell:"",pullsDown:true)
        cell.arrowPosition = .noArrow; button.cell = cell; button.isBordered = false
        button.target = context.coordinator; button.action = #selector(Coordinator.choose(_:))
        return button
    }
    func sizeThatFits(_ proposal: ProposedViewSize,nsView: NSPopUpButton,context: Context) -> CGSize? {
        CGSize(width:proposal.width ?? PrinterSelectorCell.controlWidth(for:store.selected?.name ?? "Add printer"),height:40)
    }
    func updateNSView(_ button: NSPopUpButton,context: Context) {
        context.coordinator.parent = self
        guard let cell = button.cell as? PrinterSelectorCell else { return }
        cell.printerName = store.selected?.name ?? "Add printer"
        switch printer.phase {
        case .off: cell.dotColor = .secondaryLabelColor
        case .failed: cell.dotColor = .systemOrange
        case .connecting: cell.dotColor = .systemYellow
        case .online: cell.dotColor = ["free","idle"].contains(printer.workState ?? "idle") ? .systemGreen : .systemYellow
        }
        button.setAccessibilityLabel("\(cell.printerName), \(printer.statusText). Printer selector")
        button.needsDisplay = true
        let signature = store.printers.map { $0.id.uuidString+":"+$0.name } + [store.selectedID?.uuidString ?? "",printer.statusText]
        guard context.coordinator.signature != signature else { return }
        context.coordinator.signature = signature
        let menu = NSMenu(); menu.autoenablesItems = false
        menu.addItem(withTitle:cell.printerName,action:nil,keyEquivalent:"") // Native pull-down title item.
        for (index,config) in store.printers.enumerated() {
            let item = NSMenuItem(title:config.name,action:nil,keyEquivalent:"")
            item.tag = index+1; item.state = config.id == store.selectedID ? .on : .off
            menu.addItem(item)
        }
        if store.selected != nil {
            menu.addItem(.separator())
            let status = NSMenuItem(title:printer.statusText,action:nil,keyEquivalent:""); status.isEnabled = false
            menu.addItem(status)
            let connect: Bool
            switch printer.phase { case .off,.failed: connect = true; default: connect = false }
            let item = NSMenuItem(title:connect ? "Connect" : "Disconnect",action:nil,keyEquivalent:"")
            item.tag = connect ? -1 : -2; menu.addItem(item)
        }
        menu.addItem(.separator())
        for (title,tag) in [("Add printer…",-3),("Manage printers…",-4)] {
            let item = NSMenuItem(title:title,action:nil,keyEquivalent:""); item.tag = tag; menu.addItem(item)
        }
        button.menu = menu; button.selectItem(at:0)
        button.setAccessibilityLabel("\(cell.printerName), \(printer.statusText). Printer selector")
        button.needsDisplay = true
    }
    @MainActor final class Coordinator: NSObject {
        var parent: NativePrinterSelector
        var signature: [String] = []
        init(_ parent: NativePrinterSelector) { self.parent = parent }
        @objc func choose(_ sender: NSPopUpButton) {
            let tag = sender.selectedItem?.tag ?? 0
            NSApp.keyWindow?.makeFirstResponder(nil)
            switch tag {
            case -1: parent.store.connect()
            case -2: parent.store.disconnect()
            case -3: parent.add()
            case -4: parent.manage()
            default:
                let index = tag-1
                if parent.store.printers.indices.contains(index) {
                    let config = parent.store.printers[index]
                    if parent.store.selectedID != config.id { parent.store.select(config.id,connect:config.autoConnect) }
                }
            }
            sender.selectItem(at:0)
        }
    }
}

final class PrinterSelectorCell: NSPopUpButtonCell {
    var printerName = ""
    var dotColor: NSColor = .secondaryLabelColor
    var isHovered = false
    static func controlWidth(for name: String) -> CGFloat {
        let width = (name as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:16,weight:.medium)]).width
        return min(222,ceil(width)+54)
    }
    override func draw(withFrame rect: NSRect,in controlView: NSView) {
        if isHovered || isHighlighted {
            NSColor(calibratedWhite:isHighlighted ? 0.14 : 0.10,alpha:1).setFill()
            NSBezierPath(roundedRect:rect,xRadius:8,yRadius:8).fill()
        }
        let paragraph = NSMutableParagraphStyle(); paragraph.lineBreakMode = .byTruncatingMiddle
        let text = NSAttributedString(string:printerName,attributes:[.font:NSFont.systemFont(ofSize:16,weight:.medium),
            .foregroundColor:NSColor.white,.paragraphStyle:paragraph])
        let textHeight = text.size().height
        let textWidth = min(ceil(text.size().width),max(0,rect.width-54))
        text.draw(in:NSRect(x:rect.minX+10,y:rect.midY-textHeight/2,width:textWidth,height:textHeight))
        let textEnd = rect.minX+10+textWidth
        dotColor.setFill()
        NSBezierPath(ovalIn:NSRect(x:textEnd+8,y:rect.midY-3,width:6,height:6)).fill()
        // Name, status, then disclosure; hover is the only resting-background affordance.
        let x = textEnd+27, y = rect.midY, sign: CGFloat = controlView.isFlipped ? 1 : -1
        let arrow = NSBezierPath(); arrow.move(to:NSPoint(x:x-5,y:y-2*sign))
        arrow.line(to:NSPoint(x:x,y:y+3*sign)); arrow.line(to:NSPoint(x:x+5,y:y-2*sign))
        arrow.lineWidth = 1.5; arrow.lineJoinStyle = .round; arrow.lineCapStyle = .round
        NSColor.white.setStroke(); arrow.stroke()
    }
}

final class PrinterSelectorButton: NSPopUpButton {
    private var hoverArea: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.activeAlways,.inVisibleRect],owner:self,userInfo:nil)
        addTrackingArea(area); hoverArea = area
    }
    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with:event)
        // Menu tracking may consume the exit event; don't leave the hover fill stuck on close.
        let inside = window.map { bounds.contains(convert($0.mouseLocationOutsideOfEventStream,from:nil)) } ?? false
        (cell as? PrinterSelectorCell)?.isHovered = inside; needsDisplay = true
    }
    override func mouseEntered(with event: NSEvent) {
        (cell as? PrinterSelectorCell)?.isHovered = true; needsDisplay = true
    }
    override func mouseExited(with event: NSEvent) {
        (cell as? PrinterSelectorCell)?.isHovered = false; needsDisplay = true
    }
}
