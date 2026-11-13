// Draws the one-colour app logos for Settings > Navigation > Mouse controls that Simple Icons doesn't have,
// as template PNGs (white on transparent) at 1x, 2x and 3x of 16 pt. Gaps and letters are cut out, not drawn dark.
// Run from the repo root: swift Scripts/render-navigation-logos.swift
import AppKit
import CoreText

let points = 16
let root = URL(fileURLWithPath: "App/Assets.xcassets")

/// `space` is the drawing's own square coordinate system (y down, like SVG).
func render(_ name: String, space: CGRect, draw: (CGContext) -> Void) throws {
    let folder = root.appendingPathComponent("Logo\(name).imageset")
    try? FileManager.default.removeItem(at: folder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var images: [[String: String]] = []
    for scale in 1...3 {
        let size = points * scale
        guard let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { fatalError("context") }
        c.translateBy(x: 0, y: CGFloat(size)); c.scaleBy(x: 1, y: -1)
        let k = CGFloat(size) / space.width
        c.scaleBy(x: k, y: k); c.translateBy(x: -space.minX, y: -space.minY)
        c.setFillColor(.white); c.setStrokeColor(.white)
        draw(c)
        let file = scale == 1 ? "icon.png" : "icon@\(scale)x.png"
        let rep = NSBitmapImageRep(cgImage: c.makeImage()!)
        try rep.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(file))
        images.append(["filename": file, "idiom": "universal", "scale": "\(scale)x"])
    }
    let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1],
                                   "properties": ["template-rendering-intent": "template"]]
    try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
        .write(to: folder.appendingPathComponent("Contents.json"))
}

/// Cuts `text` out (centred on x, baseline y) in bold Helvetica.
func cut(_ c: CGContext, _ text: String, x: CGFloat, y: CGFloat, size: CGFloat, bold: Bool = true, transform: CGAffineTransform = .identity) {
    let font = CTFontCreateWithName((bold ? "Helvetica-Bold" : "Helvetica") as CFString, size, nil)
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
    let width = CTLineGetTypographicBounds(line, nil, nil, nil)
    c.saveGState(); c.setBlendMode(.clear)
    c.concatenate(transform)
    c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    c.textPosition = CGPoint(x: x - CGFloat(width) / 2, y: y)
    CTLineDraw(line, c)
    c.restoreGState()
}

func cutStroke(_ c: CGContext, _ path: CGPath, width: CGFloat) {
    c.saveGState(); c.setBlendMode(.clear); c.setLineWidth(width); c.setLineJoin(.miter)
    c.addPath(path); c.strokePath(); c.restoreGState()
}

// Autodesk-style tile: a fold on the left, the main face, a layer behind with an optional band of letters.
func tile(_ c: CGContext, letter: String, letterSize: CGFloat, letterY: CGFloat, band: String?) {
    let fold = CGMutablePath(); fold.addLines(between: [CGPoint(x: 62, y: 85), CGPoint(x: 125, y: 50), CGPoint(x: 125, y: 340), CGPoint(x: 62, y: 378)]); fold.closeSubpath()
    c.addPath(fold); c.fillPath()
    c.addPath(CGPath(roundedRect: CGRect(x: 95, y: 112, width: 355, height: 336), cornerWidth: 14, cornerHeight: 14, transform: nil)); c.fillPath()
    let face = CGMutablePath()
    let bottom: CGFloat = band == nil ? 400 : 340
    face.move(to: CGPoint(x: 125, y: 50)); face.addLine(to: CGPoint(x: 404, y: 50))
    face.addQuadCurve(to: CGPoint(x: 420, y: 66), control: CGPoint(x: 420, y: 50))
    face.addLine(to: CGPoint(x: 420, y: bottom)); face.addLine(to: CGPoint(x: 125, y: bottom)); face.closeSubpath()
    cutStroke(c, face, width: 44)
    c.addPath(face); c.fillPath()
    cut(c, letter, x: 272, y: letterY, size: letterSize)
    if let band { cut(c, band, x: 272, y: 428, size: 92) }
}

