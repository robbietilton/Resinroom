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
                    Text("Printers").interfaceFont(20, weight: .semibold)
                    Text("Saved printers and local connections").interfaceFont(12).foregroundStyle(.secondary)
                }
                Spacer()
                Button { sheet = .add } label: { Label("Add printer…",systemImage:"plus") }
            }
            ScrollView {
                VStack(spacing:10) {
                    if store.printers.isEmpty {
                        VStack(spacing:12) {
                            ResinPrinterIcon(size: 40, lineWidth: 0.9)
                            Text("No printers added").interfaceFont(14, weight: .semibold)
                            Text("Add a printer using its LAN IP address to get started.")
                                .interfaceFont(12).foregroundStyle(.secondary)
                            Button("Add printer…") { sheet = .add }
                        }.frame(maxWidth:.infinity).padding(40)
                    }
                    ForEach(store.printers) { config in printerRow(config) }
                }
            }
            Text("The selected printer is shared across Prepare, Preview and Monitor.")
                .interfaceFont(11).foregroundStyle(.secondary)
        }.padding(24).background(AppTheme.background)
            .sheet(item:$sheet) { mode in PrinterSheet(store:store,mode:mode) }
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
                ResinPrinterIcon(size: 28).foregroundStyle(.secondary)
                VStack(alignment:.leading,spacing:5) {
                    HStack(spacing:8) {
                        Text(config.name).interfaceFont(14, weight: .semibold)
                        if config.id == store.selectedID {
                            Text("Selected").interfaceFont(10, weight: .medium).foregroundStyle(.secondary)
                                .padding(.horizontal,7).padding(.vertical,3)
                                .background(Color.primary.opacity(0.07),in:Capsule())
                        }
                    }
                    Text(config.model.rawValue).interfaceFont(12).foregroundStyle(.secondary)
                    Text(config.host).font(.system(size:12,design:.monospaced)).foregroundStyle(.secondary)
                }
                Spacer()
                if config.id == store.selectedID { PrinterStatusBadge(printer:printer) }
                else { Text("Not connected").interfaceFont(11).foregroundStyle(.secondary) }
            }
            Divider().overlay(AppTheme.propertySeparator)
            HStack(spacing:8) {
                if config.id == store.selectedID {
                    if !printer.connectionMenuCanDisconnect {
                        Button("Connect",action:store.connect)
                    } else { Button("Disconnect",action:store.disconnect) }
                } else {
                    Button("Use printer") { store.select(config.id,connect:config.autoConnect) }
                }
                Spacer()
                Button("Edit…") { sheet = .edit(config) }
                Button("Remove…") { removing = config; confirmingRemoval = true }
            }.interfaceFont(12)
        }.padding(16).background(AppTheme.panelBackground,in:RoundedRectangle(cornerRadius:12))
    }
}

