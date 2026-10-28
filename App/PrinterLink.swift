import Foundation
import Network
import Security
import ResinroomCore

/// Read-only live printer status over Anycubic LAN Mode. Sends only status queries and MQTT keepalives;
/// never uploads, starts, stops, or moves anything. Credentials live in memory for one connection.
@MainActor
final class PrinterLink: ObservableObject {
    enum Phase: Equatable { case off, connecting, online, failed(String) }

    @Published var host: String { didSet { UserDefaults.standard.set(host, forKey: "printerHost") } }
    @Published private(set) var phase: Phase = .off
    @Published private(set) var workState: String?
    @Published private(set) var resinTemperature: Double?
    @Published private(set) var printFields: [String: String] = [:]
    @Published private(set) var lastUpdate: Date?

    private var wantsConnection: Bool { didSet { UserDefaults.standard.set(wantsConnection, forKey: "printerAutoConnect") } }
    private var handshake: Task<Void, Never>?
    private var connection: NWConnection?
    private var parser = MQTT.Parser()
    private var credentials: AnycubicLAN.Credentials?
    private var timer: Timer?
    private var retryDelay: TimeInterval = 5
    private var generation = UUID()

    init() {
        host = UserDefaults.standard.string(forKey: "printerHost") ?? ""
        wantsConnection = UserDefaults.standard.bool(forKey: "printerAutoConnect")
    }

    var statusText: String {
        switch phase {
        case .off: "Not connected"
        case .connecting: "Connecting…"
        case .failed(let message): message
        case .online:
            switch workState {
            case nil: "Connected"
            case "free": "Idle"
            case let state?: state.replacingOccurrences(of: "_", with: " ").capitalized
            }
        }
    }

    func resume() { if wantsConnection { connect() } }

    func connect() {
        let host = host.trimmingCharacters(in: .whitespaces)
        guard let address = IPv4Address(host) else { phase = .failed("Enter the printer’s IPv4 address."); return }
        stop(); wantsConnection = true; phase = .connecting
        let revision = UUID(); generation = revision
        handshake = Task {
            do {
                let credentials = try await Self.requestCredentials(host: host)
                guard generation == revision else { return }
                self.credentials = credentials
                open(address: address, credentials: credentials, revision: revision)
            } catch {
                guard generation == revision, !Task.isCancelled else { return }
                fail(Self.explain(error), revision: revision)
            }
        }
    }

    func disconnect() { wantsConnection = false; stop(); phase = .off }

    private func stop() {
        generation = UUID(); handshake?.cancel(); handshake = nil
        timer?.invalidate(); timer = nil
        if let connection { connection.send(content: MQTT.disconnect, completion: .idempotent); connection.cancel() }
        connection = nil; credentials = nil; parser = MQTT.Parser()
        workState = nil; resinTemperature = nil; printFields = [:]; lastUpdate = nil
    }

