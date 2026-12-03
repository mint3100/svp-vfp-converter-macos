// Draws the app icon and writes Resources/AppIcon.icns.  Usage: swift scripts/make-icon.swift
import AppKit

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    // macOS icon grid: the body is about 80% of the canvas
    let body = NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8)
    let path = NSBezierPath(roundedRect: body, xRadius: s * 0.18, yRadius: s * 0.18)
    NSGradient(colors: [NSColor(red: 0.47, green: 0.47, blue: 0.95, alpha: 1), NSColor(red: 0.95, green: 0.47, blue: 0.47, alpha: 1)])!
        .draw(in: path, angle: -45)
    let style = NSMutableParagraphStyle(); style.alignment = .center
    func text(_ t: String, _ y: CGFloat, _ size: CGFloat, _ weight: NSFont.Weight) {
        let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: s * size, weight: weight),
                                                .foregroundColor: NSColor.white, .paragraphStyle: style]
        NSAttributedString(string: t, attributes: a).draw(in: NSRect(x: body.minX, y: y, width: body.width, height: s * size * 1.3))
    }
    text("SVP", s * 0.56, 0.17, .heavy)
    text("⇅", s * 0.39, 0.14, .bold)
    text("VFP", s * 0.19, 0.17, .heavy)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! render(base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try! render(base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
let out = root.appendingPathComponent("Resources/AppIcon.icns")
try! FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", out.path]
try! p.run(); p.waitUntilExit()
print("wrote \(out.path)")
