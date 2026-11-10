import Foundation
import Network
import Security
import ResinroomCore

/// Printer LAN telemetry and explicitly requested camera/print controls. Never starts/uploads a print.
/// Photon P1: signed handshake, then MQTT over TLS (credentials live in memory for one connection).
/// Elegoo Saturn: SDCP over a plain WebSocket, no credentials.
@MainActor
final class PrinterLink: ObservableObject {
    enum Phase: Equatable { case off, connecting, online, failed(String) }

    /// Set by `PrinterStore` from the selected printer; not persisted here.
    var host = "" { didSet { if host != oldValue { notices = [] } } }
    var model: PrinterModel = .photonP1
    @Published private(set) var phase: Phase = .off {
        didSet {
            guard phase != oldValue else { return }
            if case .failed(let message) = phase { notice(message,warning:true) }
            else if phase == .online { notice("Printer connected") }
        }
    }
    @Published private(set) var workState: String?
    @Published private(set) var resinTemperature: Double?
    @Published private(set) var printFields: [String: String] = [:]
    @Published private(set) var lastUpdate: Date?

    struct Notice: Identifiable {
        let id = UUID(), date = Date()
        let message: String
        let warning: Bool
    }
    @Published private(set) var notices: [Notice] = []
    @Published private(set) var cameraRequested = false
    @Published private(set) var cameraURL: URL?
    @Published private(set) var cameraError: String?
    @Published private(set) var pendingControl: String?
    private var printUpdated: Date?
    private var controlRevision = UUID(), cameraRevision = UUID()
    private var queuedControl: (action:AnycubicLAN.DeviceAction,identity:String)?
    var job: PrinterJob { PrinterJob(fields:printFields,state:workState) }
    var canPause: Bool { phase == .online && job.isPrinting && pendingControl == nil }
    var canResume: Bool { phase == .online && job.isPaused && pendingControl == nil }
    var canStop: Bool { phase == .online && (job.isPrinting || job.isPaused) && pendingControl == nil }
    func notice(_ message: String,warning: Bool = false) {
        guard !message.isEmpty else { return }
        if let last = notices.first,last.message == message,Date().timeIntervalSince(last.date) < 30 { return }
        notices.insert(Notice(message:String(message.prefix(500)),warning:warning),at:0)
        if notices.count > 50 { notices.removeLast(notices.count-50) }
    }
    func refreshPrint() {
        guard phase == .online else { return }
        if model == .saturn4Ultra16K { sendElegoo(.status) } else { _ = command(.query) }
    }
    private func command(_ action: AnycubicLAN.DeviceAction) -> Bool {
        guard phase == .online, let credentials else { return false }
        do {
            let request = try AnycubicLAN.deviceCommand(credentials,action:action,timestamp:Int(Date().timeIntervalSince1970*1000),msgid:UUID().uuidString.lowercased())
            send(MQTT.publish(topic:request.topic,payload:request.payload)); return true
        } catch { notice("Couldn’t send printer request.",warning:true); return false }
    }
    func control(_ action: AnycubicLAN.DeviceAction) {
        guard [.pause,.resume,.stop].contains(action),pendingControl == nil,
              phase == .online,let identity = job.identity,
              (action == .resume ? job.isPaused : (action == .stop ? job.isPrinting || job.isPaused : job.isPrinting)) else { return }
        pendingControl = action.rawValue; controlRevision = UUID()
        let revision = controlRevision
        if model == .saturn4Ultra16K {
            // The Saturn's status is pushed as it changes, so the job checked above is current.
            sendElegoo(action == .pause ? .pause : action == .resume ? .resume : .stop)
            notice("\(action.rawValue.capitalized) requested"); return
        }
        // Refresh before sending a control; reject a changed job or no longer applicable state.
        queuedControl = (action,identity)
        refreshPrint()
        DispatchQueue.main.asyncAfter(deadline:.now()+10) { [weak self] in
            guard let self,self.controlRevision == revision,self.pendingControl != nil else { return }
            self.queuedControl = nil; self.pendingControl = nil
            self.notice("Printer did not confirm the request. Check its status before trying again.",warning:true)
        }
    }
    func setCameraEnabled(_ enabled: Bool) {
        cameraRevision = UUID(); cameraError = nil; cameraURL = nil
        if !enabled {
            if cameraRequested { _ = command(.stopCapture) }
            cameraRequested = false; return
        }
        guard phase == .online else { cameraRequested = false; cameraError = "Connect the printer to view its camera."; return }
        guard model == .photonP1 else { cameraRequested = false; cameraError = "This printer’s camera isn’t supported yet."; return }
        cameraRequested = command(.startCapture)
        let revision = cameraRevision
        DispatchQueue.main.asyncAfter(deadline:.now()+12) { [weak self] in
            guard let self,self.cameraRevision == revision,self.cameraRequested,self.cameraURL == nil else { return }
            self.cameraError = "The printer did not start its camera. Turn the camera off and on to retry."
            self.notice(self.cameraError!,warning:true)
        }
    }

