import Foundation

/// Decides what to do when a saved printer stops answering and a search finds printers of its model: routers give
/// printers new addresses. Only the printer's own ID moves it without asking, so a print never goes to another printer.
public enum PrinterMatch {
    public struct Candidate: Sendable, Equatable {
        public let host: String
        /// The Anycubic device ID or Elegoo mainboard ID; nil when the printer doesn't give one.
        public let id: String?
        public init(host: String, id: String?) { self.host = host; self.id = id }
    }
    public enum Decision: Sendable, Equatable {
        /// The same printer, at a new address.
        case move(String)
        /// Probably it, but only the user can say.
        case ask(String)
        case none
    }

    /// - Parameters:
    ///   - id: the saved printer's ID, nil if it never connected since IDs were saved or doesn't have one.
    ///   - host: its saved address.
    ///   - otherHosts: addresses of the user's other saved printers, never offered as this one.
    ///   - otherIDs: their IDs.
    public static func decide(id: String?, host: String, candidates: [Candidate],
                              otherHosts: Set<String> = [], otherIDs: Set<String> = []) -> Decision {
        if let id {
            let same = candidates.filter { $0.id == id }
            if same.count == 1 { return same[0].host == host ? .none : .move(same[0].host) }
            if same.count > 1 { return .none } // IDs that aren't unique say nothing.
        }
        let free = candidates.filter { candidate in
            !otherHosts.contains(candidate.host) && !(candidate.id.map(otherIDs.contains) ?? false)
        }
        // With both IDs known they differ, so it's another printer; one that can't be compared might be it.
        let possible = free.filter { $0.host != host && (id == nil || $0.id == nil) }
        if possible.count == 1 { return .ask(possible[0].host) }
        // The saved address answers with another ID: a replaced printer, or a reset one. Never locked out: ask.
        if possible.isEmpty, let id, free.contains(where: { $0.host == host && $0.id != nil && $0.id != id }) { return .ask(host) }
        return .none
    }
}
