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

    public init(objects: [SceneObject], thickness: Double, supports settings: SLASupports.Settings?,
                width: Int = 1664, height: Int = 640,
                isCancelled: @escaping @Sendable () -> Bool = { false }) throws {
        let objects = objects.filter(\.isVisible)
        guard thickness.isFinite, (0.01...0.2).contains(thickness), width > 0, height > 0,
              width <= 4096, height <= 4096 else { throw ModelError.invalid("Invalid preview layer settings.") }
        for object in objects where !BuildPlate.contains(object.worldBounds) {
            throw ModelError.invalid("“\(object.name)” is outside the build volume. Move it onto the plate in Prepare.")
        }
        slicer = try MeshSlicer(objects: objects)
        if let settings {
            guard settings.isValid else { throw ModelError.invalid("Adjust the support settings in Prepare before slicing.") }
            lift = settings.padThickness + settings.elevation
            guard slicer.height + lift <= Double(BuildPlate.size.z) + 0.001 else {
                throw ModelError.invalid("Parts and supports exceed the build height.")
            }
            supports = try SLASupports.plan(objects, settings: settings, thickness: thickness, isCancelled: isCancelled)
        } else { supports = nil; lift = 0 }
        guard slicer.height + lift <= Double(BuildPlate.size.z) + 0.001 else {
            throw ModelError.invalid("Parts and supports exceed the build height.")
        }
        self.thickness = thickness
        raster = PlateRaster(width: width, height: height, pitchX: Double(BuildPlate.size.x)/Double(width), pitchY: Double(BuildPlate.size.y)/Double(height))
        count = max(Int(ceil((slicer.height + lift)/thickness)), 1)
    }
    public func layer(_ index: Int) throws -> LayerRaster {
        guard (0..<count).contains(index) else { throw ModelError.invalid("Layer is outside the sliced plate.") }
        let z = (Double(index)+0.5)*thickness
        let encoded = slicer.layer(index, thickness: thickness, raster: raster, antialias: true,
                                   lift: lift, discs: supports?.discs(at: z) ?? [])
        return try PW0.decode(encoded.image, width: raster.width, height: raster.height)
    }
}
