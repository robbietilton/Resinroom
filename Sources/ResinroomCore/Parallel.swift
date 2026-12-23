import Foundation

/// Runs independent work on every core and returns results in input order, so plans stay deterministic.
/// `Task.isCancelled` is always false on these worker threads: check it between batches on the caller.
enum Parallel {
    /// Join two different work products without capturing mutable output in
    /// worker closures. Small workloads can take the same path serially.
    static func pair<A: Sendable, B: Sendable>(concurrently: Bool,
        _ first: @Sendable () throws -> A, _ second: @Sendable () throws -> B
    ) throws -> (A, B) {
        guard concurrently else { return try (first(), second()) }
        let a = Results<A>(count: 1), b = Results<B>(count: 1)
        // Not concurrentPerform: it divides the cores between its iterations, so loops inside a pair of pairs would
        // get only a couple of threads each. A queued item leaves both halves free to use every core that's idle.
        withoutActuallyEscaping(second) { second in
            let work = Once { do { b.set(0, try second()) } catch { b.fail(error) } }
            let done = DispatchSemaphore(value: 0)
            DispatchQueue.global(qos: DispatchQoS.QoSClass(rawValue: qos_class_self()) ?? .userInitiated).async {
                work.run()
                done.signal()
            }
            do { a.set(0, try first()) } catch { a.fail(error) }
            done.wait()
        }
        try Task.checkCancellation()
        return try (a.finish()[0], b.finish()[0])
    }

    static func map<T: Sendable>(count: Int, _ body: @Sendable (Int) throws -> T) throws -> [T] {
        guard count > 1 else { return try (0..<count).map(body) }
        let results = Results<T>(count: count)
        DispatchQueue.concurrentPerform(iterations: count) { i in
            do { results.set(i,try body(i)) } catch { results.fail(error) }
        }
        return try results.finish()
    }
    /// Splits `count` items into ranges for work that keeps per-thread scratch memory.
    static func ranges(count: Int, size: Int) -> [Range<Int>] {
        stride(from: 0,to: count,by: size).map { $0..<min($0+size,count) }
    }
    /// Contiguous, ordered pieces of one large pass, at most `limit` of them and each at least `minimum` long.
    /// How a pass is cut up must never show in its result: callers combine pieces in order.
    static func pieces(count: Int, minimum: Int = 65_536, limit: Int = 16) -> [Range<Int>] {
        guard count > 0 else { return [] }
        let cores = ProcessInfo.processInfo.activeProcessorCount
        let n = max(1, min(count / max(1, minimum), min(limit, cores)))
        return (0..<n).map { (count * $0 / n)..<(count * ($0 + 1) / n) }
    }
    /// An array whose elements are written in pieces, each piece only to its own range.
    static func array<T: BitwiseCopyable & Sendable>(count: Int, minimum: Int = 65_536,
                                 _ fill: @Sendable (Range<Int>, UnsafeMutablePointer<T>) -> Void) -> [T] {
        let pieces = pieces(count: count, minimum: minimum)
        return [T](unsafeUninitializedCapacity: count) { buffer, initialized in
            if let base = buffer.baseAddress {
                let out = Shared(base)
                each(pieces.count) { fill(pieces[$0], out.pointer) }
            }
            initialized = count
        }
    }
    /// `list` in order. `before` must never call two different elements equal, so there's only one right answer.
    static func sorted<T: Sendable>(_ list: [T], by before: @escaping @Sendable (T, T) -> Bool) -> [T] {
        let pieces = pieces(count: list.count, minimum: 16_384)
        guard pieces.count > 1 else { return list.sorted(by: before) }
        var runs = (try? map(count: pieces.count) { list[pieces[$0]].sorted(by: before) }) ?? []
        while runs.count > 1 {
            let pairs = runs
            runs = (try? map(count: (pairs.count + 1) / 2) { k -> [T] in
                guard 2 * k + 1 < pairs.count else { return pairs[2 * k] }
                let a = pairs[2 * k], b = pairs[2 * k + 1]
                var out: [T] = [], i = 0, j = 0
                out.reserveCapacity(a.count + b.count)
                while i < a.count && j < b.count {
                    if before(b[j], a[i]) { out.append(b[j]); j += 1 } else { out.append(a[i]); i += 1 }
                }
                out += a[i...]; out += b[j...]
                return out
            }) ?? []
        }
        return runs[0]
    }
    static func each(_ count: Int, _ body: @Sendable (Int) -> Void) {
        if count == 1 { body(0) } else if count > 1 { DispatchQueue.concurrentPerform(iterations: count, execute: body) }
    }
    /// Memory that several workers write, each to places no other worker touches.
    struct Shared<T>: @unchecked Sendable {
        let pointer: UnsafeMutablePointer<T>
        init(_ pointer: UnsafeMutablePointer<T>) { self.pointer = pointer }
    }
    /// Work that's let go of as soon as it has run. A queue can hold on to a finished block a moment after signalling, and
    /// `withoutActuallyEscaping` stops the app if anything still holds `second` by then.
    private final class Once: @unchecked Sendable {
        private var work: (@Sendable () -> Void)?
        init(_ work: @escaping @Sendable () -> Void) { self.work = work }
        @inline(never) func run() { work?(); work = nil }
    }
    private final class Results<T>: @unchecked Sendable {
        private var values: [T?], error: Error?, lock = NSLock()
        init(count: Int) { values = Array(repeating: nil,count: count) }
        func set(_ i: Int, _ value: T) { lock.lock(); values[i] = value; lock.unlock() }
        func fail(_ failure: Error) { lock.lock(); if error == nil { error = failure }; lock.unlock() }
        func finish() throws -> [T] {
            if let error { throw error }
            return values.map { $0! }
        }
    }
}
