import AppKit
import CoreGraphics
import Foundation

let args = Array(CommandLine.arguments.dropFirst())
guard args.count >= 2 else {
    fputs("Usage: swift make_comparison.swift <out.png> <label=path.png> ...\n", stderr)
    exit(2)
}

let outPath = args[0]
var items: [(label: String, image: CGImage)] = []
for arg in args.dropFirst() {
    guard let eq = arg.firstIndex(of: "=") else { continue }
    let label = String(arg[..<eq])
    let path = String(arg[arg.index(after: eq)...])
    guard let nsImg = NSImage(contentsOfFile: path),
          let cgImg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil)
    else { continue }
    items.append((label, cgImg))
}

guard !items.isEmpty else {
    fputs("No valid screenshots supplied.\n", stderr)
    exit(1)
}

let cols = items.count <= 3 ? items.count : 3
let rows = Int(ceil(Double(items.count) / Double(cols)))
let tileW: CGFloat = 1100
let tileH: CGFloat = 700
let labelH: CGFloat = 44
let pad: CGFloat = 24

let totalW = Int(pad + CGFloat(cols) * (tileW + pad))
let totalH = Int(pad + CGFloat(rows) * (tileH + labelH + pad))

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: totalW,
    pixelsHigh: totalH,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!

NSGraphicsContext.saveGraphicsState()
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
ctx.imageInterpolation = .high
NSGraphicsContext.current = ctx

NSColor(srgbRed: 0.92, green: 0.93, blue: 0.95, alpha: 1.0).setFill()
NSRect(x: 0, y: 0, width: totalW, height: totalH).fill()

let labelAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 22, weight: .bold),
    .foregroundColor: NSColor(srgbRed: 17 / 255, green: 24 / 255, blue: 39 / 255, alpha: 1.0),
]

for (idx, item) in items.enumerated() {
    let c = idx % cols
    let r = idx / cols
    let x = pad + CGFloat(c) * (tileW + pad)
    // AppKit origin is bottom-left.
    let topY = CGFloat(totalH) - pad - CGFloat(r) * (tileH + labelH + pad)
    let imgY = topY - labelH - tileH

    let labelStr = NSAttributedString(string: item.label, attributes: labelAttrs)
    labelStr.draw(at: NSPoint(x: x + 4, y: topY - labelH + 10))

    let frame = NSRect(x: x, y: imgY, width: tileW, height: tileH)
    NSColor.white.setFill()
    frame.fill()

    let nsImage = NSImage(cgImage: item.image, size: NSSize(width: tileW, height: tileH))
    nsImage.draw(in: frame)

    NSColor(srgbRed: 0.78, green: 0.80, blue: 0.84, alpha: 1.0).setStroke()
    let border = NSBezierPath(rect: frame.insetBy(dx: 0.5, dy: 0.5))
    border.lineWidth = 1.0
    border.stroke()
}

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode comparison PNG.\n", stderr)
    exit(1)
}
try png.write(to: URL(fileURLWithPath: outPath), options: .atomic)
print("Wrote \(outPath) (\(totalW)x\(totalH), \(items.count) tiles)")
