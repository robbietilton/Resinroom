import Foundation
import Darwin
import os
import ResinroomCore

/// Finds printers on the local network so nobody has to type an IP.
/// Elegoo printers answer a UDP broadcast. Anycubic and Creality HALOT printers have none, so each address on this
/// Mac's network gets one quick `GET /info` on Anycubic's port (only that answer is read; its token is never kept) and
/// one `VERSION_CHECK` on the HALOT's WebSocket. ChiTu boards (Phrozen) answer `M99999` broadcast over UDP. Neither a
/// HALOT nor a ChiTu board says which model it is, so that's chosen next.
@MainActor
final class PrinterDiscovery: ObservableObject {
    struct Found: Identifiable, Equatable {
        var id: String { host }
        let host: String
        /// nil: a printer Resinroom doesn't support yet.
        let model: PrinterModel?
        let name: String
        /// Something to do on the printer first, or why it can't be used.
        let note: String?
        /// A printer that doesn't say which model it is (a Creality Halot, a ChiTu board): its model is chosen from those
        /// with this connection when it's added.
        var choose: PrinterDefinition.Connection.Kind? = nil
        var usable: Bool { model != nil || choose != nil }
        /// Whether it can be `model`: it is, or it's one whose model is chosen and `model` connects the same way.
        func matches(_ model: PrinterModel) -> Bool { self.model == model || choose == model.connection }
    }

    @Published private(set) var found: [Found] = []
    @Published private(set) var scanning = false
    /// macOS refused this app local network access, so nothing could be reached.
    @Published private(set) var blocked = false
    private var scan: Task<Void, Never>?
    private static let log = Logger(subsystem: "com.robbietilton.Resinroom", category: "discovery")

    /// One search of the network. `keeping` holds on to printers already found (for searching again and again while the
    /// Add a printer dialog is open, without the list emptying each time).
    func start(keeping: Bool = false) {
        scan?.cancel(); scanning = true; blocked = false
        if !keeping { found = [] }
        scan = Task {
            async let elegoo = Task.detached { Self.elegooQuery(to: Self.broadcastAddresses(), wait: 2) }.value
            async let chitu = Task.detached { Self.chituQuery(to: Self.broadcastAddresses(), wait: 2) }.value
            async let halots: Void = Self.findHalots { [weak self] printer in Task { @MainActor in self?.add([printer]) } }
            // Each P1 shows up as soon as it answers; a sweep of a large home network takes several seconds.
            let sweep = await Self.findP1s { [weak self] printer in Task { @MainActor in self?.add([printer]) } }
            let elegoos = await elegoo
            await halots
            add(await chitu.map { Self.chituFound($0.host) })
            guard !Task.isCancelled else { return }
            add(elegoos.map(Self.describe))
            blocked = found.isEmpty && sweep.blocked
            scanning = false
            Self.log.notice("Printer search: \(sweep.tried) addresses, \(sweep.answered) P1 answers, \(elegoos.count) Elegoo replies, errors \(sweep.errors, privacy: .public)")
        }
    }
    func stop() { scan?.cancel(); scan = nil; scanning = false }

    private func add(_ printers: [Found]) {
        let merged = found.filter { old in !printers.contains { $0.host == old.host } } + printers
        found = merged.sorted { ($0.usable ? 0 : 1, $0.name, $0.host) < ($1.usable ? 0 : 1, $1.name, $1.host) }
    }

    /// Asks one address what printer is there, for "Connect by IP address": an Anycubic answers its `/info`, an Elegoo
    /// the SDCP discovery message, a HALOT `VERSION_CHECK`. Nil if nothing supported answers.
    nonisolated static func lookUp(host: String) async -> Found? {
        async let elegoo = Task.detached { elegooQuery(to: [host], wait: 2.5) }.value
        async let halot = askHalot(host: host, wait: 2.5)
        async let chitu = Task.detached { chituQuery(to: [host], wait: 2.5) }.value
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 2.5; configuration.urlCache = nil
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        if let url = URL(string: "http://\(host):\(AnycubicLAN.httpPort)/info"),
           let data = try? await session.data(from: url).0,
           let info = try? JSONDecoder().decode(AnycubicLAN.Info.self, from: data), let name = info.modelName {
            let model = anycubicModel(name)
            return Found(host: host, model: model, name: name,
                         note: model == nil ? "Not supported yet" : info.isLANMode ? nil : "Turn on LAN Mode on the printer to connect")
        }
        if await halot { return halotFound(host) }
        if !(await chitu).isEmpty { return chituFound(host) }
        let replies = await elegoo
        guard let printer = replies.first(where: { $0.host == host }) ?? replies.first else { return nil }
        let found = describe(printer)
        return Found(host: host, model: found.model, name: found.name, note: found.note)
    }

