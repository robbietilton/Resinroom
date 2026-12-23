import Foundation
import Network
import Security
import ResinroomCore

/// A printer model Resinroom supports: one of the definitions in ResinroomCore's `Printers/` folder.
/// Saved by name, so a saved printer finds its definition again.
struct PrinterModel: Codable, Hashable, Identifiable {
    let definition: PrinterDefinition
    init(_ definition: PrinterDefinition) { self.definition = definition }
    init?(named name: String) { guard let d = PrinterDefinition.named(name) else { return nil }; definition = d }

    static var allCases: [PrinterModel] { PrinterDefinition.all.map(PrinterModel.init) }
    /// The model a link starts out as, before a printer is chosen.
    static var fallback: PrinterModel { allCases.first { $0.connection == .anycubicLAN } ?? allCases[0] }

    var id: String { definition.name }
    var rawValue: String { definition.name }
    var details: String { definition.details }
    var defaultName: String { definition.shortName }
    /// Build volume in mm.
    var plate: SIMD3<Float> { definition.plate }
    var connection: PrinterDefinition.Connection.Kind { definition.connection.kind }
    var hasCamera: Bool { definition.connection.camera }
    var hasLight: Bool { definition.connection.light }
    /// Wireless send and start: Anycubic LAN Mode, Elegoo SDCP and Creality HALOT.
    var canSend: Bool { connection != .none }
    /// A HALOT needs the network password shown on its screen.
    var needsPassword: Bool { connection == .crealityHalot }

    init(from decoder: any Decoder) throws {
        let name = try decoder.singleValueContainer().decode(String.self)
        guard let model = PrinterModel(named: name) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown printer \(name)"))
        }
        self = model
    }
    func encode(to encoder: any Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(definition.name) }
}

extension Notification.Name {
    /// The build plate changed size because a different printer was picked.
    static let plateChanged = Notification.Name("Resinroom.plateChanged")
}

struct PrinterConfig: Codable, Identifiable, Equatable {
    var id = UUID()
    var model: PrinterModel
    var name: String
    var host: String
    /// The printer's own ID, learned when it connects (Anycubic, Elegoo), to recognise it at a new address.
    var deviceID: String?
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

    /// A search for the selected printer, which stopped answering at its saved address, is running.
    @Published private(set) var searching = false
    /// A printer of the same model at another address, which only the user can say is the same one.
    struct Suggestion: Equatable { let printer: UUID, name: String, host: String }
    @Published private(set) var suggestion: Suggestion?
    private var declined: Set<String> = [], search: Task<Void, Never>?, searchedAt = Date.distantPast
    /// How often to search again while the printer stays away (usually it's just off).
    private static let searchInterval: TimeInterval = 300

    var selected: PrinterConfig? { printers.first { $0.id == selectedID } }

