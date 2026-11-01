import XCTest
@testable import ResinroomCore

final class PrinterDeviceTests: XCTestCase {
    func testJobProgressAndMinuteTiming() {
        let job = PrinterJob(fields:["filename":"test.pp1","taskid":"0","progress":"25","print_time":"10","remain_time":"30","curr_layer":"50","total_layers":"200"],state:"printing")
        XCTAssertEqual(job.progress,0.25); XCTAssertEqual(job.elapsed,600)
        XCTAssertEqual(job.remaining,1800); XCTAssertEqual(job.total,2400)
        XCTAssertTrue(job.isPrinting); XCTAssertEqual(job.identity,"0:test.pp1")
    }
    func testMissingAndInvalidTelemetryStaysUnknown() {
        let job = PrinterJob(fields:["progress":"NaN","print_time":"-1","remain_time":"infinity"],state:nil)
        XCTAssertNil(job.progress); XCTAssertNil(job.elapsed); XCTAssertNil(job.remaining); XCTAssertNil(job.total)
        XCTAssertFalse(job.isPrinting); XCTAssertFalse(job.isPaused)
        XCTAssertEqual(PrinterJob(fields:["progress":"101","curr_layer":"5","total_layers":"20"],state:"paused").progress,0.25)
        XCTAssertNil(PrinterJob(fields:["curr_layer":"21","total_layers":"20"],state:nil).progress)
    }
    func testDocumentedControlEnvelopesAndVideoSubscription() throws {
        let data = Data(#"{"broker":"127.0.0.1:8883","clientId":"c","deviceId":"d","username":"u","password":"p","cacrt":"","modeId":"131"}"#.utf8)
        let c = try JSONDecoder().decode(AnycubicLAN.Credentials.self,from:data)
        for action in [AnycubicLAN.DeviceAction.pause,.resume,.stop,.query,.startCapture,.stopCapture] {
            let request = try AnycubicLAN.deviceCommand(c,action:action,timestamp:123,msgid:"a\"b")
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with:request.payload) as? [String:Any])
            XCTAssertEqual(request.topic,"anycubic/anycubicCloud/v1/pc/printer/131/d/\(action.type)")
            XCTAssertEqual(body["action"] as? String,action.rawValue)
            XCTAssertEqual(body["msgid"] as? String,"a\"b"); XCTAssertTrue(body["data"] is NSNull)
        }
        XCTAssertTrue(AnycubicLAN.reportTopics(c).contains("anycubic/anycubicCloud/v1/printer/public/131/d/video/report"))
    }
    func testErrorAndCheckReportsArePreserved() throws {
        let r = try XCTUnwrap(PrinterReport.decode(Data(#"{"type":"print","action":"monitor","state":"paused","code":301,"msg":"Model detached","msgid":"id","data":{"checkStatus":[{"name":"resin","status":4}]}}"#.utf8)))
        XCTAssertEqual(r.code,301); XCTAssertEqual(r.message,"Model detached"); XCTAssertEqual(r.msgid,"id")
        XCTAssertEqual(r.fields["check.resin"],"4")
    }
    private func tag(_ payload: [UInt8],timestamp: Int = 25) -> Data {
        let n = payload.count
        return Data([9,UInt8(n>>16),UInt8((n>>8)&255),UInt8(n&255),0,0,UInt8(timestamp),0,0,0,0]+payload+[0,0,0,UInt8(n+11)])
    }
    private var header: Data { Data([70,76,86,1,1,0,0,0,9,0,0,0,0]) }
    func testIncrementalFLVVideoAndSignedCompositionTime() throws {
        let bytes = header+tag([0x17,0,0,0,0,1,66,0,30])+tag([0x27,1,255,255,254,0,0,0,1,9])
        var parser = FLVVideoParser(), packets: [FLVVideoParser.Packet] = []
        for byte in bytes { packets += try parser.append(Data([byte])) }
        XCTAssertEqual(packets.count,2); XCTAssertTrue(packets[0].configuration)
        XCTAssertFalse(packets[1].configuration); XCTAssertEqual(packets[1].milliseconds,23)
        XCTAssertEqual(packets[1].bytes,Data([0,0,0,1,9]))
    }
    func testFLVRejectsInvalidAndUnboundedInput() throws {
        var wrong = FLVVideoParser()
        XCTAssertThrowsError(try wrong.append(Data(repeating:0,count:13)))
        var codec = FLVVideoParser()
        XCTAssertThrowsError(try codec.append(header+tag([0x12,1,0,0,0,9])))
        var oversized = FLVVideoParser()
        XCTAssertThrowsError(try oversized.append(header+Data([9,0x30,0,0,0,0,0,0,0,0,0])))
        var bounded = FLVVideoParser()
        XCTAssertThrowsError(try bounded.append(Data(repeating:0,count:4*1024*1024+1)))
    }
}
