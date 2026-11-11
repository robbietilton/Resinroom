import Foundation
import CryptoKit
import CommonCrypto

/// Read-only subset of the Anycubic LAN Mode protocol, verified on a Photon P1 (firmware 5.0.6.7).
/// Handshake: GET :18910/info → signed POST /ctrl → AES-CBC bundle with local MQTT credentials.
public enum AnycubicLAN {
    public static let httpPort = 18910

    public struct Info: Decodable, Sendable {
        public let token: String
        public let ctrlType: String?
        public let modelName: String?
        public var isLANMode: Bool { ctrlType == "lan" }
    }

    /// Credentials stay in memory only; `description` never prints them.
    public struct Credentials: Decodable, Sendable, CustomStringConvertible {
        public let broker: String
        public let clientId: String
        public let deviceId: String
        public let username: String
        public let password: String
        public let cacrt: String
        public let modeId: String
        public let modelName: String?
        public var description: String { "AnycubicLAN.Credentials(<redacted>)" }
        public var brokerPort: UInt16 { broker.split(separator: ":").last.flatMap { UInt16($0) } ?? 8883 }
        /// DER bytes of the printer-supplied CA certificate, used to pin the broker's TLS certificate.
        public var caCertificateDER: Data? {
            let body = cacrt.split(whereSeparator: \.isNewline).filter { !$0.hasPrefix("-----") }.joined()
            return Data(base64Encoded: body)
        }
        enum CodingKeys: String, CodingKey { case broker, clientId, deviceId, username, password, cacrt, modeId, modelName }
        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            broker = try c.decode(String.self, forKey: .broker); clientId = try c.decode(String.self, forKey: .clientId)
            deviceId = try c.decode(String.self, forKey: .deviceId); username = try c.decode(String.self, forKey: .username)
            password = try c.decode(String.self, forKey: .password); cacrt = try c.decode(String.self, forKey: .cacrt)
            modelName = try c.decodeIfPresent(String.self, forKey: .modelName)
            if let text = try? c.decode(String.self, forKey: .modeId) { modeId = text } else { modeId = String(try c.decode(Int.self, forKey: .modeId)) }
            guard !deviceId.isEmpty, !deviceId.contains("/"), !deviceId.contains("#"), !deviceId.contains("+"),
                  !modeId.isEmpty, modeId.allSatisfy(\.isNumber) else {
                throw ModelError.invalid("The printer returned an unusable device identity.")
            }
        }
    }

    public static func md5(_ text: String) -> String {
        Insecure.MD5.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Query items for the signed POST: sign = md5(md5(token[0..<16]) + ts + nonce).
    public static func signedQuery(token: String, timestamp: Int, nonce: String, did: String) throws -> [URLQueryItem] {
        guard token.utf8.count >= 32 else { throw ModelError.invalid("The printer returned an invalid LAN token.") }
        let ts = String(timestamp)
        return [URLQueryItem(name: "ts", value: ts), URLQueryItem(name: "nonce", value: nonce),
                URLQueryItem(name: "sign", value: md5(md5(String(token.prefix(16))) + ts + nonce)),
                URLQueryItem(name: "did", value: did)]
    }

    public static func credentials(fromCtrlResponse data: Data, token: String) throws -> Credentials {
        struct Response: Decodable { struct Payload: Decodable { let info: String; let token: String }; let code: Int; let data: Payload? }
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard response.code == 200, let payload = response.data else {
            throw ModelError.invalid("The printer refused the LAN connection (code \(response.code)).")
        }
        let key = Data(token.utf8.dropFirst(16).prefix(16)), iv = Data(payload.token.utf8)
        guard key.count == 16, iv.count == 16, let encrypted = Data(base64Encoded: payload.info) else {
            throw ModelError.invalid("The printer returned invalid LAN credential data.")
        }
        return try JSONDecoder().decode(Credentials.self, from: aesCBC(encrypted, key: key, iv: iv, operation: CCOperation(kCCDecrypt)))
    }

    static func aesCBC(_ input: Data, key: Data, iv: Data, operation: CCOperation) throws -> Data {
        var output = Data(count: input.count + kCCBlockSizeAES128)
        var written = 0
        let capacity = output.count
        let status = output.withUnsafeMutableBytes { out in
            input.withUnsafeBytes { inp in key.withUnsafeBytes { k in iv.withUnsafeBytes { v in
                CCCrypt(operation, CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
                        k.baseAddress, key.count, v.baseAddress, inp.baseAddress, input.count, out.baseAddress, capacity, &written)
            } } }
        }
        guard status == kCCSuccess else { throw ModelError.invalid("Could not decrypt the printer's LAN credentials.") }
        return output.prefix(written)
    }

    static let topicBase = "anycubic/anycubicCloud/v1"
    /// The P1 broker rejects wildcard filters; only these exact report topics are granted.
    public static func reportTopics(_ c: Credentials) -> [String] {
        ["status", "print", "properties", "info", "video", "light"].map { "\(topicBase)/printer/public/\(c.modeId)/\(c.deviceId)/\($0)/report" }
    }
    /// A read-only query; never use this for commands that change printer state.
    public static func statusQuery(_ c: Credentials, timestamp: Int, msgid: String) -> (topic: String, payload: Data) {
        let payload = #"{"type":"status","action":"query","timestamp":\#(timestamp),"msgid":"\#(msgid)","data":null}"#
        return ("\(topicBase)/slicer/printer/\(c.modeId)/\(c.deviceId)/status", Data(payload.utf8))
    }
}

