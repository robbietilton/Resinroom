import AppKit
import SwiftUI
import AVFoundation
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
        error = message; hasFrame = false
        task?.cancel(); task = nil; display.sampleBufferRenderer.flush(removingDisplayedImage:true,completionHandler:nil)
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