let tileSpace = CGRect(x: 0, y: 0, width: 512, height: 512)
try render("Fusion", space: tileSpace) { tile($0, letter: "F", letterSize: 220, letterY: 275, band: "FUS") }
// Alias and 3ds Max: Maya's tile (Simple Icons, CC0) with their own letters cut in.
func mayaTile(_ c: CGContext) {
    let front = CGMutablePath()
    front.move(to: CGPoint(x: 4.348, y: 0)); front.addLine(to: CGPoint(x: 0.69, y: 2.203)); front.addLine(to: CGPoint(x: 0.69, y: 19.078))
    front.addLine(to: CGPoint(x: 4.347, y: 16.875)); front.addLine(to: CGPoint(x: 21.644, y: 16.875)); front.addLine(to: CGPoint(x: 21.644, y: 1.219))
    front.addCurve(to: CGPoint(x: 20.424, y: 0), control1: CGPoint(x: 21.644, y: 0.549), control2: CGPoint(x: 21.093, y: 0)); front.closeSubpath()
    let back = CGMutablePath()
    back.move(to: CGPoint(x: 22.645, y: 3.75)); back.addLine(to: CGPoint(x: 22.645, y: 17.875)); back.addLine(to: CGPoint(x: 4.627, y: 17.875))
    back.addLine(to: CGPoint(x: 2.684, y: 19.045)); back.addLine(to: CGPoint(x: 2.684, y: 22.781))
    back.addCurve(to: CGPoint(x: 3.902, y: 24), control1: CGPoint(x: 2.684, y: 23.451), control2: CGPoint(x: 3.234, y: 24))
    back.addLine(to: CGPoint(x: 23.31, y: 24)); back.addLine(to: CGPoint(x: 23.31, y: 3.75)); back.closeSubpath()
    c.addPath(front); c.fillPath(); c.addPath(back); c.fillPath()
}
let mayaSpace = CGRect(x: 0, y: 0, width: 24, height: 24)
try render("Alias", space: mayaSpace) { c in mayaTile(c); cut(c, "A", x: 12, y: 13.13, size: 13) }
try render("3dsMax", space: mayaSpace) { c in
    mayaTile(c); cut(c, "3ds", x: 12, y: 11.9, size: 7.6); cut(c, "MAX", x: 12.85, y: 22.71, size: 4.9) // Centred in the band (17.875 to 24), like Maya's AYA
}

// SolidWorks: a cube with S and W cut into its sides.
try render("SolidWorks", space: CGRect(x: 0, y: 0, width: 24, height: 24)) { c in
    func face(_ p: [CGPoint]) -> CGPath { let path = CGMutablePath(); path.addLines(between: p); path.closeSubpath(); return path }
    let faces = [face([CGPoint(x: 12, y: 1.6), CGPoint(x: 21.8, y: 4.9), CGPoint(x: 12, y: 8.1), CGPoint(x: 2.2, y: 4.9)]),
                 face([CGPoint(x: 2.2, y: 4.9), CGPoint(x: 12, y: 8.1), CGPoint(x: 12, y: 22.4), CGPoint(x: 2.2, y: 18.2)]),
                 face([CGPoint(x: 12, y: 8.1), CGPoint(x: 21.8, y: 4.9), CGPoint(x: 21.8, y: 18.2), CGPoint(x: 12, y: 22.4)])]
    for f in faces { c.addPath(f); c.fillPath() }
    for f in faces { cutStroke(c, f, width: 1.7) }
    let skew = tan(17.5 * CGFloat.pi / 180)
    cut(c, "S", x: 0, y: 0, size: 8.4, bold: false, transform: CGAffineTransform(a: 1, b: skew, c: 0, d: 1, tx: 7.1, ty: 17.4))
    cut(c, "W", x: 0, y: 0, size: 8.4, bold: false, transform: CGAffineTransform(a: 1, b: -skew, c: 0, d: 1, tx: 16.9, ty: 17.2))
}

// Plasticity: a solid P with a round bowl, and a row of blocks under the bowl.
try render("Plasticity", space: CGRect(x: -16, y: -4, width: 186, height: 186)) { c in
    let p = CGMutablePath()
    p.move(to: .zero); p.addLine(to: CGPoint(x: 95, y: 0))
    p.addArc(center: .zero, radius: 1, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false,
             transform: CGAffineTransform(translationX: 95, y: 64).scaledBy(x: 57, y: 64))
    for point in [CGPoint(x: 42, y: 128), CGPoint(x: 42, y: 178), CGPoint(x: 0, y: 178)] { p.addLine(to: point) }; p.closeSubpath()
    for r in [CGRect(x: 53, y: 139, width: 34, height: 39), CGRect(x: 98, y: 139, width: 27, height: 39), CGRect(x: 136, y: 139, width: 16, height: 39)] { p.addRect(r) }
    c.addPath(p); c.fillPath()
}