/// Native popup preserves the compact name/status layout and standard menu interaction.
struct NativePrinterSelector: NSViewRepresentable {
    @Environment(\.interfaceSize) private var interfaceSize
    let store: PrinterStore
    let printer: PrinterLink
    let manage: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    /// Fits what the selector shows, including the debug switcher's stand-ins.
    static func width(store: PrinterStore, fontSize: CGFloat) -> CGFloat {
        let override = store.status.debug.selectorOverride
        let missing = override == nil ? store.selected == nil : store.status.debug == .noPrinter
        return PrinterSelectorCell.controlWidth(for: override?.name ?? store.selected?.name ?? "Add printer",
                                                fontSize: fontSize, missing: missing)
    }
    func makeNSView(context: Context) -> NSPopUpButton {
        let button = PrinterSelectorButton(frame:.zero,pullsDown:true)
        let cell = PrinterSelectorCell(textCell:"",pullsDown:true)
        cell.arrowPosition = .noArrow; button.cell = cell; button.isBordered = false
        button.target = context.coordinator; button.action = #selector(Coordinator.choose(_:))
        return button
    }
    func sizeThatFits(_ proposal: ProposedViewSize,nsView: NSPopUpButton,context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? Self.width(store: store, fontSize: 16 + interfaceSize.extra),
               height: HeaderControlMetrics.height + 2 * interfaceSize.extra)
    }
    func updateNSView(_ button: NSPopUpButton,context: Context) {
        context.coordinator.parent = self
        guard let cell = button.cell as? PrinterSelectorCell else { return }
        cell.printerName = store.selected?.name ?? "Add printer"
        cell.missing = store.selected == nil
        cell.fontSize = 16 + interfaceSize.extra
        switch printer.phase {
        case .off: cell.dotColor = .secondaryLabelColor
        case .failed: cell.dotColor = .systemOrange
        case .connecting: cell.dotColor = .systemYellow
        case .online: cell.dotColor = ["free","idle"].contains(printer.workState ?? "idle") ? .systemGreen : .systemYellow
        }
        if printer.isOffline { cell.dotColor = .secondaryLabelColor }
        if let override = store.status.debug.selectorOverride {
            cell.printerName = override.name; cell.dotColor = override.dot
            cell.missing = store.status.debug == .noPrinter
        }
        button.setAccessibilityLabel("\(cell.printerName), \(printer.statusText). Printer selector")
        button.needsDisplay = true
        let signature = store.printers.map { $0.id.uuidString+":"+$0.name } + [store.selectedID?.uuidString ?? "",printer.statusText,printer.connectionMenuStatus,String(printer.connectionMenuCanDisconnect)]
        guard context.coordinator.signature != signature else { return }
        context.coordinator.signature = signature
        let menu = PrinterSelectorButton.makeMenu(title:cell.printerName)
        for config in store.printers {
            let selected = config.id == store.selectedID
            let status = selected ? printer.connectionMenuStatus : "Not connected"
            let item = PrinterSelectorButton.printerItem(name:config.name,status:status,id:config.id,
                selected:selected,disconnect:selected && printer.connectionMenuCanDisconnect,
                target:context.coordinator,action:#selector(Coordinator.printerCommand(_:)))
            menu.addItem(item)
        }
        menu.addItem(.separator())
        for (title,tag) in [("Manage printers…",-4)] {
            let item = NSMenuItem(title:title,action:nil,keyEquivalent:""); item.tag = tag; menu.addItem(item)
        }
        (button as? PrinterSelectorButton)?.installMenu(menu)
        button.setAccessibilityLabel("\(cell.printerName), \(printer.statusText). Printer selector")
        button.needsDisplay = true
    }
    @MainActor final class Coordinator: NSObject {
        var parent: NativePrinterSelector
        var signature: [String] = []
        init(_ parent: NativePrinterSelector) { self.parent = parent }
        @objc func printerCommand(_ item: NSMenuItem) {
            guard let value = item.representedObject as? String,let id = UUID(uuidString:value),
                  let config = parent.store.printers.first(where:{ $0.id == id }) else { return }
            NSApp.keyWindow?.makeFirstResponder(nil)
            switch item.tag {
            case -1:
                if parent.store.selectedID == id { parent.store.connect() }
                else { parent.store.select(id,connect:true) }
            case -2:
                if parent.store.selectedID == id { parent.store.disconnect() }
            default:
                if parent.store.selectedID != id { parent.store.select(id,connect:config.autoConnect) }
            }
        }
        @objc func choose(_ sender: NSPopUpButton) {
            let tag = sender.selectedItem?.tag ?? 0
            NSApp.keyWindow?.makeFirstResponder(nil)
            switch tag {
            case -4: parent.manage()
            default: break
            }
            sender.selectItem(at:0)
        }
    }
}

enum HeaderControlMetrics {
    static let height: CGFloat = 40
    static let cornerRadius: CGFloat = 12
}

