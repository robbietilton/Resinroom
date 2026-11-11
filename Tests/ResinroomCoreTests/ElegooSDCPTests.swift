import XCTest
@testable import ResinroomCore

final class ElegooSDCPTests: XCTestCase {
    func testDiscoveryReply() {
        let reply = #"{"Id":"x","Data":{"Name":"Saturn","MachineName":"ELEGOO Saturn 4 Ultra 16K","BrandName":"CBD","MainboardIP":"10.0.0.7","MainboardID":"000000000001d354","ProtocolVersion":"V3.0.0","FirmwareVersion":"V1.2.3"}}"#
        let printer = ElegooSDCP.printer(fromDiscoveryReply: Data(reply.utf8))
        XCTAssertEqual(printer, .init(name: "Saturn", machine: "ELEGOO Saturn 4 Ultra 16K", host: "10.0.0.7",
                                      mainboardID: "000000000001d354", firmware: "V1.2.3"))
        XCTAssertNil(ElegooSDCP.printer(fromDiscoveryReply: Data("M99999".utf8)))
    }

    func testRequestEnvelope() throws {
        let text = ElegooSDCP.request(.pause, mainboardID: "abc", requestID: "r1", timestamp: 5)
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        XCTAssertEqual(root["Topic"] as? String, "sdcp/request/abc")
        let data = try XCTUnwrap(root["Data"] as? [String: Any])
        XCTAssertEqual(data["Cmd"] as? Int, 129); XCTAssertEqual(data["MainboardID"] as? String, "abc")
        XCTAssertEqual(data["From"] as? Int, 0); XCTAssertEqual(data["RequestID"] as? String, "r1")
    }

    func testStatusMapsToPrinterJob() throws {
        let text = #"{"Status":{"CurrentStatus":[1],"PrintInfo":{"Status":3,"CurrentLayer":100,"TotalLayer":1000,"CurrentTicks":600000,"TotalTicks":"3000000.0","Filename":"part.ctb","TaskId":"t9"}},"MainboardID":"abc","Topic":"sdcp/status/abc"}"#
        let message = try XCTUnwrap(ElegooSDCP.message(text))
        XCTAssertEqual(message.kind, .status); XCTAssertEqual(message.machineState, "printing")
        let job = PrinterJob(fields: message.printFields, state: message.machineState)
        XCTAssertTrue(job.isPrinting); XCTAssertEqual(job.name, "part.ctb"); XCTAssertEqual(job.identity, "t9:part.ctb")
        XCTAssertEqual(job.currentLayer, 100); XCTAssertEqual(job.totalLayers, 1000)
        XCTAssertEqual(job.elapsed ?? 0, 600, accuracy: 1e-6); XCTAssertEqual(job.remaining ?? 0, 2400, accuracy: 1e-6)
        XCTAssertEqual(job.progress ?? 0, 0.2, accuracy: 1e-9) // By time (600 s of 3000), not layers: layers vary in length.

        let paused = try XCTUnwrap(ElegooSDCP.message(#"{"Status":{"CurrentStatus":1,"PrintInfo":{"Status":6}},"Topic":"sdcp/status/abc"}"#))
        XCTAssertTrue(PrinterJob(fields: paused.printFields, state: paused.machineState).isPaused)
        let done = try XCTUnwrap(ElegooSDCP.message(#"{"Status":{"CurrentStatus":[0],"PrintInfo":{"Status":9}},"Topic":"sdcp/status/abc"}"#))
        XCTAssertEqual(done.machineState, "free"); XCTAssertEqual(done.printFields["state"], "finished")
    }

    func testResponseAck() {
        let text = #"{"Id":"x","Data":{"Cmd":130,"Data":{"Ack":0},"RequestID":"r","MainboardID":"abc","TimeStamp":1},"Topic":"sdcp/response/abc"}"#
        XCTAssertEqual(ElegooSDCP.message(text)?.kind, .response(command: 130, ack: 0))
    }
}
