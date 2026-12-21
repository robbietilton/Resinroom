import Foundation

/// Template-independent layer preview. Uses the same cross-section engine as print export.
/// Raster resolution is reduced for display; layer heights and support geometry are unchanged.
public struct PlateSlice: Sendable {
    public let slicer: MeshSlicer
    public let supports: SLASupports.Plan?
    public let thickness: Double
    public let raster: PlateRaster
    public let count: Int
    public let lift: Double
    /// The bottom correction included in `lift` (see `SupportScene.bottomCorrection`); the layers under it print the
    /// parts' first layer.
    public let correction: Double

    /// `planned`: supports already worked out for these parts (Prepare's, moved with them), used instead of planning again.
    public init(objects: [SceneObject], thickness: Double, supports settings: SLASupports.Settings?,
                planned: SLASupports.Plan? = nil, width: Int = 1664, height: Int = 640,
                isCancelled: @escaping @Sendable () -> Bool = { false }) throws {
        let objects = objects.filter(\.isVisible)
        guard thickness.isFinite, (0.01...0.2).contains(thickness), width > 0, height > 0,
              width <= 4096, height <= 4096 else { throw ModelError.invalid("Invalid preview layer settings.") }
        for object in objects where !BuildPlate.contains(object.worldBounds) {
            throw ModelError.invalid("“\(object.name)” is outside the build volume. Move it onto the plate in Prepare.")
        }
        guard objects.allSatisfy({ SupportScene.settings(for: $0, defaults: settings)?.isValid != false }) else {
            throw ModelError.invalid("Adjust the support settings in Prepare before slicing.")
        }
        correction = SupportScene.bottomCorrection(objects: objects, defaults: settings)
        lift = SupportScene.lift(objects: objects, defaults: settings) + correction
        let displayed = SupportScene.displayObjects(objects, defaults: settings)
        slicer = try AdaptivePlanMemo.shared.slicer(objects: displayed, thickness: thickness)
            ?? MeshSlicer(objects: displayed, sourceLift: lift)
        let supports = try planned ?? SupportScene.plan(objects, defaults: settings, thickness: thickness, isCancelled: isCancelled)
        self.supports = supports
        guard slicer.height + lift <= Double(BuildPlate.size.z) + 0.001 else {
            throw ModelError.invalid("Parts and supports exceed the build height.")
        }
        self.thickness = thickness
        raster = PlateRaster(width: width, height: height, pitchX: Double(BuildPlate.size.x)/Double(width), pitchY: Double(BuildPlate.size.y)/Double(height))
        // A layer samples at its middle, so the top one can land just above the part. Nothing prints there.
        var layers = max(Int(ceil((slicer.height + lift)/thickness)), 1)
        while layers > 1 {
            let z = (Double(layers-1)+0.5)*thickness
            let top = slicer.layer(layers-1, thickness: thickness, raster: raster, antialias: true, lift: lift, discs: supports?.discs(at: z) ?? [], fillsBelow: correction > 0)
            if top.litPixels > 0 { break }
            layers -= 1
        }
        count = layers
    }
    /// One layer of just `region`, as sharp as `maxPixels` across the longer side allows (never finer than the
    /// P1's own pixel). For showing a zoomed slice: the plate-wide `layer` stays coarse for speed.
    public func detail(_ index: Int, region: PlateRect, maxPixels: Int = 2400) throws -> LayerRaster {
        guard (0..<count).contains(index) else { throw ModelError.invalid("Layer is outside the sliced plate.") }
        let w = max(region.x1 - region.x0, 0.1), h = max(region.y1 - region.y0, 0.1)
        let pitch = max(w / Double(maxPixels), h / Double(maxPixels), 0.017)
        let detail = PlateRaster(width: Int((w / pitch).rounded(.up)), height: Int((h / pitch).rounded(.up)),
                                 pitchX: pitch, pitchY: pitch,
                                 centerX: (region.x0 + region.x1) / 2, centerY: (region.y0 + region.y1) / 2)
        let z = (Double(index)+0.5)*thickness
        return slicer.pixels(index, thickness: thickness, raster: detail, lift: lift,
                             discs: supports?.discs(at: z) ?? [], fillsBelow: correction > 0)
    }
    public func layer(_ index: Int) throws -> LayerRaster {
        guard (0..<count).contains(index) else { throw ModelError.invalid("Layer is outside the sliced plate.") }
        let z = (Double(index)+0.5)*thickness
        return slicer.pixels(index, thickness: thickness, raster: raster, lift: lift,
                             discs: supports?.discs(at: z) ?? [], fillsBelow: correction > 0)
    }
    public struct CheckedLayer: Sendable {
        public let raster: LayerRaster, islands: IslandAnalysis, issues: [String], millilitres: Double
    }
    /// How many layers to hand `check` at a time: one for each core, so only a few are in memory.
    public static var checkBatch: Int { min(16, max(1, ProcessInfo.processInfo.activeProcessorCount)) }
    /// Several layers in a row, drawn and checked on every core. `previous` is the result for the layer below the first.
    /// The same as checking them one by one: only a layer over floating specks needs the one below it finished first,
    /// and those few are done again in order.
    public func check(_ layers: Range<Int>, previous: CheckedLayer?) throws -> [CheckedLayer] {
        try Task.checkCancellation()
        let rasters = try Parallel.map(count: layers.count) { try layer(layers.lowerBound + $0) }
        try Task.checkCancellation()
        let below = previous?.raster
        let found = try Parallel.map(count: rasters.count) { k in
            (try IslandAnalysis.inspect(rasters[k], previous: k > 0 ? rasters[k - 1] : below), rasters[k].basicIssues,
             PrintEstimate.millilitres(rasters[k], pitchX: raster.pitchX, pitchY: raster.pitchY, thickness: thickness))
        }
        var result: [CheckedLayer] = [], floating = previous?.islands.floating
        for (k, (islands, issues, volume)) in found.enumerated() {
            try Task.checkCancellation()
            var islands = islands
            if let specks = floating, specks.contains(where: { $0 > 0 }) {
                islands = try IslandAnalysis.inspect(rasters[k], previous: k > 0 ? rasters[k - 1] : below, previousFloating: specks)
            }
            floating = islands.floating
            result.append(CheckedLayer(raster: rasters[k], islands: islands, issues: issues, millilitres: volume))
        }
        return result
    }
}
