import Foundation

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

    public enum Command: Int, Sendable { case status = 0, attributes = 1, pause = 129, stop = 130, resume = 131 }

    /// A request on `sdcp/request/<mainboard>`. `From` 0 is a local PC on the LAN.
    public static func request(_ command: Command, mainboardID: String, requestID: String, timestamp: Int) -> String {
        let body: [String: Any] = [
            "Id": requestID,
            "Data": ["Cmd": command.rawValue, "Data": [String: Any](), "RequestID": requestID,
                     "MainboardID": mainboardID, "TimeStamp": timestamp, "From": 0] as [String: Any],
            "Topic": "sdcp/request/\(mainboardID)"]
        let data = (try? JSONSerialization.data(withJSONObject: body, options: .sortedKeys)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    /// What one message from the printer says, in the same terms as the P1's reports.
    public struct Message: Sendable, Equatable {
        public enum Kind: Sendable, Equatable { case status, response(command: Int, ack: Int?), other }
        public let kind: Kind
        /// "free", "printing", "file_transferring", … (status messages only).
        public let machineState: String?
        /// `PrinterJob` fields: state, filename, taskid, curr_layer, total_layers, print_time and remain_time (minutes).
        public let printFields: [String: String]
    }

    static let machineStates = [0: "free", 1: "printing", 2: "file_transferring", 3: "exposure_testing", 4: "devices_testing"]
    /// PrintInfo.Status. Moving, exposing and checking are all "printing"; it keeps COMPLETE after the print ends.
    static let printStates = [0: "idle", 1: "printing", 2: "printing", 3: "printing", 4: "printing", 5: "printing",
                              6: "paused", 7: "printing", 8: "stopped", 9: "finished", 10: "printing"]

    public static func message(_ text: String) -> Message? {
        guard let root = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return nil }
        let topic = root["Topic"] as? String ?? ""
        if topic.hasPrefix("sdcp/response/") {
            let d = root["Data"] as? [String: Any]
            let ack = (d?["Data"] as? [String: Any])?["Ack"].flatMap(int)
            return Message(kind: .response(command: d?["Cmd"].flatMap(int) ?? -1, ack: ack), machineState: nil, printFields: [:])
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
