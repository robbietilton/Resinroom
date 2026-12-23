// Checks that a saved printer is followed to a new address, with stand-ins for the connection and the search (nothing
// goes on the network). From the repository root:
//   d=$(mktemp -d); (printf 'import SwiftUI\nimport Network\nimport Security\n'; sed -n '/^struct PrinterConfig/,$p' App/PrinterStore.swift) > $d/PrinterStore.swift
//   cp Sources/ResinroomCore/PrinterMatch.swift $d/; cp Scripts/check-printer-move.swift $d/main.swift
//   swiftc -swift-version 6 $d/*.swift -o $d/check && $d/check
import Foundation
import SwiftUI

struct PrinterModel: Codable, Equatable, Hashable {
    var needsPassword = false, defaultName = "P1", plate = 0
    static let fallback = PrinterModel()
}
@MainActor enum BuildPlate { static var size = 0; static func use(_ s: Int) { size = s } }
extension Notification.Name { static let plateChanged = Notification.Name("plateChanged") }
@MainActor final class PrinterStatusModel { init(link: PrinterLink, _ store: @escaping () -> PrinterConfig?) {} }
@MainActor final class PrinterLink: ObservableObject {
    enum Phase { case off, connecting, online, failed }
    var host = "", model = PrinterModel.fallback, password: String?, expectedID: String?, sending: Int?
    var identified: ((String?) -> Void)?, attemptFailed: (() -> Void)?
    var phase = Phase.off, wantsConnection = false, localNetworkBlocked = false, attempts = 0, connects = 0
    func connect() { attempts = 1; connects += 1; wantsConnection = true; phase = .connecting }
    func disconnect() { wantsConnection = false; phase = .off }
    func answer(_ id: String?) { phase = .online; identified?(id) }
    func fail() { phase = .failed; attemptFailed?() }
}
@MainActor enum PrinterDiscovery {
    static var answers: [PrinterMatch.Candidate] = [], searches = 0
    static func candidates(for model: PrinterModel) async -> [PrinterMatch.Candidate] {
        searches += 1; try? await Task.sleep(for: .milliseconds(20)); return answers
    }
}
@MainActor func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.15)) }
@MainActor func run() {
    let defaults = UserDefaults.standard
    func clear() { defaults.removeObject(forKey: "printers.v1"); defaults.removeObject(forKey: "printers.selected") }
    clear(); defer { clear() }
    let old = "192.168.4.21", new = "192.168.4.108"
    // Saved by an earlier version: no ID yet.
    let id = UUID()
    defaults.set(Data(#"[{"id":"\#(id.uuidString)","name":"P1","host":"\#(old)","model":{"needsPassword":false,"defaultName":"P1","plate":0}}]"#.utf8), forKey: "printers.v1")
    let link = PrinterLink(), store = PrinterStore(link: link)
    precondition(store.selected?.host == old && store.selected?.deviceID == nil, "Earlier settings still open")
    store.resume(); link.answer("a")
    precondition(store.selected?.deviceID == "a" && link.expectedID == "a", "The ID is learned on connecting")
    precondition(PrinterStore(link: PrinterLink()).selected?.deviceID == "a", "and saved")
    // The same printer at a new address.
    PrinterDiscovery.answers = [.init(host: "192.168.4.9", id: "b"), .init(host: new, id: "a")]
    store.connect(); link.fail(); precondition(store.searching); settle()
    precondition(!store.searching && store.selected?.host == new && link.host == new && link.phase == .connecting && link.expectedID == "a")
    link.answer("a")
    // Another printer only: stays put, and doesn't search again on every retry.
    PrinterDiscovery.answers = [.init(host: old, id: "b")]
    store.connect(); link.fail(); settle()
    precondition(store.selected?.host == new && store.suggestion == nil)
    let searches = PrinterDiscovery.searches
    link.attempts = 2; link.fail(); settle(); precondition(PrinterDiscovery.searches == searches, "Not on every retry")
    // Never during a send, or when macOS blocks the network, or after Disconnect.
    link.attempts = 1; link.sending = 1; link.fail(); settle(); link.sending = nil
    link.localNetworkBlocked = true; link.fail(); settle(); link.localNetworkBlocked = false
    precondition(PrinterDiscovery.searches == searches)
    PrinterDiscovery.answers = [.init(host: old, id: "a")]
    store.connect(); link.fail(); store.disconnect(); settle(); precondition(store.selected?.host == new && !store.searching)
    // One that gives no ID: ask. No isn't asked again; yes connects.
    PrinterDiscovery.answers = [.init(host: old, id: nil)]
    store.connect(); link.fail(); settle(); precondition(store.suggestion?.host == old && store.selected?.host == new)
    link.answer("a"); precondition(store.suggestion == nil, "Connected: nothing to ask")
    store.connect(); link.fail(); settle(); store.declineSuggestion()
    store.connect(); link.fail(); settle(); precondition(store.suggestion == nil)
    PrinterDiscovery.answers = [.init(host: "192.168.4.50", id: nil)]
    store.connect(); link.fail(); settle(); store.acceptSuggestion()
    precondition(store.selected?.host == "192.168.4.50" && link.phase == .connecting && link.expectedID == nil && store.suggestion == nil)
    // A typed address is a new start; a new name isn't.
    link.answer("c"); var edited = store.selected!; edited.name = "Left"; store.update(edited); precondition(store.selected?.deviceID == "c")
    edited.host = "192.168.4.60"; store.update(edited); precondition(store.selected?.deviceID == nil && link.expectedID == nil)
    print("Printer move passed")
}
MainActor.assumeIsolated { run() }