    /// Every printer on the network that could be `model`, with its ID where it gives one, for finding a saved printer
    /// whose address changed.
    static func candidates(for model: PrinterModel) async -> [PrinterMatch.Candidate] {
        let hosts = OSAllocatedUnfairLock(initialState: [String]())
        // One that needs something done on it first (LAN Mode) can't be connected to anyway.
        let collect: @Sendable (Found) -> Void = { printer in
            if printer.matches(model), printer.note == nil || printer.choose != nil { hosts.withLock { $0.append(printer.host) } }
        }
        switch model.connection {
        case .elegooSDCP:
            return await Task.detached { elegooQuery(to: broadcastAddresses(), wait: 3) }.value
                .filter { describe($0).model == model }.map { .init(host: $0.host, id: $0.mainboardID) }
        case .anycubicLAN:
            _ = await findP1s(collect)
            var found: [PrinterMatch.Candidate] = []
            for host in hosts.withLock({ $0 }) where !Task.isCancelled {
                found.append(.init(host: host, id: try? await PrinterLink.requestCredentials(host: host).deviceId))
            }
            return found
        case .crealityHalot:
            await findHalots(collect)
        case .chituNetwork:
            return await Task.detached { chituQuery(to: broadcastAddresses(), wait: 2) }.value.map { .init(host: $0.host, id: nil) }
        default: return []
        }
        return hosts.withLock { $0 }.map { .init(host: $0, id: nil) }
    }

    // MARK: Creality HALOT

    nonisolated static func halotFound(_ host: String) -> Found {
        Found(host: host, model: nil, name: "Creality Halot", note: "Choose its model next", choose: .crealityHalot)
    }

    // MARK: ChiTu boards (Phrozen)

    nonisolated static func chituFound(_ host: String) -> Found {
        Found(host: host, model: nil, name: "Phrozen printer", note: "Choose its model next", choose: .chituNetwork)
    }

