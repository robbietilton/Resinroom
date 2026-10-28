import XCTest
import CommonCrypto
@testable import ResinroomCore

final class AnycubicLANTests: XCTestCase {
    private let token = "abcdefghijklmnop0123456789ABCDEF"

    func testSignatureMatchesIndependentVector() throws {
        // Expected value computed with /sbin/md5, independently of this implementation.
        let items = try AnycubicLAN.signedQuery(token: token, timestamp: 1_700_000_000_000, nonce: "Ab3xYz", did: "D1")
        XCTAssertEqual(items.first { $0.name == "sign" }?.value, "882375379486abb8285dcc270797b252")
        XCTAssertThrowsError(try AnycubicLAN.signedQuery(token: "short", timestamp: 1, nonce: "a", did: "b"))
    }

    func testCredentialBundleDecryptsAndRedacts() throws {
        let bundle = #"{"broker":"10.0.0.5:8883","clientId":"c1","deviceId":"dev42","username":"u","password":"secret","cacrt":"-----BEGIN CERTIFICATE-----\nAAEC\n-----END CERTIFICATE-----\n","modeId":131,"modelName":"Anycubic Photon P1"}"#
        let iv = "fedcba9876543210"
        let encrypted = try AnycubicLAN.aesCBC(Data(bundle.utf8), key: Data(token.utf8.dropFirst(16)), iv: Data(iv.utf8), operation: CCOperation(kCCEncrypt))
        let response = #"{"code":200,"data":{"info":"\#(encrypted.base64EncodedString())","token":"\#(iv)"},"message":"success"}"#
        let credentials = try AnycubicLAN.credentials(fromCtrlResponse: Data(response.utf8), token: token)
        XCTAssertEqual(credentials.modeId, "131")
        XCTAssertEqual(credentials.brokerPort, 8883)
        XCTAssertEqual(credentials.caCertificateDER, Data([0, 1, 2]))
        XCTAssertFalse(String(describing: credentials).contains("secret"))
        XCTAssertEqual(AnycubicLAN.reportTopics(credentials).first, "anycubic/anycubicCloud/v1/printer/public/131/dev42/status/report")
        XCTAssertThrowsError(try AnycubicLAN.credentials(fromCtrlResponse: Data(#"{"code":19002,"message":"failed"}"#.utf8), token: token))
    }

    func testMQTTFramingRoundTripAcrossPartialReads() throws {
        let payload = Data(String(repeating: "x", count: 300).utf8) // Forces a two-byte remaining length.
        let publish = MQTT.publish(topic: "a/b", payload: payload)
        var parser = MQTT.Parser()
        XCTAssertEqual(try parser.append(publish.prefix(2)), [])
        let packets = try parser.append(publish.dropFirst(2) + Data([0x20, 2, 0, 0, 0x90, 4, 0, 1, 0, 0x80, 0xD0, 0]))
        XCTAssertEqual(packets, [.publish(topic: "a/b", payload: payload), .connAck(returnCode: 0),
                                 .subAck(packetId: 1, codes: [0, 0x80]), .pingResponse])
        var malformed = MQTT.Parser()
        XCTAssertThrowsError(try malformed.append(Data([0x30, 0xFF, 0xFF, 0xFF, 0xFF, 0x7F])))
    }

    func testReportDecodingFlattensScalars() {
        let report = PrinterReport.decode(Data(#"{"type":"properties","action":"report","state":"done","data":{"resin_temp":21.17,"name":"x","nested":{}}}"#.utf8))
        XCTAssertEqual(report?.type, "properties")
        XCTAssertEqual(report?.fields, ["resin_temp": "21.17", "name": "x"])
        XCTAssertNil(PrinterReport.decode(Data("not json".utf8)))
    }
}
