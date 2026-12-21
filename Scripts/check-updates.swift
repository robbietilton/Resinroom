// Checks when Check for Updates is available, with a stand-in for Sparkle. From the repository root:
//   d=$(mktemp -d); sed '/^import Sparkle/d' App/Updates.swift > $d/Updates.swift; cp Scripts/check-updates.swift $d/main.swift
//   swiftc -swift-version 6 $d/Updates.swift $d/main.swift -o $d/check && $d/check
import Foundation

@MainActor final class UpdateDriver { weak var updater: SPUUpdater? }
final class UpdaterDelegate {}
final class SPUUpdater: NSObject {
    nonisolated(unsafe) static var last: SPUUpdater!
    @objc dynamic var canCheckForUpdates = false
    var automaticallyChecksForUpdates = true, lastUpdateCheckDate: Date?, userChecks = 0, showing = false
    init(hostBundle: Bundle, applicationBundle: Bundle, userDriver: UpdateDriver, delegate: UpdaterDelegate) { super.init(); Self.last = self }
    func start() throws { canCheckForUpdates = true }
    func checkForUpdates() {
        if showing { return }
        precondition(canCheckForUpdates, "Sparkle refuses a check while another runs"); userChecks += 1; canCheckForUpdates = false
    }
}
@MainActor func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
@MainActor func run() {
    let updates = Updates.shared
    precondition(!updates.checking, "Available as soon as the app opens")
    updates.check() // Before the delayed start.
    let sparkle = SPUUpdater.last!
    precondition(sparkle.userChecks == 1 && updates.checking)
    updates.check(); precondition(sparkle.userChecks == 1, "One at a time")
    sparkle.canCheckForUpdates = true; settle()
    precondition(!updates.checking && sparkle.userChecks == 1, "Available again, with no extra check")
    // A quiet check leaves it available, and a click during one runs when it ends.
    sparkle.canCheckForUpdates = false; precondition(!updates.checking)
    updates.check(); precondition(updates.checking && sparkle.userChecks == 1)
    sparkle.canCheckForUpdates = true; settle(); precondition(sparkle.userChecks == 2 && updates.checking)
    sparkle.canCheckForUpdates = true; settle(); precondition(!updates.checking && sparkle.userChecks == 2)
    // An update already on screen is brought forward, and the item stays available.
    sparkle.showing = true; updates.check(); precondition(!updates.checking && sparkle.userChecks == 2)
    print("Check for Updates passed")
}
MainActor.assumeIsolated { run() }
