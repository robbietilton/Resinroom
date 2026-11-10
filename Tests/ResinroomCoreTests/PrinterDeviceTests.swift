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
        // The P1 ignores pause/resume/stop unless they name the print.
        let pause = try AnycubicLAN.deviceCommand(c,action:.pause,taskID:"0",timestamp:1,msgid:"m")
        XCTAssertEqual((try JSONSerialization.jsonObject(with:pause.payload) as? [String:Any])?["data"] as? [String:String],["taskid":"0"])
    }
    func testUploadAndStartMatchWhatThePrinterAccepted() throws {
        XCTAssertEqual(AnycubicLAN.printFileName("Bracket v3 (final)"),"Bracket_v3__final.pp1")
        XCTAssertEqual(AnycubicLAN.printFileName("é.pp1"),"plate.pp1")
        let upload = try XCTUnwrap(AnycubicLAN.uploadRequest(host:"10.0.0.2",fileName:"a.pp1"))
        XCTAssertEqual(upload.url?.absoluteString,"http://10.0.0.2:18910/upload/a.pp1"); XCTAssertEqual(upload.httpMethod,"POST")
        XCTAssertEqual(upload.value(forHTTPHeaderField:"Content-Type"),"application/octet-stream")
        XCTAssertTrue(AnycubicLAN.uploadAccepted(Data(#"{"code":200,"filePath":"a.pp1","message":"OK"}"#.utf8)))
        XCTAssertFalse(AnycubicLAN.uploadAccepted(Data("<html>".utf8)))
        let c = try JSONDecoder().decode(AnycubicLAN.Credentials.self,from:Data(#"{"broker":"h:8883","clientId":"c","deviceId":"d","username":"u","password":"p","cacrt":"","modeId":"131"}"#.utf8))
        let start = try AnycubicLAN.startPrint(c,fileName:"rr-a-plain.pp1",file:Data("abc".utf8),timestamp:1,msgid:"m")
        XCTAssertEqual(start.topic,"anycubic/anycubicCloud/v1/pc/printer/131/d/print")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with:start.payload) as? [String:Any]), data = try XCTUnwrap(body["data"] as? [String:Any])
        XCTAssertEqual(body["action"] as? String,"start")
        XCTAssertEqual(data["filepath"] as? String,"/") // The folder: the file's own path fails with code 113.
        XCTAssertEqual(data["filename"] as? String,"rr-a-plain.pp1"); XCTAssertEqual(data["modelname"] as? String,"rr-a-plain")
        XCTAssertEqual(data["md5"] as? String,"900150983cd24fb0d6963f7d28e17f72"); XCTAssertEqual(data["filesize"] as? Int,3)
        // Defaults are the user's options from before Resinroom: all on except time-lapse (and AI detection, unsupported).
        XCTAssertEqual(data["task_settings"] as? [String:Int],["autoTop":1,"failDetection":1,"resinHeat":1,"dynamicRelease":1,
                       "offLightCompensation":1,"platformOffsetComp":1,"camera_timelapse":0,"ai_detect":0])
        var options = AnycubicLAN.PrintOptions(); options.timelapse = true; options.liftWhenDone = false
        XCTAssertEqual(options.moreOn,5)
        let custom = try AnycubicLAN.startPrint(c,fileName:"a.pp1",file:Data(),options:options,timestamp:1,msgid:"m")
        let settings = ((try JSONSerialization.jsonObject(with:custom.payload) as? [String:Any])?["data"] as? [String:Any])?["task_settings"] as? [String:Int]
        XCTAssertEqual(settings?["camera_timelapse"],1); XCTAssertEqual(settings?["autoTop"],0)
    }
    func testInProgressCodesAreNotFailures() throws {
        func report(_ json: String) throws -> PrinterReport { try XCTUnwrap(PrinterReport.decode(Data(json.utf8))) }
        XCTAssertFalse(try report(#"{"type":"print","action":"pause","state":"pausing","code":401,"data":{}}"#).isFailure)
        XCTAssertFalse(try report(#"{"type":"print","action":"resume","state":"resumed","code":501,"data":{}}"#).isFailure)
        XCTAssertFalse(try report(#"{"type":"video","action":"stopCapture","state":"initSuccess","code":1404,"data":null}"#).isFailure)
        XCTAssertTrue(try report(#"{"type":"print","action":"start","state":"failed","code":113,"data":{}}"#).isFailure)
        XCTAssertTrue(try report(#"{"type":"print","action":"query","code":500,"data":{}}"#).isFailure)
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
