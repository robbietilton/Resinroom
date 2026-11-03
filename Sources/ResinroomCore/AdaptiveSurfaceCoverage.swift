import Foundation
import simd

/// Bounded geometric reach over sampled downward surfaces, not a strength model.
/// Graph distance prevents a nearby contact across a hole, another shell, or a
/// thin wall from automatically satisfying a surface's attachment requirement.
struct AdaptiveSurfaceCoverage {
    struct Sample {
        var point:SIMD3<Double>
        var normal:SIMD3<Double>
        var patch:Int
        var reach:Double
    }
    struct Cell:Hashable { var patch:Int;var xyz:SIMD3<Int> }
    let samples:[Sample]
    let pitch:Double
    private var cells:[Cell:[Int]] = [:]
    private var neighbors:[[(Int,Double)]]
    private(set) var counts:[Int]
    private var influences:[[Int]] = []
    private var linkCount=0
    private var candidateInfluence:[Int:[Int]]=[:],candidateLinks=0
    init(samples:[Sample],pitch:Double,isCancelled:() -> Bool) throws {
        if isCancelled() || Task.isCancelled {throw CancellationError()}
        guard samples.count<=1_000_000,pitch.isFinite,pitch>0,
              samples.allSatisfy({$0.reach.isFinite && $0.reach>0}) else {throw ModelError.invalid("Invalid adaptive coverage grid.")}
        self.samples=samples;self.pitch=pitch
        counts=Array(repeating:0,count:samples.count)
        neighbors=Array(repeating:[],count:samples.count)
        for (i,s) in samples.enumerated() {
            spatial[SIMD3(Int(floor(s.point.x/pitch)),Int(floor(s.point.y/pitch)),Int(floor(s.point.z/pitch))),default:[]].append(i)
            cells[Cell(patch:s.patch,xyz:SIMD3(Int(floor(s.point.x/pitch)),Int(floor(s.point.y/pitch)),Int(floor(s.point.z/pitch)))),default:[]].append(i)
        }
        for (i,s) in samples.enumerated() {
            if i.isMultiple(of:1024) && (isCancelled() || Task.isCancelled) { throw CancellationError() }
            let cell=SIMD3(Int(floor(s.point.x/pitch)),Int(floor(s.point.y/pitch)),Int(floor(s.point.z/pitch)))
            for x in -2...2 { for y in -2...2 { for z in -2...2 {
                for j in cells[Cell(patch:s.patch,xyz:cell &+ SIMD3(x,y,z))] ?? [] where j>i {
                    let other=samples[j],delta=other.point-s.point,distance=simd_length(delta)
                    guard distance<=pitch*1.6,
                          abs(simd_dot(delta,s.normal))<=pitch*0.45,
                          abs(simd_dot(delta,other.normal))<=pitch*0.45,
                          simd_dot(s.normal,other.normal)>0.5 else { continue }
                    let cost=distance/min(s.reach,other.reach)
                    neighbors[i].append((j,cost));neighbors[j].append((i,cost));linkCount += 2
                }
            } } }
            guard linkCount<=16_000_000 else { throw ModelError.invalid("Adaptive coverage graph exceeds its work budget. Split the model or use larger spacing.") }
        }
    }
    mutating func register(_ point:SIMD3<Double>,sample:Int?=nil,isCancelled:() -> Bool) throws {
        if isCancelled() || Task.isCancelled {throw CancellationError()}
        // Only seed the nearest local surface, never every sheet near a tip.
        let cell=SIMD3(Int(floor(point.x/pitch)),Int(floor(point.y/pitch)),Int(floor(point.z/pitch)))
        var seeds:[(Int,Double)]=[]
        let nearby=samplesNear(cell)
        if let i=sample ?? nearby.min(by:{simd_distance_squared(samples[$0].point,point)<simd_distance_squared(samples[$1].point,point)}),
           simd_distance(samples[i].point,point)<=pitch*1.5 {
            seeds.append((i,simd_distance(samples[i].point,point)/samples[i].reach))
        }
        let influence:[Int]
        if let sample,simd_distance(samples[sample].point,point)<1e-5 {influence=try candidate(sample,isCancelled:isCancelled)}
        else {influence=try reachable(seeds,isCancelled:isCancelled).map(\.0).sorted()}
        linkCount += influence.count
        guard linkCount<=24_000_000 else {throw ModelError.invalid("Adaptive coverage links exceed their work budget. Split the model or use larger spacing.")}
        influences.append(influence)
        for i in influence {counts[i] += 1}
    }
    /// Lazy greedy set cover favors contacts that cover the most remaining
    /// witnesses, rather than marching dense rows across an already served face.
    mutating func fill(isCancelled:() -> Bool,add:(Int) throws -> Bool) throws {
        var queue=MinHeap()
        for i in samples.indices {
            if i.isMultiple(of:128) && (isCancelled() || Task.isCancelled) {throw CancellationError()}
            let influence=try candidate(i,isCancelled:isCancelled)
            let benefit=influence.reduce(0) {$0+(counts[$1]==0 ? 1:0)}
            if benefit>0 {queue.push((-Double(benefit),i))}
        }
        var steps=0
        while let (negative,i)=queue.pop() {
            steps += 1
            if steps.isMultiple(of:128) && (isCancelled() || Task.isCancelled) {throw CancellationError()}
            let influence=candidateInfluence[i]!
            let benefit=influence.reduce(0) {$0+(counts[$1]==0 ? 1:0)}
            if benefit==0 {continue}
            if Double(benefit) < -negative {queue.push((-Double(benefit),i));continue}
            if try add(i) {try register(samples[i].point,sample:i,isCancelled:isCancelled)}
        }
    }
    private mutating func candidate(_ i:Int,isCancelled:() -> Bool) throws -> [Int] {
        if let cached=candidateInfluence[i] {return cached}
        let result=try reachable([(i,0)],isCancelled:isCancelled).map(\.0).sorted()
        candidateLinks += result.count
        guard candidateLinks<=24_000_000 else {throw ModelError.invalid("Adaptive contact optimization exceeds its work budget. Split the model or increase spacing.")}
        candidateInfluence[i]=result
        return result
    }
    func alternatives(for sample:Int,isCancelled:() -> Bool) throws -> [Int] {
        try reachable([(sample,0)],isCancelled:isCancelled).sorted {($0.1,$0.0)<($1.1,$1.0)}.map(\.0)
    }
    private func reachable(_ seeds:[(Int,Double)],isCancelled:() -> Bool) throws -> [(Int,Double)] {
        if isCancelled() || Task.isCancelled {throw CancellationError()}
        var best:[Int:Double]=[:],heap=MinHeap()
        for (i,cost) in seeds where cost<=1 {best[i]=cost;heap.push((cost,i))}
        var steps=0
        while let (cost,i)=heap.pop() {
            if cost>(best[i] ?? .infinity) {continue}
            steps += 1
            if steps.isMultiple(of:1024) && (isCancelled() || Task.isCancelled) {throw CancellationError()}
            for (j,edge) in neighbors[i] {
                let next=cost+edge
                if next<=1 && next<(best[j] ?? .infinity) {best[j]=next;heap.push((next,j))}
            }
        }
        return best.map {($0.key,$0.value)}
    }
    private func samplesNear(_ cell:SIMD3<Int>) -> [Int] {
        // Separate patch lookup index avoids scanning the full surface for each tip.
        var result:[Int]=[]
        for x in -2...2 {for y in -2...2 {for z in -2...2 {
            result += spatial[cell &+ SIMD3(x,y,z)] ?? []
        }}}
        return result
    }
    private var spatial:[SIMD3<Int>:[Int]] = [:]
    mutating func prune(_ pillars:[SLASupports.Pillar],isCancelled:() -> Bool) throws -> [SLASupports.Pillar] {
        precondition(influences.count==pillars.count)
        var keep=Array(repeating:true,count:pillars.count)
        // Starts/stabilizers/reinforcement are deliberately protected. Remove an
        // ordinary point only if every surface witness retains another contact.
        for i in pillars.indices.reversed() where pillars[i].role == .overhang {
            if i.isMultiple(of:1024) && (isCancelled() || Task.isCancelled) {throw CancellationError()}
            if influences[i].allSatisfy({counts[$0]>1}) {
                keep[i]=false
                for j in influences[i] {counts[j] -= 1}
            }
        }
        influences=zip(influences,keep).filter(\.1).map(\.0)
        return zip(pillars,keep).filter(\.1).map(\.0)
    }
    func unresolvedRegions(isCancelled:() -> Bool) throws -> [SIMD3<Double>] {
        var visited=Array(repeating:false,count:samples.count),result:[SIMD3<Double>]=[],steps=0
        for i in samples.indices where counts[i]==0 && !visited[i] {
            if isCancelled() || Task.isCancelled {throw CancellationError()}
            result.append(samples[i].point);visited[i]=true
            var stack=[i]
            while let j=stack.popLast() {
                steps += 1
                if steps.isMultiple(of:1024) && (isCancelled() || Task.isCancelled) {throw CancellationError()}
                for (k,_) in neighbors[j] where counts[k]==0 && !visited[k] {visited[k]=true;stack.append(k)}
            }
        }
        return result
    }
    private struct MinHeap {
        var data:[(Double,Int)]=[]
        mutating func push(_ value:(Double,Int)) {
            data.append(value);var i=data.count-1
            while i>0 {let p=(i-1)/2;if data[p]<=data[i] {break};data.swapAt(p,i);i=p}
        }
        mutating func pop() -> (Double,Int)? {
            guard !data.isEmpty else {return nil}
            if data.count==1 {return data.removeLast()}
            let value=data[0];data[0]=data.removeLast();var i=0
            while i*2+1<data.count {
                let left=i*2+1,right=left+1,j=right<data.count && data[right]<data[left] ? right:left
                if data[i]<=data[j] {break};data.swapAt(i,j);i=j
            }
            return value
        }
    }
}