// ZBrush: the running figure, with the gaps in its hand and leg cut out.
try render("ZBrush", space: CGRect(x: 410, y: 420, width: 1110, height: 1110)) { c in
    func path(_ d: [Any]) -> CGMutablePath {
        let p = CGMutablePath(); var i = 0
        func pt(_ j: Int) -> CGPoint { CGPoint(x: (d[j] as! NSNumber).doubleValue, y: (d[j + 1] as! NSNumber).doubleValue) }
        while i < d.count {
            switch d[i] as! String {
            case "M": p.move(to: pt(i + 1)); i += 3
            case "L": p.addLine(to: pt(i + 1)); i += 3
            case "C": p.addCurve(to: pt(i + 5), control1: pt(i + 1), control2: pt(i + 3)); i += 7
            default: p.closeSubpath(); i += 1
            }
        }
        return p
    }
    let shapes: [[Any]] = [
        ["M",1030,510,"C",1080,485,1120,520,1140,545,"C",1160,575,1170,600,1170,630,"C",1170,660,1140,668,1110,672,"C",1080,676,1050,678,1020,672,"C",990,664,975,640,972,610,"C",970,570,1000,525,1030,510,"Z"],
        ["M",550,950,"C",600,860,690,760,790,718,"C",870,690,960,690,1050,725,"C",1090,740,1120,752,1145,762,"C",1160,768,1172,764,1188,754,
         "C",1240,718,1290,700,1325,722,"C",1352,740,1356,772,1338,798,"C",1290,870,1240,900,1185,912,"C",1140,920,1105,905,1083,887,"L",965,1015,
         "C",1010,1015,1050,1020,1080,1028,"C",1260,1075,1400,1190,1470,1340,"C",1490,1380,1500,1410,1497,1425,"C",1492,1440,1478,1442,1465,1435,
         "C",1400,1400,1350,1365,1325,1335,"C",1305,1312,1305,1290,1313,1270,"C",1322,1245,1315,1225,1295,1210,"C",1250,1170,1200,1158,1150,1145,
         "C",1060,1123,970,1112,890,1113,"C",870,1113,860,1120,850,1132,"C",760,1240,660,1320,560,1365,"C",520,1382,490,1390,460,1390,
         "C",435,1388,430,1375,432,1355,"C",434,1335,445,1318,455,1305,"C",520,1200,600,1140,700,1085,"C",770,1048,830,1030,880,1025,
         "C",890,1022,893,1018,896,1014,"L",1033,862,"C",970,825,900,770,840,762,"C",800,758,770,768,740,785,"C",700,810,690,845,693,875,
         "C",695,893,685,905,672,913,"C",640,932,600,945,568,952,"C",555,955,548,952,550,950,"Z"]]
    for shape in shapes { c.addPath(path(shape)); c.fillPath() }
    let holes: [[Any]] = [
        ["M",1215,785,"C",1240,760,1300,755,1313,767,"C",1300,790,1255,798,1215,785,"Z"],
        ["M",790,1143,"C",720,1220,650,1280,590,1315,"C",560,1332,525,1345,505,1335,"C",495,1315,505,1295,520,1270,"C",540,1240,570,1218,600,1200,"C",660,1165,720,1155,790,1143,"Z"]]
    c.saveGState(); c.setBlendMode(.clear)
    for hole in holes { c.addPath(path(hole)); c.fillPath() }
    c.restoreGState()
}

// Cinema 4D: a disc with the seam cut out.
try render("Cinema4D", space: CGRect(x: 0, y: 0, width: 305, height: 305)) { c in
    c.fillEllipse(in: CGRect(x: 2.5, y: 2.5, width: 300, height: 300))
    let s = CGMutablePath()
    s.move(to: CGPoint(x: 200, y: 4))
    s.addCurve(to: CGPoint(x: 122, y: 108), control1: CGPoint(x: 194, y: 58), control2: CGPoint(x: 150, y: 82))
    s.addCurve(to: CGPoint(x: 162, y: 238), control1: CGPoint(x: 94, y: 150), control2: CGPoint(x: 108, y: 234))
    s.addCurve(to: CGPoint(x: 238, y: 170), control1: CGPoint(x: 206, y: 240), control2: CGPoint(x: 226, y: 206))
    s.addCurve(to: CGPoint(x: 302, y: 104), control1: CGPoint(x: 250, y: 136), control2: CGPoint(x: 266, y: 112))
    s.addLine(to: CGPoint(x: 303, y: 118))
    s.addCurve(to: CGPoint(x: 256, y: 176), control1: CGPoint(x: 274, y: 126), control2: CGPoint(x: 264, y: 146))
    s.addCurve(to: CGPoint(x: 158, y: 264), control1: CGPoint(x: 244, y: 222), control2: CGPoint(x: 214, y: 268))
    s.addCurve(to: CGPoint(x: 112, y: 100), control1: CGPoint(x: 70, y: 258), control2: CGPoint(x: 60, y: 150))
    s.addCurve(to: CGPoint(x: 186, y: 6), control1: CGPoint(x: 140, y: 74), control2: CGPoint(x: 182, y: 56))
    s.closeSubpath()
    c.saveGState(); c.setBlendMode(.clear); c.addPath(s); c.fillPath(); c.restoreGState()
}
print("Rendered navigation logos into \(root.path)")
