// Application lifecycle control only; no UI automation.
// `--discard` asks Resinroom to quit without saving (the user's standing preference for rebuild relaunches).
// Builds without that handler are terminated and their recovery snapshot removed, which also discards unsaved work.
import AppKit

let discard = CommandLine.arguments.contains("--discard")
let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.robbietilton.Resinroom")
func wait(_ seconds: TimeInterval) -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    while apps.contains(where: { !$0.isTerminated }) && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
    return apps.allSatisfy(\.isTerminated)
}
guard !apps.isEmpty else { print("Resinroom was not running."); exit(0) }
if discard {
    DistributedNotificationCenter.default().postNotificationName(.init("com.robbietilton.Resinroom.discardAndQuit"), object: nil,
                                                                 userInfo: nil, deliverImmediately: true)
    if !wait(5) {
        for app in apps where !app.isTerminated { app.forceTerminate() } // Older build without the handler.
        guard wait(5) else { fputs("Resinroom did not quit.\n", stderr); exit(1) }
        let recovery = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Resinroom/Recovery/unsaved-plate.resinroom")
        try? FileManager.default.removeItem(at: recovery)
    }
    print("Resinroom closed; unsaved changes discarded.")
    exit(0)
}
for app in apps where !app.isTerminated {
    guard app.terminate() else {
        fputs("Resinroom declined the quit request. Finish any active operation, then retry.\n", stderr)
        exit(1)
    }
}
guard wait(20) else {
    fputs("Resinroom is still open. Save or discard changes in its quit dialog, then retry. No force-quit was performed.\n", stderr)
    exit(1)
}
print("Resinroom stopped gracefully.")