    /// Sends `M99999` to each address on UDP 3000 and collects the boards that answer until `wait` runs out.
    nonisolated static func chituQuery(to addresses: [String], wait: TimeInterval) -> [ChituNetwork.Found] {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return [] }
        defer { close(fd) }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &yes, socklen_t(MemoryLayout<Int32>.size))
        var timeout = timeval(tv_sec: 0, tv_usec: 250_000)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        let request = Data(ChituNetwork.discover.utf8)
        for address in addresses {
            var target = sockaddr_in()
            target.sin_len = UInt8(MemoryLayout<sockaddr_in>.size); target.sin_family = sa_family_t(AF_INET)
            target.sin_port = ChituNetwork.port.bigEndian
            guard inet_pton(AF_INET, address, &target.sin_addr) == 1 else { continue }
            _ = request.withUnsafeBytes { bytes in
                withUnsafePointer(to: &target) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        sendto(fd, bytes.baseAddress, bytes.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
        }
        var found: [ChituNetwork.Found] = []
        var buffer = [UInt8](repeating: 0, count: 2048)
        let deadline = Date().addingTimeInterval(wait)
        while Date() < deadline {
            var from = sockaddr_in(), length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let count = withUnsafeMutablePointer(to: &from) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(fd, &buffer, buffer.count, 0, $0, &length) }
            }
            guard count > 0 else { continue }
            // The sender's address, not the one in the text: that's what answers.
            var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            inet_ntop(AF_INET, &from.sin_addr, &text, socklen_t(INET_ADDRSTRLEN))
            let sender = String(cString: text)
            if let reply = ChituNetwork.discovered(String(decoding: buffer[0..<count], as: UTF8.self)),
               !found.contains(where: { $0.host == sender }) { found.append(ChituNetwork.Found(host: sender, name: reply.name)) }
        }
        return found
    }

    /// Whether a HALOT answers `VERSION_CHECK` on its WebSocket within `wait` seconds.
    nonisolated static func askHalot(host: String, wait: Double, session: URLSession? = nil) async -> Bool {
        guard let url = URL(string: "ws://\(host):\(CrealityHalot.port)") else { return false }
        let own = session == nil ? URLSession(configuration: .ephemeral) : nil
        defer { own?.invalidateAndCancel() }
        let socket = (session ?? own!).webSocketTask(with: url)
        socket.resume()
        return await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                do {
                    try await socket.send(.string(CrealityHalot.request(.version)))
                    for _ in 0..<3 {
                        guard case .string(let text) = try await socket.receive() else { continue }
                        if CrealityHalot.message(text)?.version != nil { return true }
                    }
                } catch {}
                return false
            }
            group.addTask { try? await Task.sleep(for: .seconds(wait)); return false }
            let answered = await group.next() ?? false
            socket.cancel(with: .goingAway, reason: nil) // Ends the receive still waiting.
            group.cancelAll()
            return answered
        }
    }

    /// Asks every address on this Mac's network for a HALOT, reporting each as it answers.
    private static func findHalots(_ report: @escaping @Sendable (Found) -> Void) async {
        let hosts = localHosts()
        guard !hosts.isEmpty else { return }
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        await withTaskGroup(of: String?.self) { group in
            var next = 0
            func add() {
                guard next < hosts.count else { return }
                let host = hosts[next]; next += 1
                group.addTask { await askHalot(host: host, wait: 1.5, session: session) ? host : nil }
            }
            for _ in 0..<64 { add() } // At most 64 at once.
            for await host in group {
                if let host { report(halotFound(host)) }
                add()
            }
        }
    }

    // MARK: Elegoo

    /// Asks one Elegoo printer who it is (its mainboard ID is needed to talk to it).
    nonisolated static func askElegoo(host: String) async throws -> ElegooSDCP.Printer {
        let reply = await Task.detached { elegooQuery(to: [host], wait: 3) }.value
        guard let printer = reply.first(where: { $0.host == host }) ?? reply.first else {
            throw ModelError.invalid("Printer not reachable. Check the IP and that it’s on.")
        }
        return printer
    }

    /// The Anycubic model whose discovery name the printer's reported model name contains; the longest match wins, so
    /// "Photon P1 Max" isn't taken for "Photon P1".
    nonisolated static func anycubicModel(_ name: String) -> PrinterModel? {
        PrinterModel.allCases.filter { $0.connection == .anycubicLAN }
            .compactMap { model in model.definition.connection.discovery.flatMap { name.localizedCaseInsensitiveContains($0) ? (model, $0.count) : nil } }
            .max { $0.1 < $1.1 }?.0
    }

    private nonisolated static func describe(_ printer: ElegooSDCP.Printer) -> Found {
        let key = printer.machine.lowercased().filter { $0.isLetter || $0.isNumber }
        // The longest name it contains wins, so a Saturn 4 Ultra 16K isn't taken for a Saturn 4 Ultra.
        let model = PrinterModel.allCases.filter { $0.connection == .elegooSDCP }
            .compactMap { model in model.definition.connection.discovery.flatMap { key.contains($0) ? (model, $0.count) : nil } }
            .max { $0.1 < $1.1 }?.0
        let name = printer.machine.isEmpty ? (printer.name.isEmpty ? "Elegoo printer" : printer.name) : printer.machine
        return Found(host: printer.host, model: model, name: name, note: model == nil ? "Not supported yet" : nil)
    }

    /// Sends the SDCP discovery string to each address and collects replies until `wait` runs out.
    nonisolated static func elegooQuery(to addresses: [String], wait: TimeInterval) -> [ElegooSDCP.Printer] {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return [] }
        defer { close(fd) }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &yes, socklen_t(MemoryLayout<Int32>.size))
        var timeout = timeval(tv_sec: 0, tv_usec: 250_000)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        let request = ElegooSDCP.discoveryRequest
        for address in addresses {
            var target = sockaddr_in()
            target.sin_len = UInt8(MemoryLayout<sockaddr_in>.size); target.sin_family = sa_family_t(AF_INET)
            target.sin_port = ElegooSDCP.discoveryPort.bigEndian
            guard inet_pton(AF_INET, address, &target.sin_addr) == 1 else { continue }
            _ = request.withUnsafeBytes { bytes in
                withUnsafePointer(to: &target) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        sendto(fd, bytes.baseAddress, bytes.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
        }
        var printers: [ElegooSDCP.Printer] = []
        var buffer = [UInt8](repeating: 0, count: 4096)
        let deadline = Date().addingTimeInterval(wait)
        while Date() < deadline {
            let count = recv(fd, &buffer, buffer.count, 0)
            guard count > 0 else { continue } // Timed out this slice; keep listening until the deadline.
            if let printer = ElegooSDCP.printer(fromDiscoveryReply: Data(buffer[0..<count])),
               !printers.contains(where: { $0.mainboardID == printer.mainboardID }) { printers.append(printer) }
        }
        return printers
    }

    // MARK: Photon P1

    struct Sweep: Sendable { var tried = 0, answered = 0, blocked = false, errors: [String: Int] = [:] }

    /// Asks every address on this Mac's network for a P1's `/info`, reporting each printer as it answers.
    private static func findP1s(_ report: @escaping @Sendable (Found) -> Void) async -> Sweep {
        let hosts = localHosts()
        guard !hosts.isEmpty else { return Sweep() }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 1.5; configuration.urlCache = nil
        configuration.httpMaximumConnectionsPerHost = 1
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        enum Outcome: Sendable { case printer(Found), other, failed(String) }
        return await withTaskGroup(of: Outcome.self) { group in
            var sweep = Sweep(tried: hosts.count), next = 0
            func add() {
                guard next < hosts.count else { return }
                let host = hosts[next]; next += 1
                group.addTask {
                    guard let url = URL(string: "http://\(host):\(AnycubicLAN.httpPort)/info") else { return .other }
                    let data: Data
                    do { data = try await session.data(from: url).0 } catch { return .failed(describe(error)) }
                    guard let info = try? JSONDecoder().decode(AnycubicLAN.Info.self, from: data),
                          let name = info.modelName, let model = Self.anycubicModel(name) else { return .other }
                    return .printer(Found(host: host, model: model, name: name,
                                          note: info.isLANMode ? nil : "Turn on LAN Mode on the printer to connect"))
                }
            }
            for _ in 0..<128 { add() } // At most 128 at once.
            for await outcome in group {
                switch outcome {
                case .printer(let found): sweep.answered += 1; report(found)
                case .failed(let kind): sweep.errors[kind, default: 0] += 1
                case .other: break
                }
                add()
            }
            // Timeouts are normal (no device there). Local network refusals on (nearly) every address are not.
            let refused = sweep.errors["refused by macOS", default: 0]
            sweep.blocked = refused > 0 && refused * 10 >= hosts.count * 9
            return sweep
        }
    }

    private nonisolated static func describe(_ error: Error) -> String {
        let ns = error as NSError, underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError
        if ns.code == NSURLErrorTimedOut { return "timed out" }
        if ns.code == NSURLErrorCannotConnectToHost { return "no service" }
        // Local Network privacy shows up as "not connected" or a POSIX unreachable/permission error.
        if ns.code == NSURLErrorNotConnectedToInternet
            || [EHOSTUNREACH, ENETUNREACH, EPERM, EACCES].contains(Int32(underlying?.code ?? 0)) && underlying?.domain == NSPOSIXErrorDomain {
            return "refused by macOS"
        }
        return "\(ns.domain) \(ns.code)"
    }

    /// Every other address on this Mac's IPv4 networks; a network bigger than 1,024 addresses is narrowed to the
    /// 256 around this Mac.
    private nonisolated static func localHosts() -> [String] {
        var hosts: [String] = []
        for (address, mask, _) in interfaces() {
            var prefix = (~mask).nonzeroBitCount == 0 ? 32 : 32 - (~mask).nonzeroBitCount
            var network = address & mask
            if prefix < 22 { prefix = 24; network = address & 0xFFFF_FF00 }
            let size = UInt32(1) << UInt32(32 - prefix)
            guard size > 2 else { continue }
            for offset in 1..<(size - 1) where network + offset != address { hosts.append(text(network + offset)) }
        }
        return Array(Set(hosts))
    }

    private nonisolated static func broadcastAddresses() -> [String] {
        Array(Set(["255.255.255.255"] + interfaces().map { text(($0.address & $0.mask) | ~$0.mask) }))
    }

    /// Up, non-loopback IPv4 interfaces as host-order address and netmask.
    private nonisolated static func interfaces() -> [(address: UInt32, mask: UInt32, name: String)] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [] }
        defer { freeifaddrs(list) }
        var result: [(UInt32, UInt32, String)] = []
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let entry = pointer.pointee, flags = Int32(entry.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0, let address = entry.ifa_addr, let mask = entry.ifa_netmask,
                  address.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            let ip = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            let netmask = mask.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            // Private ranges only: never sweep a public network.
            let isPrivate = ip >> 24 == 10 || ip >> 20 == 0xAC1 || ip >> 16 == 0xC0A8
            guard isPrivate, netmask != 0 else { continue }
            result.append((ip, netmask, String(cString: entry.ifa_name)))
        }
        return result
    }

    private nonisolated static func text(_ address: UInt32) -> String {
        "\(address >> 24 & 0xFF).\(address >> 16 & 0xFF).\(address >> 8 & 0xFF).\(address & 0xFF)"
    }
}
