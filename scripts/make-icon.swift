// 生成 Resources/AppIcon.icns：swift scripts/make-icon.swift
import AppKit

let size: CGFloat = 1024
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
NSGraphicsContext.current?.imageInterpolation = .high

func rr(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
}

// 底板
let bg = rr(100, 100, 824, 824, 185)
NSGradient(starting: NSColor(srgbRed: 0.26, green: 0.47, blue: 0.96, alpha: 1),
           ending: NSColor(srgbRed: 0.11, green: 0.20, blue: 0.55, alpha: 1))!.draw(in: bg, angle: -90)

// 后方：竖放的实体屏
let back = rr(232, 268, 250, 430, 26)
NSColor(white: 1, alpha: 0.22).setFill(); back.fill()
NSColor(white: 1, alpha: 0.55).setStroke(); back.lineWidth = 14; back.stroke()
let stand = rr(332, 220, 50, 56, 8)
NSColor(white: 1, alpha: 0.45).setFill(); stand.fill()

// 前方：横放的平板
let shadow = NSShadow()
shadow.shadowColor = NSColor(white: 0, alpha: 0.35)
shadow.shadowBlurRadius = 30
shadow.shadowOffset = NSSize(width: 0, height: -12)
NSGraphicsContext.saveGraphicsState()
shadow.set()
let tablet = rr(352, 318, 456, 304, 40)
NSColor.white.setFill(); tablet.fill()
NSGraphicsContext.restoreGraphicsState()
let screen = rr(376, 342, 408, 256, 20)
NSGradient(starting: NSColor(srgbRed: 0.55, green: 0.78, blue: 1, alpha: 1),
           ending: NSColor(srgbRed: 0.30, green: 0.55, blue: 0.98, alpha: 1))!.draw(in: screen, angle: -90)

image.unlockFocus()

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let work = FileManager.default.temporaryDirectory.appendingPathComponent("make-icon-\(UUID().uuidString)")
let iconset = work.appendingPathComponent("AppIcon.iconset")
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: work) }

for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = base * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! rep.representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent(name))
    }
}

let out = root.appendingPathComponent("Resources/AppIcon.icns").path
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", out]
try! p.run(); p.waitUntilExit()
try? FileManager.default.removeItem(at: work)
guard p.terminationStatus == 0 else {
    FileHandle.standardError.write("iconutil 失败\n".data(using: .utf8)!)
    exit(p.terminationStatus)
}
print("已生成 \(out)")
