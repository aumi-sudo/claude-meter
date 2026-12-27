import AppKit
// render <in.svg> <out.iconset>
let a = CommandLine.arguments, svg = NSImage(contentsOfFile: a[1])!
try! FileManager.default.createDirectory(atPath: a[2], withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] { for k in [1, 2] {
    let n = s * k
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    svg.draw(in: NSRect(x: 0, y: 0, width: n, height: n))
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(a[2])/icon_\(s)x\(s)\(k == 2 ? "@2x" : "").png"))
} }
