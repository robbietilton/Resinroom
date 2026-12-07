import Foundation
import simd

/// Independent combined model/support layer-connectivity pass at the declared analysis pitch.
/// It catches missed starts and proposes bounded repairs; native-resolution Preview/export
/// checks remain separate, and connectivity is not a calibrated strength certificate.
enum AdaptiveSupportValidation {
    struct Issue { var point:SIMD3<Double>; var layer:Int }
    /// `starts` are the heights, in the part's own coordinates, where the analysis found a piece of the part beginning with
    /// nothing under it. A piece can only begin unsupported at one of those, so only the layers around them are looked at.
    /// Nil looks at every layer.
    static func inspect(objects:[SceneObject],plan:SLASupports.Plan,thickness:Double,pitch:Double,starts heights:[Double]?=nil,
                        slicer existingSlicer: MeshSlicer? = nil,
                        isCancelled:@Sendable () -> Bool) throws -> [Issue] {
        // Reuse the analysis slicer when available; otherwise keep only triangles near the checked start heights.
        let slicer = try existingSlicer ?? MeshSlicer(objects:objects,sourceLift:0,keeping:heights.map { heights in { _ in
            heights.map { z in z-0.5-2*thickness-0.01...z+0.5+2*thickness+0.01 }
        } })
        let grid=try SupportAnalysisGrid(objects:objects,pitch:pitch,padding:plan.settings.padRadius+pitch)
        guard (slicer.height+plan.lift)/thickness<=20_000 else { throw ModelError.invalid("Adaptive validation exceeds its layer budget.") }
        let count=Int(ceil((slicer.height+plan.lift)/thickness))
        var every=Array(0..<count)
        if let heights {
            // Half a millimetre either side: this pass and the analysis sample the part on grids that don't line up exactly.
            var keep=Set<Int>()
            for z in heights {
                let low=Int(((z-0.5+plan.lift)/thickness).rounded(.down)),high=Int(((z+0.5+plan.lift)/thickness).rounded(.up))
                for layer in max(0,low)...max(0,min(count-1,high)) where layer<count { keep.insert(layer) }
            }
            every=keep.sorted()
        }
        let wanted=every
        @Sendable func frame(_ layer:Int) throws -> (segments:[MeshSlicer.Segment],combined:[UInt8],regions:[SupportAnalysisGrid.Component]) {
            let printZ=(Double(layer)+0.5)*thickness,z=printZ-plan.lift
            let segments=z>0 ? slicer.segments(at:z):[]
            let combined=grid.mask(segments:segments,discs:plan.discs(at:printZ))
            let regions=layer>0 && z>=0 ? try grid.components(combined,isCancelled:isCancelled).regions:[]
            return (segments,combined,regions)
        }
        var previous=[UInt8](repeating:0,count:grid.width*grid.height),issues:[Issue]=[],last = -1
        // Each layer rasterizes on its own. Only comparing a layer with the one below needs order.
        for batch in Parallel.ranges(count:wanted.count,size:32) {
            if isCancelled() || Task.isCancelled { throw CancellationError() }
            let layers=Array(wanted[batch]);let frames=try Parallel.map(count:layers.count) { offset in try frame(layers[offset]) }
            for (offset,current) in frames.enumerated() {
                let layer=wanted[batch.lowerBound+offset],z=(Double(layer)+0.5)*thickness-plan.lift
                // After a gap in the layers looked at, the one below has to be worked out on its own.
                if layer>0 && last != layer-1 { previous=try frame(layer-1).combined }
                let starts=current.regions.filter { !$0.pixels.contains(where:{previous[$0]>0}) }
                if !starts.isEmpty {
                    let model=grid.mask(segments:current.segments)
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
                previous=current.combined;last=layer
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
