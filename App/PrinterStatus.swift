import AppKit
import Combine
import ResinroomCore

/// What the printer is doing, in the terms the header shows: the Send button turns into this while there's a print
/// to watch, and its popover shows the details.
struct PrinterStatus: Equatable {
    enum Activity: Equatable { case idle, printing, paused, finished, failed }
    enum Connection: Equatable { case noPrinter, offline, connecting, online }
    struct Alert: Identifiable, Equatable {
        let id: String
        let title: String
        var detail: String? = nil
        var isError = false
    }
    var connection: Connection = .noPrinter
    var activity: Activity = .idle
    var jobName: String?
    /// The printer's task id with the file name, so a reprint of the same file counts as a new print.
    var jobID: String?
    var progress: Double?
    var remaining: Double?
    var elapsed: Double?
    var layer: Int?
    var totalLayers: Int?
    var finishedAt: Date?
    /// Why a print failed, when the printer says.
    var failure: String?
    var alerts: [Alert] = []
    /// Made-up data from the debug switcher: nothing here came from the printer, and controls don't reach it.
    var isDebug = false

    /// The button shows status instead of Send.
    var showsStatus: Bool { activity != .idle }
    var hasError: Bool { activity == .failed || alerts.contains(where: \.isError) }
    var hasWarning: Bool { !alerts.isEmpty }
}

/// Turns the live printer link into a `PrinterStatus`, remembers a finished or failed print until you've seen it,
/// and holds the temporary debug override.
@MainActor
final class PrinterStatusModel: ObservableObject {
    /// Temporary: every state the header can show, with made-up data, so the design can be reviewed without a
    /// printer. Remove with the switcher at the bottom of Objects once the design is settled.
    enum DebugState: String, CaseIterable, Identifiable {
        case live = "Live (real printer)"
        case noPrinter = "No printer"
        case notConnected = "Not connected"
        case connecting = "Connecting"
        case ready = "Ready"
        case printing = "Printing"
        case paused = "Paused"
        case warning = "Printing, warning"
        case error = "Printing, error"
        case manyAlerts = "Printing, 3 alerts"
        case finished = "Finished"
        case failed = "Failed"
        var id: String { rawValue }
        /// What the printer selector shows for this state, when it isn't the real one.
        var selectorOverride: (name: String, dot: NSColor)? {
            switch self {
            case .live: nil
            case .noPrinter: ("Add printer", .secondaryLabelColor)
            case .notConnected: ("Photon P1", .secondaryLabelColor)
            case .connecting: ("Photon P1", .systemYellow)
            default: ("Photon P1", .systemGreen)
            }
        }
    }

    @Published var debug: DebugState = .live { didSet { dismissedAlerts = [] } }
    @Published private(set) var dismissedAlerts: Set<String> = []
    /// A print that ended and hasn't been looked at yet.
    @Published private(set) var outcome: PrinterStatus?
    /// Changes each time connecting gives up after its retries, so the viewport can say so once.
    @Published private(set) var connectionGaveUp: UUID?
    private var wasTrying = false

    /// Connecting, or between retries, until it gives up (the selector shows "Reconnecting…" meanwhile). After giving
    /// up the link still checks quietly every minute; those checks don't count, so the button stays "Connect printer".
    private var stillTrying: Bool {
        guard !link.isOffline, link.phase != .online else { return false }
        return link.phase == .connecting || (link.wantsConnection && link.phase != .off)
    }

    private let link: PrinterLink
    private let store: () -> PrinterConfig?
    private var watching: AnyCancellable?
    private var active: (identity: String, status: PrinterStatus, started: Date)?
    private let seenKey = "printers.seenOutcomes"

