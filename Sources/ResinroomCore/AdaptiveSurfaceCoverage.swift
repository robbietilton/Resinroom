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
        /// Distances up or down the slope count this many times over, so rows up a tilted face sit closer than tips within a row.
        var rise:Double=1
        func stretched(_ delta:SIMD3<Double>) -> Double {
            let up=SIMD3<Double>(0,0,1)-normal*normal.z,length=simd_length(up)
            guard rise>1,length>1e-6 else { return simd_length(delta) }
            let along=simd_dot(delta,up/length)
            return sqrt(simd_length_squared(delta)+(rise*rise-1)*along*along)
        }
    }
    let samples:[Sample]
    let pitch:Double
    private var neighbors:[[(Int,Double)]]
    private(set) var counts:[Int]
    private var influences:[[Int]] = []
    private var linkCount=0
    private var candidateInfluence:[[Int]?],candidateLinks=0
    private var scratch:Scratch
    /// Grid cell packed into one word, which hashes far faster than a vector key.
    private static func cellKey(_ x:Int,_ y:Int,_ z:Int) -> Int {
        (x&0x1F_FFFF)<<42 | (y&0x1F_FFFF)<<21 | (z&0x1F_FFFF)
    }
    private static func cell(_ p:SIMD3<Double>,_ pitch:Double) -> SIMD3<Int> {
        SIMD3(Int(floor(p.x/pitch)),Int(floor(p.y/pitch)),Int(floor(p.z/pitch)))
    }
    /// Reusable search memory. One array per sample replaces a dictionary per search.
    private struct Scratch:Sendable {
        var best:[Double],touched:[Int]=[],heap=MinHeap()
        init(count:Int) { best=Array(repeating:.infinity,count:count) }
    }
    init(samples:[Sample],pitch:Double,isCancelled:@Sendable () -> Bool) throws {
        if isCancelled() || Task.isCancelled {throw CancellationError()}
        guard samples.count<=1_000_000,pitch.isFinite,pitch>0,
              samples.allSatisfy({$0.reach.isFinite && $0.reach>0}) else {throw ModelError.invalid("Invalid adaptive coverage grid.")}
        self.samples=samples;self.pitch=pitch
        counts=Array(repeating:0,count:samples.count)
        neighbors=Array(repeating:[],count:samples.count)
        candidateInfluence=Array(repeating:nil,count:samples.count)
        scratch=Scratch(count:samples.count)
        var grid:[Int:[Int]]=[:]
        grid.reserveCapacity(samples.count)
        for (i,s) in samples.enumerated() {
            let c=Self.cell(s.point,pitch)
            grid[Self.cellKey(c.x,c.y,c.z),default:[]].append(i)
        }
        spatial=grid
        let spatial=grid
        // Find each sample's later neighbors in parallel, then join the links in the same order every time.
        for batch in Parallel.ranges(count:samples.count,size:8192) {
            if isCancelled() || Task.isCancelled { throw CancellationError() }
            let chunks=Parallel.ranges(count:batch.count,size:256)
            let found=try Parallel.map(count:chunks.count) { chunk -> [[(Int,Double)]] in
                chunks[chunk].map { offset in
                    let i=batch.lowerBound+offset,s=samples[i],c=Self.cell(s.point,pitch)
                    var links:[(Int,Double)]=[]
                    for x in -2...2 { for y in -2...2 { for z in -2...2 {
                        for j in spatial[Self.cellKey(c.x+x,c.y+y,c.z+z)] ?? [] where j>i {
                            let other=samples[j]
                            guard other.patch==s.patch else { continue }
                            let delta=other.point-s.point,distance=simd_length(delta)
                            guard distance<=pitch*1.6,
                                  abs(simd_dot(delta,s.normal))<=pitch*0.45,
                                  abs(simd_dot(delta,other.normal))<=pitch*0.45,
                                  simd_dot(s.normal,other.normal)>0.5 else { continue }
                            links.append((j,max(s.stretched(delta),other.stretched(delta))/min(s.reach,other.reach)))
                        }
                    } } }
                    return links
                }
            }
            var i=batch.lowerBound
            for chunk in found { for links in chunk {
                for (j,cost) in links { neighbors[i].append((j,cost));neighbors[j].append((i,cost));linkCount += 2 }
                i += 1
            } }
            guard linkCount<=16_000_000 else { throw ModelError.invalid("Adaptive coverage graph exceeds its work budget. Split the model or use larger spacing.") }
        }
    }
    /// `everySheet` is for a support kept from an earlier plan, which doesn't record the sample it was placed
    /// on: where sheets meet at that point, it counts for each of them rather than only the first found.
    mutating func register(_ point:SIMD3<Double>,sample:Int?=nil,everySheet:Bool=false,isCancelled:@Sendable () -> Bool) throws {
        if isCancelled() || Task.isCancelled {throw CancellationError()}
        // Only seed the nearest local surface, never every sheet near a tip.
        let cell=Self.cell(point,pitch)
        var seeds:[(Int,Double)]=[]
        let nearby=samplesNear(cell)
        let exact=everySheet ? nearby.filter { simd_distance(samples[$0].point,point)<1e-5 } : []
        if !exact.isEmpty {
            seeds=exact.map { ($0,0) }
        } else if let i=sample ?? nearby.min(by:{simd_distance_squared(samples[$0].point,point)<simd_distance_squared(samples[$1].point,point)}),
           simd_distance(samples[i].point,point)<=pitch*1.5 {
            seeds.append((i,simd_distance(samples[i].point,point)/samples[i].reach))
        }
        let influence:[Int]
        if let sample,simd_distance(samples[sample].point,point)<1e-5 {influence=try candidate(sample,isCancelled:isCancelled)}
        else {influence=Self.reach(seeds,neighbors:neighbors,scratch:&scratch)}
        linkCount += influence.count
        guard linkCount<=24_000_000 else {throw ModelError.invalid("Adaptive coverage links exceed their work budget. Split the model or use larger spacing.")}
        influences.append(influence)
        for i in influence {counts[i] += 1}
    }
    /// Visits samples in `order` and offers each one that nothing reaches yet. Given print order, that puts a tip where
    /// the part first needs one and the next a full reach along, so tips line up in rows that follow the part as it grows.
    /// `add` places a tip for sample `i` and says where it went (it may have moved a little, toward or away from an
    /// edge), or nil. Coverage counts from where it actually is. `add` also gets its place in `order` and
    /// how many tips reach each sample so far, so work for the samples after it can start early.
    mutating func fill(inOrder order:[Int],isCancelled:@Sendable () -> Bool,add:(_ i:Int,_ step:Int,_ counts:[Int]) throws -> SIMD3<Double>?) throws {
        for (step,i) in order.enumerated() where counts[i]==0 {
            if step.isMultiple(of:256) && (isCancelled() || Task.isCancelled) {throw CancellationError()}
            if let point=try add(i,step,counts) {try register(point,sample:point==samples[i].point ? i:nil,isCancelled:isCancelled)}
        }
    }
    /// Lazy greedy set cover favors contacts that cover the most remaining
    /// witnesses, rather than marching dense rows across an already served face.
    mutating func fill(isCancelled:@Sendable () -> Bool,add:(Int) throws -> Bool) throws {
        var queue=MinHeap()
        // Every candidate's reach is its own search, which suits every core. Batches keep cancelling prompt.
        for batch in Parallel.ranges(count:samples.count,size:8192) {
            if isCancelled() || Task.isCancelled {throw CancellationError()}
            let chunks=Parallel.ranges(count:batch.count,size:256),neighbors=neighbors,count=samples.count
            let found=try Parallel.map(count:chunks.count) { chunk -> [[Int]] in
                var scratch=Scratch(count:count)
                return chunks[chunk].map { Self.reach([(batch.lowerBound+$0,0)],neighbors:neighbors,scratch:&scratch) }
            }
            var i=batch.lowerBound
            for chunk in found { for influence in chunk {
                candidateInfluence[i]=influence;candidateLinks += influence.count;i += 1
            } }
            guard candidateLinks<=24_000_000 else {throw ModelError.invalid("Adaptive contact optimization exceeds its work budget. Split the model or increase spacing.")}
        }
        for i in samples.indices {
            let influence=candidateInfluence[i]!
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
        let result=Self.reach([(i,0)],neighbors:neighbors,scratch:&scratch)
        candidateLinks += result.count
        guard candidateLinks<=24_000_000 else {throw ModelError.invalid("Adaptive contact optimization exceeds its work budget. Split the model or increase spacing.")}
        candidateInfluence[i]=result
        return result
    }
    /// For each of `list`, up to `limit` samples within its reach, nearest first. The links never change, so neither do
    /// these, and each search can run on its own.
    func alternatives(for list:[Int],limit:Int,isCancelled:@Sendable () -> Bool) throws -> [[Int]] {
        if isCancelled() || Task.isCancelled {throw CancellationError()}
        let pieces=Parallel.pieces(count:list.count,minimum:4),neighbors=neighbors,count=samples.count
        return try Parallel.map(count:pieces.count) { piece -> [[Int]] in
            var scratch=Scratch(count:count)
            return list[pieces[piece]].map { sample in
                scratch.touched.removeAll(keepingCapacity:true)
                scratch.best[sample]=0;scratch.touched.append(sample);scratch.heap.push((0,sample))
                while let (cost,i)=scratch.heap.pop() {
                    if cost>scratch.best[i] {continue}
                    for (j,edge) in neighbors[i] {
                        let next=cost+edge
                        if next<=1 && next<scratch.best[j] {
                            if scratch.best[j] == .infinity {scratch.touched.append(j)}
                            scratch.best[j]=next;scratch.heap.push((next,j))
                        }
                    }
                }
                let found=scratch.touched.map {($0,scratch.best[$0])}.sorted {($0.1,$0.0)<($1.1,$1.0)}.prefix(limit).map(\.0)
                for i in scratch.touched {scratch.best[i] = .infinity}
                return found
            }
        }.flatMap { $0 }
    }
    /// Every sample within reach of the seeds, sorted, leaving the scratch memory clean for the next search.
    private static func reach(_ seeds:[(Int,Double)],neighbors:[[(Int,Double)]],scratch:inout Scratch) -> [Int] {
        scratch.touched.removeAll(keepingCapacity:true)
        for (i,cost) in seeds where cost<=1 {scratch.best[i]=cost;scratch.touched.append(i);scratch.heap.push((cost,i))}
        while let (cost,i)=scratch.heap.pop() {
            if cost>scratch.best[i] {continue}
            for (j,edge) in neighbors[i] {
                let next=cost+edge
                if next<=1 && next<scratch.best[j] {
                    if scratch.best[j] == .infinity {scratch.touched.append(j)}
                    scratch.best[j]=next;scratch.heap.push((next,j))
                }
            }
        }
        for i in scratch.touched {scratch.best[i] = .infinity}
        return scratch.touched.sorted()
    }
    private func samplesNear(_ cell:SIMD3<Int>) -> [Int] {
        // Separate patch lookup index avoids scanning the full surface for each tip.
        var result:[Int]=[]
        for x in -2...2 {for y in -2...2 {for z in -2...2 {
            result += spatial[Self.cellKey(cell.x+x,cell.y+y,cell.z+z)] ?? []
        }}}
        return result
    }
    private var spatial:[Int:[Int]] = [:]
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
    /// Connected surfaces left with no support that really are overhangs. A steep wall can't take a tip and
    /// doesn't need one, so it only counts where at least `minimumArea` mm² is as flat as `overhangDown`.
    func unresolvedRegions(overhangDown:Double,minimumArea:Double,isCancelled:() -> Bool) throws -> [SIMD3<Double>] {
        var visited=Array(repeating:false,count:samples.count),result:[SIMD3<Double>]=[],steps=0
        for i in samples.indices where counts[i]==0 && !visited[i] {
            if isCancelled() || Task.isCancelled {throw CancellationError()}
            visited[i]=true
            var stack=[i],overhang=[Int]()
            while let j=stack.popLast() {
                steps += 1
                if steps.isMultiple(of:1024) && (isCancelled() || Task.isCancelled) {throw CancellationError()}
                if -samples[j].normal.z>=overhangDown {overhang.append(j)}
                for (k,_) in neighbors[j] where counts[k]==0 && !visited[k] {visited[k]=true;stack.append(k)}
            }
            if Double(overhang.count)*pitch*pitch>=minimumArea,let first=overhang.min() {result.append(samples[first].point)}
        }
        return result
    }
    private struct MinHeap:Sendable {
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
