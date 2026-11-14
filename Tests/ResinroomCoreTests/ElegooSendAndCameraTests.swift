import XCTest
@testable import ResinroomCore

final class ElegooSendAndCameraTests: XCTestCase {
    func testPrintFileNamesAreSafeGooNames() {
        XCTAssertEqual(ElegooSDCP.printFileName("Case test 1"), "Case test 1.goo")
        XCTAssertEqual(ElegooSDCP.printFileName("a/b:c?.resin"), "a_b_c_.goo")
        XCTAssertEqual(ElegooSDCP.printFileName("  "), "Resinroom.goo")
    }
    func testUploadPartCarriesTheFieldsThePrinterChecks() {
        let part = ElegooSDCP.uploadPart(Data([1, 2, 3]), offset: 1_048_576, total: 2_000_000, md5: "abc", uploadID: "u1",
                                         fileName: "x.goo", boundary: "B")
        XCTAssertEqual(part.contentType, "multipart/form-data; boundary=B")
        let text = String(decoding: part.body, as: UTF8.self)
        for field in ["name=\"S-File-MD5\"\r\n\r\nabc", "name=\"Check\"\r\n\r\n1", "name=\"Offset\"\r\n\r\n1048576",
                      "name=\"Uuid\"\r\n\r\nu1", "name=\"TotalSize\"\r\n\r\n2000000", "name=\"File\"; filename=\"x.goo\""] {
            XCTAssertTrue(text.contains(field), field)
        }
        XCTAssertTrue(part.body.range(of: Data([1, 2, 3])) != nil)
        XCTAssertTrue(text.hasSuffix("\r\n--B--\r\n"))
        XCTAssertEqual(ElegooSDCP.md5(Data("abc".utf8)), "900150983cd24fb0d6963f7d28e17f72")
    }
    func testUploadAnswerStartAndFileList() {
        XCTAssertTrue(ElegooSDCP.uploadAccepted(Data(#"{"code":"000000","messages":null,"data":{},"success":true}"#.utf8)))
        XCTAssertFalse(ElegooSDCP.uploadAccepted(Data(#"{"code":"000002","success":false}"#.utf8)))
        XCTAssertEqual(ElegooSDCP.startData("x.goo")["Filename"] as? String, "/local/x.goo")
        // Until the printer has checked a file it lists it as "<upload id>_name".
        XCTAssertTrue(ElegooSDCP.listed("x.goo", in: ["/local//a.goo", "/local//x.goo"]))
        XCTAssertFalse(ElegooSDCP.listed("x.goo", in: ["/local//0f3c_x.goo"]))
        XCTAssertFalse(ElegooSDCP.startRefusal(7).isEmpty)
    }
    func testResponsesCarryVideoAddressAndFiles() throws {
        let video = try XCTUnwrap(ElegooSDCP.message(#"{"Id":"i","Data":{"Cmd":386,"Data":{"Ack":0,"VideoUrl":"rtsp://10.0.0.2:554/video"},"RequestID":"r","MainboardID":"m","TimeStamp":1},"Topic":"sdcp/response/m"}"#))
        XCTAssertEqual(video.kind, .response(command: 386, ack: 0))
        XCTAssertEqual(video.videoURL, "rtsp://10.0.0.2:554/video")
        let list = try XCTUnwrap(ElegooSDCP.message(#"{"Id":"i","Data":{"Cmd":258,"Data":{"Ack":0,"FileList":[{"name":"/local//a.goo","type":1}]},"RequestID":"r","MainboardID":"m","TimeStamp":1},"Topic":"sdcp/response/m"}"#))
        XCTAssertEqual(list.files, ["/local//a.goo"])
        let request = ElegooSDCP.request(.start, mainboardID: "m", requestID: "r", timestamp: 1, data: ElegooSDCP.startData("x.goo"))
        XCTAssertTrue(request.contains(#""Cmd":128"#) && request.contains(#""Filename":"\/local\/x.goo""#) || request.contains(#""Filename":"/local/x.goo""#))
    }

    func testRTSPResponsesAndTheTrackToSetUp() throws {
        let sdp = "v=0\r\nt=0 0\r\na=control:*\r\nm=video 0 RTP/AVP 96\r\na=rtpmap:96 H264/9000\r\na=control:track0\r\n"
        let whole = Data("RTSP/1.0 200 OK\r\nCSeq: 2\r\nContent-Type: application/sdp\r\nContent-Length: \(sdp.utf8.count)\r\n\r\n\(sdp)RTSP/1.0 200".utf8)
        // The body cut short: nothing until all of it is there.
        var short = Data(whole.prefix(whole.count - 30)); XCTAssertNil(RTSP.response(from: &short))
        var buffer = whole
        let describe = try XCTUnwrap(RTSP.response(from: &buffer))
        XCTAssertEqual(describe.status, 200)
        XCTAssertEqual(describe.track(base: "rtsp://h:554/video"), "rtsp://h:554/video/track0")
        XCTAssertEqual(String(decoding: buffer, as: UTF8.self), "RTSP/1.0 200", "The next response stays in the buffer")
        var setup = Data("RTSP/1.0 200 OK\r\nCSeq: 3\r\nTransport: RTP/AVP;unicast;client_port=57506-57507;server_port=55532-55533\r\nSession: 988931808;timeout=60\r\n\r\n".utf8)
        let reply = try XCTUnwrap(RTSP.response(from: &setup))
        XCTAssertEqual(reply.serverPort, 55532); XCTAssertEqual(reply.session, "988931808"); XCTAssertTrue(setup.isEmpty)
    }

    private func rtp(_ payload: [UInt8], sequence: UInt16, time: UInt32, marker: Bool = false) -> Data {
        Data([0x80, (marker ? 0x80 : 0) | 96, UInt8(sequence >> 8), UInt8(sequence & 0xFF),
              UInt8(time >> 24), UInt8(time >> 16 & 0xFF), UInt8(time >> 8 & 0xFF), UInt8(time & 0xFF), 0, 0, 0, 1] + payload)
    }
    private let sps: [UInt8] = [0x67, 0x64, 0x00, 0x1F, 0xAC], pps: [UInt8] = [0x68, 0xEE, 0x3C]

    func testStandardRTPGivesSettingsThenWholeFrames() {
        var d = RTPH264Depacketizer()
        var out = d.push(rtp([0x18, 0, 5] + sps + [0, 3] + pps, sequence: 1, time: 900)) // STAP-A
        // An IDR in two FU-A pieces, ending with the marker.
        out += d.push(rtp([0x7C, 0x85, 1, 2, 3], sequence: 2, time: 900))
        out += d.push(rtp([0x7C, 0x45, 4, 5], sequence: 3, time: 900, marker: true))
        XCTAssertEqual(out.map(\.configuration), [true, false])
        XCTAssertEqual([UInt8](out[1].bytes), [0, 0, 0, 6, 0x65, 1, 2, 3, 4, 5])
        XCTAssertEqual(out[1].milliseconds, 10)
        // A lost packet: nothing until the next keyframe.
        XCTAssertTrue(d.push(rtp([0x41, 9], sequence: 5, time: 1800, marker: true)).isEmpty)
        XCTAssertEqual(d.push(rtp([0x65, 7], sequence: 6, time: 2700, marker: true)).count, 1)
    }
    func testTheSaturnsAnnexBStyleRTP() {
        // Settings as packets that start with a start code; frames as "type 0" FU-A pieces of start code + NAL;
        // no marker bits, so a frame ends when the timestamp moves on.
        var d = RTPH264Depacketizer()
        var out = d.push(rtp([0, 0, 0, 1] + sps, sequence: 1, time: 0))
        out += d.push(rtp([0, 0, 0, 1] + pps, sequence: 2, time: 0))
        out += d.push(rtp([0x1C, 0x80, 0, 0, 1, 0x65, 1, 2], sequence: 3, time: 0))
        out += d.push(rtp([0x1C, 0x40, 3, 4], sequence: 4, time: 0))
        out += d.push(rtp([0x1C, 0x80, 0, 0, 1, 0x41, 7], sequence: 5, time: 3000))
        XCTAssertEqual(out.map(\.configuration), [true, false])
        XCTAssertEqual([UInt8](out[1].bytes), [0, 0, 0, 5, 0x65, 1, 2, 3, 4])
        XCTAssertEqual([UInt8](out[0].bytes.suffix(3)), pps)
    }
}
