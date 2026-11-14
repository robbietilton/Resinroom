import XCTest
import simd
@testable import ResinroomCore

final class AutoPreparerTests: XCTestCase {
    private let settings = SLASupports.Settings(preset: .medium)
    func testPreparesWholePlateWithSupportClearanceAndPreservesModels() throws {
        let original = (0..<3).map { i -> SceneObject in
            var object = SceneObject(name: "Part \(i)",mesh: .calibrationBlock())
            object.transform.position = [Float(i)*500,-700,-50]
            if i == 1 { object.transform = object.transform.scaled(by: SIMD3<Float>(1.2,0.8,1),about: .zero) }
            return object
        }
        let result = try AutoPreparer.prepare(original,settings: settings)
        XCTAssertEqual(result.objects.map(\.id),original.map(\.id))
        XCTAssertEqual(result.objects.map { $0.mesh.id },original.map { $0.mesh.id })
        XCTAssertFalse(result.supports.pillars.isEmpty)
        let radius = Float(result.supports.settings.padRadius)
        for (i,object) in result.objects.enumerated() {
            let b = object.worldBounds
            XCTAssertTrue(BuildPlate.contains(b))
            XCTAssertEqual(b.minimum.z,0,accuracy: 1e-3)
            XCTAssertLessThanOrEqual(b.maximum.z+Float(result.supports.lift),BuildPlate.size.z+1e-3)
            XCTAssertGreaterThanOrEqual(b.minimum.x,-BuildPlate.size.x/2+3+radius-1e-3)
            XCTAssertGreaterThanOrEqual(b.minimum.y,-BuildPlate.size.y/2+3+radius-1e-3)
            XCTAssertLessThanOrEqual(b.maximum.x,BuildPlate.size.x/2-3-radius+1e-3)
            XCTAssertLessThanOrEqual(b.maximum.y,BuildPlate.size.y/2-3-radius+1e-3)
            // Arbitrary source-space distances stay unchanged: orient/translate, never resize.
            let a = SIMD4<Float>(1,2,3,1), c = SIMD4<Float>(4,6,8,1)
            XCTAssertEqual(simd_length(object.transform.matrix*a-object.transform.matrix*c),
                           simd_length(original[i].transform.matrix*a-original[i].transform.matrix*c),accuracy: 1e-3)
            for j in result.objects.indices where j > i {
                let other = result.objects[j].worldBounds, gap = 5+2*radius-1e-3
                XCTAssertTrue(b.maximum.x+gap <= other.minimum.x || other.maximum.x+gap <= b.minimum.x ||
                              b.maximum.y+gap <= other.minimum.y || other.maximum.y+gap <= b.minimum.y)
            }
        }
        for pillar in result.supports.pillars where !pillar.onPart {
            XCTAssertLessThanOrEqual(abs(pillar.x)+Double(radius),Double(BuildPlate.size.x/2)+1e-3)
            XCTAssertLessThanOrEqual(abs(pillar.y)+Double(radius),Double(BuildPlate.size.y/2)+1e-3)
        }
    }
    func testOrientationIsTiltedRatherThanJustArrangedAndIsDeterministic() throws {
        let object = SceneObject(name: "Block",mesh: .calibrationBlock())
        let first = try AutoPreparer.prepare([object],settings: settings)
        let second = try AutoPreparer.prepare([object],settings: settings)
        XCTAssertEqual(first.objects.map(\.transform),second.objects.map(\.transform))
        XCTAssertEqual(first.supports.pillars,second.supports.pillars)
        let up = first.objects[0].transform.orientation.act(SIMD3<Float>(0,0,1))
        XCTAssertLessThan(abs(up.z),0.99)
        XCTAssertGreaterThan(abs(up.z),0.01)
        XCTAssertNotNil(try first.supports.mesh())
    }
    func testNoFitDoesNotResizeOrMutateInput() {
        var large = SceneObject(name: "Huge",mesh: .calibrationBlock()); large.transform.scale = 100
        let transform = large.transform
        XCTAssertThrowsError(try AutoPreparer.prepare([large],settings: settings))
        XCTAssertEqual(large.transform,transform)
    }
    func testACubeIsTiltedSoItsFaceDoesNotStartAllAtOnce() throws {
        let block = Mesh.calibrationBlock()
        let mesh = try Mesh(positions: block.positions.map { SIMD3($0.x,$0.y*1.5,$0.z*0.75) },indices: block.indices)
        var cube = SceneObject(name: "Cube",mesh: mesh); cube.centerOnPlate(); cube.dropToPlate()
        for preset in SLASupports.Settings.Preset.allCases {
            let plan = try AutoPreparer.prepare([cube],settings: .init(preset: preset)).supports
            XCTAssertLessThanOrEqual(try XCTUnwrap(plan.diagnostics).largestFlatStep,SupportReport.largeFlatLayer,preset.rawValue)
            XCTAssertEqual(plan.diagnostics?.unresolvedSurfaceRegions,0,preset.rawValue)
        }
    }
    func testSupportLiftIsIncludedInFitCheck() throws {
        // Bare 112×112×225 fits, but the 5.5 mm support lift makes it too tall.
        // Its nearly full-depth footprint also prevents our tilted alternatives from fitting.
        let block = Mesh.calibrationBlock()
        let mesh = try Mesh(positions: block.positions.map { SIMD3($0.x*(112/30),$0.y*(112/20),$0.z*(225/40)) },indices: block.indices)
        let object = SceneObject(name: "Tall block",mesh: mesh)
        XCTAssertTrue(BuildPlate.contains(object.worldBounds))
        var lowLift = settings; lowLift.elevation = 0.5; lowLift.padThickness = 0.3
        XCTAssertNoThrow(try AutoPreparer.prepare([object],settings: lowLift))
        XCTAssertThrowsError(try AutoPreparer.prepare([object],settings: settings))
    }
    func testCancellationDuringOrientationAndPackingFailureLeaveInputUnchanged() throws {
        final class Flag: @unchecked Sendable {
            private let lock = NSLock()
            private var value = false
            func cancel() { lock.lock(); value = true; lock.unlock() }
            var cancelled: Bool { lock.lock(); defer { lock.unlock() }; return value }
        }
        let object = SceneObject(name: "Block",mesh: .calibrationBlock()), flag = Flag()
        XCTAssertThrowsError(try AutoPreparer.prepare([object],settings: settings,isCancelled: { flag.cancelled },progress: { _ in flag.cancel() })) {
            XCTAssertTrue($0 is CancellationError)
        }
        let plate = (0..<40).map { SceneObject(name: "Part \($0)",mesh: object.mesh) }
        let before = plate.map(\.transform)
        XCTAssertThrowsError(try AutoPreparer.prepare(plate,settings: settings))
        XCTAssertEqual(plate.map(\.transform),before)
    }
    func testInvalidSettingsAndCancellationLeavePlateUntouched() {
        let objects = [SceneObject(name: "Block",mesh: .calibrationBlock())]
        var invalid = settings; invalid.spacing = 0
        XCTAssertThrowsError(try AutoPreparer.prepare(objects,settings: invalid))
        XCTAssertThrowsError(try AutoPreparer.prepare([],settings: settings))
        XCTAssertThrowsError(try AutoPreparer.prepare(objects,settings: settings,thickness: .nan))
        XCTAssertThrowsError(try AutoPreparer.prepare(objects,settings: settings,isCancelled: { true })) { error in
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertEqual(objects[0].transform,Transform())
    }
    func testCaseSizedPartGetsInclinedOrientationAndStrongerSupportsThanSparseInput() throws {
        var object = SceneObject(name:"Case-sized plate",mesh:.calibrationBlock())
        object.transform = object.transform.scaled(by:SIMD3<Float>(150/30,74/20,20/40),about:.zero)
        var sparse = SLASupports.Settings(preset:.light)
        sparse.spacing = 10; sparse.tipRadius = 0.05; sparse.pillarRadius = 0.2
        sparse.braceRadius = 0.1; sparse.bracing = false
        let result = try AutoPreparer.prepare([object],settings:sparse)
        let settings = result.supports.settings
        XCTAssertLessThanOrEqual(settings.spacing,3)
        XCTAssertEqual(settings.tipRadius,0.175)
        XCTAssertEqual(settings.pillarRadius,0.75)
        XCTAssertTrue(result.supports.pillars.contains { $0.role == .anchor && $0.tipRadius == settings.tipRadius*AdaptiveSupportPlanner.startTipScale })
        XCTAssertTrue(settings.bracing)
        let b = result.objects[0].worldBounds
        XCTAssertLessThan(b.size.z,110,"Do not stand a shallow case nearly upright merely to minimize projected area")
        XCTAssertGreaterThan(b.size.z,25,"Do not leave a broad case flat")
        let comparison = try SLASupports.plan(result.objects,settings:sparse,thickness:0.05)
        XCTAssertGreaterThan(try XCTUnwrap(result.supports.diagnostics?.contactArea),try XCTUnwrap(comparison.diagnostics?.contactArea))
    }

    func testTwoCaseSizedPartsRetainCompactOrientationAlternatives() throws {
        let block=Mesh.calibrationBlock()
        let mesh=try Mesh(positions:block.positions.map { SIMD3($0.x*5,$0.y*3.7,$0.z*0.5) },indices:block.indices)
        let objects=[SceneObject(name:"Case",mesh:mesh),SceneObject(name:"Copy",mesh:mesh)]
        let result=try AutoPreparer.prepare(objects,settings:settings)
        XCTAssertEqual(result.objects.map(\.id),objects.map(\.id))
        XCTAssertFalse(result.supports.pillars.isEmpty)
        for o in result.objects {
            XCTAssertTrue(BuildPlate.contains(o.worldBounds))
            XCTAssertEqual(o.transform.scale,1)
            XCTAssertLessThanOrEqual(o.worldBounds.maximum.z+Float(result.supports.lift),BuildPlate.size.z)
        }
    }

}
