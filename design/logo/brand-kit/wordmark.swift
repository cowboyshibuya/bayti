// Turns the name into outlines: swift wordmark.swift > wordmark.txt
import AppKit
let base = NSFont.systemFont(ofSize: 460, weight: .bold)
let font = NSFont(descriptor: base.fontDescriptor.withDesign(.rounded)!, size: 460)!
let line = CTLineCreateWithAttributedString(NSAttributedString(string: "Bayti", attributes: [.font: font, .kern: -6]))
var d = ""
for run in CTLineGetGlyphRuns(line) as! [CTRun] {
    let n = CTRunGetGlyphCount(run)
    var glyphs = [CGGlyph](repeating: 0, count: n), places = [CGPoint](repeating: .zero, count: n)
    CTRunGetGlyphs(run, CFRange(), &glyphs); CTRunGetPositions(run, CFRange(), &places)
    let used = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
    for i in 0..<n {
        guard let p = CTFontCreatePathForGlyph(used, glyphs[i], nil) else { continue }
        func f(_ q: CGPoint) -> String { String(format: "%.1f %.1f", q.x + places[i].x, -q.y) }
        p.applyWithBlock { e in
            let q = e.pointee.points
            switch e.pointee.type {
            case .moveToPoint: d += "M" + f(q[0])
            case .addLineToPoint: d += "L" + f(q[0])
            case .addQuadCurveToPoint: d += "Q" + f(q[0]) + " " + f(q[1])
            case .addCurveToPoint: d += "C" + f(q[0]) + " " + f(q[1]) + " " + f(q[2])
            case .closeSubpath: d += "Z"
            @unknown default: break
            }
        }
    }
}
print("\(d)|\(CTLineGetTypographicBounds(line, nil, nil, nil))|0", terminator: "")
