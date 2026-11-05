import Foundation
import simd

/// Independent combined model/support layer-connectivity pass at the declared analysis pitch.
/// It catches missed starts and proposes bounded repairs; native-resolution Preview/export
/// checks remain separate, and connectivity is not a calibrated strength certificate.
enum AdaptiveSupportValidation {
    struct Issue { var point:SIMD3<Double>; var layer:Int }
    static func inspect(objects:[SceneObject],plan:SLASupports.Plan,thickness:Double,pitch:Double,
                        isCancelled:@Sendable () -> Bool) throws -> [Issue] {
        let slicer=try MeshSlicer(objects:objects)
        let grid=try SupportAnalysisGrid(objects:objects,pitch:pitch,padding:plan.settings.padRadius+pitch)
        guard (slicer.height+plan.lift)/thickness<=20_000 else { throw ModelError.invalid("Adaptive validation exceeds its layer budget.") }
        let count=Int(ceil((slicer.height+plan.lift)/thickness))
        var previous=[UInt8](repeating:0,count:grid.width*grid.height),issues:[Issue]=[]
        // Each layer rasterizes on its own. Only comparing a layer with the one below needs order.
        for batch in Parallel.ranges(count:count,size:32) {
            if isCancelled() || Task.isCancelled { throw CancellationError() }
            let frames=try Parallel.map(count:batch.count) { offset -> (segments:[MeshSlicer.Segment],combined:[UInt8],regions:[SupportAnalysisGrid.Component]) in
                let layer=batch.lowerBound+offset,printZ=(Double(layer)+0.5)*thickness,z=printZ-plan.lift
                let segments=z>0 ? slicer.segments(at:z):[]
                let combined=grid.mask(segments:segments,discs:plan.discs(at:printZ))
                let regions=layer>0 && z>=0 ? try grid.components(combined,isCancelled:isCancelled).regions:[]
                return (segments,combined,regions)
            }
            for (offset,frame) in frames.enumerated() {
                let layer=batch.lowerBound+offset,z=(Double(layer)+0.5)*thickness-plan.lift
                let starts=frame.regions.filter { !$0.pixels.contains(where:{previous[$0]>0}) }
                if !starts.isEmpty {
                    let model=grid.mask(segments:frame.segments)
                    for component in starts {
                        // Ignore raster aliases of rods alone: repairs must touch actual model geometry.
                        if let pixel=component.pixels.first(where:{model[$0]>0}) {
                            let p=grid.point(pixel%grid.width,pixel/grid.width)
                            let issue=Issue(point:SIMD3(p.x,p.y,z),layer:layer)
                            if try !hasFineAttachment(issue,objects:objects,slicer:slicer,plan:plan,thickness:thickness,isCancelled:isCancelled) {
                                issues.append(issue)
                            }
                        }
                    }
                }
                previous=frame.combined
                // Explicitly bounded failure; never silently report a truncated pass as complete.
                if issues.count>512 { throw ModelError.invalid("Adaptive validation found more than512 unsupported starts. Reorient or inspect the mesh.") }
            }
        }
        return issues
    }
    /// Thin tips can disappear between coarse pixel centers. Refine the candidate
    /// neighborhood before treating it as a missing contact. An attachment found
    /// wholly inside this ROI is valid; absence remains unresolved, not suppressed.
    private static func hasFineAttachment(_ issue:Issue,objects:[SceneObject],slicer:MeshSlicer,plan:SLASupports.Plan,
                                          thickness:Double,isCancelled:@Sendable () -> Bool) throws -> Bool {
        let grid=SupportAnalysisGrid(center:SIMD2(issue.point.x,issue.point.y),halfSize:2,pitch:0.05)
        let printZ=(Double(issue.layer)+0.5)*thickness
        let z=printZ-plan.lift
        let model=grid.mask(segments:z>0 ? slicer.segments(at:z):[])
        let current=grid.mask(segments:z>0 ? slicer.segments(at:z):[],discs:plan.discs(at:printZ))
        let previous=grid.mask(segments:z-thickness>0 ? slicer.segments(at:z-thickness):[],discs:plan.discs(at:printZ-thickness))
        let components=try grid.components(current,isCancelled:isCancelled)
        let nearby=components.regions.filter { region in
            region.pixels.contains { pixel in
                model[pixel]>0 && simd_distance(grid.point(pixel%grid.width,pixel/grid.width),SIMD2(issue.point.x,issue.point.y))<0.75
            }
        }
        return !nearby.isEmpty && nearby.allSatisfy { $0.pixels.contains { previous[$0]>0 } }
    }

}
