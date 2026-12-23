import Foundation
import Network
import Security
import os
import ResinroomCore

/// Printer LAN telemetry, camera, print controls, and sending a print when asked.
/// Photon P1: signed handshake, then MQTT over TLS (credentials live in memory for one connection); files go up over
/// HTTP and start over MQTT.
/// Elegoo Saturn: SDCP over a plain WebSocket, no credentials.
/// Creality HALOT: JSON over a plain WebSocket, with a token from the printer's network password (from the Keychain,
/// held only while connected); files go up over the same socket.
/// Phrozen (ChiTu board): G-code over UDP port 3000, no credentials; files go up in small numbered parts.
@MainActor
final class PrinterLink: ObservableObject {
    enum Phase: Equatable { case off, connecting, online, failed(String) }

    /// Set by `PrinterStore` from the selected printer; not persisted here.
    var host = "" { didSet { if host != oldValue { notices = [] } } }
    var model: PrinterModel = .fallback
    /// A HALOT's network password, set by `PrinterStore` from the Keychain. Never logged.
    var password: String?
    @Published private(set) var phase: Phase = .off {
        didSet {
            guard phase != oldValue else { return }
            if case .failed(let message) = phase { notice(message,warning:true,aboutPrint:false) }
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
        /// False for the connection's own news (can't reach it), which is never a warning about the print.
        var aboutPrint = true
        /// A refused or unconfirmed pause, resume or stop: worth a moment's warning, not one that lasts the whole print.
        var expires: Date? = nil
    }
    @Published private(set) var notices: [Notice] = []
    /// The pre-print checks' latest statuses by name (see `PrinterJob.preprintChecks`), for "3 of 5" while starting.
    @Published private(set) var preprintChecks: [String: String] = [:]
    /// The P1's light, as the printer last reported it (nil until it has).
    @Published private(set) var lightOn: Bool?
    @Published private(set) var cameraRequested = false
    @Published private(set) var cameraURL: URL?
    @Published private(set) var cameraError: String?
    @Published private(set) var pendingControl: String?
    private var printUpdated: Date?
    private var controlRevision = UUID(), cameraRevision = UUID()
    private var queuedControl: (action:AnycubicLAN.DeviceAction,identity:String)?
    var job: PrinterJob { PrinterJob(fields:printFields,state:workState) }
    /// Nothing to pause during the checks: the P1 refuses it then (code 9000; its own screen offers only Stop).
    var canPause: Bool { phase == .online && job.isPrinting && !job.isStarting && pendingControl == nil }
    var canResume: Bool { phase == .online && job.isPaused && pendingControl == nil }
    var canStop: Bool { phase == .online && (job.isPrinting || job.isPaused) && pendingControl == nil }
    func notice(_ message: String,warning: Bool = false,aboutPrint: Bool = true,lasts: TimeInterval? = nil) {
        guard !message.isEmpty else { return }
        if lasts == nil,let last = notices.first,last.message == message,Date().timeIntervalSince(last.date) < 30 { return }
        notices.insert(Notice(message:String(message.prefix(500)),warning:warning,aboutPrint:aboutPrint,
                              expires:lasts.map { Date().addingTimeInterval($0) }),at:0)
        // Redraw when it lapses, even if the printer has gone quiet (paused).
        if let lasts { DispatchQueue.main.asyncAfter(deadline:.now()+lasts+0.1) { [weak self] in self?.objectWillChange.send() } }
        if notices.count > 50 { notices.removeLast(notices.count-50) }
    }
    func refreshPrint() {
        guard phase == .online else { return }
        switch model.connection {
        case .elegooSDCP: sendElegoo(.status)
        case .crealityHalot: sendHalotStatus()
        case .chituNetwork: sendChitu(ChituNetwork.status)
        default: _ = command(.query)
        }
    }
    private func command(_ action: AnycubicLAN.DeviceAction) -> Bool {
        guard phase == .online, let credentials else { return false }
        // Pause, resume and stop name the print, or the printer ignores them.
        let task = [.pause, .resume, .stop].contains(action) ? printFields["taskid"] : nil
        do {
            let request = try AnycubicLAN.deviceCommand(credentials,action:action,taskID:task,timestamp:Int(Date().timeIntervalSince1970*1000),msgid:UUID().uuidString.lowercased())
            send(MQTT.publish(topic:request.topic,payload:request.payload)); return true
        } catch { notice("Couldn’t send printer request.",warning:true); return false }
    }
    func control(_ action: AnycubicLAN.DeviceAction) {
        let applies = action == .resume ? job.isPaused : (action == .stop ? job.isPrinting || job.isPaused : job.isPrinting)
        guard [.pause,.resume,.stop].contains(action),pendingControl == nil,
              phase == .online,let identity = job.identity, applies else {
            // Never silently: Settings › Printers › Recent says why.
            notice("\(action.rawValue.capitalized) not sent: " + (pendingControl != nil ? "already waiting on \(pendingControl!)" : phase != .online ? "not connected"
                  : job.identity == nil ? "no task id or file name yet" : "doesn't apply in state \(job.state)"))
            return
        }
        pendingControl = action.rawValue; controlRevision = UUID(); busyRetries = 0
        let revision = controlRevision
        if model.connection == .elegooSDCP {
            // The Saturn's status is pushed as it changes, so the job checked above is current.
            sendElegoo(action == .pause ? .pause : action == .resume ? .resume : .stop)
            notice("\(action.rawValue.capitalized) requested")
            // A resin printer finishes the layer under way before it pauses or stops, so it gets longer to confirm.
            controlTimeout(revision, after: 60); return
        }
        if model.connection == .chituNetwork {
            sendChitu(action == .pause ? ChituNetwork.pause : action == .resume ? ChituNetwork.resume : ChituNetwork.stop)
            notice("\(action.rawValue.capitalized) requested")
            controlTimeout(revision, after: 60); return
        }
        if model.connection == .crealityHalot {
            // One command pauses and resumes; the status poll confirms it.
            sendHalot(CrealityHalot.request(action == .stop ? .stop : .pause, token: halotToken))
            notice("\(action.rawValue.capitalized) requested")
            controlTimeout(revision, after: 60); return
        }
        if job.isStarting || job.isPaused || job.compensationLayer != nil {
            // During its pre-print checks, Z bottom compensation, and while paused, the P1 doesn't answer a print query, so there's nothing to
            // refresh from: send now, for the print the last report described (task -1 until the first layer).
            if command(action) { notice("\(action.rawValue.capitalized) requested") } else { pendingControl = nil; return }
        } else {
        // Refresh before sending a control; reject a changed job or no longer applicable state.
        queuedControl = (action,identity)
        refreshPrint()
        }
        controlTimeout(revision)
    }
    private func controlTimeout(_ revision: UUID, after seconds: Double = 10) {
        DispatchQueue.main.asyncAfter(deadline:.now()+seconds) { [weak self] in
            guard let self,self.controlRevision == revision,self.pendingControl != nil else { return }
            self.queuedControl = nil; self.pendingControl = nil
            self.notice("Printer did not confirm the request. Check its status before trying again.",warning:true,lasts:30)
        }
    }
    /// Code 102 is the P1 saying it's busy: it reports Paused while the plate is still rising, and refuses a Resume
    /// sent a couple of seconds later. Try again quietly a few times before saying anything.
    var busyRetries = 0
    static let busyRetryDelay: TimeInterval = 3
    /// Switches the printer's light; the button follows the printer's answer.
    func setLight(_ on: Bool) {
        guard phase == .online, model.hasLight, let credentials else { return }
        guard let request = try? AnycubicLAN.light(credentials, on: on, timestamp: Int(Date().timeIntervalSince1970 * 1000),
                                                    msgid: UUID().uuidString.lowercased()) else { return }
        send(MQTT.publish(topic: request.topic, payload: request.payload))
    }
    private func queryLight() {
        guard let credentials, let request = try? AnycubicLAN.light(credentials, on: nil, timestamp: Int(Date().timeIntervalSince1970 * 1000),
                                                                      msgid: UUID().uuidString.lowercased()) else { return }
        send(MQTT.publish(topic: request.topic, payload: request.payload))
    }

    func setCameraEnabled(_ enabled: Bool) {
        cameraRevision = UUID(); cameraError = nil; cameraURL = nil
        let elegoo = model.connection == .elegooSDCP
        if !enabled {
            if cameraRequested { if elegoo { sendElegoo(.video, data: ["Enable": 0]) } else { _ = command(.stopCapture) } }
            cameraRequested = false; return
        }
        guard phase == .online else { cameraRequested = false; cameraError = "Connect the printer to view its camera."; return }
        guard model.hasCamera else { cameraRequested = false; cameraError = "This printer’s camera isn’t supported yet."; return }
        // The Saturn answers Cmd 386 with its RTSP address (see handleElegoo).
        if elegoo { sendElegoo(.video, data: ["Enable": 1]); cameraRequested = elegooSocket != nil } else { cameraRequested = command(.startCapture) }
        let revision = cameraRevision
        DispatchQueue.main.asyncAfter(deadline:.now()+12) { [weak self] in
            guard let self,self.cameraRevision == revision,self.cameraRequested,self.cameraURL == nil else { return }
            self.cameraError = "The printer did not start its camera. Turn the camera off and on to retry."
            self.notice(self.cameraError!,warning:true)
        }
    }

    // MARK: Sending

    /// A print on its way: uploading, then started and waiting for the printer to report it printing.
    struct Sending: Equatable {
        let name: String
        var sent: Int64
        let total: Int64
        let began = Date()
        var started = false
    }
    @Published private(set) var sending: Sending?
    private var sendTask: Task<Void, Never>?
    private var sendDone: ((String?) -> Void)?
    /// Printers that take prints over the network, once connected and not busy (an Anycubic needs LAN Mode on).
    var canSend: Bool { model.canSend && phase == .online && sending == nil && !job.isPrinting && !job.isPaused }

    /// Uploads the file to the printer, then starts it. `done` gets nil once the printer reports it printing, or why not.
    func sendPrint(_ file: Data, name: String, preview: Data?, options: AnycubicLAN.PrintOptions, done: @escaping (String?) -> Void) {
        if model.connection == .elegooSDCP { sendElegooPrint(file, name: name, preview: preview, done: done); return }
        if model.connection == .crealityHalot { sendHalotPrint(file, name: name, preview: preview, done: done); return }
        if model.connection == .chituNetwork { sendChituPrint(file, name: name, preview: preview, done: done); return }
        let fileName = AnycubicLAN.printFileName(name, extension: model.definition.file.extension)
        if let preview { PrintPreviews.save(preview, for: fileName) }
        guard canSend, let request = AnycubicLAN.uploadRequest(host: host, fileName: fileName) else {
            done(model.canSend ? "The printer isn’t ready for a new print." : "Sending to this printer isn’t available yet."); return
        }
        sending = Sending(name: fileName, sent: 0, total: Int64(file.count)); sendDone = done; preprintChecks = [:]
        let progress = UploadProgress { [weak self] sent in
            Task { @MainActor in
                guard let self, self.sending?.name == fileName, self.sending?.started == false else { return }
                self.sending?.sent = sent
            }
        }
        sendTask = Task {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 60; configuration.timeoutIntervalForResource = 30 * 60
            let session = URLSession(configuration: configuration)
            defer { session.finishTasksAndInvalidate() }
            do {
                let (body, _) = try await session.upload(for: request, from: file, delegate: progress)
                try Task.checkCancellation()
                guard AnycubicLAN.uploadAccepted(body) else { finishSending(failure: "The printer didn’t accept the file."); return }
                guard phase == .online, let credentials else {
                    finishSending(failure: "The printer disconnected before the print could start. The file is on the printer."); return
                }
                let start = try AnycubicLAN.startPrint(credentials, fileName: fileName, file: file, options: options,
                                                       timestamp: Int(Date().timeIntervalSince1970 * 1000), msgid: UUID().uuidString.lowercased())
                sending?.sent = Int64(file.count); sending?.started = true
                send(MQTT.publish(topic: start.topic, payload: start.payload))
                // The printer checks itself first (resin, plate, levelling), which takes a while.
                try await Task.sleep(for: .seconds(180))
                finishSending(failure: "The printer didn’t confirm the print started. Check its screen.")
            } catch is CancellationError {
            } catch {
                if (error as? URLError)?.code == .cancelled { return }
                let ns = error as NSError
                Self.log.notice("Anycubic upload failed at \(self.sending?.sent ?? 0, privacy: .public)/\(self.sending?.total ?? 0, privacy: .public): \(ns.domain, privacy: .public) \(ns.code, privacy: .public)")
                finishSending(failure: "Sending failed. " + Self.explain(error, uploading: true))
            }
        }
    }

    /// The Saturn: upload in 1 MB parts over HTTP, wait for the printer to check the file and list it under its own name,
    /// then start it (Cmd 128) and wait for its status to say printing.
    private func sendElegooPrint(_ file: Data, name: String, preview: Data?, done: @escaping (String?) -> Void) {
        let fileName = ElegooSDCP.printFileName(name)
        if let preview { PrintPreviews.save(preview, for: fileName) }
        guard canSend, let url = ElegooSDCP.uploadURL(host: host) else {
            done("The printer isn’t ready for a new print."); return
        }
        sending = Sending(name: fileName, sent: 0, total: Int64(file.count)); sendDone = done
        elegooFiles = nil; elegooStartAck = nil
        let md5 = ElegooSDCP.md5(file), uploadID = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        sendTask = Task {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 60; configuration.timeoutIntervalForResource = 30 * 60
            let session = URLSession(configuration: configuration)
            defer { session.finishTasksAndInvalidate() }
            do {
                var offset = 0
                while offset < file.count {
                    let end = min(file.count, offset + ElegooSDCP.uploadChunk), base = Int64(offset)
                    let part = ElegooSDCP.uploadPart(file.subdata(in: offset..<end), offset: offset, total: file.count, md5: md5,
                                                    uploadID: uploadID, fileName: fileName, boundary: "resinroom" + uploadID)
                    var request = URLRequest(url: url); request.httpMethod = "POST"
                    request.setValue(part.contentType, forHTTPHeaderField: "Content-Type")
                    let progress = UploadProgress { [weak self] sent in
                        Task { @MainActor in
                            guard let self, self.sending?.name == fileName, self.sending?.started == false else { return }
                            self.sending?.sent = min(Int64(file.count), base + sent * Int64(end - offset) / Int64(max(part.body.count, 1)))
                        }
                    }
                    let (body, _) = try await session.upload(for: request, from: part.body, delegate: progress)
                    try Task.checkCancellation()
                    guard ElegooSDCP.uploadAccepted(body) else { finishSending(failure: "The printer didn’t accept the file."); return }
                    offset = end; sending?.sent = Int64(offset)
                }
                // The printer checks the file's MD5, then lists it under its own name.
                var listed = false
                for _ in 0..<60 where !listed {
                    elegooFiles = nil; sendElegoo(.fileList, data: ["Url": "/local/"])
                    try await Task.sleep(for: .seconds(1))
                    listed = elegooFiles.map { ElegooSDCP.listed(fileName, in: $0) } ?? false
                }
                guard listed else { finishSending(failure: "The printer didn’t finish checking the file. Check its screen."); return }
                guard phase == .online else { finishSending(failure: "The printer disconnected before the print could start. The file is on the printer."); return }
                sending?.started = true
                // Right after the upload the printer is still busy with the file for a moment, and refuses a start
                // (Ack 1) until it reports itself free. Wait for that, then start, asking again while it says busy.
                for _ in 0..<20 where workState != "free" { sendElegoo(.status); try await Task.sleep(for: .seconds(1)) }
                var refused: Int?
                for _ in 0..<15 {
                    elegooStartAck = nil
                    sendElegoo(.start, data: ElegooSDCP.startData(fileName))
                    for _ in 0..<20 where elegooStartAck == nil { try await Task.sleep(for: .milliseconds(250)) }
                    refused = elegooStartAck.flatMap { $0 == 0 ? nil : $0 }
                    if refused != 1 { break }
                    try await Task.sleep(for: .seconds(2))
                }
                if let ack = refused { finishSending(failure: ElegooSDCP.startRefusal(ack)); return }
                try await Task.sleep(for: .seconds(120))
                finishSending(failure: "The printer didn’t confirm the print started. Check its screen.")
            } catch is CancellationError {
            } catch {
                if (error as? URLError)?.code == .cancelled { return }
                let ns = error as NSError
                Self.log.notice("Elegoo upload failed at \(self.sending?.sent ?? 0, privacy: .public)/\(self.sending?.total ?? 0, privacy: .public): \(ns.domain, privacy: .public) \(ns.code, privacy: .public)")
                finishSending(failure: "Sending failed. " + Self.explain(error, uploading: true))
            }
        }
    }
    /// A HALOT: announce the file, send it in 1 MiB parts (zlib-packed when the printer asks), each answered with how
    /// much has arrived; the printer checks it, then it's started by name and the status poll confirms it printing.
    private func sendHalotPrint(_ file: Data, name: String, preview: Data?, done: @escaping (String?) -> Void) {
        let fileName = CrealityHalot.printFileName(name, extension: model.definition.file.extension)
        if let preview { PrintPreviews.save(preview, for: fileName) }
        guard canSend, halotSocket != nil else { done("The printer isn’t ready for a new print."); return }
        sending = Sending(name: fileName, sent: 0, total: Int64(file.count)); sendDone = done
        halotInbox = []
        sendTask = Task {
            var announced = false
            do {
                sendHalot(CrealityHalot.startFile(fileName, file: file)); announced = true
                let answer = try await halotReply(["START_FILE"], timeout: 30)
                if answer.errorCode == 1 {
                    announced = false
                    finishSending(failure: "The printer is still receiving another file. Restart it, then try again."); return
                }
                guard answer.errorCode == 0 else { finishSending(failure: "The printer refused the file (code \(answer.errorCode))."); return }
                let compress = ["true", "1"].contains(answer["compress"] ?? "")
                var offset = 0, check: CrealityHalot.Message?
                while offset < file.count, check == nil {
                    let end = min(file.count, offset + CrealityHalot.uploadChunk)
                    guard let socket = halotSocket else { throw ModelError.invalid("The printer disconnected.") }
                    try await socket.send(.data(CrealityHalot.uploadPart(file.subdata(in: offset..<end), compress: compress)))
                    let reply = try await halotReply(["START_DATA", "CHECK_DATA"], timeout: 60)
                    if reply.command == "CHECK_DATA" { check = reply; break }
                    guard reply.errorCode == 0 else { throw ModelError.invalid("The printer stopped the upload (code \(reply.errorCode)).") }
                    offset = end; sending?.sent = Int64(offset)
                }
                sending?.sent = Int64(file.count)
                let checked: CrealityHalot.Message
                if let check { checked = check } else { checked = try await halotReply(["CHECK_DATA"], timeout: 120) }
                announced = false
                // Accepted is 1 on the HALOT-R6, 0 on the Mage Pro.
                guard ["0", "1"].contains(checked["checkstate"] ?? "") else {
                    finishSending(failure: "The printer rejected the file (check \(checked["checkstate"] ?? "?"))."); return
                }
                guard phase == .online else { finishSending(failure: "The printer disconnected before the print could start. The file is on the printer."); return }
                sending?.started = true
                sendHalot(CrealityHalot.request(.start, token: halotToken, fields: ["filename": fileName]))
                try await Task.sleep(for: .seconds(120))
                finishSending(failure: "The printer didn’t confirm the print started. Check its screen.")
            } catch {
                // A half-sent file stays tied to this connection and blocks the next upload until it's cancelled.
                if announced { sendHalot(CrealityHalot.cancelFile(fileName, file: file)) }
                if error is CancellationError { return }
                finishSending(failure: "Sending failed. " + Self.explain(error, uploading: true))
            }
        }
    }

    /// Waits for the HALOT's next answer of one of these kinds during an upload.
    private func halotReply(_ commands: [String], timeout: Double) async throws -> CrealityHalot.Message {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            try Task.checkCancellation()
            if let i = halotInbox.firstIndex(where: { commands.contains($0.command ?? "") }) { return halotInbox.remove(at: i) }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw ModelError.invalid("The printer stopped answering.")
    }

    /// A ChiTu board: open the file by name, send it in 1280-byte parts (each answered "ok", sent again if not), close it,
    /// then start it by name; the status poll confirms it printing. Status polling pauses while the parts go up, so
    /// every answer then is the upload's.
    private func sendChituPrint(_ file: Data, name: String, preview: Data?, done: @escaping (String?) -> Void) {
        let fileName = ChituNetwork.printFileName(name, extension: model.definition.file.extension)
        if let preview { PrintPreviews.save(preview, for: fileName) }
        guard canSend, chituConnection != nil else { done("The printer isn’t ready for a new print."); return }
        sending = Sending(name: fileName, sent: 0, total: Int64(file.count)); sendDone = done
        chituInbox = []
        sendTask = Task {
            var open = false
            do {
                sendChitu(ChituNetwork.closeFile); _ = await chituReply(timeout: 2) // Closes a file left open by an earlier try.
                chituInbox = []
                sendChitu(ChituNetwork.beginUpload(fileName)); open = true
                guard let begin = await chituReply(timeout: 10), begin.hasPrefix("ok") else {
                    throw ModelError.invalid("The printer didn’t open the file for writing.")
                }
                var offset = 0, sentParts = 0
                while offset < file.count {
                    let end = min(file.count, offset + ChituNetwork.chunk)
                    let part = ChituNetwork.part(file.subdata(in: offset..<end), offset: offset)
                    var tries = 0
                    while true {
                        try Task.checkCancellation()
                        chituInbox = []
                        chituConnection?.send(content: part, completion: .idempotent)
                        if let reply = await chituReply(timeout: 2), reply.hasPrefix("ok") { break }
                        tries += 1
                        guard tries < 5 else { throw ModelError.invalid("The printer stopped answering during the upload.") }
                    }
                    offset = end; sentParts += 1
                    if sentParts % 32 == 0 || offset == file.count { sending?.sent = Int64(offset) }
                }
                chituInbox = []
                sendChitu(ChituNetwork.endUpload); open = false
                var saved = false
                for _ in 0..<3 where !saved {
                    guard let reply = await chituReply(timeout: 20) else { break }
                    saved = reply.contains("Done saving") || reply.hasPrefix("ok")
                }
                guard saved else { finishSending(failure: "The printer didn’t confirm it saved the file. Check its screen."); return }
                guard phase == .online else { finishSending(failure: "The printer disconnected before the print could start. The file is on the printer."); return }
                sending?.started = true
                sendChitu(ChituNetwork.start(fileName))
                try await Task.sleep(for: .seconds(120))
                finishSending(failure: "The printer didn’t confirm the print started. Check its screen.")
            } catch {
                if open { sendChitu(ChituNetwork.endUpload) } // Also ends an upload half done.
                if error is CancellationError { return }
                finishSending(failure: "Sending failed. " + Self.explain(error, uploading: true))
            }
        }
    }

    /// The board's next answer during an upload, or nil after `timeout` seconds.
    private func chituReply(timeout: Double) async -> String? {
        if !chituInbox.isEmpty { return chituInbox.removeFirst() }
        return await withCheckedContinuation { continuation in
            let id = UUID(); chituWaiterID = id
            chituWaiter = continuation
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.chituWaiterID == id, let waiter = self.chituWaiter else { return }
                    self.chituWaiter = nil; waiter.resume(returning: nil)
                }
            }
        }
    }

    /// The Saturn's last file list and its answer to a start, while sending.
    private var elegooFiles: [String]?, elegooStartAck: Int?

    /// Stops an upload that's still going. Once the print has been started, use Stop instead.
    func cancelSending() {
        guard let sending, !sending.started else { return }
        sendTask?.cancel(); sendTask = nil; self.sending = nil; sendDone = nil
        notice("Sending cancelled")
    }

    private func finishSending(failure: String?) {
        guard let sending else { return }
        let done = sendDone
        sendTask?.cancel(); sendTask = nil; self.sending = nil; sendDone = nil
        if let failure { notice(failure, warning: true) } else { notice("Printing \(sending.name)") }
        done?(failure)
    }

    private(set) var wantsConnection = false
    /// The saved printer's own ID. A printer answering with another one isn't connected to: its address was reused.
    var expectedID: String?
    /// The printer is online, with its ID if it gives one; and an attempt to connect that failed (not a dropped connection).
    var identified: ((String?) -> Void)?, attemptFailed: (() -> Void)?
    private var handshake: Task<Void, Never>?
    private var connection: NWConnection?
    private var parser = MQTT.Parser()
    private var credentials: AnycubicLAN.Credentials?
    private var elegooSession: URLSession?
    private var elegooSocket: URLSessionWebSocketTask?
    private var mainboardID: String?
    private var halotSession: URLSession?
    private var halotSocket: URLSessionWebSocketTask?
    /// The token form the printer accepted (see `CrealityHalot.token`), and answers to upload commands.
    private var halotExtended = true, halotTriedBoth = false, halotToken: String?
    private var halotInbox: [CrealityHalot.Message] = []
    private var chituConnection: NWConnection?
    /// Answers during an upload, and the upload waiting for the next one.
    private var chituInbox: [String] = [], chituWaiter: CheckedContinuation<String?, Never>?, chituWaiterID = UUID()
    /// The file the printer says it has selected (`M4006`), for the print's name.
    private var chituName: String?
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
            case "free": "Ready"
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
    /// The last attempt failed because macOS refused Resinroom local network access, not because the printer was off.
    @Published private(set) var localNetworkBlocked = false
    /// Counts attempts that ended, connected or not. A refusal can come back before the screen updates, leaving `phase`
    /// exactly as it was, so this is what to watch to know an attempt is over.
    @Published private(set) var finishedAttempts = 0
    private static let log = Logger(subsystem: "com.robbietilton.Resinroom", category: "connection")

    func connect() { retryPolicy.reset(); attempts = 0; beginConnectionAttempt() }

    private func beginConnectionAttempt() {
        let host = host.trimmingCharacters(in: .whitespaces)
        guard let address = IPv4Address(host) else { phase = .failed("Enter the printer’s IPv4 address."); return }
        stop(clean: phase == .online); wantsConnection = true; phase = .connecting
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
        if model.connection == .crealityHalot { openHalot(host: host, revision: revision); return }
        if model.connection == .chituNetwork { openChitu(address: address, revision: revision); return }
        if model.connection == .elegooSDCP {
            handshake = Task {
                do {
                    let printer = try await PrinterDiscovery.askElegoo(host: host)
                    guard generation == revision else { return }
                    guard isExpected(printer.mainboardID) else { fail(Self.otherPrinter, revision: revision); return }
                    openElegoo(host: host, mainboardID: printer.mainboardID, revision: revision)
                } catch {
                    guard generation == revision, !Task.isCancelled else { return }
                    localNetworkBlocked = Self.isLocalNetworkRefusal(error)
                    fail(Self.explain(error), revision: revision)
                }
            }
            return
        }
        handshake = Task {
            do {
                let credentials = try await Self.requestCredentials(host: host)
                guard generation == revision else { return }
                guard isExpected(credentials.deviceId) else { fail(Self.otherPrinter, revision: revision); return }
                self.credentials = credentials
                open(address: address, credentials: credentials, revision: revision)
            } catch {
                guard generation == revision, !Task.isCancelled else { return }
                localNetworkBlocked = Self.isLocalNetworkRefusal(error)
                fail(Self.explain(error), revision: revision)
            }
        }
    }

    private static let otherPrinter = "Another printer is using this address."
    private func isExpected(_ id: String) -> Bool { expectedID == nil || expectedID == id }

    /// True when an open session should flush a clean disconnect (or camera stop) before the app terminates.
    var hasActiveConnection: Bool {
        phase == .online && (connection != nil || (elegooSocket != nil && cameraRequested))
    }

    func disconnect() {
        wantsConnection = false; retryPolicy.reset(); nextAttempt = nil
        stop(clean: true); phase = .off
    }

    /// Disconnects and waits briefly for the camera-stop and disconnect packets to flush onto the wire before `completion` runs.
    func disconnectAndFlush(timeout: Double = 0.35, completion: @escaping () -> Void) {
        wantsConnection = false; retryPolicy.reset(); nextAttempt = nil
        stop(clean: true, flushTimeout: timeout, completion: completion)
        phase = .off
    }

    /// Builds the bytes flushed on a clean Anycubic disconnect: `stopCapture` if the camera was active, followed by `MQTT.disconnect`.
    private func cleanDisconnectPayload(stopCamera: Bool, credentials: AnycubicLAN.Credentials?) -> Data {
        var payload = Data()
        if stopCamera, let credentials,
           let request = try? AnycubicLAN.deviceCommand(credentials, action: .stopCapture, taskID: nil,
                                                        timestamp: Int(Date().timeIntervalSince1970 * 1000),
                                                        msgid: UUID().uuidString.lowercased()) {
            payload.append(MQTT.publish(topic: request.topic, payload: request.payload))
        }
        payload.append(MQTT.disconnect)
        return payload
    }

    @MainActor
    private final class FinishOnce {
        private var done = false
        func run(_ body: () -> Void) {
            guard !done else { return }
            done = true
            body()
        }
    }

    private func stop(clean: Bool = false, flushTimeout: Double = 0.35, completion: (() -> Void)? = nil) {
        let wasOnline = phase == .online
        let stopCamera = clean && wasOnline && cameraRequested
        let savedConnection = connection, savedCredentials = credentials
        let savedElegooSocket = elegooSocket, savedElegooSession = elegooSession, savedMainboardID = mainboardID

        connectionDeadline?.cancel(); connectionDeadline = nil
        generation = UUID(); handshake?.cancel(); handshake = nil
        timer?.invalidate(); timer = nil
        connection = nil; credentials = nil; parser = MQTT.Parser()
        elegooSocket = nil; elegooSession = nil; mainboardID = nil
        halotSocket?.cancel(with: .goingAway, reason: nil); halotSocket = nil
        halotSession?.invalidateAndCancel(); halotSession = nil; halotToken = nil; halotInbox = []
        chituConnection?.cancel(); chituConnection = nil; chituInbox = []; chituName = nil
        if let waiter = chituWaiter { chituWaiter = nil; waiter.resume(returning: nil) }
        workState = nil; resinTemperature = nil; printFields = [:]; lastUpdate = nil; printUpdated = nil; lightOn = nil; preprintChecks = [:]
        cameraRequested = false; cameraURL = nil; cameraError = nil; cameraRevision = UUID()
        queuedControl = nil; pendingControl = nil; controlRevision = UUID()

        if clean, wasOnline, let mqtt = savedConnection {
            savedElegooSocket?.cancel(with: .goingAway, reason: nil); savedElegooSession?.invalidateAndCancel()
            let payload = cleanDisconnectPayload(stopCamera: stopCamera, credentials: savedCredentials)
            let once = FinishOnce()
            let finish = { once.run { mqtt.cancel(); completion?() } }
            mqtt.send(content: payload, completion: .contentProcessed { _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { finish() } }
            })
            DispatchQueue.main.asyncAfter(deadline: .now() + flushTimeout) { MainActor.assumeIsolated { finish() } }
            return
        }

        savedConnection?.cancel()

        if stopCamera, let socket = savedElegooSocket, let id = savedMainboardID {
            let text = ElegooSDCP.request(.video, mainboardID: id,
                                          requestID: UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(),
                                          timestamp: Int(Date().timeIntervalSince1970), data: ["Enable": 0])
            let once = FinishOnce()
            let finish = {
                once.run {
                    socket.cancel(with: .goingAway, reason: nil)
                    savedElegooSession?.invalidateAndCancel()
                    completion?()
                }
            }
            socket.send(.string(text)) { _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { finish() } }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + flushTimeout) { MainActor.assumeIsolated { finish() } }
            return
        }

        savedElegooSocket?.cancel(with: .goingAway, reason: nil)
        savedElegooSession?.invalidateAndCancel()
        completion?()
    }

    private func fail(_ message: String, revision: UUID) {
        guard generation == revision else { return }
        let attempting = phase == .connecting
        stop()
        let delay = retryPolicy.failed()
        lastError = message
        phase = .failed(message)
        finishedAttempts += 1
        guard wantsConnection else { return }
        nextAttempt = Date().addingTimeInterval(delay)
        let retry = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.generation == retry, self.wantsConnection else { return }
            self.beginConnectionAttempt()
        }
        if attempting { attemptFailed?() }
    }

    // MARK: Handshake

    static func requestCredentials(host: String) async throws -> AnycubicLAN.Credentials {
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

    /// macOS turns a Local Network refusal into "not connected to the internet", which can't be true of a printer on the
    /// same network, so that error alone means it's macOS.
    static func isLocalNetworkRefusal(_ error: Error) -> Bool {
        let ns = error as NSError, underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError
        let refused = ns.domain == NSURLErrorDomain && ns.code == NSURLErrorNotConnectedToInternet
        log.notice("Connection failed: \(ns.domain, privacy: .public) \(ns.code, privacy: .public), underlying \(underlying?.domain ?? "-", privacy: .public) \(underlying?.code ?? 0, privacy: .public); Local Network refusal: \(refused, privacy: .public)")
        return refused
    }

    private static func explain(_ error: Error, uploading: Bool = false) -> String {
        if let error = error as? ModelError { return error.localizedDescription }
        let ns = error as NSError, underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError
        // macOS reports a Local Network refusal as "not connected to the internet" or "host unreachable".
        let unreachable = ns.code == NSURLErrorNotConnectedToInternet
            || [ns, underlying].contains { $0?.domain == NSPOSIXErrorDomain && $0?.code == Int(EHOSTUNREACH) }
            || { if case .posix(.EHOSTUNREACH)? = error as? NWError { return true }; return false }()
        if unreachable { return "Can’t reach the printer. If it’s on, allow Resinroom in System Settings → Privacy & Security → Local Network." }
        if let code = (error as? URLError)?.code {
            if uploading {
                switch code {
                case .timedOut:
                    return "The printer stopped accepting the file (timed out). Check its storage or restart it, then try again."
                case .networkConnectionLost:
                    return "The printer closed the upload connection. Check its storage or restart it, then try again."
                case .cannotConnectToHost:
                    return "Couldn’t connect to the printer’s upload port. Check that it’s on and not busy."
                default: break
                }
            } else if [.timedOut, .cannotConnectToHost, .networkConnectionLost].contains(code) {
                return "Printer not reachable. Check the IP and that it’s on."
            }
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
            phase = .online; lastUpdate = Date(); lastError = nil; nextAttempt = nil; localNetworkBlocked = false; finishedAttempts += 1
            identified?(credentials.deviceId)
            queryStatus(); refreshPrint(); queryLight()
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
            if report.type == "print" {
                let names = Set(PrinterJob.preprintChecks.map(\.name))
                for (key, value) in report.fields where key.hasPrefix("check.") && names.contains(String(key.dropFirst(6))) {
                    preprintChecks[String(key.dropFirst(6))] = value
                }
            }
            if report.isFailure {
                let code = report.code ?? 0
                let message = report.message.flatMap { $0.isEmpty ? nil : $0 }
                if report.type == "print", report.action == "start", sending != nil {
                    finishSending(failure: message ?? AnycubicLAN.explainPrintCode(code)); return
                }
                // Camera reports other than a failed start are stream housekeeping, not problems.
                if report.type == "video", report.action != "startCapture" { return }
                if report.type == "print", code == 102, let pending = pendingControl, pending == report.action, busyRetries < 3,
                   let retry = AnycubicLAN.DeviceAction(rawValue: pending) {
                    busyRetries += 1; controlRevision = UUID(); let revision = controlRevision
                    DispatchQueue.main.asyncAfter(deadline:.now()+Self.busyRetryDelay) { [weak self] in
                        // Already done (the printer confirmed meanwhile) or cleared: nothing to resend.
                        guard let self,self.controlRevision == revision,self.pendingControl == pending else { return }
                        if self.command(retry) { self.controlTimeout(revision) } else { self.pendingControl = nil }
                    }
                    return
                }
                if report.type == "print", ["pause","resume","stop"].contains(report.action) {
                    let action = report.action
                    // Usually a second click while the printer is still busy with the first. It carries on as before.
                    notice(message ?? "\(action.capitalized) didn't go through (code \(code)). Try again in a moment.",warning:true,lasts:20)
                } else { notice(message ?? "Printer reported code \(code)",warning:true) }
                if report.type == "video" { cameraError = message ?? "Camera request failed." }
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
                if let state = report.state,["printing","paused","finished","completed","stopped","stoped","cancelled","monitoring","preheating"].contains(state) {
                    printFields["state"] = state
                }
                if ["start","update","query","pause","resume","stop"].contains(report.action) {
                    printFields.merge(report.fields) { $1 }; printUpdated = Date()
                    if let sending, sending.started, report.state == "printing", report.fields["filename"] == sending.name {
                        finishSending(failure: nil)
                    }
                    if oldState != job.state { notice("Print status: \(job.state.capitalized)") }
                    if let queued = queuedControl {
                        // "monitoring" is the pre-print checks: still this print, and Stop must work then too.
                        guard ["printing", "paused", "monitoring"].contains(report.state ?? ""),
                              report.fields["filename"] != nil else { return }
                        queuedControl = nil
                        guard job.identity == queued.identity,
                              queued.action == .resume ? job.isPaused : (queued.action == .stop ? job.isPrinting || job.isPaused : job.isPrinting) else {
                            pendingControl = nil; notice("Print changed before the request; no control was sent.",warning:true); return
                        }
                        if command(queued.action) { notice("\(queued.action.rawValue.capitalized) requested") }
                        else { pendingControl = nil }
                    } else if let pendingControl,
                              (pendingControl == "pause" && job.isPaused) || (pendingControl == "resume" && job.isPrinting) || (pendingControl == "stop" && ["stopped","stoped","cancelled","finished","completed"].contains(job.state)) { // The P1 spells it "stoped".
                        self.pendingControl = nil; controlRevision = UUID(); notice("Printer confirmed \(pendingControl)")
                    }
                }
            case "light":
                if let status = report.fields["status"] { lightOn = status == "1" }
            case "video":
                if cameraRequested,report.action == "startCapture",report.state == "initSuccess" {
                    cameraURL = URL(string:"http://\(host):18088/flv")
                } else if cameraRequested,report.action == "startCapture",let message = report.message,!message.isEmpty {
                    // Only a camera that didn't start is a problem. The printer also reports routine stream news
                    // ("LanStream push ended", "stop success"), which mustn't turn the header yellow.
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

    func sendElegoo(_ command: ElegooSDCP.Command, data: [String: Any] = [:]) {
        guard let elegooSocket, let mainboardID else { return }
        let id = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        elegooSocket.send(.string(ElegooSDCP.request(command, mainboardID: mainboardID, requestID: id,
                                                     timestamp: Int(Date().timeIntervalSince1970), data: data))) { _ in }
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
            phase = .online; lastError = nil; nextAttempt = nil; localNetworkBlocked = false; finishedAttempts += 1
            identified?(mainboardID)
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
            // A print just sent counts as started once the printer reports it printing.
            if let sending, sending.started, job.isPrinting, job.name.map({ ElegooSDCP.listed(sending.name, in: [$0]) }) ?? true {
                finishSending(failure: nil)
            }
            if let pendingControl,
               (pendingControl == "pause" && job.isPaused) || (pendingControl == "resume" && job.isPrinting)
                || (pendingControl == "stop" && ["stopped","finished"].contains(job.state)) {
                self.pendingControl = nil; controlRevision = UUID(); notice("Printer confirmed \(pendingControl)")
            }
        case .response(let command, let ack):
            if command == ElegooSDCP.Command.fileList.rawValue, let files = message.files { elegooFiles = files }
            if command == ElegooSDCP.Command.start.rawValue { elegooStartAck = ack ?? 0 }
            if command == ElegooSDCP.Command.video.rawValue, cameraRequested {
                if let link = message.videoURL, ack ?? 0 == 0 {
                    cameraURL = URL(string: link.hasPrefix("rtsp://") ? link : "rtsp://" + link)
                } else if ack == 1 {
                    // "Two viewers already": the printer's count keeps viewers that left without saying so, and its video
                    // server streams regardless. Go straight to where it always streams.
                    cameraURL = URL(string: "rtsp://\(host):554/video")
                } else {
                    cameraRequested = false
                    cameraError = "The printer did not start its camera (code \(ack ?? -1))."
                    notice(cameraError!, warning: true)
                }
            }
            if [129, 130, 131].contains(command), let ack, ack != 0, pendingControl != nil {
                pendingControl = nil; controlRevision = UUID()
                notice("Printer refused the request (code \(ack)).", warning: true)
            }
        case .other: break
        }
    }

    // MARK: ChiTu board (Phrozen)

    private func openChitu(address: IPv4Address, revision: UUID) {
        let connection = NWConnection(host: .ipv4(address), port: NWEndpoint.Port(rawValue: ChituNetwork.port)!, using: .udp)
        chituConnection = connection
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                guard let self, self.generation == revision else { return }
                switch state {
                case .ready: self.receiveChitu(revision: revision); self.sendChitu(ChituNetwork.status) // Online on its answer.
                case .failed(let error): self.fail(Self.explain(error), revision: revision)
                default: break
                }
            }
        }
        connection.start(queue: .main)
    }

    private func sendChitu(_ text: String) { chituConnection?.send(content: Data(text.utf8), completion: .idempotent) }

    private func receiveChitu(revision: UUID) {
        chituConnection?.receiveMessage { [weak self] data, _, _, error in
            MainActor.assumeIsolated {
                guard let self, self.generation == revision else { return }
                if let data, !data.isEmpty { self.handleChitu(String(decoding: data, as: UTF8.self), revision: revision) }
                // A UDP error is usually "port unreachable" from a printer that's off; the silence check handles that.
                if error == nil { self.receiveChitu(revision: revision) }
            }
        }
    }

    private var chituUploading: Bool { sending.map { !$0.started } ?? false }

    private func handleChitu(_ text: String, revision: UUID) {
        lastUpdate = Date()
        if phase != .online {
            connectionDeadline?.cancel(); connectionDeadline = nil; retryPolicy.reset()
            phase = .online; lastError = nil; nextAttempt = nil; localNetworkBlocked = false; finishedAttempts += 1
            identified?(nil)
            timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.generation == revision else { return }
                    if self.chituUploading { self.lastUpdate = Date(); return } // The upload's own answers keep it alive.
                    if let last = self.lastUpdate, Date().timeIntervalSince(last) > 45 { self.fail("Printer stopped responding.", revision: revision); return }
                    self.sendChitu(ChituNetwork.status)
                    if self.job.isPrinting || self.job.isPaused { self.sendChitu(ChituNetwork.selectedFile) }
                }
            }
        }
        if chituUploading {
            if let waiter = chituWaiter { chituWaiter = nil; waiter.resume(returning: text) }
            else { chituInbox.append(text); if chituInbox.count > 50 { chituInbox.removeFirst() } }
            return
        }
        if let name = ChituNetwork.selectedName(text) { chituName = name; printFields["filename"] = name; return }
        guard var fields = ChituNetwork.printFields(text) else { return }
        let oldState = job.state
        if fields["state"] != "idle", let chituName { fields["filename"] = chituName }
        workState = fields["state"]
        printFields = fields["state"] == "idle" ? [:] : fields; printUpdated = Date()
        if fields["state"] == "idle" { chituName = nil }
        if oldState != job.state, job.isPrinting || job.isPaused { sendChitu(ChituNetwork.selectedFile) }
        if oldState != job.state, oldState != "unknown" { notice("Print status: \(job.state.capitalized)") }
        if let sending, sending.started, job.isPrinting { finishSending(failure: nil) }
        if let pendingControl,
           (pendingControl == "pause" && job.isPaused) || (pendingControl == "resume" && job.isPrinting)
            || (pendingControl == "stop" && !job.isPrinting && !job.isPaused) {
            self.pendingControl = nil; controlRevision = UUID(); notice("Printer confirmed \(pendingControl)")
        }
    }

    // MARK: Creality HALOT

    private func openHalot(host: String, revision: UUID) {
        guard let password, !password.isEmpty else {
            fail("Enter the printer’s network password: Settings → Printers → Edit.", revision: revision); return
        }
        guard let url = URL(string: "ws://\(host):\(CrealityHalot.port)") else { fail("Enter the printer’s IPv4 address.", revision: revision); return }
        halotExtended = true; halotTriedBoth = false
        do { halotToken = try CrealityHalot.token(password: password, extended: halotExtended) }
        catch { fail(Self.explain(error), revision: revision); return }
        let session = URLSession(configuration: .ephemeral)
        let socket = session.webSocketTask(with: url)
        socket.maximumMessageSize = 1 << 20
        halotSession = session; halotSocket = socket
        socket.resume()
        receiveHalot(revision: revision)
        sendHalot(CrealityHalot.request(.version))
    }

    private func sendHalot(_ text: String) { halotSocket?.send(.string(text)) { _ in } }
    private func sendHalotStatus() { if let halotToken { sendHalot(CrealityHalot.request(.status, token: halotToken)) } }

    private func receiveHalot(revision: UUID) {
        halotSocket?.receive { [weak self] result in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.generation == revision else { return }
                    switch result {
                    case .failure(let error): self.fail(Self.explain(error), revision: revision)
                    case .success(let message):
                        if case .string(let text) = message { self.handleHalot(text, revision: revision) }
                        self.receiveHalot(revision: revision)
                    }
                }
            }
        }
    }

    private func handleHalot(_ text: String, revision: UUID) {
        guard let message = CrealityHalot.message(text) else { return }
        lastUpdate = Date()
        if message.command == nil, message.version != nil { sendHalotStatus(); return } // Answer to VERSION_CHECK.
        guard let command = message.command else { return }
        if command != CrealityHalot.Command.status.rawValue {
            if sending != nil { halotInbox.append(message); if halotInbox.count > 50 { halotInbox.removeFirst() } }
            return
        }
        if message.tokenRejected {
            // Two forms of token exist for passwords over 4 characters; the printer accepts one.
            if !halotTriedBoth, (password?.count ?? 0) > 4, let password {
                halotTriedBoth = true; halotExtended.toggle()
                halotToken = try? CrealityHalot.token(password: password, extended: halotExtended)
                sendHalotStatus(); return
            }
            fail("The printer didn’t accept its password. Check the network password on its screen, then edit the printer.", revision: revision)
            return
        }
        if phase != .online {
            connectionDeadline?.cancel(); connectionDeadline = nil; retryPolicy.reset()
            phase = .online; lastError = nil; nextAttempt = nil; localNetworkBlocked = false; finishedAttempts += 1
            identified?(nil)
            timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.generation == revision else { return }
                    if let last = self.lastUpdate, Date().timeIntervalSince(last) > 45 { self.fail("Printer stopped responding.", revision: revision); return }
                    self.sendHalotStatus()
                }
            }
        }
        let fields = message.printFields
        let oldState = job.state
        workState = fields["state"]
        printFields = fields["state"] == "idle" ? [:] : fields; printUpdated = Date()
        if oldState != job.state, job.name != nil { notice("Print status: \(job.state.capitalized)") }
        if let sending, sending.started, job.isPrinting, job.name == nil || job.name == sending.name { finishSending(failure: nil) }
        if let pendingControl,
           (pendingControl == "pause" && job.isPaused) || (pendingControl == "resume" && job.isPrinting)
            || (pendingControl == "stop" && !job.isPrinting && !job.isPaused) {
            self.pendingControl = nil; controlRevision = UUID(); notice("Printer confirmed \(pendingControl)")
        }
    }
}

/// Reports how much of an upload has gone.
private final class UploadProgress: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let report: @Sendable (Int64) -> Void
    init(_ report: @escaping @Sendable (Int64) -> Void) { self.report = report }
    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64,
                    totalBytesExpectedToSend: Int64) { report(totalBytesSent) }
}
