// Exercise capture bookkeeping with a fake driver; never hide/move the actual pointer or inject input.
import Foundation
let source = try String(contentsOfFile: "App/MetalViewport.swift",encoding: .utf8)
let start = source.range(of: "// MARK: Relative camera drag")!.upperBound
let end = source.range(of: "// MARK: Camera navigation buttons",range: start..<source.endIndex)!.lowerBound
let helper = String(source[start..<end])
let checks = #"""
MainActor.assumeIsolated {
    var calls: [String] = [], completed: [Bool] = []
    let driver = RelativeMouseDrag.Driver(associate: { connected in calls.append(connected ? "connect" : "disconnect"); return true },
                                         hide: { calls.append("hide") },show: { calls.append("show") })
    let drag = RelativeMouseDrag(driver: driver,observeLifecycle: false)
    precondition(drag.begin(window: nil,completion: { completed.append($0) }))
    precondition(drag.isActive && calls == ["disconnect","hide"])
    precondition(drag.delta(dx: 1,dy: 1) == nil && !drag.hasDragged)
    precondition(drag.delta(dx: 3,dy: 1) == SIMD2<Float>(4,2) && drag.hasDragged)
    var travel = SIMD2<Float>.zero
    for _ in 0..<20_000 { travel += drag.delta(dx: 5,dy: -4)! }
    precondition(travel == SIMD2<Float>(100_000,-80_000),"Relative motion must remain unbounded")
    precondition(drag.delta(dx: .nan,dy: 0) == nil)
    drag.finish(cancelled: false); drag.finish(cancelled: true)
    precondition(calls == ["disconnect","hide","connect","show"] && completed == [false],"Release must reconnect/unhide exactly once")
    precondition(drag.delta(dx: 1,dy: 1) == nil)
    precondition(drag.begin(window: nil,completion: { completed.append($0) }))
    precondition(!drag.hasDragged,"A fresh press must retain click-to-snap semantics")
    drag.finish(cancelled: true)
    precondition(completed == [false,true],"Escape/focus loss should cancel click actions")
    let first = RelativeMouseDrag(driver: driver,observeLifecycle: false)
    let second = RelativeMouseDrag(driver: driver,observeLifecycle: false)
    var firstCancelled = false
    first.begin(window: nil,completion: { firstCancelled = $0 })
    second.begin(window: nil,completion: { _ in })
    precondition(firstCancelled && !first.isActive && second.isActive,"Only one viewport can own capture")
    second.finish(cancelled: true)
    let failure = RelativeMouseDrag(driver: .init(associate: { _ in false },hide: { fatalError("Cannot hide cursor after failed capture") },show: { fatalError("Cannot unhide without a matching hide") }),observeLifecycle: false)
    precondition(!failure.begin(window: nil,completion: { _ in fatalError("Failed capture must not trigger a click action") }))
    precondition(!failure.isActive)
}
print("PASS: relative motion, click threshold, balanced release/cancel, session handoff and failed capture (fake driver only).")
"""#
let file = FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-relative-mouse-check-\(UUID()).swift")
defer { try? FileManager.default.removeItem(at: file) }
try ("import AppKit\nimport simd\n"+helper+checks).write(to: file,atomically: true,encoding: .utf8)
let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/swift")
process.arguments = [file.path]
try process.run(); process.waitUntilExit()
exit(process.terminationStatus)
