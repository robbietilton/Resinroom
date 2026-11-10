import Foundation
import Darwin
import ResinroomCore

/// Finds printers on the local network so nobody has to type an IP.
/// Elegoo printers answer a UDP broadcast. The Photon P1 has no broadcast, so each address on this Mac's
/// network gets one quick `GET /info` on the P1's port; only that answer is read (its token is never kept).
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
    }

    @Published private(set) var found: [Found] = []
    @Published private(set) var scanning = false
    private var scan: Task<Void, Never>?

    func start() {
        scan?.cancel(); scanning = true
        scan = Task {
            async let elegoo = Task.detached { Self.elegooQuery(to: Self.broadcastAddresses(), wait: 2) }.value
            async let anycubic = Self.findP1s()
            let printers = await elegoo.map(Self.describe) + anycubic
            guard !Task.isCancelled else { return }
            found = printers.sorted { ($0.model == nil ? 1 : 0, $0.name, $0.host) < ($1.model == nil ? 1 : 0, $1.name, $1.host) }
            scanning = false
        }
    }
    func stop() { scan?.cancel(); scan = nil; scanning = false }

    // MARK: Elegoo

    /// Asks one Elegoo printer who it is (its mainboard ID is needed to talk to it).
    nonisolated static func askElegoo(host: String) async throws -> ElegooSDCP.Printer {
        let reply = await Task.detached { elegooQuery(to: [host], wait: 3) }.value
        guard let printer = reply.first(where: { $0.host == host }) ?? reply.first else {
            throw ModelError.invalid("Printer not reachable. Check the IP and that it’s on.")
        }
        return printer
    }

    private static func describe(_ printer: ElegooSDCP.Printer) -> Found {
        let key = printer.machine.lowercased().filter { $0.isLetter || $0.isNumber }
        let model: PrinterModel? = key.contains("saturn4ultra16k") ? .saturn4Ultra16K : nil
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

    private static func findP1s() async -> [Found] {
        let hosts = localHosts()
        guard !hosts.isEmpty else { return [] }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 1.5; configuration.urlCache = nil
        configuration.httpMaximumConnectionsPerHost = 1
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        return await withTaskGroup(of: Found?.self) { group in
            var results: [Found] = [], next = 0
            func add() {
                guard next < hosts.count else { return }
                let host = hosts[next]; next += 1
                group.addTask {
                    guard let url = URL(string: "http://\(host):\(AnycubicLAN.httpPort)/info"),
                          let (data, _) = try? await session.data(from: url),
                          let info = try? JSONDecoder().decode(AnycubicLAN.Info.self, from: data),
                          let name = info.modelName, name.localizedCaseInsensitiveContains("Photon P1") else { return nil }
                    return Found(host: host, model: .photonP1, name: name,
                                 note: info.isLANMode ? nil : "Turn on LAN Mode on the printer to connect")
                }
            }
            for _ in 0..<64 { add() } // At most 64 at once.
            for await result in group {
                if let result { results.append(result) }
                add()
            }
            return results
        }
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
