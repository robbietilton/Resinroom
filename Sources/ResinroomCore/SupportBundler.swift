import Foundation
import simd

/// Lets nearby tall supports share one trunk: each tip runs from its contact down to a trunk on a hexagonal grid.
/// Fewer shafts means less resin, a smaller pad and easier removal. Contacts don't move, so surface coverage is
/// unaffected. Trunk size, member count and reach are provisional until test prints.
enum SupportBundler {
    /// Below this, a shaft costs little and a straight support is simpler.
    static let minimumHeight = 8.0
    static let maximumMembers = 6
    /// Tips lean at most this far from vertical on the way to a trunk.
    static let lean = 45.0 * .pi/180
    /// How far off square to the surface a tip may arrive.
    static let maximumOffSquare = 60.0 * .pi/180

    static func bundle(_ pillars: [SLASupports.Pillar], keepAlone pinned: [SIMD3<Double>], objects: [SceneObject],
                       settings s: SLASupports.Settings, world: SupportGeometry)
    -> (pillars: [SLASupports.Pillar], trunks: [SLASupports.Pillar]) {
        guard pillars.count >= 2 else { return (pillars,[]) }
        let lift = s.padThickness+s.elevation, down = SIMD3<Double>(0,0,lift)
        // Anchored to the parts, not the plate, so moving them doesn't change the result.
        let bounds = Bounds(points: objects.flatMap { [$0.worldBounds.minimum,$0.worldBounds.maximum] })
        let origin = SIMD2(Double(bounds.minimum.x),Double(bounds.minimum.y)), pitch = s.spacing*2, rowPitch = pitch*sqrt(3)/2
        func center(_ row: Int, _ column: Int) -> SIMD2<Double> {
            origin+SIMD2((Double(column)+(row.isMultiple(of: 2) ? 0:0.5))*pitch,Double(row)*rowPitch)
        }
        func cell(_ p: SIMD2<Double>) -> SIMD2<Int> {
            let nearRow = Int(((p.y-origin.y)/rowPitch).rounded())
            var best = SIMD2(nearRow,0), distance = Double.infinity
            for row in nearRow-1...nearRow+1 {
                let column = Int(((p.x-origin.x)/pitch-(row.isMultiple(of: 2) ? 0:0.5)).rounded())
                let d = simd_distance_squared(center(row,column),p)
                if d < distance { distance = d; best = SIMD2(row,column) }
            }
            return best
        }
        struct Member { var index: Int, junction: SIMD3<Double>, reach: Double }
        var cells: [SIMD2<Int>: [Member]] = [:]
        for (i,p) in pillars.enumerated() where !p.onPart && (p.role == .overhang || p.role == .stabilization) {
            let contact = p.contactPoint, surface = contact-down
            guard contact.z-s.padThickness >= minimumHeight,
                  !pinned.contains(where: { simd_distance($0,surface) < 0.01 }),
                  let normal = world.surfaceNormal(near: surface) else { continue }
            let key = cell(SIMD2(contact.x,contact.y)), axis = center(key.x,key.y)
            let reach = simd_distance(axis,SIMD2(contact.x,contact.y))
            let stem = p.shaftRadius ?? s.pillarRadius, tip = p.tipRadius ?? s.tipRadius, length = max(s.tipLength,stem*3)
            // Lean at the limit, unless the trunk is so close that a shorter drop keeps the tip's full length.
            let drop = max(reach/tan(lean),sqrt(max(0,length*length-reach*reach)))
            let knee = SIMD3(axis.x,axis.y,surface.z-drop)
            let out = simd_normalize(knee-surface)
            guard simd_dot(out,normal) >= cos(maximumOffSquare),knee.z+lift > s.padThickness+minimumHeight/2,
                  AdaptiveSupportPlanner.tipIsClear(from: surface,out: out,length: simd_distance(knee,surface),tip: tip,stem: stem,world: world) else { continue }
            cells[key,default: []].append(Member(index: i,junction: knee+down,reach: reach))
        }
        var result = pillars, trunks: [SLASupports.Pillar] = []
        for key in cells.keys.sorted(by: { ($0.x,$0.y) < ($1.x,$1.y) }) {
            let members = cells[key]!.sorted { ($0.reach,$0.index) < ($1.reach,$1.index) }.prefix(maximumMembers)
            guard members.count >= 2 else { continue }
            let axis = center(key.x,key.y), stem = members.map { pillars[$0.index].shaftRadius ?? s.pillarRadius }.max() ?? s.pillarRadius
            // Scaled by volume rather than area: a thicker column is much stiffer for the resin it uses.
            let radius = min(2,stem*cbrt(Double(members.count)))
            let high = members.map(\.junction.z).max()!+radius*0.5
            let halfX = Double(BuildPlate.size.x/2), halfY = Double(BuildPlate.size.y/2)
            guard abs(axis.x)+s.padRadius <= halfX,abs(axis.y)+s.padRadius <= halfY,
                  world.highestSurface(belowX: axis.x,y: axis.y,z: high-lift,radius: 0) == nil else { continue }
            var trunk = SLASupports.Pillar(x: axis.x,y: axis.y,top: high,bottom: s.padThickness,onPart: false)
            trunk.shaftRadius = radius; trunk.tipRadius = radius; trunk.isTrunk = true
            guard world.isClear(trunk,settings: s,lift: lift,lowerContact: s.padThickness-lift,upperContact: high-lift+s.tipLength) else { continue }
            trunks.append(trunk)
            for member in members {
                var p = pillars[member.index]
                let contact = p.contactPoint, out = simd_normalize(member.junction-contact)
                p.x = axis.x; p.y = axis.y; p.top = member.junction.z; p.bottom = member.junction.z; p.joined = true
                p.contactZ = contact.z
                p.head = .init(knee: member.junction,contact: contact,tip: contact-out*AdaptiveSupportPlanner.leaningTipDepth(at: contact-down,out: out,settings: s,world: world))
                result[member.index] = p
            }
        }
        return (result,trunks)
    }
}
