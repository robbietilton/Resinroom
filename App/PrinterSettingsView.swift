import AppKit
import SwiftUI

struct PrinterSettingsView: View {
    @ObservedObject var store: PrinterStore
    @ObservedObject var printer: PrinterLink
    @State private var sheet: PrinterSheet.Mode?
    @State private var removing: PrinterConfig?
    @State private var confirmingRemoval = false
    /// Reordering, as the object list does it: the printer being dragged (dimmed), and where it would land, as an index
    /// into the list and the height of the line drawn there.
    @State private var dragging: UUID?
    @State private var dropIndex = 0
    @State private var dropLineY: CGFloat = 0
    @State private var cardFrames: [UUID: CGRect] = [:]
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text("Printers").interfaceFont(20, weight: .semibold)
                Spacer()
                Button { sheet = .add } label: { Label("Add printer…",systemImage:"plus") }
            }
            if store.printers.isEmpty {
                // Centred in the space below the header.
                VStack(spacing:12) {
                    ResinPrinterIcon(size: 40, lineWidth: 0.9)
                    Text("No printers added").interfaceFont(14, weight: .semibold)
                    Text("Resinroom finds printers on this Mac’s Wi-Fi.")
                        .interfaceFont(12).foregroundStyle(.secondary)
                }.frame(maxWidth:.infinity, maxHeight:.infinity)
            } else {
                ScrollView {
                    VStack(spacing:10) {
                        ForEach(store.printers) { config in
                            printerRow(config)
                                .opacity(dragging == config.id ? 0.5 : 1)
                                .background(GeometryReader { geometry in
                                    Color.clear.preference(key: PrinterCardFrames.self, value: [config.id: geometry.frame(in: .named("printerList"))])
                                })
                                .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("printerList"))
                                    .onChanged { drag in
                                        guard store.printers.count > 1 else { return }
                                        dragging = config.id; dragMoved(to: drag.location.y)
                                    }
                                    .onEnded { _ in dragEnded() })
                        }
                    }
                    .coordinateSpace(name: "printerList")
                    .onPreferenceChange(PrinterCardFrames.self) { cardFrames = $0 }
                    // Where the dragged printer would land.
                    .overlay(alignment: .topLeading) {
                        if dragging != nil {
                            Capsule().fill(AppTheme.label).frame(height: 2).offset(y: dropLineY - 1).allowsHitTesting(false)
                        }
                    }
                    .padding(.vertical, 6) // Room for the line above the first printer or below the last.
                }
            }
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
    /// One printer: name and status, its details as a labelled list, and its actions. The printer in use is outlined
    /// and has its connection's details. Drag anywhere on it (not a button) to reorder.
    private func printerRow(_ config: PrinterConfig) -> some View {
        let inUse = config.id == store.selectedID
        return VStack(alignment:.leading,spacing:0) {
            HStack(spacing:8) {
                Text(config.name).interfaceFont(15, weight: .semibold).lineLimit(1)
                if inUse {
                    Text("Selected").interfaceFont(11).foregroundStyle(.secondary)
                        .padding(.horizontal,7).padding(.vertical,2)
                        .background(Color.primary.opacity(0.07),in:RoundedRectangle(cornerRadius:5))
                }
                Spacer()
                if inUse && !config.host.isEmpty { PrinterStatusBadge(printer:printer) }
                else { Text(config.host.isEmpty ? "Set up manually" : "Not connected").interfaceFont(12).foregroundStyle(.secondary) }
            }
            .padding(.bottom,10)
            Grid(alignment:.leading,horizontalSpacing:16,verticalSpacing:6) {
                detail("Model", config.model.rawValue)
                detail("Address", config.host.isEmpty ? "None yet; exports print files only" : config.host, quiet: config.host.isEmpty)
                if inUse && !config.host.isEmpty {
                    detail("Connection", printer.connectionMenuStatus)
                    detail("Camera and light", [config.model.hasCamera ? "Camera" : nil, config.model.definition.connection.light ? "light" : nil]
                        .compactMap { $0 }.joined(separator: " and ").capitalizedFirst.nonEmpty ?? "None")
                }
            }
            .interfaceFont(12)
            if inUse && !config.host.isEmpty {
                PrinterConnectionDetails(printer: printer).padding(.top,12)
            }
            Divider().overlay(AppTheme.propertySeparator).padding(.top,12).padding(.bottom,10)
            HStack(spacing:8) {
                if config.host.isEmpty {
                    // Set up manually: no address yet, so connecting starts with finding it.
                    if !inUse { Button("Use this printer") { store.select(config.id) } }
                    Button("Connect…") { sheet = .connect(config) }
                } else if inUse {
                    if !printer.connectionMenuCanDisconnect {
                        Button("Connect",action:store.connect)
                    } else {
                        if printer.phase != .online { Button("Try now",action:store.connect) }
                        Button("Disconnect",action:store.disconnect)
                    }
                } else {
                    Button("Use this printer") { store.select(config.id) }
                }
                Spacer()
                HStack(spacing:2) {
                    DialogActionButton(title: "Edit…", kind: .quiet) { sheet = .edit(config) }
                    DialogActionButton(title: "Remove…", kind: .destructive) { removing = config; confirmingRemoval = true }
                }
            }.interfaceFont(12)
        }
        .padding(16)
        .background(AppTheme.panelBackground,in:RoundedRectangle(cornerRadius:12))
        .contentShape(RoundedRectangle(cornerRadius:12))
        .help(store.printers.count > 1 ? "Drag to reorder" : "")
    }

    /// The gap the pointer is nearest: before the first card, between two, or after the last.
    private func dragMoved(to y: CGFloat) {
        let frames = store.printers.compactMap { cardFrames[$0.id] }
        guard frames.count == store.printers.count, let first = frames.first, let last = frames.last else { return }
        let index = frames.firstIndex { y < $0.midY } ?? frames.count
        dropIndex = index
        dropLineY = index == 0 ? first.minY - 5 : index == frames.count ? last.maxY + 5 : (frames[index - 1].maxY + frames[index].minY) / 2
    }
    private func dragEnded() {
        guard let id = dragging else { return }
        dragging = nil
        store.move(id, toIndex: dropIndex)
    }

    @ViewBuilder private func detail(_ label: String, _ value: String, quiet: Bool = false) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary).frame(minWidth:110,alignment:.leading)
            Text(value).foregroundStyle(quiet ? .secondary : .primary)
        }
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
    var nonEmpty: String? { isEmpty ? nil : self }
}

