import AppKit
import SwiftUI
import AVFoundation
import Network
import ResinroomCore

/// Native H.264 playback; no FFmpeg process, browser or recording. Streaming is explicitly opt-in.
@MainActor
final class PrinterCamera: NSObject, ObservableObject, URLSessionDataDelegate {
    let display = AVSampleBufferDisplayLayer()
    @Published private(set) var hasFrame = false
    @Published private(set) var error: String?
    private var parser = FLVVideoParser()
    private var format: CMVideoFormatDescription?
    private var session: URLSession?, task: URLSessionDataTask?
    private var nalLength = 4
    private var revision = UUID()
    func start(_ url: URL?) {
        stop()
        guard let url else { return }
        if url.scheme == "rtsp" { startRTSP(url); return }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil; config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 24*60*60
        session = URLSession(configuration:config,delegate:self,delegateQueue:.main)
        task = session?.dataTask(with:url); task?.resume()
        let revision = self.revision
        DispatchQueue.main.asyncAfter(deadline:.now()+15) { [weak self] in
            guard let self,self.revision == revision,!self.hasFrame else { return }
            self.fail("No camera frames received. Turn the camera off and on to retry.")
        }
    }
    func stop() {
        stopRTSP()
        revision = UUID(); task?.cancel(); task = nil
        session?.invalidateAndCancel(); session = nil
        parser = FLVVideoParser(); format = nil; hasFrame = false; error = nil
        display.sampleBufferRenderer.flush(removingDisplayedImage:true,completionHandler:nil)
    }
    nonisolated func urlSession(_ session: URLSession,dataTask: URLSessionDataTask,didReceive data: Data) {
        Task { @MainActor [weak self] in
            guard let self,self.task === dataTask else { return }
            do { for packet in try self.parser.append(data) { try self.consume(packet) } }
            catch { self.fail(error.localizedDescription) }
        }
    }
    nonisolated func urlSession(_ session: URLSession,task: URLSessionTask,didCompleteWithError error: Error?) {
        Task { @MainActor [weak self] in
            guard let self,self.task === task else { return }
            self.fail(error?.localizedDescription ?? "The printer ended the camera stream.")
        }
    }
    private func fail(_ message: String) {
        error = message; hasFrame = false; stopRTSP()
        task?.cancel(); task = nil; display.sampleBufferRenderer.flush(removingDisplayedImage:true,completionHandler:nil)
    }

    // MARK: RTSP (Elegoo Saturn)

    /// The control connection, the RTP video socket, and what the camera has said so far.
    private var control: NWConnection?, video: NWConnection?
    private var controlBuffer = Data(), waiting: CheckedContinuation<RTSP.Response, Error>?
    private var cseq = 1, rtspSession: String?, rtspURL: String?, keepAlive: Timer?
    private var depacketizer = RTPH264Depacketizer()

