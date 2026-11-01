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