/// One JSON report from the printer. Data fields are flattened to display strings.
public struct PrinterReport: Sendable, Equatable {
    public let type: String
    public let action: String
    public let state: String?
    public let fields: [String: String]
    public let code: Int?
    public let message: String?
    public let msgid: String?
    public static func decode(_ data: Data) -> PrinterReport? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = object["type"] as? String, let action = object["action"] as? String else { return nil }
        var fields: [String: String] = [:]
        for (key, value) in object["data"] as? [String: Any] ?? [:] {
            switch value {
            case let number as NSNumber: fields[key] = number.stringValue
            case let text as String: fields[key] = text
            default: continue
            }
        }
        // The light's query answer is a list: {"lights":[{"type":3,"status":1}]}.
        if let light = ((object["data"] as? [String:Any])?["lights"] as? [[String:Any]])?.first(where: { ($0["type"] as? NSNumber)?.intValue == 3 }),
           let status = light["status"] as? NSNumber { fields["status"] = status.stringValue }
        if let checks = (object["data"] as? [String:Any])?["checkStatus"] as? [[String:Any]] {
            for check in checks {
                if let name = check["name"] as? String,let status = check["status"] as? NSNumber {
                    fields["check."+name] = status.stringValue
                }
            }
        }
        return PrinterReport(type: type, action: action, state: object["state"] as? String, fields: fields,code:object["code"] as? Int,message:(object["msg"] as? String) ?? (object["message"] as? String),msgid:object["msgid"] as? String)
    }
}

/// Minimal MQTT 3.1.1 framing for a QoS 0 read-only client.
public enum MQTT {
    public enum Packet: Equatable, Sendable {
        case connAck(returnCode: UInt8)
        case subAck(packetId: UInt16, codes: [UInt8])
        case publish(topic: String, payload: Data)
        case pingResponse
        case other(type: UInt8)
    }
    public static let maximumPacket = 1 << 20
    public static let pingRequest = Data([0xC0, 0])
    public static let disconnect = Data([0xE0, 0])

    static func string(_ text: String) -> [UInt8] {
        let bytes = Array(text.utf8); return [UInt8(bytes.count >> 8), UInt8(bytes.count & 0xff)] + bytes
    }
    static func frame(_ header: UInt8, _ body: [UInt8]) -> Data {
        var length = body.count, out = [header]
        repeat { var byte = UInt8(length % 128); length /= 128; if length > 0 { byte |= 0x80 }; out.append(byte) } while length > 0
        return Data(out + body)
    }
    public static func connect(clientId: String, username: String, password: String, keepAlive: UInt16) -> Data {
        frame(0x10, string("MQTT") + [4, 0xC2, UInt8(keepAlive >> 8), UInt8(keepAlive & 0xff)]
              + string(clientId) + string(username) + string(password))
    }
    public static func subscribe(packetId: UInt16, topics: [String]) -> Data {
        frame(0x82, [UInt8(packetId >> 8), UInt8(packetId & 0xff)] + topics.flatMap { string($0) + [0] })
    }
    public static func publish(topic: String, payload: Data) -> Data { frame(0x30, string(topic) + Array(payload)) }

    /// Streaming decoder: append bytes as they arrive; complete packets are returned.
    public struct Parser: Sendable {
        private var buffer = Data()
        public init() {}
        public mutating func append(_ data: Data) throws -> [Packet] {
            buffer.append(data)
            var packets: [Packet] = []
            while buffer.count >= 2 {
                var length = 0, multiplier = 1, index = 1
                while true {
                    guard index < buffer.count else { return packets }
                    guard index <= 4 else { throw ModelError.invalid("Malformed MQTT packet length.") }
                    let byte = Int(buffer[buffer.startIndex + index]); index += 1
                    length += (byte & 0x7f) * multiplier; multiplier *= 128
                    if byte & 0x80 == 0 { break }
                }
                guard length <= MQTT.maximumPacket else { throw ModelError.invalid("MQTT packet exceeds 1 MB.") }
                guard buffer.count >= index + length else { return packets }
                let header = buffer[buffer.startIndex]
                let body = Array(buffer[(buffer.startIndex + index)..<(buffer.startIndex + index + length)])
                buffer = Data(buffer.dropFirst(index + length))
                packets.append(try Self.packet(header: header, body: body))
            }
            return packets
        }
        static func packet(header: UInt8, body: [UInt8]) throws -> Packet {
            switch header >> 4 {
            case 2:
                guard body.count >= 2 else { throw ModelError.invalid("Malformed MQTT CONNACK.") }
                return .connAck(returnCode: body[1])
            case 9:
                guard body.count >= 2 else { throw ModelError.invalid("Malformed MQTT SUBACK.") }
                return .subAck(packetId: UInt16(body[0]) << 8 | UInt16(body[1]), codes: Array(body[2...]))
            case 3:
                guard body.count >= 2 else { throw ModelError.invalid("Malformed MQTT PUBLISH.") }
                let topicLength = Int(body[0]) << 8 | Int(body[1])
                let start = 2 + topicLength + ((header & 0x06) != 0 ? 2 : 0)
                guard body.count >= start else { throw ModelError.invalid("Malformed MQTT PUBLISH.") }
                return .publish(topic: String(decoding: body[2..<(2 + topicLength)], as: UTF8.self), payload: Data(body[start...]))
            case 13: return .pingResponse
            default: return .other(type: header >> 4)
            }
        }
    }
}
