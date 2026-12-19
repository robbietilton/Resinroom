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
        DispatchQueue.concurrentPerform(iterations: 2) { i in
            if i == 0 {
                do { a.set(0, try first()) } catch { a.fail(error) }
            } else {
                do { b.set(0, try second()) } catch { b.fail(error) }
            }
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
