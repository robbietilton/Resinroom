import Foundation
import Network

/// Printer models Resinroom can talk to. Only the Photon P1 is supported so far.
enum PrinterModel: String, Codable, CaseIterable, Identifiable {
    case photonP1 = "Anycubic Photon P1"
    var id: String { rawValue }
    var details: String { switch self { case .photonP1: "Single vat · 14K mono LCD · 223 × 126 × 230 mm" } }
    var defaultName: String { switch self { case .photonP1: "Photon P1" } }
}

struct PrinterConfig: Codable, Identifiable, Equatable {
    var id = UUID()
    var model: PrinterModel
    var name: String
    var host: String
    /// Reconnect on launch; set when the user connects, cleared when they disconnect.
    var autoConnect = true
}

/// Saved printers and which one is selected. The selected printer drives the shared `PrinterLink`.
@MainActor
final class PrinterStore: ObservableObject {
    @Published private(set) var printers: [PrinterConfig] = []
    @Published private(set) var selectedID: UUID?
    let link: PrinterLink
    /// What the header shows about the printer. Set up in `init`.
    private(set) var status: PrinterStatusModel!
    /// Bumped to open the printer selector's menu, from the dimmed Send button.
    @Published private(set) var menuRequest = 0
    func openMenu() { menuRequest += 1 }
    private let key = "printers.v1", selectedKey = "printers.selected"

    var selected: PrinterConfig? { printers.first { $0.id == selectedID } }

    init(link: PrinterLink) {
        self.link = link
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: key), let saved = try? JSONDecoder().decode([PrinterConfig].self, from: data) {
            printers = saved
        } else if let host = defaults.string(forKey: "printerHost"), IPv4Address(host) != nil {
            // Carry over the single IP from the earlier prototype, without reconnecting on its own.
            printers = [PrinterConfig(model: .photonP1, name: PrinterModel.photonP1.defaultName, host: host,
                                      autoConnect: defaults.bool(forKey: "printerAutoConnect"))]
            defaults.removeObject(forKey: "printerHost"); defaults.removeObject(forKey: "printerAutoConnect")
        }
        selectedID = defaults.string(forKey: selectedKey).flatMap(UUID.init(uuidString:)).flatMap { id in printers.first { $0.id == id }?.id }
            ?? printers.first?.id
        save()
        status = PrinterStatusModel(link: link) { [weak self] in self?.selected }
    }

    static func validate(host: String) -> String? {
        IPv4Address(host.trimmingCharacters(in: .whitespaces)) == nil ? "Enter the IPv4 address shown on the printer, like 192.168.1.50." : nil
    }

    /// Adds a printer, selects it, and connects (the user just asked for it).
    func add(model: PrinterModel, name: String, host: String) {
        var printer = PrinterConfig(model: model, name: name, host: host.trimmingCharacters(in: .whitespaces))
        if printer.name.trimmingCharacters(in: .whitespaces).isEmpty { printer.name = model.defaultName }
        printers.append(printer); save(); select(printer.id, connect: true)
    }

    func update(_ printer: PrinterConfig) {
        guard let i = printers.firstIndex(where: { $0.id == printer.id }) else { return }
        let hostChanged = printers[i].host != printer.host
        printers[i] = printer; save()
        if printer.id == selectedID, hostChanged { select(printer.id, connect: link.wantsConnection || printer.autoConnect) }
    }

    func remove(_ id: UUID) {
        printers.removeAll { $0.id == id }; save()
        if selectedID == id { select(printers.first?.id, connect: printers.first?.autoConnect ?? false) }
    }

    func select(_ id: UUID?, connect: Bool) {
        link.disconnect()
        selectedID = id; UserDefaults.standard.set(id?.uuidString, forKey: selectedKey)
        guard let printer = selected else { link.host = ""; return }
        link.host = printer.host
        if connect { self.connect() }
    }

    /// Restores the previous session: reconnect only if the user left this printer connected.
    func resume() { if let printer = selected { link.host = printer.host; if printer.autoConnect { link.connect() } } }

    func connect() { setAutoConnect(true); link.connect() }
    func disconnect() { setAutoConnect(false); link.disconnect() }

    private func setAutoConnect(_ value: Bool) {
        guard let i = printers.firstIndex(where: { $0.id == selectedID }), printers[i].autoConnect != value else { return }
        printers[i].autoConnect = value; save()
    }
    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(printers), forKey: key) }
}
