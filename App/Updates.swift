import Foundation
import Combine
import Sparkle

/// Software updates through Sparkle, the same as Compositor's: the feed is appcast.xml on main (SUFeedURL in
/// Info.plist), each update is signed with the key whose public half is SUPublicEDKey, and an update found is
/// offered in UpdateDriver's alert with what's new listed under it. scripts/release.sh and publish.sh make them.
@MainActor
final class Updates: ObservableObject {
    static let shared = Updates()

    /// True while a check the user asked for is running. Sparkle's own quiet checks don't count, nor does the moment
    /// before it starts: Check for Updates stays available through those, and `check` waits for them.
    @Published private(set) var checking = false
    /// Asked for during a quiet check, to run as soon as that's done.
    private var waiting = false
    private var ready: AnyCancellable?
    private let driver = UpdateDriver()
    private let delegate = UpdaterDelegate()
    private var updater: SPUUpdater?

    /// Test and helper launches never check: an update alert would stop them.
    private var active: Bool { !CommandLine.arguments.dropFirst().contains { $0.hasPrefix("--") } }

    /// Started a moment after launch, so a first-run prompt never holds up the workspace.
    func start() {
        guard active, updater == nil else { return }
        let u = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: delegate)
        driver.updater = u
        do { try u.start() } catch { NSLog("Sparkle didn't start: \(error)"); return }
        updater = u
        // Straight from Sparkle, on the main thread. Going through the run loop would hold changes back while a menu is open.
        ready = u.publisher(for: \.canCheckForUpdates).sink { [weak self] can in
            MainActor.assumeIsolated { if can { self?.becameReady() } }
        }
        #if DEBUG
        // Trying an update against a local feed: check straight away.
        if UserDefaults.standard.string(forKey: "UpdateFeedURL") != nil { u.checkForUpdates() }
        #endif
    }

    func check() {
        start()
        guard let updater, !checking else { return }
        checking = true
        guard updater.canCheckForUpdates else { waiting = true; return }
        updater.checkForUpdates()
        // With an update already on screen this only brings it forward, and no check follows.
        if updater.canCheckForUpdates { checking = false }
    }

    private func becameReady() {
        guard checking else { return }
        checking = false
        guard waiting else { return }
        waiting = false
        // Once Sparkle has finished putting the last check away.
        DispatchQueue.main.async { self.check() }
    }

    var automatic: Bool {
        get { updater?.automaticallyChecksForUpdates ?? false }
        set { objectWillChange.send(); updater?.automaticallyChecksForUpdates = newValue }
    }

    var lastCheck: Date? { updater?.lastUpdateCheckDate }
    var running: Bool { updater != nil }
}
