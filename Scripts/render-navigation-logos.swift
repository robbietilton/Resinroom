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
try render("Alias", space: tileSpace) { tile($0, letter: "A", letterSize: 240, letterY: 305, band: nil) }
try render("3dsMax", space: tileSpace) { tile($0, letter: "3ds", letterSize: 150, letterY: 262, band: "MAX") }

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

// Plasticity: the P as a box with its bowl, a cylinder end, and three blocks along the base.
try render("Plasticity", space: CGRect(x: -6, y: -6, width: 194, height: 194)) { c in
    c.setLineWidth(9); c.setLineJoin(.miter)
    let p = CGMutablePath()
    p.addLines(between: [CGPoint(x: 165, y: 3), CGPoint(x: 3, y: 3), CGPoint(x: 3, y: 176), CGPoint(x: 170, y: 176)])
    p.move(to: CGPoint(x: 42, y: 128)); p.addLine(to: CGPoint(x: 165, y: 128))
    for x in [42.0, 90, 135] { p.move(to: CGPoint(x: x, y: 128)); p.addLine(to: CGPoint(x: x, y: 176)) }
    func halfEllipse(cx: CGFloat, rx: CGFloat, right: Bool) {
        let t = CGAffineTransform(translationX: cx, y: 65.5).scaledBy(x: rx, y: 62.5)
        p.move(to: CGPoint(x: cx, y: 3))
        p.addArc(center: .zero, radius: 1, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: !right, transform: t)
    }
    halfEllipse(cx: 95, rx: 40, right: true)
    halfEllipse(cx: 165, rx: 15, right: true)
    c.addPath(p); c.strokePath()
    let hidden = CGMutablePath()
    hidden.move(to: CGPoint(x: 165, y: 3))
    hidden.addArc(center: .zero, radius: 1, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: true,
                  transform: CGAffineTransform(translationX: 165, y: 65.5).scaledBy(x: 15, y: 62.5))
    c.setLineDash(phase: 0, lengths: [6, 6]); c.addPath(hidden); c.strokePath()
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
