import Foundation
import CryptoKit

/// Elegoo (CBD mainboard) LAN protocol, SDCP V3.0.0: UDP discovery on port 3000, then a WebSocket on port 3030.
/// No pairing, token or printer-side mode. Messages only; sockets live in the app.
public enum ElegooSDCP {
    public static let discoveryPort: UInt16 = 3000
    public static let socketPort = 3030
    /// Broadcast (or sent to one printer) to ask who's there.
    public static let discoveryRequest = Data("M99999".utf8)

    public struct Printer: Sendable, Equatable {
        public let name: String
        public let machine: String
        public let host: String
        public let mainboardID: String
        public let firmware: String?
    }

    /// The printer's reply to `discoveryRequest`.
    public static func printer(fromDiscoveryReply data: Data) -> Printer? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = root["Data"] as? [String: Any],
              let host = d["MainboardIP"] as? String, let id = d["MainboardID"] as? String, !id.isEmpty else { return nil }
        return Printer(name: d["Name"] as? String ?? "", machine: d["MachineName"] as? String ?? "",
                       host: host, mainboardID: id, firmware: d["FirmwareVersion"] as? String)
    }

    public enum Command: Int, Sendable {
        case status = 0, attributes = 1, start = 128, pause = 129, stop = 130, resume = 131
        case fileList = 258, deleteFiles = 259, video = 386
    }

    /// A request on `sdcp/request/<mainboard>`. `From` 0 is a local PC on the LAN.
    public static func request(_ command: Command, mainboardID: String, requestID: String, timestamp: Int,
                               data: [String: Any] = [:]) -> String {
        let body: [String: Any] = [
            "Id": requestID,
            "Data": ["Cmd": command.rawValue, "Data": data, "RequestID": requestID,
                     "MainboardID": mainboardID, "TimeStamp": timestamp, "From": 0] as [String: Any],
            "Topic": "sdcp/request/\(mainboardID)"]
        let data = (try? JSONSerialization.data(withJSONObject: body, options: .sortedKeys)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: Sending a print
    //
    // Upload: HTTP POST to :3030/uploadFile/upload, multipart, up to 1 MB a part, each part naming the whole file's MD5,
    // its offset, one upload ID and the total size. The printer keeps it as "<id>_<name>" until it has checked the MD5,
    // then renames it to plain <name> in /local/ (seen in the file list). Then Cmd 128 starts it.

    /// Bytes per upload part.
    public static let uploadChunk = 1 << 20
    public static func uploadURL(host: String) -> URL? { URL(string: "http://\(host):\(socketPort)/uploadFile/upload") }
    /// A file name the printer keeps as given: letters, digits, spaces, dashes, underscores and dots, ending .goo.
    public static func printFileName(_ name: String) -> String {
        let base = (name as NSString).deletingPathExtension
        let kept = String(base.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) && $0.isASCII || "-_ .".unicodeScalars.contains($0) ? Character($0) : "_" })
            .trimmingCharacters(in: .whitespaces)
        return String((kept.isEmpty ? "Resinroom" : kept).prefix(80)) + ".goo"
    }
    public static func md5(_ data: Data) -> String { Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    /// One part of the upload: the multipart body and its content type.
    public static func uploadPart(_ chunk: Data, offset: Int, total: Int, md5: String, uploadID: String, fileName: String,
                                  boundary: String) -> (body: Data, contentType: String) {
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        field("S-File-MD5", md5); field("Check", "1"); field("Offset", String(offset)); field("Uuid", uploadID); field("TotalSize", String(total))
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"File\"; filename=\"\(fileName)\"\r\nContent-Type: application/octet-stream\r\n\r\n".utf8))
        body.append(chunk); body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        return (body, "multipart/form-data; boundary=\(boundary)")
    }
    /// The printer's answer to an upload part: {"code":"000000",…,"success":true}.
    public static func uploadAccepted(_ body: Data) -> Bool {
        guard let root = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return false }
        return root["success"] as? Bool == true && (root["code"] as? String ?? "000000") == "000000"
    }
    /// Where a sent file lives on the printer, as Cmd 128 wants it.
    public static func printerPath(_ fileName: String) -> String { "/local/\(fileName)" }
    public static func startData(_ fileName: String) -> [String: Any] { ["Filename": printerPath(fileName), "StartLayer": 0] }
    /// Whether the printer's file list has the finished file (it lists them as "/local//name").
    public static func listed(_ fileName: String, in files: [String]) -> Bool {
        files.contains { ($0 as NSString).lastPathComponent == fileName }
    }
    /// Why Cmd 128 was refused, by its Ack.
    public static func startRefusal(_ ack: Int) -> String {
        switch ack {
        case 1: "The printer is busy."
        case 2: "The printer couldn’t find the file it was sent."
        case 3: "The file didn’t arrive intact. Try sending again."
        case 4: "The printer couldn’t read the file."
        case 5: "The file’s resolution doesn’t match this printer."
        case 6: "The printer doesn’t recognise the file format."
        case 7: "The file was made for a different printer model."
        default: "The printer refused to start (code \(ack))."
        }
    }

    /// What one message from the printer says, in the same terms as the P1's reports.
    public struct Message: Sendable, Equatable {
        public enum Kind: Sendable, Equatable { case status, response(command: Int, ack: Int?), other }
        public let kind: Kind
        /// "free", "printing", "file_transferring", … (status messages only).
        public let machineState: String?
        /// `PrinterJob` fields: state, filename, taskid, curr_layer, total_layers, print_time and remain_time (minutes).
        public let printFields: [String: String]
        /// Cmd 386's answer: where the camera streams (RTSP).
        public var videoURL: String? = nil
        /// Cmd 258's answer: file paths on the printer.
        public var files: [String]? = nil
    }

    static let machineStates = [0: "free", 1: "printing", 2: "file_transferring", 3: "exposure_testing", 4: "devices_testing"]
    /// PrintInfo.Status. Moving, exposing and checking are all "printing"; it keeps COMPLETE after the print ends.
    static let printStates = [0: "idle", 1: "printing", 2: "printing", 3: "printing", 4: "printing", 5: "printing",
                              6: "paused", 7: "printing", 8: "stopped", 9: "finished", 10: "printing"]

    public static func message(_ text: String) -> Message? {
        guard let root = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return nil }
        let topic = root["Topic"] as? String ?? ""
        if topic.hasPrefix("sdcp/response/") {
            let d = root["Data"] as? [String: Any], inner = d?["Data"] as? [String: Any]
            let ack = inner?["Ack"].flatMap(int)
            var message = Message(kind: .response(command: d?["Cmd"].flatMap(int) ?? -1, ack: ack), machineState: nil, printFields: [:])
            message.videoURL = inner?["VideoUrl"] as? String
            message.files = (inner?["FileList"] as? [[String: Any]])?.compactMap { $0["name"] as? String }
            return message
        }
        guard topic.hasPrefix("sdcp/status/"), let status = root["Status"] as? [String: Any] else {
            return Message(kind: .other, machineState: nil, printFields: [:])
        }
        // The spec's example sends CurrentStatus as an array; its table says a single value. Take either.
        let current = (status["CurrentStatus"] as? [Any])?.first.flatMap(int) ?? status["CurrentStatus"].flatMap(int)
        var fields: [String: String] = [:]
        if let info = status["PrintInfo"] as? [String: Any] {
            if let code = info["Status"].flatMap(int), let state = printStates[code] { fields["state"] = state }
            if let name = info["Filename"] as? String, !name.isEmpty { fields["filename"] = name }
            if let task = info["TaskId"] as? String, !task.isEmpty { fields["taskid"] = task }
            if let layer = info["CurrentLayer"].flatMap(int) { fields["curr_layer"] = String(layer) }
            if let total = info["TotalLayer"].flatMap(int) { fields["total_layers"] = String(total) }
            let now = info["CurrentTicks"].flatMap(double), total = info["TotalTicks"].flatMap(double) // milliseconds
            if let now { fields["print_time"] = String(now / 60_000) }
            if let now, let total, total >= now { fields["remain_time"] = String((total - now) / 60_000) }
        }
        return Message(kind: .status, machineState: current.flatMap { machineStates[$0] }, printFields: fields)
    }

    // Some firmware sends numbers as text or as "0.0".
    private static func double(_ value: Any) -> Double? {
        if let n = value as? NSNumber { return n.doubleValue }
        if let s = value as? String { return Double(s) }
        return nil
    }
    private static func int(_ value: Any) -> Int? { double(value).flatMap { $0.isFinite ? Int($0) : nil } }
}