    init(link: PrinterLink, selected: @escaping () -> PrinterConfig?) {
        self.link = link; self.store = selected
        watching = link.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
            DispatchQueue.main.async { self?.track() }
        }
    }

    var status: PrinterStatus {
        if debug != .live { return Self.sample(debug, dismissed: dismissedAlerts) }
        var status = PrinterStatus()
        status.connection = store() == nil ? .noPrinter
            : link.phase == .online ? .online : stillTrying ? .connecting : .offline
        if let outcome { return merged(outcome, connection: status.connection) }
        guard status.connection == .online else { return status }
        let job = link.job
        guard job.isPrinting || job.isPaused else { return status }
        status = Self.describe(job, connection: .online)
        let since = active?.started ?? .distantPast
        status.alerts = link.notices.filter { $0.warning && $0.date >= since && !dismissedAlerts.contains($0.id.uuidString) }
            .map { PrinterStatus.Alert(id: $0.id.uuidString, title: $0.message) }
        return status
    }

    /// Opening the popover counts as seeing a finished or failed print, as does sending the next one.
    func markSeen() {
        if debug == .finished || debug == .failed { return }
        guard let outcome else { return }
        var seen = UserDefaults.standard.stringArray(forKey: seenKey) ?? []
        if let id = outcome.jobID { seen.append(id); UserDefaults.standard.set(Array(seen.suffix(50)), forKey: seenKey) }
        self.outcome = nil
    }

    func dismiss(_ alert: PrinterStatus.Alert) { dismissedAlerts.insert(alert.id) }

    private func merged(_ outcome: PrinterStatus, connection: PrinterStatus.Connection) -> PrinterStatus {
        var status = outcome; status.connection = connection; return status
    }

    /// Follows the job: while it runs, remember it; when it stops, decide whether it finished or failed.
    private func track() {
        let trying = stillTrying
        if wasTrying, !trying, link.isOffline { connectionGaveUp = UUID() }
        wasTrying = trying
        guard link.phase == .online else { return }
        let job = link.job
        if job.isPrinting || job.isPaused, let identity = job.identity {
            if active?.identity != identity { active = (identity, Self.describe(job, connection: .online), Date()) }
            else { active?.status = Self.describe(job, connection: .online) }
            return
        }
        let state = job.state
        let seen = Set(UserDefaults.standard.stringArray(forKey: seenKey) ?? [])
        // A print that ended while the app was closed shows up here too, as long as it hasn't been seen.
        if let previous = active?.status ?? (job.name.map { Self.describe(job, connection: .online, name: $0) }),
           let id = previous.jobID, !seen.contains(id), outcome == nil {
            if ["fail", "error"].contains(where: state.contains) {
                var failed = previous; failed.activity = .failed; failed.finishedAt = Date()
                outcome = failed
            } else if ["finish", "complete", "done"].contains(where: state.contains) || (previous.progress ?? 0) >= 0.99 {
                var finished = previous; finished.activity = .finished; finished.finishedAt = Date()
                finished.progress = 1
                outcome = finished
            }
        }
        active = nil
    }

    private static func describe(_ job: PrinterJob, connection: PrinterStatus.Connection, name: String? = nil) -> PrinterStatus {
        PrinterStatus(connection: connection, activity: job.isPaused ? .paused : .printing, jobName: name ?? job.name, jobID: job.identity,
                      progress: job.progress, remaining: job.remaining, elapsed: job.elapsed,
                      layer: job.currentLayer, totalLayers: job.totalLayers)
    }

    private static func sample(_ state: DebugState, dismissed: Set<String>) -> PrinterStatus {
        var s = PrinterStatus(connection: .online, jobName: "bracket_v3", progress: 0.42, remaining: 38 * 60,
                              elapsed: 92 * 60, layer: 612, totalLayers: 1450, isDebug: true)
        let low = PrinterStatus.Alert(id: "low", title: "Resin is running low",
                                      detail: "The vat may run dry before layer 1,100. Top it up now.")
        let temperature = PrinterStatus.Alert(id: "cold", title: "Resin is cold (18 °C)",
                                              detail: "Cold resin cures more slowly. Layers may not stick as well.")
        let release = PrinterStatus.Alert(id: "release", title: "Release is taking longer than usual",
                                          detail: "The plate is pulling hard off the film. Check the FEP for damage.",
                                          isError: true)
        switch state {
        case .live, .ready: s.activity = .idle
        case .noPrinter: s = PrinterStatus(connection: .noPrinter, isDebug: true)
        case .notConnected: s = PrinterStatus(connection: .offline, isDebug: true)
        case .connecting: s = PrinterStatus(connection: .connecting, isDebug: true)
        case .printing: s.activity = .printing
        case .paused: s.activity = .paused
        case .warning: s.activity = .printing; s.alerts = [low]
        case .error: s.activity = .printing; s.alerts = [release]
        case .manyAlerts: s.activity = .printing; s.alerts = [release, low, temperature]
        case .finished:
            s.activity = .finished; s.progress = 1; s.layer = 1450; s.remaining = 0; s.elapsed = 130 * 60
            s.finishedAt = Date().addingTimeInterval(-25 * 60)
        case .failed:
            s.activity = .failed; s.failure = "The printer reported a release error. Check the FEP and the build plate before printing again."
            s.finishedAt = Date().addingTimeInterval(-8 * 60)
        }
        s.alerts.removeAll { dismissed.contains($0.id) }
        return s
    }
}
