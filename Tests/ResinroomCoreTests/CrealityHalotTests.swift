import XCTest
import zlib
@testable import ResinroomCore

/// The HALOT network protocol's pieces. Token vectors computed with OpenSSL (DES-CBC, key "a85e9d68", zero IV).
final class CrealityHalotTests: XCTestCase {
    func testToken() throws {
        XCTAssertEqual(try CrealityHalot.token(password: "abc", extended: true), "E/8A0f6OHM4=")
        XCTAssertEqual(try CrealityHalot.token(password: "12345678", extended: false), "uUR3lPKfxcE=")
        XCTAssertEqual(try CrealityHalot.token(password: "halot", extended: false), "r42CsRePqpk=")
        XCTAssertEqual(try CrealityHalot.token(password: "halot", extended: true), "r42CsRePqpmsR7ACiBVuXA==")
        XCTAssertThrowsError(try CrealityHalot.token(password: "", extended: false))
        XCTAssertThrowsError(try CrealityHalot.token(password: "123456789", extended: false))
    }

    func testRequestsAndKey() throws {
        let start = try XCTUnwrap(CrealityHalot.message(CrealityHalot.request(.start, token: "t", fields: ["filename": "a.cxdlpv4"])))
        XCTAssertEqual(start.fields, ["cmd": "START_PRINT", "token": "t", "filename": "a.cxdlpv4"])
        XCTAssertEqual(CrealityHalot.uploadKey(Data([1, 2, 0xC1, 0x3F, 0x19, 0xC0])), "-3fe6c03f") // Only the last 4 bytes.
        // 0xC0193FC1 little-endian is negative: -(0x100000000 - 0xC0193FC1) = -0x3FE6C03F.
        XCTAssertEqual(CrealityHalot.uploadKey(Data([0xC1, 0x3F, 0x19, 0xC0])), "-3fe6c03f")
        XCTAssertEqual(CrealityHalot.uploadKey(Data([9, 0x10, 0, 0])), "1009")
        let begin = try XCTUnwrap(CrealityHalot.message(CrealityHalot.startFile("a.cxdlp", file: Data([1, 0, 0, 0]))))
        XCTAssertEqual(begin.fields, ["cmd": "START_FILE", "filename": "a.cxdlp", "key": "1", "offset": "0", "size": "4"])
        XCTAssertEqual(CrealityHalot.printFileName("Case: test 1", extension: "cxdlpv4"), "Case_ test 1.cxdlpv4")
    }

    func testCompressedPartIsQtCompress() throws {
        for part in [Data(repeating: 7, count: 300_000), Data((0..<5000).map { UInt8(truncatingIfNeeded: $0 &* 2654435761 >> 13) }), Data()] {
            let packed = CrealityHalot.uploadPart(part, compress: true)
            XCTAssertEqual(packed.prefix(4), Data([UInt8(part.count >> 24), UInt8(part.count >> 16 & 0xFF), UInt8(part.count >> 8 & 0xFF), UInt8(part.count & 0xFF)]))
            // zlib's own uncompress takes the stream, checking its Adler-32.
            var out = [UInt8](repeating: 0, count: max(part.count, 1)), length = uLong(out.count)
            let stream = [UInt8](packed.dropFirst(4))
            XCTAssertEqual(uncompress(&out, &length, stream, uLong(stream.count)), Z_OK)
            XCTAssertEqual(Data(out.prefix(Int(length))), part)
        }
        XCTAssertEqual(CrealityHalot.uploadPart(Data([1, 2]), compress: false), Data([1, 2]))
    }

    func testStatus() throws {
        let text = #"{"cmd":"GET_PRINT_STATUS","printStatus":"PRINT_PROCESSING","filename":"part.cxdlpv4","curSliceLayer":"200","sliceLayerCount":"380","printRemainTime":"2700"}"#
        let status = try XCTUnwrap(CrealityHalot.message(text))
        XCTAssertEqual(status.printFields, ["state": "printing", "filename": "part.cxdlpv4", "curr_layer": "200", "total_layers": "380", "remain_time": "45.0"])
        XCTAssertTrue(try XCTUnwrap(CrealityHalot.message(#"{"cmd":"GET_PRINT_STATUS","printStatus":"TOKEN_ERROR"}"#)).tokenRejected)
        XCTAssertEqual(CrealityHalot.message(#"{"version":"1"}"#)?.version, "1")
        let started = try XCTUnwrap(CrealityHalot.message(#"{"cmd":"START_FILE","compress":true,"errorcode":0}"#))
        XCTAssertEqual(started["compress"], "true"); XCTAssertEqual(started.errorCode, 0)
    }
}