    private func fail(_ message: String, revision: UUID) {
        guard generation == revision else { return }
        stop(); phase = .failed(message)
        guard wantsConnection else { return }
        let delay = retryDelay; retryDelay = min(retryDelay * 2, 60)
        let retry = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.generation == retry, self.wantsConnection else { return }
            self.connect()
        }
    }

    // MARK: Handshake

    private static func requestCredentials(host: String) async throws -> AnycubicLAN.Credentials {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 6; configuration.urlCache = nil
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let base = URL(string: "http://\(host):\(AnycubicLAN.httpPort)")!
        let (infoData, _) = try await session.data(from: base.appendingPathComponent("info"))
        let info = try JSONDecoder().decode(AnycubicLAN.Info.self, from: infoData)
        guard info.isLANMode else { throw ModelError.invalid("Turn on LAN Mode on the printer (Settings → Network).") }
        // Build the ctrl URL from the user-entered host rather than trusting the advertised one.
        var components = URLComponents(url: base.appendingPathComponent("ctrl"), resolvingAgainstBaseURL: false)!
        let nonce = String((0..<6).map { _ in "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789".randomElement()! })
        components.queryItems = try AnycubicLAN.signedQuery(token: info.token, timestamp: Int(Date().timeIntervalSince1970 * 1000),
                                                            nonce: nonce, did: UUID().uuidString.replacingOccurrences(of: "-", with: ""))
        var request = URLRequest(url: components.url!); request.httpMethod = "POST"
        let (ctrlData, _) = try await session.data(for: request)
        return try AnycubicLAN.credentials(fromCtrlResponse: ctrlData, token: info.token)
    }

    private static func explain(_ error: Error) -> String {
        if let error = error as? ModelError { return error.localizedDescription }
        let ns = error as NSError, underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError
        let unreachable = [ns, underlying].contains { $0?.domain == NSPOSIXErrorDomain && $0?.code == Int(EHOSTUNREACH) }
            || { if case .posix(.EHOSTUNREACH)? = error as? NWError { return true }; return false }()
        if unreachable { return "Can’t reach the printer. If it’s on, allow Resinroom in System Settings → Privacy & Security → Local Network." }
        if let code = (error as? URLError)?.code, [.timedOut, .cannotConnectToHost, .networkConnectionLost].contains(code) {
            return "Printer not reachable. Check the IP and that it’s on."
        }
        return "Connection failed: \(error.localizedDescription)"
    }

    // MARK: MQTT

    private func open(address: IPv4Address, credentials: AnycubicLAN.Credentials, revision: UUID) {
        guard let der = credentials.caCertificateDER, let anchor = SecCertificateCreateWithData(nil, der as CFData) else {
            fail("The printer sent an invalid certificate.", revision: revision); return
        }
        let tls = NWProtocolTLS.Options()
        // Pin to the CA the printer just supplied. The leaf names an IP, so check the chain, not the hostname.
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, trustRef, complete in
            let trust = sec_trust_copy_ref(trustRef).takeRetainedValue()
            SecTrustSetPolicies(trust, SecPolicyCreateBasicX509())
            SecTrustSetAnchorCertificates(trust, [anchor] as CFArray)
            SecTrustSetAnchorCertificatesOnly(trust, true)
            complete(SecTrustEvaluateWithError(trust, nil))
        }, .main)
        let connection = NWConnection(host: .ipv4(address), port: NWEndpoint.Port(rawValue: credentials.brokerPort)!, using: NWParameters(tls: tls))
        self.connection = connection
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                guard let self, self.generation == revision else { return }
                switch state {
                case .ready:
                    self.send(MQTT.connect(clientId: credentials.clientId, username: credentials.username, password: credentials.password, keepAlive: 60))
                    self.receive(revision: revision)
                case .failed(let error): self.fail(Self.explain(error), revision: revision)
                case .waiting(let error): self.fail(Self.explain(error), revision: revision)
                default: break
                }
            }
        }
        connection.start(queue: .main)
    }

    private func send(_ data: Data) { connection?.send(content: data, completion: .idempotent) }

    private func receive(revision: UUID) {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, complete, error in
            MainActor.assumeIsolated {
                guard let self, self.generation == revision else { return }
                if let data {
                    do { try self.parser.append(data).forEach { self.handle($0, revision: revision) } }
                    catch { self.fail("Printer sent malformed data.", revision: revision); return }
                }
                if let error { self.fail(Self.explain(error), revision: revision); return }
                if complete { self.fail("Printer closed the connection.", revision: revision); return }
                self.receive(revision: revision)
            }
        }
    }

    private func handle(_ packet: MQTT.Packet, revision: UUID) {
        guard let credentials else { return }
        switch packet {
        case .connAck(let code):
            guard code == 0 else { fail("Printer rejected the login (code \(code)).", revision: revision); return }
            send(MQTT.subscribe(packetId: 1, topics: AnycubicLAN.reportTopics(credentials)))
        case .subAck(_, let codes):
            guard codes.contains(where: { $0 != 0x80 }) else { fail("Printer refused status updates.", revision: revision); return }
            phase = .online; retryDelay = 5; lastUpdate = Date(); queryStatus()
            timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.generation == revision else { return }
                    // Properties arrive about every 5 s; a long silence means the link is dead.
                    if let last = self.lastUpdate, Date().timeIntervalSince(last) > 45 { self.fail("Printer stopped responding.", revision: revision); return }
                    self.send(MQTT.pingRequest); self.queryStatus()
                }
            }
        case .publish(_, let payload):
            guard let report = PrinterReport.decode(payload) else { return }
            lastUpdate = Date()
            switch report.type {
            case "status": workState = report.state
            case "properties": if let value = report.fields["resin_temp"].flatMap(Double.init) { resinTemperature = value }
            case "print": printFields = report.fields.merging(report.state.map { ["state": $0] } ?? [:]) { $1 }
            default: break
            }
        case .pingResponse, .other: break
        }
    }

    private func queryStatus() {
        guard let credentials else { return }
        let query = AnycubicLAN.statusQuery(credentials, timestamp: Int(Date().timeIntervalSince1970 * 1000), msgid: UUID().uuidString.lowercased())
        send(MQTT.publish(topic: query.topic, payload: query.payload))
    }
}
