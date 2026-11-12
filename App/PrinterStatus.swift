import AppKit
import UserNotifications
import Combine
import ResinroomCore

/// What the printer is doing, in the terms the header shows: the Send button turns into this while there's a print
/// to watch, and its popover shows the details.
struct PrinterStatus: Equatable {
    /// `sending`: the plate is uploading to the printer, then waiting for it to start.
    enum Activity: Equatable { case idle, sending, printing, paused, finished, failed }
    /// No "connecting": the app is always trying in the background, so anything short of connected is offline.
    enum Connection: Equatable { case noPrinter, offline, online }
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
    /// While sending: how much of the file has gone, in bytes.
    var sentBytes: Int64?
    var totalBytes: Int64?
    /// Sent and started, or printing but still before the first layer: the printer is checking itself.
    var starting = false
    /// While starting: which check is running, like "Checking for leftover resin · 3 of 5", or "Warming the resin"
    /// (also after a resume).
    var checkProgress: String?
    /// During Z bottom compensation: the printer's "cp" layer, while its normal layer count waits at 0.
    var compensationLayer: Int?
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
        case noPrinterNoResin = "No printer, no resin"
        case offline = "Offline"
        case offlineBlocked = "Offline, no Local Network"
        case ready = "Ready"
        case sending = "Sending"
        case starting = "Starting"
        case printing = "Printing"
        case paused = "Paused"
        case warning = "Printing, warning"
        case error = "Printing, error"
        case manyAlerts = "Printing, 3 alerts"
        case finished = "Finished"
        case failed = "Failed"
        var id: String { rawValue }
        /// What the printer selector shows for this state, when it isn't the real one.
        var selectorName: String? {
            switch self {
            case .live: nil
            case .noPrinter, .noPrinterNoResin: "Add printer"
            default: "Photon P1"
            }
        }
    }

    @Published var debug: DebugState = .live
    /// Set when a connection the user asked for was refused by macOS (Local Network privacy): the viewport shows how
    /// to fix it. A new value shows it again.
    @Published var localNetworkHelp: UUID?
    /// A print that ended and hasn't been acknowledged with Done yet. Kept across relaunches for its printer.
    @Published private(set) var outcome: PrinterStatus? { didSet { saveOutcome() } }

    private let link: PrinterLink
    private let store: () -> PrinterConfig?
    private var watching: AnyCancellable?
    /// The print being followed. Saved, so a print that ends while the app is quit or the Mac sleeps still shows
    /// Finished when the printer is next seen idle.
    private var active: (identity: String, status: PrinterStatus, started: Date)? { didSet { saveActive() } }
    private let seenKey = "printers.seenOutcomes", outcomeKey = "printers.unseenOutcome", activeKey = "printers.followedPrint"

    init(link: PrinterLink, selected: @escaping () -> PrinterConfig?) {
        self.link = link; self.store = selected
        if let saved = loadOutcome() { outcome = saved } // Never write "none" over a saved one at startup.
        if let followed = loadActive() { active = followed }
        watching = link.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
            DispatchQueue.main.async { self?.track() }
        }
    }

    var status: PrinterStatus {
        if debug != .live { return Self.sample(debug) }
        var status = PrinterStatus()
        status.connection = store() == nil ? .noPrinter
            : link.phase == .online ? .online : .offline
        if let sending = link.sending {
            status.activity = .sending; status.jobName = sending.name; status.starting = sending.started
            if sending.started { status.checkProgress = PrinterJob.preprintProgress(link.preprintChecks, state: link.job.state) }
            status.sentBytes = sending.sent; status.totalBytes = sending.total
            status.progress = sending.total > 0 ? Double(sending.sent) / Double(sending.total) : 0
            let elapsed = Date().timeIntervalSince(sending.began)
            if !sending.started, sending.sent > 0, elapsed > 1 { status.remaining = elapsed * Double(sending.total - sending.sent) / Double(sending.sent) }
            return status
        }
        if let outcome { return merged(outcome, connection: status.connection) }
        guard status.connection == .online else { return status }
        let job = link.job
        guard job.isPrinting || job.isPaused else { return status }
        status = Self.describe(job, connection: .online)
        if status.starting || job.state == "preheating" { status.checkProgress = PrinterJob.preprintProgress(link.preprintChecks, state: job.state) }
        // Only the printer's own warnings since this print was picked up: not the connection's "can't reach it"
        // from before it connected, which used to flash the header yellow for a moment on connecting.
        guard let since = active?.started else { return status }
        status.alerts = link.notices.filter { $0.warning && $0.aboutPrint && $0.date >= since && ($0.expires ?? .distantFuture) > Date() }
            .map { PrinterStatus.Alert(id: $0.id.uuidString, title: $0.message) }
        return status
    }

    /// Done in the popover acknowledges a finished or failed print, as does sending the next one. Just opening the
    /// popover doesn't, and the printer can't tell us when OK is tapped on its screen (it reports free the moment a
    /// print completes).
    func markSeen() {
        if debug == .finished || debug == .failed { return }
        guard let outcome else { return }
        var seen = UserDefaults.standard.stringArray(forKey: seenKey) ?? []
        if let id = outcome.jobID { seen.append(id); UserDefaults.standard.set(Array(seen.suffix(50)), forKey: seenKey) }
        self.outcome = nil
    }


    private func merged(_ outcome: PrinterStatus, connection: PrinterStatus.Connection) -> PrinterStatus {
        var status = outcome; status.connection = connection; return status
    }

    /// Follows the job: while it runs, remember it; when it stops, decide whether it finished or failed.
    private func track() {
        guard link.phase == .online else { return }
        let job = link.job
        if job.isPrinting || job.isPaused, let identity = job.identity {
            if active?.identity != identity { active = (identity, Self.describe(job, connection: .online), Date()) }
            else { active?.status = Self.describe(job, connection: .online) }
            return
        }
        let state = job.state
        let stopped = ["stop", "cancel"].contains(where: state.contains)
        let ended = ["finish", "complete", "done", "fail", "error"].contains(where: state.contains) || stopped
        let idle = ["free", "idle"].contains(link.workState ?? "")
        // Just reconnected and the printer hasn't said what it's doing yet: keep following the print.
        if active != nil, !ended, !idle { return }
        let seen = Set(UserDefaults.standard.stringArray(forKey: seenKey) ?? [])
        // A print that ended while the app was closed shows up here too, as long as it hasn't been seen.
        if let previous = active?.status ?? (job.name.map { Self.describe(job, connection: .online, name: $0) }),
           let id = previous.jobID, !seen.contains(id), outcome == nil {
            if ["fail", "error"].contains(where: state.contains) {
                var failed = previous; failed.activity = .failed; failed.finishedAt = Date()
                outcome = failed; PrintNotifications.post(failed, printer: store()?.name)
            } else if ["finish", "complete", "done"].contains(where: state.contains) || (previous.progress ?? 0) >= 0.99
                        || (idle && !stopped && active != nil) {
                // The last case: it ended while the app was quit or the Mac slept, and the printer keeps no record of
                // how. Most prints finish, and you'll see the part at the printer anyway, so it's shown as Finished.
                var finished = previous; finished.activity = .finished; finished.finishedAt = Date()
                if !["finish", "complete", "done"].contains(where: state.contains), (previous.progress ?? 0) < 0.99 {
                    // How long it took and when it ended aren't known, so neither the popover nor the notification says.
                    finished.elapsed = nil; finished.finishedAt = nil
                    finished.layer = previous.totalLayers ?? previous.layer
                }
                finished.progress = 1
                outcome = finished; PrintNotifications.post(finished, printer: store()?.name)
            }
        }
        active = nil
    }

    /// The followed print, saved with its printer.
    private struct SavedActive: Codable {
        let printer: UUID, identity: String, jobName: String?, progress: Double?, elapsed: Double?, remaining: Double?
        let layer: Int?, totalLayers: Int?
    }
    private func saveActive() {
        guard let active, let printer = store()?.id else { UserDefaults.standard.removeObject(forKey: activeKey); return }
        let s = active.status
        let saved = SavedActive(printer: printer, identity: active.identity, jobName: s.jobName, progress: s.progress,
                                elapsed: s.elapsed, remaining: s.remaining, layer: s.layer, totalLayers: s.totalLayers)
        UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: activeKey)
    }
    private func loadActive() -> (identity: String, status: PrinterStatus, started: Date)? {
        guard let data = UserDefaults.standard.data(forKey: activeKey),
              let saved = try? JSONDecoder().decode(SavedActive.self, from: data), saved.printer == store()?.id else { return nil }
        let status = PrinterStatus(connection: .offline, activity: .printing, jobName: saved.jobName, jobID: saved.identity,
                                   progress: saved.progress, remaining: saved.remaining, elapsed: saved.elapsed,
                                   layer: saved.layer, totalLayers: saved.totalLayers)
        return (saved.identity, status, Date())
    }

    /// The unacknowledged result, saved with the printer it belongs to.
    private struct SavedOutcome: Codable {
        let printer: UUID, failed: Bool, jobName: String?, jobID: String?, finishedAt: Date?
        let elapsed: Double?, layer: Int?, totalLayers: Int?, failure: String?
    }
    private func saveOutcome() {
        guard let outcome, let printer = store()?.id else { UserDefaults.standard.removeObject(forKey: outcomeKey); return }
        let saved = SavedOutcome(printer: printer, failed: outcome.activity == .failed, jobName: outcome.jobName, jobID: outcome.jobID,
                                 finishedAt: outcome.finishedAt, elapsed: outcome.elapsed, layer: outcome.layer,
                                 totalLayers: outcome.totalLayers, failure: outcome.failure)
        UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: outcomeKey)
    }
    private func loadOutcome() -> PrinterStatus? {
        guard let data = UserDefaults.standard.data(forKey: outcomeKey),
              let saved = try? JSONDecoder().decode(SavedOutcome.self, from: data), saved.printer == store()?.id else { return nil }
        var status = PrinterStatus(activity: saved.failed ? .failed : .finished, jobName: saved.jobName, jobID: saved.jobID,
                                   progress: saved.failed ? nil : 1, elapsed: saved.elapsed, layer: saved.layer,
                                   totalLayers: saved.totalLayers, finishedAt: saved.finishedAt, failure: saved.failure)
        status.connection = .offline
        return status
    }

    private static func describe(_ job: PrinterJob, connection: PrinterStatus.Connection, name: String? = nil) -> PrinterStatus {
        var status = PrinterStatus(connection: connection, activity: job.isPaused ? .paused : .printing, jobName: name ?? job.name, jobID: job.identity,
                      progress: job.progress, remaining: job.remaining, elapsed: job.elapsed,
                      layer: job.currentLayer, totalLayers: job.totalLayers)
        status.starting = job.isStarting
        status.compensationLayer = job.compensationLayer
        return status
    }

    private static func sample(_ state: DebugState) -> PrinterStatus {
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
        case .noPrinter, .noPrinterNoResin: s = PrinterStatus(connection: .noPrinter, isDebug: true)
        case .offline, .offlineBlocked: s = PrinterStatus(connection: .offline, isDebug: true)
        case .sending:
            s.activity = .sending; s.progress = 0.45; s.sentBytes = 12_400_000; s.totalBytes = 27_600_000
            s.layer = nil; s.elapsed = nil; s.remaining = 9
        case .printing: s.activity = .printing
        case .starting: s.activity = .printing; s.starting = true; s.progress = 0; s.layer = 0; s.remaining = nil; s.elapsed = 0
            s.checkProgress = "Checking for leftover resin · 3 of 5"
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
        return s
    }
}