final class PrinterSelectorCell: NSPopUpButtonCell {
    private static let leadingPadding: CGFloat = 17
    private static let trailingPadding: CGFloat = 10
    private static let statusGap: CGFloat = 8
    private static let statusDiameter: CGFloat = 6
    private static var horizontalChrome: CGFloat { leadingPadding+trailingPadding+statusGap+statusDiameter }
    /// With no printer: "Add printer" in the yellow of other unfilled must-haves (like Choose resin), no dot.
    private static let missingPadding: CGFloat = 14
    var printerName = ""
    var missing = false
    var fontSize: CGFloat = 16
    var dotColor: NSColor = .secondaryLabelColor
    var isHovered = false
    /// "Add printer" matches "Choose resin": 13 pt text with a 12 pt icon before it and a chevron after it.
    private static let missingFont = NSFont.systemFont(ofSize: 13), missingIcon: CGFloat = 14, missingGap: CGFloat = 5
    private static let missingChevron = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
    static func controlWidth(for name: String, fontSize: CGFloat, missing: Bool = false) -> CGFloat {
        if missing {
            let text = (name as NSString).size(withAttributes:[.font:missingFont]).width
            return ceil(2*missingPadding+missingIcon+2*missingGap+text+(missingChevron?.size.width ?? 8))
        }
        let width = (name as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:fontSize,weight:.medium)]).width
        return min(222,ceil(width)+horizontalChrome)
    }
    private static func tinted(_ image: NSImage, _ color: NSColor) -> NSImage {
        NSImage(size: image.size, flipped: false) { rect in
            image.draw(in: rect); color.set(); rect.fill(using: .sourceAtop); return true
        }
    }
    override func draw(withFrame rect: NSRect,in controlView: NSView) {
        if missing {
            NSColor.systemYellow.withAlphaComponent(isHighlighted ? 0.24 : (isHovered ? 0.18 : 0.12)).setFill()
            if let context = NSGraphicsContext.current?.cgContext {
                context.addPath(RoundedRectangle(cornerRadius:HeaderControlMetrics.cornerRadius,style:.continuous).path(in:rect).cgPath)
                context.fillPath()
            }
            var x = rect.minX+Self.missingPadding
            let icon = Self.tinted(.resinPrinter(size: Self.missingIcon), .systemYellow)
            icon.draw(in: NSRect(x: x, y: rect.midY-Self.missingIcon/2, width: Self.missingIcon, height: Self.missingIcon),
                      from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            x += Self.missingIcon+Self.missingGap
            let text = NSAttributedString(string:printerName,attributes:[.font:Self.missingFont,.foregroundColor:NSColor.systemYellow])
            let size = text.size()
            text.draw(at:NSPoint(x:x,y:rect.midY-size.height/2))
            x += ceil(size.width)+Self.missingGap
            if let chevron = Self.missingChevron {
                Self.tinted(chevron, .systemYellow).draw(in: NSRect(x: x, y: rect.midY-chevron.size.height/2, width: chevron.size.width, height: chevron.size.height),
                    from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
            return
        }
        if isHovered || isHighlighted {
            (AppTheme.isLight ? NSColor(calibratedWhite: isHighlighted ? 0.82 : 0.90, alpha: 1) : NSColor(calibratedWhite: isHighlighted ? 0.14 : 0.10, alpha: 1)).setFill()
            if let context = NSGraphicsContext.current?.cgContext {
                context.addPath(RoundedRectangle(cornerRadius:HeaderControlMetrics.cornerRadius,style:.continuous).path(in:rect).cgPath)
                context.fillPath()
            }
        }
        let paragraph = NSMutableParagraphStyle(); paragraph.lineBreakMode = .byTruncatingMiddle
        let text = NSAttributedString(string:printerName,attributes:[.font:NSFont.systemFont(ofSize:fontSize,weight:.medium),
            .foregroundColor:AppTheme.textColor,.paragraphStyle:paragraph])
        let textHeight = text.size().height
        let textWidth = min(ceil(text.size().width),max(0,rect.width-Self.horizontalChrome))
        text.draw(in:NSRect(x:rect.minX+Self.leadingPadding,y:rect.midY-textHeight/2,width:textWidth,height:textHeight))
        let textEnd = rect.minX+Self.leadingPadding+textWidth
        dotColor.setFill()
        NSBezierPath(ovalIn:NSRect(x:textEnd+Self.statusGap,y:rect.midY-Self.statusDiameter/2,width:Self.statusDiameter,height:Self.statusDiameter)).fill()

    }
}

final class PrinterSelectorButton: NSPopUpButton, NSMenuDelegate {
    private var trackingMenu: NSMenu?
    private var pendingMenu: NSMenu?
    static func printerItem(name: String,status: String,id: UUID,selected: Bool,disconnect: Bool,
                            target: AnyObject,action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title:"\(name) • \(status)",action:nil,keyEquivalent:"")
        let title = NSMutableAttributedString(string:item.title,attributes:[.font:NSFont.menuFont(ofSize:0)])
        title.addAttribute(.foregroundColor,value:AppTheme.secondaryTextColor,
                           range:NSRange(location:name.utf16.count,length:item.title.utf16.count-name.utf16.count))
        item.attributedTitle = title
        item.state = selected ? .on : .off; item.representedObject = id.uuidString
        let submenu = NSMenu(); submenu.autoenablesItems = false
        func command(_ title: String,_ tag: Int) -> NSMenuItem {
            let command = NSMenuItem(title:title,action:action,keyEquivalent:"")
            command.target = target; command.tag = tag; command.representedObject = id.uuidString
            return command
        }
        if !selected { submenu.addItem(command("Use printer",0)); submenu.addItem(.separator()) }
        submenu.addItem(command(disconnect ? "Disconnect" : "Connect",disconnect ? -2 : -1))
        item.submenu = submenu
        return item
    }
    static func makeMenu(title: String) -> NSMenu {
        let menu = NSMenu(); menu.autoenablesItems = false
        // AppKit needs a title item for a pull-down, but it must never become a row.
        let placeholder = NSMenuItem(title:title,action:nil,keyEquivalent:"")
        placeholder.isHidden = true; placeholder.isEnabled = false
        menu.addItem(placeholder)
        return menu
    }
    func installMenu(_ replacement: NSMenu) {
        if let trackingMenu {
            if Self.matchesStructure(trackingMenu,replacement) {
                Self.updateItems(trackingMenu,from:replacement); pendingMenu = nil
            } else { pendingMenu = replacement }
            return
        }
        replacement.delegate = self
        menu = replacement; selectItem(at:0)
    }
    private static func matchesStructure(_ current: NSMenu,_ replacement: NSMenu) -> Bool {
        guard current.items.count == replacement.items.count else { return false }
        return zip(current.items,replacement.items).allSatisfy { old,new in
            guard old.isSeparatorItem == new.isSeparatorItem,
                  old.representedObject as? String == new.representedObject as? String else { return false }
            switch (old.submenu,new.submenu) {
            case (nil,nil): return true
            case let (old?,new?): return matchesStructure(old,new)
            default: return false
            }
        }
    }
    private static func updateItems(_ current: NSMenu,from replacement: NSMenu) {
        for (old,new) in zip(current.items,replacement.items) {
            old.title = new.title; old.attributedTitle = new.attributedTitle; old.state = new.state; old.isEnabled = new.isEnabled; old.isHidden = new.isHidden
            old.tag = new.tag; old.target = new.target; old.action = new.action
            if let oldMenu = old.submenu,let newMenu = new.submenu { updateItems(oldMenu,from:newMenu) }
        }
    }
    func menuWillOpen(_ menu: NSMenu) { trackingMenu = menu }
    func menuDidClose(_ menu: NSMenu) {
        // Preserve the selected action until AppKit dispatches it after tracking ends.
        DispatchQueue.main.async { [weak self,weak menu] in
            guard let self,let menu,self.trackingMenu === menu else { return }
            self.trackingMenu = nil
            if let pending = self.pendingMenu {
                self.pendingMenu = nil; self.installMenu(pending)
            }
        }
    }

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