    private(set) var wantsConnection = false
    private var handshake: Task<Void, Never>?
    private var connection: NWConnection?
    private var parser = MQTT.Parser()
    private var credentials: AnycubicLAN.Credentials?
    private var elegooSession: URLSession?
    private var elegooSocket: URLSessionWebSocketTask?
    private var mainboardID: String?
    private var timer: Timer?
    private var retryPolicy = ConnectionRetry()
    private var connectionDeadline: DispatchWorkItem?
    private var generation = UUID()

    var statusText: String {
        if isOffline { return "Offline" }
        return switch phase {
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

    var isOffline: Bool { phase != .online && retryPolicy.isOffline && wantsConnection }

    var connectionMenuStatus: String {
        if isOffline { return "Offline" }
        return switch phase {
        case .off: "Offline"
        case .connecting: "Connecting…"
        case .failed: wantsConnection ? "Reconnecting…" : "Offline"
        case .online: statusText
        }
    }
    var connectionMenuCanDisconnect: Bool { wantsConnection || phase == .connecting || phase == .online }

    /// For Settings › Printers, when working out why a printer won't connect.
    @Published private(set) var attempts = 0
    @Published private(set) var lastAttempt: Date?
    @Published private(set) var nextAttempt: Date?
    @Published private(set) var lastError: String?

    func connect() { retryPolicy.reset(); attempts = 0; beginConnectionAttempt() }

    private func beginConnectionAttempt() {
        let host = host.trimmingCharacters(in: .whitespaces)
        guard let address = IPv4Address(host) else { phase = .failed("Enter the printer’s IPv4 address."); return }
        stop(); wantsConnection = true; phase = .connecting
        attempts += 1; lastAttempt = Date(); nextAttempt = nil
        let revision = UUID(); generation = revision
        let deadline = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self,self.generation == revision,self.phase != .online else { return }
                self.fail("Printer connection timed out.",revision:revision)
            }
        }
        connectionDeadline = deadline
        DispatchQueue.main.asyncAfter(deadline:.now()+ConnectionRetry.attemptTimeout,execute:deadline)
        if model == .saturn4Ultra16K {
            handshake = Task {
                do {
                    let printer = try await PrinterDiscovery.askElegoo(host: host)
                    guard generation == revision else { return }
                    openElegoo(host: host, mainboardID: printer.mainboardID, revision: revision)
                } catch {
                    guard generation == revision, !Task.isCancelled else { return }
                    fail(Self.explain(error), revision: revision)
                }
            }
            return
        }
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

    func disconnect() { wantsConnection = false; retryPolicy.reset(); nextAttempt = nil; stop(); phase = .off }

    private func stop() {
        connectionDeadline?.cancel(); connectionDeadline = nil
        generation = UUID(); handshake?.cancel(); handshake = nil
        timer?.invalidate(); timer = nil
        if let connection { connection.send(content: MQTT.disconnect, completion: .idempotent); connection.cancel() }
        elegooSocket?.cancel(with: .goingAway, reason: nil); elegooSocket = nil
        elegooSession?.invalidateAndCancel(); elegooSession = nil; mainboardID = nil
        connection = nil; credentials = nil; parser = MQTT.Parser()
        workState = nil; resinTemperature = nil; printFields = [:]; lastUpdate = nil; printUpdated = nil
        cameraRequested = false; cameraURL = nil; cameraError = nil; cameraRevision = UUID()
        queuedControl = nil; pendingControl = nil; controlRevision = UUID()
    }

    private func fail(_ message: String, revision: UUID) {
        guard generation == revision else { return }
        stop()
        let delay = retryPolicy.failed()
        lastError = message
        phase = .failed(message)
        guard wantsConnection else { return }
        nextAttempt = Date().addingTimeInterval(delay)
        let retry = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.generation == retry, self.wantsConnection else { return }
            self.beginConnectionAttempt()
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
            connectionDeadline?.cancel(); connectionDeadline = nil; retryPolicy.reset()
            phase = .online; lastUpdate = Date(); lastError = nil; nextAttempt = nil; queryStatus(); refreshPrint()
            timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.generation == revision else { return }
                    // Properties arrive about every 5 s; a long silence means the link is dead.
                    if let last = self.lastUpdate, Date().timeIntervalSince(last) > 45 { self.fail("Printer stopped responding.", revision: revision); return }
                    self.send(MQTT.pingRequest); self.queryStatus(); self.refreshPrint()
                }
            }
        case .publish(_, let payload):
            guard let report = PrinterReport.decode(payload) else { return }
            lastUpdate = Date()
            if let code = report.code, code != 0 && code != 200 {
                notice(report.message ?? "Printer reported code \(code)",warning:true)
                if report.type == "video" { cameraError = report.message ?? "Camera request failed." }
                if report.type == "print",pendingControl != nil { queuedControl = nil; pendingControl = nil; controlRevision = UUID() }
                return
            }
            for (key,value) in report.fields where key.hasPrefix("check.") && !["0","-1","-2"].contains(value) {
                notice("Printer check \(key.dropFirst(6)): status \(value)",warning:true)
            }
            if report.type == "print",["monitor","autoOperation"].contains(report.action),let message = report.message,!message.isEmpty {
                notice(message,warning:true)
            }
            switch report.type {
            case "status":
                workState = report.state
                if ["free","idle"].contains(report.state ?? "") {
                    printFields = [:]; printUpdated = nil
                    if pendingControl == "stop",queuedControl == nil { pendingControl = nil; notice("Print stopped") }
                }
            case "properties": if let value = report.fields["resin_temp"].flatMap(Double.init) { resinTemperature = value }
            case "print":
                let oldState = job.state
                if let state = report.state,["printing","paused","finished","completed","stopped","cancelled","monitoring"].contains(state) {
                    printFields["state"] = state
                }
                if ["start","update","query","pause","resume","stop"].contains(report.action) {
                    printFields.merge(report.fields) { $1 }; printUpdated = Date()
                    if oldState != job.state { notice("Print status: \(job.state.capitalized)") }
                    if let queued = queuedControl {
                        guard report.state == "printing" || report.state == "paused",
                              report.fields["filename"] != nil else { return }
                        queuedControl = nil
                        guard job.identity == queued.identity,
                              queued.action == .resume ? job.isPaused : (queued.action == .stop ? job.isPrinting || job.isPaused : job.isPrinting) else {
                            pendingControl = nil; notice("Print changed before the request; no control was sent.",warning:true); return
                        }
                        if command(queued.action) { notice("\(queued.action.rawValue.capitalized) requested") }
                        else { pendingControl = nil }
                    } else if let pendingControl,
                              (pendingControl == "pause" && job.isPaused) || (pendingControl == "resume" && job.isPrinting) || (pendingControl == "stop" && ["stopped","cancelled","finished","completed"].contains(job.state)) {
                        self.pendingControl = nil; controlRevision = UUID(); notice("Printer confirmed \(pendingControl)")
                    }
                }
            case "video":
                if cameraRequested,report.action == "startCapture",report.state == "initSuccess" {
                    cameraURL = URL(string:"http://\(host):18088/flv")
                } else if cameraRequested,let message = report.message,!message.isEmpty {
                    cameraError = message; notice(message,warning:true)
                }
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

    // MARK: Elegoo (SDCP)

    private func openElegoo(host: String, mainboardID: String, revision: UUID) {
        guard let url = URL(string: "ws://\(host):\(ElegooSDCP.socketPort)/websocket") else { fail("Enter the printer’s IPv4 address.", revision: revision); return }
        let session = URLSession(configuration: .ephemeral)
        let socket = session.webSocketTask(with: url)
        elegooSession = session; elegooSocket = socket; self.mainboardID = mainboardID
        socket.resume()
        receiveElegoo(revision: revision)
        sendElegoo(.status); sendElegoo(.attributes)
    }

    func sendElegoo(_ command: ElegooSDCP.Command) {
        guard let elegooSocket, let mainboardID else { return }
        let id = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        elegooSocket.send(.string(ElegooSDCP.request(command, mainboardID: mainboardID, requestID: id,
                                                     timestamp: Int(Date().timeIntervalSince1970)))) { _ in }
    }

    private func receiveElegoo(revision: UUID) {
        elegooSocket?.receive { [weak self] result in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.generation == revision else { return }
                    switch result {
                    case .failure(let error): self.fail(Self.explain(error), revision: revision)
                    case .success(let message):
                        switch message {
                        case .string(let text): self.handleElegoo(text, revision: revision)
                        case .data(let data): self.handleElegoo(String(decoding: data, as: UTF8.self), revision: revision)
                        @unknown default: break
                        }
                        self.receiveElegoo(revision: revision)
                    }
                }
            }
        }
    }

    private func handleElegoo(_ text: String, revision: UUID) {
        lastUpdate = Date()
        if phase != .online {
            connectionDeadline?.cancel(); connectionDeadline = nil; retryPolicy.reset()
            phase = .online; lastError = nil; nextAttempt = nil
            timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.generation == revision else { return }
                    // Status only comes when something changes, so ask for it; silence after asking means the link is dead.
                    if let last = self.lastUpdate, Date().timeIntervalSince(last) > 45 { self.fail("Printer stopped responding.", revision: revision); return }
                    self.elegooSocket?.send(.string("ping")) { _ in }
                    self.sendElegoo(.status)
                }
            }
        }
        guard text != "pong", let message = ElegooSDCP.message(text) else { return }
        switch message.kind {
        case .status:
            if let state = message.machineState { workState = state }
            guard !message.printFields.isEmpty else { return }
            let oldState = job.state
            printFields.merge(message.printFields) { $1 }; printUpdated = Date()
            if oldState != job.state, job.name != nil { notice("Print status: \(job.state.capitalized)") }
            if let pendingControl,
               (pendingControl == "pause" && job.isPaused) || (pendingControl == "resume" && job.isPrinting)
                || (pendingControl == "stop" && ["stopped","finished"].contains(job.state)) {
                self.pendingControl = nil; controlRevision = UUID(); notice("Printer confirmed \(pendingControl)")
            }
        case .response(let command, let ack):
            if [129, 130, 131].contains(command), let ack, ack != 0, pendingControl != nil {
                pendingControl = nil; controlRevision = UUID()
                notice("Printer refused the request (code \(ack)).", warning: true)
            }
        case .other: break
        }
    }
}