/// "Print finished" or "Print failed" from macOS, over whatever is in front, so a result is noticed away from the
/// header. Permission is asked when the first print is sent.
@MainActor
enum PrintNotifications {
    /// Shows the banner even while Resinroom is the front app.
    private final class Presenter: NSObject, UNUserNotificationCenterDelegate {
        nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
            done([.banner, .sound, .list])
        }
    }
    private static let presenter = Presenter()

    static func requestPermission() {
        let center = UNUserNotificationCenter.current()
        center.delegate = presenter
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func post(_ outcome: PrinterStatus, printer: String?) {
        let center = UNUserNotificationCenter.current()
        center.delegate = presenter
        let content = UNMutableNotificationContent()
        let failed = outcome.activity == .failed
        content.title = failed ? "Print failed" : "Print finished"
        var lines = [[outcome.jobName, printer.map { "on \($0)" }].compactMap { $0 }.joined(separator: " ")]
        if failed, let layer = outcome.layer { lines.append("Stopped at layer \(layer.formatted())" + (outcome.totalLayers.map { " of \($0.formatted())" } ?? "")) }
        else if let elapsed = outcome.elapsed, elapsed > 0 { lines.append("Took \(PrinterStatusPopover.duration(elapsed))") }
        content.body = lines.filter { !$0.isEmpty }.joined(separator: ". ")
        content.sound = .default
        center.add(UNNotificationRequest(identifier: "print-\(outcome.jobID ?? UUID().uuidString)", content: content, trigger: nil))
    }
}
