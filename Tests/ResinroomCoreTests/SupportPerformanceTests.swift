import XCTest
import Foundation
@testable import ResinroomCore

/// Opt-in, optimized end-to-end benchmark. Each cold run gets a fresh object identity;
/// an immediate repeat measures the memoized path. Import and mesh construction are excluded.
final class SupportPerformanceTests: XCTestCase {
    func testSupportGenerationBenchmark() throws {
        guard ProcessInfo.processInfo.environment["RESINROOM_SUPPORT_BENCHMARK"] == "1" else {
            throw XCTSkip("Set RESINROOM_SUPPORT_BENCHMARK=1 and run in release mode")
        }
        var fixtures: [(String, Mesh)] = [("block", Mesh.calibrationBlock())]
        if let path = ProcessInfo.processInfo.environment["RESINROOM_SUPPORT_MODEL"] {
            fixtures.append(("case", try MeshImporter.load(url: URL(fileURLWithPath: path), unit: .millimeters)))
        }
        for (name, mesh) in fixtures {
            for structure in [SLASupports.Settings.Structure.classic, .lattice] {
                for run in 0..<3 {
                    var object = SceneObject(name: name, mesh: mesh)
                    object.transform.rotation = [30, 15, 0]
                    object.dropToPlate()
                    object.centerOnPlate()
                    var settings = SLASupports.Settings()
                    settings.structure = structure
                    let start = Date()
                    let plan = try SLASupports.plan([object], settings: settings, thickness: 0.05)
                    let cold = Date().timeIntervalSince(start)
                    if run == 0, let d = plan.diagnostics, d.unresolvedStarts > 0 {
                        print("SUPPORT_BENCH_ISSUES \(name) \(structure) \(d.unresolvedPoints)")
                    }
                    let cachedStart = Date()
                    _ = try SLASupports.plan([object], settings: settings, thickness: 0.05)
                    let cached = Date().timeIntervalSince(cachedStart)
                    print("SUPPORT_BENCH \(name) \(structure) run=\(run) cold=\(cold) cached=\(cached) contacts=\(plan.pillars.count) trunks=\(plan.trunks.count) braces=\(plan.braces.count) starts=\(plan.diagnostics?.unresolvedStarts ?? -1) gaps=\(plan.diagnostics?.unresolvedSurfaceRegions ?? -1)")
                }
            }
        }
    }
}
