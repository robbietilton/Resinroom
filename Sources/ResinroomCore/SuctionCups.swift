import Foundation
import simd

/// Finds pockets that would pull like a suction cup. Each layer forms against the film, so a void enclosed by
/// the layer, with solid behind it, holds resin against the film with nowhere for pressure to equalize.
/// A void with any path to the outside through the layers already printed is vented.
/// A geometric check at the analysis pitch: vents narrower than a sample can be missed.
enum SuctionCups {
    struct Cup { var point: SIMD3<Double>, peakArea: Double, height: Double, volume: Double }
    /// Smaller pockets rarely matter: a shallow dish in a surface seals against the film for a few layers, then opens,
    /// and barely pulls. A pocket must stay sealed this deep (mm) and hold this much resin (mm³). Provisional until
    /// test prints.
    static let minimumArea = 10.0, minimumHeight = 2.0, minimumVolume = 100.0
    /// Measured on a grid this fine (mm) where the footprint allows, so thin rims don't swell a pocket's area.
    static let pitch = 0.25
    /// A void persists over many layers, so sampling every quarter millimetre finds it at much lower cost.
    static let sampleStep = 0.25

    static func find(slicer: MeshSlicer, grid: SupportAnalysisGrid, thickness: Double, count: Int,
                     isCancelled: @Sendable () -> Bool) throws -> [Cup] {
        struct Pocket { var start, end, peak: Double; var point: SIMD3<Double>; var volume = 0.0; var merged = false }
        let stride = max(1,Int((sampleStep/thickness).rounded())), layers = Array(Swift.stride(from: 0,to: count,by: stride))
        var pockets: [Pocket] = []
        var previous = [Int32](repeating: 0,count: grid.width*grid.height), previousOpen: [Bool] = [], previousPocket: [Int?] = []
        var first = true
        for batch in Parallel.ranges(count: layers.count,size: 16) {
            if isCancelled() || Task.isCancelled { throw CancellationError() }
            let frames = try Parallel.map(count: batch.count) { offset -> (labels: [Int32],regions: [SupportAnalysisGrid.Component]) in
                let z = (Double(layers[batch.lowerBound+offset])+0.5)*thickness
                let solid = grid.mask(segments: slicer.segments(at: z))
                return try grid.voidComponents(solid,isCancelled: isCancelled)
            }
            for (offset,frame) in frames.enumerated() {
                let z = (Double(layers[batch.lowerBound+offset])+0.5)*thickness
                var open = [Bool](repeating: true,count: frame.regions.count), owner = [Int?](repeating: nil,count: frame.regions.count)
                var touched = [Bool](repeating: false,count: previousOpen.count)
                // Every region in `frame.regions` is strictly interior (border-connected air has label 1).
                if !first {
                    for (i,void) in frame.regions.enumerated() {
                        // Each enclosed void below is noted once; touching border-open air (label 1) or an open void vents it.
                        var below: [Int] = []
                        var vented = false
                        for pixel in void.pixels {
                            let label = previous[pixel]
                            if label == 1 { vented = true; break }
                            if label >= 2 {
                                let idx = Int(label) - 2
                                if previousOpen[idx] { vented = true; break }
                                if !touched[idx] { touched[idx] = true; below.append(idx) }
                            }
                        }
                        for idx in below { touched[idx] = false }
                        if vented { continue }
                        open[i] = false
                        let area = Double(void.pixels.count)*grid.pitch*grid.pitch
                        let inherited = below.compactMap { previousPocket[$0] }.sorted()
                        let pixel = void.pixels[void.pixels.count/2], p = grid.point(pixel%grid.width,pixel/grid.width)
                        let index: Int
                        if let keep = inherited.first {
                            index = keep
                            for other in inherited.dropFirst() where other != keep {
                                pockets[keep].start = min(pockets[keep].start,pockets[other].start)
                                pockets[keep].peak = max(pockets[keep].peak,pockets[other].peak)
                                pockets[keep].volume += pockets[other].volume
                                pockets[other].merged = true
                            }
                        } else {
                            index = pockets.count
                            pockets.append(Pocket(start: z,end: z,peak: 0,point: SIMD3(p.x,p.y,z)))
                        }
                        pockets[index].end = z
                        pockets[index].volume += area*Double(stride)*thickness
                        if area > pockets[index].peak { pockets[index].peak = area; pockets[index].point = SIMD3(p.x,p.y,z) }
                        owner[i] = index
                    }
                }
                previous = frame.labels; previousOpen = open; previousPocket = owner; first = false
            }
        }
        return pockets.filter { !$0.merged && $0.peak >= minimumArea && $0.volume >= minimumVolume
                                && $0.end-$0.start+Double(stride)*thickness >= minimumHeight }
            .map { Cup(point: $0.point,peakArea: $0.peak,height: $0.end-$0.start,volume: $0.volume) }
    }
}
