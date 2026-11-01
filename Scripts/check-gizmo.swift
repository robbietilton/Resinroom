// Render only the standalone gizmo drawing helper to an offscreen bitmap. No UI capture.
import Foundation
let source = try String(contentsOfFile: "App/MetalViewport.swift",encoding: .utf8)
let start = source.range(of: "// MARK: Antialiased transform drawing")!.upperBound
let end = source.range(of: "// MARK: Camera",range: start..<source.endIndex)!.lowerBound
let helper = String(source[start..<end])
let checks = #"""
let rect = NSRect(x:20,y:30,width:180,height:120)
let horizontal = GizmoDrawing.axisLine(origin:NSPoint(x:100,y:80),direction:NSPoint(x:1,y:0),rect:rect)!
precondition(horizontal == [NSPoint(x:20,y:80),NSPoint(x:200,y:80)])
let vertical = GizmoDrawing.axisLine(origin:NSPoint(x:100,y:-900),direction:NSPoint(x:0,y:1),rect:rect)!
precondition(vertical == [NSPoint(x:100,y:30),NSPoint(x:100,y:150)],"Offscreen pivot must still span exposed viewport")
let diagonal = GizmoDrawing.axisLine(origin:NSPoint(x:0,y:10),direction:NSPoint(x:1,y:1),rect:rect)!
precondition(abs(diagonal[0].x-20)<0.001 && abs(diagonal[0].y-30)<0.001)
precondition(abs(diagonal[1].x-140)<0.001 && abs(diagonal[1].y-150)<0.001)
precondition(GizmoDrawing.axisLine(origin:NSPoint(x:0,y:0),direction:NSPoint(x:0,y:1),rect:rect) == nil)
precondition(GizmoDrawing.axisLine(origin:NSPoint(x:100,y:80),direction:.zero,rect:rect) == nil)
precondition(GizmoDrawing.axisLine(origin:NSPoint(x:CGFloat.nan,y:80),direction:NSPoint(x:1,y:1),rect:rect) == nil)
for scale in [1,2] {
let size = 128*scale
let context = CGContext(data: nil,width: size,height: size,bitsPerComponent: 8,bytesPerRow: size*4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue)!
context.scaleBy(x: CGFloat(scale),y: CGFloat(scale))
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext: context,flipped: false)
NSGraphicsContext.current?.shouldAntialias = true
let corners = [NSPoint(x: 32.25,y: 64.5),NSPoint(x: 64.5,y: 96.75),NSPoint(x: 96.75,y: 64.5),NSPoint(x: 64.5,y: 32.25)]
let square = GizmoDrawing(points: corners,closed: true,color: ViewportAxisPalette.colors[0],lineWidth: 0,fill: ViewportAxisPalette.colors[0])
let closes = (0..<square.path.elementCount).filter { square.path.element(at: $0) == .closePath }.count
precondition(closes == 1,"Plane rectangle must be one closed path")
square.draw()
let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
// AppKit points are bottom-left based; the bitmap stores its top row first.
func alpha(_ x: Int,_ y: Int) -> UInt8 { bytes[((size-1-y)*size+x)*4+3] }
for corner in corners {
    let x = Int(corner.x*CGFloat(scale)), y = Int(corner.y*CGFloat(scale))
    let values = (-1...1).flatMap { dy in (-1...1).map { dx in alpha(x+dx,y+dy) } }
    precondition(values.max()! > 20,"Filled corner must retain antialiased coverage")
    // A fill has fractional coverage at its mathematical boundary; inspect the solid interior separately.
    let inside = NSPoint(x:corner.x+(64.5-corner.x)*0.12,y:corner.y+(64.5-corner.y)*0.12)
    precondition(alpha(Int(inside.x*CGFloat(scale)),Int(inside.y*CGFloat(scale))) >= 250,"Gap inside filled plane corner")
}
precondition(alpha(size/2,size/2) == 255,"Plane handle interior must be filled even without hover")
let fractional = (0..<(size*size)).filter { bytes[$0*4+3] > 0 && bytes[$0*4+3] < 255 }.count
precondition(fractional > 100,"Filled plane edges must have coverage antialiasing")
let hull = GizmoDrawing.convexHull(corners+[NSPoint(x: 64,y: 64),corners[0]])
precondition(hull.count == 4,"Scale box silhouette must remove interior/duplicate projected points")
NSGraphicsContext.restoreGraphicsState()
}
print("PASS: axis clipping/degenerate cases, closed corner coverage, solid plane interiors, antialiased edges and scale-tip silhouette at 1×/2× (offscreen only).")
"""#
let file = FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-gizmo-check-\(UUID()).swift")
defer { try? FileManager.default.removeItem(at: file) }
try ("import AppKit\n"+helper+checks).write(to: file,atomically: true,encoding: .utf8)
let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/swift")
process.arguments = [file.path]
try process.run(); process.waitUntilExit()
exit(process.terminationStatus)