/// Each printer card's frame in the list, to find where a dragged one would land.
private struct PrinterCardFrames: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) { value.merge(nextValue()) { $1 } }
}

enum HeaderControlMetrics {
    static let height: CGFloat = 40
    static let cornerRadius: CGFloat = 12
}

/// What the connection is doing, for working out why a printer won't connect. The rest of the app just says
/// "Printer offline"; this is where the detail lives. Collapsed by default, so the live numbers don't move about
/// unless you're looking at them.
private struct PrinterConnectionDetails: View {
    @ObservedObject var printer: PrinterLink
    @State private var expanded = false

    private var headline: String {
        switch printer.phase {
        case .online: return "Connected"
        case .off: return "Not trying: disconnected until you connect or relaunch"
        case .connecting: return "Trying to connect…"
        case .failed: return printer.wantsConnection ? "Not answering. Trying again by itself." : "Not connected"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { expanded.toggle() } label: {
                HStack(spacing: 5) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right").interfaceFont(9, weight: .semibold)
                        .frame(width: 10)
                    Text("Connection details").interfaceFont(11, weight: .semibold)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            if expanded { details }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var details: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(headline).interfaceFont(12)
            // Ticks once a second so "next try in" counts down.
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: 3) {
                    if printer.phase == .online, let update = printer.lastUpdate {
                        line("Last heard", update.formatted(date: .omitted, time: .standard))
                    } else {
                        if printer.attempts > 0 { line("Tries", printer.attempts.formatted()) }
                        if let last = printer.lastAttempt { line("Last try", last.formatted(date: .omitted, time: .standard)) }
                        if let next = printer.nextAttempt {
                            line("Next try", "in \(max(0, Int(next.timeIntervalSince(context.date).rounded(.up)))) s")
                        }
                        if let error = printer.lastError { line("Last error", error) }
                    }
                }
            }
            if !printer.notices.isEmpty {
                Text("Recent").interfaceFont(11, weight: .semibold).foregroundStyle(.secondary).padding(.top, 4)
                // The newest 30, straight in the page (a scroll area inside the page's own drew lines upside down).
                ForEach(Array(printer.notices.prefix(30))) { notice in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(notice.date.formatted(date: .omitted, time: .standard))
                            .font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                        Text(notice.message).interfaceFont(11)
                            .foregroundStyle(notice.warning ? AppTheme.warning : AppTheme.secondaryLabel)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    private func line(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label).interfaceFont(11).foregroundStyle(.secondary).frame(width: 70, alignment: .leading)
            Text(value).interfaceFont(11).fixedSize(horizontal: false, vertical: true)
        }
    }
}