    init(link: PrinterLink) {
        self.link = link
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: key), let saved = try? JSONDecoder().decode([PrinterConfig].self, from: data) {
            printers = saved
        }
        selectedID = defaults.string(forKey: selectedKey).flatMap(UUID.init(uuidString:)).flatMap { id in printers.first { $0.id == id }?.id }
            ?? printers.first?.id
        save()
        status = PrinterStatusModel(link: link) { [weak self] in self?.selected }
        link.identified = { [weak self] id in self?.learn(id) }
        link.attemptFailed = { [weak self] in self?.findMovedPrinter() }
    }

    /// An empty address is fine: the printer is then only used for exporting files.
    static func validate(host: String) -> String? {
        // IPv4Address alone also accepts shorthand like "1" (0.0.0.1), which is never what's on the printer's screen.
        let address = host.trimmingCharacters(in: .whitespaces)
        if address.isEmpty { return nil }
        return address.split(separator: ".", omittingEmptySubsequences: false).count == 4 && IPv4Address(address) != nil
            ? nil : "Enter the IPv4 address shown on the printer, like 192.168.1.50."
    }

    /// Adds a printer, selects it, and connects (the user just asked for it). A password goes to the Keychain.
    func add(model: PrinterModel, name: String, host: String, password: String? = nil) {
        var printer = PrinterConfig(model: model, name: name, host: host.trimmingCharacters(in: .whitespaces))
        if printer.name.trimmingCharacters(in: .whitespaces).isEmpty { printer.name = model.defaultName }
        if let password { PrinterPasswords.set(password, for: printer.id) }
        printers.append(printer); save(); select(printer.id)
    }

    /// `password` nil leaves the saved one as it is.
    func update(_ printer: PrinterConfig, password: String? = nil) {
        guard let i = printers.firstIndex(where: { $0.id == printer.id }) else { return }
        var changed = printers[i].host != printer.host || printers[i].model != printer.model
        if let password, password != PrinterPasswords.get(printer.id) { PrinterPasswords.set(password, for: printer.id); changed = true }
        // Another address may be another printer: its ID is learned again.
        var printer = printer
        printer.deviceID = printers[i].host == printer.host ? printers[i].deviceID : nil
        printers[i] = printer; save()
        if printer.id == selectedID, changed { select(printer.id) }
    }

    /// Puts printer `id` in the gap before `index` (0 is the top; `count` the end). This is the order of Printer
    /// settings and the header's printer menu.
    func move(_ id: UUID, toIndex index: Int) {
        guard let from = printers.firstIndex(where: { $0.id == id }) else { return }
        let to = max(0, min(index, printers.count))
        guard to != from, to != from + 1 else { return }
        printers.move(fromOffsets: IndexSet(integer: from), toOffset: to); save()
    }

    func remove(_ id: UUID) {
        printers.removeAll { $0.id == id }; save(); PrinterPasswords.set(nil, for: id)
        if selectedID == id { select(printers.first?.id) }
    }

    /// The selected printer is always being connected to: the app keeps trying in the background until it answers.
    func select(_ id: UUID?) {
        stopSearching(); link.disconnect()
        selectedID = id; UserDefaults.standard.set(id?.uuidString, forKey: selectedKey)
        usePlate()
        guard let printer = selected else { link.host = ""; link.password = nil; link.expectedID = nil; return }
        link.model = printer.model; link.host = printer.host; link.password = printer.model.needsPassword ? PrinterPasswords.get(printer.id) : nil
        link.expectedID = printer.deviceID
        if !printer.host.isEmpty { link.connect() } // No address: export only, nothing to connect to.
    }

    /// At launch: connect to the selected printer.
    func resume() {
        usePlate()
        if let printer = selected {
            link.model = printer.model; link.host = printer.host; link.password = printer.model.needsPassword ? PrinterPasswords.get(printer.id) : nil
            link.expectedID = printer.deviceID
            if !printer.host.isEmpty { link.connect() }
        }
    }

    /// The plate is the selected printer's (the P1's with none).
    private func usePlate() {
        let size = (selected?.model ?? .fallback).plate
        guard size != BuildPlate.size else { return }
        BuildPlate.use(size)
        NotificationCenter.default.post(name: .plateChanged, object: nil)
    }

    /// Try again now, without waiting for the next background try.
    func connect() { link.connect() }
    /// Leave the printer alone until the next launch or until it's picked again (Settings only).
    func disconnect() { stopSearching(); link.disconnect() }

    // MARK: A printer that moved to another address

    private func learn(_ id: String?) {
        stopSearching()
        guard let id, let i = printers.firstIndex(where: { $0.id == selectedID }), printers[i].host == link.host, printers[i].deviceID != id else { return }
        printers[i].deviceID = id; link.expectedID = id; save()
    }

    private func stopSearching() {
        search?.cancel(); search = nil; suggestion = nil
        if searching { searching = false }
    }

    /// Searches after the first failed attempt the user or the launch asked for, then now and then.
    private func findMovedPrinter() {
        guard search == nil, let printer = selected, !printer.host.isEmpty, link.sending == nil, !link.localNetworkBlocked,
              link.attempts == 1 || Date().timeIntervalSince(searchedAt) > Self.searchInterval else { return }
        searchedAt = Date(); searching = true
        search = Task { [weak self] in
            let candidates = await PrinterDiscovery.candidates(for: printer.model)
            guard let self, !Task.isCancelled else { return }
            search = nil; searching = false
            // It may have answered, or been changed, meanwhile.
            guard let now = selected, now == printer, link.wantsConnection, link.phase != .online, link.sending == nil else { return }
            let others = printers.filter { $0.id != printer.id }
            switch PrinterMatch.decide(id: printer.deviceID, host: printer.host, candidates: candidates,
                                       otherHosts: Set(others.map(\.host)), otherIDs: Set(others.compactMap(\.deviceID))) {
            case .move(let host): move(printer.id, to: host, keepingID: true)
            case .ask(let host): if !declined.contains(host) { suggestion = .init(printer: printer.id, name: printer.name, host: host) }
            case .none: suggestion = nil
            }
        }
    }

    private func move(_ id: UUID, to host: String, keepingID: Bool) {
        guard let i = printers.firstIndex(where: { $0.id == id }) else { return }
        printers[i].host = host
        if !keepingID { printers[i].deviceID = nil }
        save(); select(id)
    }

    /// "Is this your printer?" Yes.
    func acceptSuggestion() {
        guard let suggestion else { return }
        move(suggestion.printer, to: suggestion.host, keepingID: false)
    }
    /// No: not asked again about that address until the next launch.
    func declineSuggestion() {
        guard let suggestion else { return }
        declined.insert(suggestion.host); self.suggestion = nil
    }
    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(printers), forKey: key) }
}

/// Printer passwords (a HALOT's network password), kept in the Keychain under the printer's ID: never in settings,
/// files or logs.
enum PrinterPasswords {
    private static let service = "com.robbietilton.Resinroom.printer"

    static func get(_ id: UUID) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: id.uuidString, kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// nil or empty removes it.
    static func set(_ password: String?, for id: UUID) {
        let match: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: id.uuidString]
        SecItemDelete(match as CFDictionary)
        guard let password, !password.isEmpty else { return }
        var item = match
        item[kSecValueData as String] = Data(password.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        item[kSecAttrLabel as String] = "Resinroom printer password"
        SecItemAdd(item as CFDictionary, nil)
    }
}
