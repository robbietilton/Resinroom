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
}

/// Saved printers and which one is selected. The selected printer drives the shared `PrinterLink`.
@MainActor
final class PrinterStore: ObservableObject {
    @Published private(set) var printers: [PrinterConfig] = []
    @Published private(set) var selectedID: UUID?
    let link: PrinterLink
    /// What the header shows about the printer. Set up in `init`.
    private(set) var status: PrinterStatusModel!
    private let key = "printers.v1", selectedKey = "printers.selected"

    var selected: PrinterConfig? { printers.first { $0.id == selectedID } }

    init(link: PrinterLink) {
        self.link = link
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: key), let saved = try? JSONDecoder().decode([PrinterConfig].self, from: data) {
            printers = saved
        } else if let host = defaults.string(forKey: "printerHost"), IPv4Address(host) != nil {
            // Carry over the single IP from the earlier prototype, without reconnecting on its own.
            printers = [PrinterConfig(model: .photonP1, name: PrinterModel.photonP1.defaultName, host: host)]
            defaults.removeObject(forKey: "printerHost"); defaults.removeObject(forKey: "printerAutoConnect")
        }
        selectedID = defaults.string(forKey: selectedKey).flatMap(UUID.init(uuidString:)).flatMap { id in printers.first { $0.id == id }?.id }
            ?? printers.first?.id
        save()
        status = PrinterStatusModel(link: link) { [weak self] in self?.selected }
    }

    static func validate(host: String) -> String? {
        // IPv4Address alone also accepts shorthand like "1" (0.0.0.1), which is never what's on the printer's screen.
        let address = host.trimmingCharacters(in: .whitespaces)
        return address.split(separator: ".", omittingEmptySubsequences: false).count == 4 && IPv4Address(address) != nil
            ? nil : "Enter the IPv4 address shown on the printer, like 192.168.1.50."
    }

    /// Adds a printer, selects it, and connects (the user just asked for it).
    func add(model: PrinterModel, name: String, host: String) {
        var printer = PrinterConfig(model: model, name: name, host: host.trimmingCharacters(in: .whitespaces))
        if printer.name.trimmingCharacters(in: .whitespaces).isEmpty { printer.name = model.defaultName }
        printers.append(printer); save(); select(printer.id)
    }

    func update(_ printer: PrinterConfig) {
        guard let i = printers.firstIndex(where: { $0.id == printer.id }) else { return }
        let hostChanged = printers[i].host != printer.host
        printers[i] = printer; save()
        if printer.id == selectedID, hostChanged { select(printer.id) }
    }

    func remove(_ id: UUID) {
        printers.removeAll { $0.id == id }; save()
        if selectedID == id { select(printers.first?.id) }
    }

    /// The selected printer is always being connected to: the app keeps trying in the background until it answers.
    func select(_ id: UUID?) {
        link.disconnect()
        selectedID = id; UserDefaults.standard.set(id?.uuidString, forKey: selectedKey)
        guard let printer = selected else { link.host = ""; return }
        link.host = printer.host
        link.connect()
    }

    /// At launch: connect to the selected printer.
    func resume() { if let printer = selected { link.host = printer.host; link.connect() } }

    /// Try again now, without waiting for the next background try.
    func connect() { link.connect() }
    /// Leave the printer alone until the next launch or until it's picked again (Settings only).
    func disconnect() { link.disconnect() }
    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(printers), forKey: key) }
}
