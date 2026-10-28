// Graceful application lifecycle control only; no UI automation or force-quit.
import AppKit

let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.robbietilton.Resinroom")
for app in apps where !app.isTerminated {
    guard app.terminate() else {
        fputs("Resinroom declined the quit request. Finish any active operation, then retry.\n", stderr)
        exit(1)
    }
}
let deadline = Date().addingTimeInterval(20)
while apps.contains(where: { !$0.isTerminated }) && Date() < deadline {
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
}
guard apps.allSatisfy(\.isTerminated) else {
    fputs("Resinroom is still open. Save or discard changes in its quit dialog, then retry. No force-quit was performed.\n", stderr)
    exit(1)
}
print("Resinroom stopped gracefully.")
