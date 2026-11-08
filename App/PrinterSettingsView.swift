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

enum HeaderControlMetrics {
    static let height: CGFloat = 40
    static let cornerRadius: CGFloat = 12
}
