import XCTest
@testable import ResinroomCore

final class PrinterDeviceTests: XCTestCase {
    func testJobProgressAndMinuteTiming() {
        let job = PrinterJob(fields:["filename":"test.pp1","taskid":"0","progress":"25","print_time":"10","remain_time":"30","curr_layer":"50","total_layers":"200"],state:"printing")
        XCTAssertEqual(job.progress,0.25); XCTAssertEqual(job.elapsed,600)
        XCTAssertEqual(job.remaining,1800); XCTAssertEqual(job.total,2400)
        XCTAssertTrue(job.isPrinting); XCTAssertEqual(job.identity,"0:test.pp1")
    }
    func testPrePrintChecksCountAsAStartingPrint() {
        let checking = PrinterJob(fields:["filename":"cube.pp1","taskid":"0","state":"monitoring","curr_layer":"0","total_layers":"60"],state:nil)
        XCTAssertTrue(checking.isPrinting); XCTAssertTrue(checking.isStarting)
        let later = PrinterJob(fields:["filename":"cube.pp1","state":"monitoring","curr_layer":"12"],state:nil)
        XCTAssertTrue(later.isPrinting); XCTAssertFalse(later.isStarting)
        XCTAssertFalse(PrinterJob(fields:["state":"printing","curr_layer":"0"],state:nil).isStarting)
    }
    func testEachPrintIsItsOwnAndProgressFollowsTime() {
        // Same taskid and file name, different prints: localtask tells them apart.
        let a = PrinterJob(fields:["taskid":"0","filename":"Untitled_plate.pp1","localtask":"5c35"],state:"printing")
        let b = PrinterJob(fields:["taskid":"0","filename":"Untitled_plate.pp1","localtask":"9e1f"],state:"printing")
        XCTAssertNotEqual(a.identity,b.identity)
        // Bottom compensation: layer and percent at 0, the "cp" count ahead, time moving.
        let comp = PrinterJob(fields:["state":"printing","curr_layer":"0","compensation_layers":"11","total_layers":"60","progress":"0",
                                      "print_time":"3","remain_time":"27"],state:nil)
        XCTAssertEqual(comp.compensationLayer,11); XCTAssertEqual(comp.progress ?? 0,0.1,accuracy:1e-9); XCTAssertFalse(comp.isStarting)
        XCTAssertNil(PrinterJob(fields:["curr_layer":"3","compensation_layers":"3"],state:"printing").compensationLayer)
        // What the P1 really sends during compensation.
        XCTAssertEqual(PrinterJob(fields:["curr_layer":"0","compensation_layers":"cp6"],state:"printing").compensationLayer,6)
        // "cp0" already appears during the pre-print checks.
        let checking = PrinterJob(fields:["curr_layer":"0","compensation_layers":"cp0"],state:"monitoring")
        XCTAssertNil(checking.compensationLayer); XCTAssertTrue(checking.isStarting)
        // Warming the resin before layer 1 is starting; after a resume it's still printing.
        XCTAssertTrue(PrinterJob(fields:["state":"preheating","curr_layer":"0"],state:nil).isStarting)
        XCTAssertTrue(PrinterJob(fields:["state":"preheating","curr_layer":"9"],state:nil).isPrinting)
        XCTAssertEqual(PrinterJob.preprintProgress([:],state:"preheating"),"Warming the resin")
    }
    func testPreprintCheckProgressFollowsTheScreen() {
        // As seen on the P1: file checked, platform just done, the rest waiting; a check not in this print is -2.
        let checks = ["FileVerification":"0","platform":"0","residual":"-1","resin":"-1","levelling":"-1","model":"-2"]
        XCTAssertEqual(PrinterJob.preprintProgress(checks),"Checking for leftover resin · 3 of 5")
        XCTAssertEqual(PrinterJob.preprintProgress(checks.merging(["resin":"-2"]) { $1 }),"Checking for leftover resin · 3 of 4")
        XCTAssertEqual(PrinterJob.preprintProgress(checks.mapValues { $0 == "-1" ? "0" : $0 }),"Checks done · starting the first layer")
        XCTAssertNil(PrinterJob.preprintProgress([:]))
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
        XCTAssertEqual(AnycubicLAN.printFileName("Case.pp1m", extension: "pp1m"),"Case.pp1m")
        XCTAssertEqual(AnycubicLAN.printFileName("Case", extension: "pp1m"),"Case.pp1m")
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
        // Defaults are the user's options from before Resinroom: all on except time-lapse and AI detection, in
        // Photon Workshop's shape (from its log).
        func settings(_ options: AnycubicLAN.PrintOptions) throws -> NSDictionary {
            let start = try AnycubicLAN.startPrint(c,fileName:"a.pp1",file:Data(),options:options,timestamp:1,msgid:"m")
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with:start.payload) as? [String:Any])
            return try XCTUnwrap((body["data"] as? [String:Any])?["task_settings"] as? NSDictionary)
        }
        XCTAssertEqual(try settings(.init()),["autoTop":1,"failDetection":1,"resinHeat":1,"dynamicRelease":1,"offLightCompensation":1,
                       "platformOffsetComp":1,"camera_timelapse":0,"ai_detect":0,"ai_settings":["count":60,"status":0,"type":2],
                       "timelapse":["mode":0,"status":0]] as NSDictionary)
        var options = AnycubicLAN.PrintOptions(); options.timelapse = true; options.liftWhenDone = false; options.aiDetection = true
        let custom = try settings(options)
        XCTAssertEqual(custom["camera_timelapse"] as? Int,1); XCTAssertEqual(custom["autoTop"] as? Int,0)
        XCTAssertEqual(custom["timelapse"] as? NSDictionary,["mode":0,"status":1])
        // What Workshop sent with AI detection on.
        XCTAssertEqual(custom["ai_detect"] as? Int,1); XCTAssertEqual(custom["ai_settings"] as? NSDictionary,["count":60,"status":1,"type":2])
    }
    func testLightCommandsAndState() throws {
        let c = try JSONDecoder().decode(AnycubicLAN.Credentials.self,from:Data(#"{"broker":"h:8883","clientId":"c","deviceId":"d","username":"u","password":"p","cacrt":"","modeId":"131"}"#.utf8))
        let on = try AnycubicLAN.light(c,on:true,timestamp:1,msgid:"m")
        XCTAssertEqual(on.topic,"anycubic/anycubicCloud/v1/pc/printer/131/d/light")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with:on.payload) as? [String:Any])
        XCTAssertEqual(body["action"] as? String,"control"); XCTAssertEqual(body["data"] as? [String:Int],["type":3,"status":1])
        XCTAssertEqual((try JSONSerialization.jsonObject(with:AnycubicLAN.light(c,on:nil,timestamp:1,msgid:"m").payload) as? [String:Any])?["action"] as? String,"query")
        // Both answers the printer gave.
        XCTAssertEqual(PrinterReport.decode(Data(#"{"type":"light","action":"query","state":"done","code":200,"data":{"lights":[{"type":3,"status":1}]}}"#.utf8))?.fields["status"],"1")
        XCTAssertEqual(PrinterReport.decode(Data(#"{"type":"light","action":"control","state":"done","code":200,"data":{"type":3,"status":0}}"#.utf8))?.fields["status"],"0")
        XCTAssertTrue(AnycubicLAN.reportTopics(c).contains("anycubic/anycubicCloud/v1/printer/public/131/d/light/report"))
    }
    func testInProgressCodesAreNotFailures() throws {
        func report(_ json: String) throws -> PrinterReport { try XCTUnwrap(PrinterReport.decode(Data(json.utf8))) }
        XCTAssertFalse(try report(#"{"type":"print","action":"pause","state":"pausing","code":401,"data":{}}"#).isFailure)
        XCTAssertFalse(try report(#"{"type":"print","action":"resume","state":"resumed","code":501,"data":{}}"#).isFailure)
        XCTAssertFalse(try report(#"{"type":"video","action":"stopCapture","state":"initSuccess","code":1404,"data":null}"#).isFailure)
        XCTAssertFalse(try report(#"{"type":"print","action":"stop","state":"monitoring","code":601,"data":{}}"#).isFailure)
        for spelling in ["stoped", "stopped"] { // Today's firmware, and a fixed one.
            XCTAssertFalse(try report(#"{"type":"print","action":"query","state":"\#(spelling)","code":602,"data":{}}"#).isFailure)
        }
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