    private func startRTSP(_ url: URL) {
        guard let host = url.host else { fail("The printer gave an invalid camera address."); return }
        let revision = self.revision, base = url.absoluteString
        rtspURL = base; depacketizer = RTPH264Depacketizer()
        let control = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: UInt16(url.port ?? 554)) ?? 554, using: .tcp)
        self.control = control
        control.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                guard let self, self.revision == revision else { return }
                if case .failed(let error) = state { self.fail("Camera connection failed: \(error.localizedDescription)") }
            }
        }
        control.start(queue: .main)
        receiveControl(revision)
        Task { [weak self] in
            guard let self else { return }
            do {
                let described = try await self.rtsp("DESCRIBE", base, [("Accept", "application/sdp")])
                guard described.status == 200 else { throw ModelError.invalid("The camera refused (\(described.status)).") }
                // Its RTP goes to the even/odd port pair named here. The Saturn's camera only reads the pair right
                // when the transport is spelled RTP/AVP/UDP.
                var port: UInt16 = 0, socket: NWConnection?, setup: RTSP.Response?
                for _ in 0..<8 where setup == nil {
                    port = UInt16.random(in: 25000...29999) * 2
                    let reply = try await self.rtsp("SETUP", described.track(base: base),
                                                    [("Transport", "RTP/AVP/UDP;unicast;client_port=\(port)-\(port + 1)")])
                    guard reply.status == 200, let serverPort = reply.serverPort, let session = reply.session else {
                        throw ModelError.invalid("The camera refused to stream (\(reply.status)).")
                    }
                    self.rtspSession = session
                    let parameters = NWParameters.udp
                    parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.any), port: NWEndpoint.Port(rawValue: port)!)
                    parameters.allowLocalEndpointReuse = true
                    socket = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: serverPort)!, using: parameters)
                    setup = reply
                }
                guard let socket, self.revision == revision else { return }
                self.video = socket
                socket.start(queue: .main)
                // One packet to the camera first, from the port it will send to, or nothing comes back.
                socket.send(content: Data([0x80, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]), completion: .contentProcessed { _ in })
                self.receiveVideo(socket, revision)
                let played = try await self.rtsp("PLAY", base, [("Range", "npt=0.000-")])
                guard played.status == 200 else { throw ModelError.invalid("The camera refused to play (\(played.status)).") }
                // It drops the session after 60 s without a request.
                self.keepAlive = Timer.scheduledTimer(withTimeInterval: 25, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self, self.revision == revision, let control = self.control else { return }
                        self.cseq += 1
                        control.send(content: RTSP.request("OPTIONS", base, cseq: self.cseq, headers: self.sessionHeader),
                                     completion: .contentProcessed { _ in })
                    }
                }
            } catch {
                guard self.revision == revision else { return }
                self.fail(error.localizedDescription)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            guard let self, self.revision == revision, !self.hasFrame else { return }
            self.fail("No camera frames received. Turn the camera off and on to retry.")
        }
    }
    private var sessionHeader: [(String, String)] { rtspSession.map { [("Session", $0)] } ?? [] }

    /// Sends a request and waits for its answer (one at a time).
    private func rtsp(_ method: String, _ url: String, _ headers: [(String, String)]) async throws -> RTSP.Response {
        guard let control else { throw CancellationError() }
        cseq += 1
        let request = RTSP.request(method, url, cseq: cseq, headers: headers + sessionHeader)
        return try await withCheckedThrowingContinuation { continuation in
            waiting = continuation
            control.send(content: request, completion: .contentProcessed { error in
                guard let error else { return }
                Task { @MainActor [weak self] in self?.waiting?.resume(throwing: error); self?.waiting = nil }
            })
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
                guard let self, let waiting = self.waiting else { return }
                self.waiting = nil; waiting.resume(throwing: ModelError.invalid("The camera didn’t answer."))
            }
        }
    }
    private func receiveControl(_ revision: UUID) {
        control?.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, done, error in
            Task { @MainActor in
                guard let self, self.revision == revision else { return }
                if let data { self.controlBuffer.append(data) }
                while let response = RTSP.response(from: &self.controlBuffer) {
                    if let waiting = self.waiting { self.waiting = nil; waiting.resume(returning: response) }
                }
                if error == nil && !done { self.receiveControl(revision) }
                else if self.hasFrame || self.waiting != nil { self.fail("The printer ended the camera stream.") }
            }
        }
    }
    private func receiveVideo(_ socket: NWConnection, _ revision: UUID) {
        socket.receiveMessage { [weak self] data, _, _, error in
            Task { @MainActor in
                guard let self, self.revision == revision, self.video === socket else { return }
                if let data {
                    do { for packet in self.depacketizer.push(data) { try self.consume(packet) } }
                    catch { self.fail(error.localizedDescription); return }
                }
                if error == nil { self.receiveVideo(socket, revision) }
            }
        }
    }
    private func stopRTSP() {
        keepAlive?.invalidate(); keepAlive = nil
        if let control, let rtspURL, rtspSession != nil {
            cseq += 1
            control.send(content: RTSP.request("TEARDOWN", rtspURL, cseq: cseq, headers: sessionHeader), completion: .contentProcessed { _ in control.cancel() })
        } else { control?.cancel() }
        video?.cancel(); video = nil; control = nil; controlBuffer = Data(); rtspSession = nil; rtspURL = nil
        if let waiting { self.waiting = nil; waiting.resume(throwing: CancellationError()) }
    }
    private func consume(_ packet: FLVVideoParser.Packet) throws {
        if packet.configuration {
            let bytes = [UInt8](packet.bytes)
            guard bytes.count >= 7,bytes[0] == 1 else { throw ModelError.invalid("Invalid H.264 camera configuration.") }
            nalLength = Int(bytes[4]&3)+1
            guard [1,2,4].contains(nalLength) else { throw ModelError.invalid("Unsupported camera NAL format.") }
            var at = 6, sps: [UInt8] = [], pps: [UInt8] = []
            func readSets(_ count: Int) throws -> [UInt8] {
                var first: [UInt8] = []
                for _ in 0..<count {
                    guard at+2 <= bytes.count else { throw ModelError.invalid("Truncated camera configuration.") }
                    let size = Int(bytes[at])*256+Int(bytes[at+1]); at += 2
                    guard size > 0,at+size <= bytes.count else { throw ModelError.invalid("Invalid camera parameter set.") }
                    if first.isEmpty { first = Array(bytes[at..<at+size]) }; at += size
                }
                return first
            }
            sps = try readSets(Int(bytes[5]&31))
            guard at < bytes.count else { throw ModelError.invalid("Missing camera picture parameters.") }
            let count = Int(bytes[at]); at += 1; pps = try readSets(count)
            guard !sps.isEmpty,!pps.isEmpty else { throw ModelError.invalid("Missing H.264 camera parameters.") }
            let result = sps.withUnsafeBufferPointer { a in pps.withUnsafeBufferPointer { b in
                var pointers = [a.baseAddress!,b.baseAddress!], sizes = [a.count,b.count]
                return CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator:kCFAllocatorDefault,parameterSetCount:2,
                    parameterSetPointers:&pointers,parameterSetSizes:&sizes,nalUnitHeaderLength:Int32(nalLength),formatDescriptionOut:&format)
            } }
            guard result == noErr else { throw ModelError.invalid("Couldn’t configure the camera decoder (\(result)).") }
            display.sampleBufferRenderer.flush(removingDisplayedImage:true,completionHandler:nil); return
        }
        guard let format,!packet.bytes.isEmpty else { return }
        var block: CMBlockBuffer?
        var result = CMBlockBufferCreateWithMemoryBlock(allocator:kCFAllocatorDefault,memoryBlock:nil,blockLength:packet.bytes.count,
            blockAllocator:kCFAllocatorDefault,customBlockSource:nil,offsetToData:0,dataLength:packet.bytes.count,flags:0,blockBufferOut:&block)
        guard result == noErr,let block else { throw ModelError.invalid("Couldn’t buffer camera frame.") }
        result = packet.bytes.withUnsafeBytes { CMBlockBufferReplaceDataBytes(with:$0.baseAddress!,blockBuffer:block,offsetIntoDestination:0,dataLength:packet.bytes.count) }
        guard result == noErr else { throw ModelError.invalid("Couldn’t copy camera frame.") }
        var timing = CMSampleTimingInfo(duration:.invalid,presentationTimeStamp:CMTime(value:packet.milliseconds,timescale:1000),decodeTimeStamp:.invalid)
        var size = packet.bytes.count, sample: CMSampleBuffer?
        result = CMSampleBufferCreateReady(allocator:kCFAllocatorDefault,dataBuffer:block,formatDescription:format,
            sampleCount:1,sampleTimingEntryCount:1,sampleTimingArray:&timing,sampleSizeEntryCount:1,sampleSizeArray:&size,sampleBufferOut:&sample)
        guard result == noErr,let sample else { throw ModelError.invalid("Couldn’t decode camera frame (\(result)).") }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample,createIfNecessary:true) as? [NSMutableDictionary] {
            attachments.first?[kCMSampleAttachmentKey_DisplayImmediately as String] = true
        }
        if display.sampleBufferRenderer.status == .failed { throw ModelError.invalid(display.sampleBufferRenderer.error?.localizedDescription ?? "Camera decoder failed.") }
        if display.sampleBufferRenderer.isReadyForMoreMediaData { display.sampleBufferRenderer.enqueue(sample); hasFrame = true }
    }
}

struct PrinterCameraView: NSViewRepresentable {
    let camera: PrinterCamera
    func makeNSView(context: Context) -> CameraSurface {
        let view = CameraSurface(); view.wantsLayer = true
        camera.display.videoGravity = .resizeAspect; view.layer?.addSublayer(camera.display)
        return view
    }
    func updateNSView(_ view: CameraSurface,context: Context) { view.video = camera.display; view.needsLayout = true }
    final class CameraSurface: NSView {
        weak var video: AVSampleBufferDisplayLayer?
        override func layout() { super.layout(); CATransaction.begin(); CATransaction.setDisableActions(true); video?.frame = bounds; CATransaction.commit() }
    }
}
