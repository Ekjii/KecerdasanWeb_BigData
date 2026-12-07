// Gambar ikon app 1024×1024: squircle gradien + gelembung chat berisi 3 batang sentimen.
// Pakai: swift make_icon.swift out.png
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

// latar squircle (inset seperti ikon macOS)
let inset: CGFloat = 100
let bg = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
let bgPath = NSBezierPath(roundedRect: bg, xRadius: 185, yRadius: 185)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: NSColor.black.withAlphaComponent(0.28).cgColor)
rgb(0x5B5BD6).setFill()
bgPath.fill()
ctx.restoreGState()
NSGradient(colors: [rgb(0x6E6AF0), rgb(0x5B5BD6), rgb(0x8E4EC6)])!.draw(in: bgPath, angle: -55)
// kilau atas
NSGradient(colors: [NSColor.white.withAlphaComponent(0.22), NSColor.white.withAlphaComponent(0)])!
    .draw(in: NSBezierPath(roundedRect: NSRect(x: bg.minX, y: bg.midY, width: bg.width, height: bg.height / 2), xRadius: 185, yRadius: 185), angle: -90)

// gelembung chat putih
let bubble = NSRect(x: 230, y: 300, width: 564, height: 430)
let bubblePath = NSBezierPath(roundedRect: bubble, xRadius: 110, yRadius: 110)
let tail = NSBezierPath()
tail.move(to: NSPoint(x: 330, y: 320))
tail.line(to: NSPoint(x: 280, y: 215))
tail.line(to: NSPoint(x: 440, y: 305))
tail.close()
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.22).cgColor)
NSColor.white.setFill()
bubblePath.fill()
tail.fill()
ctx.restoreGState()

// tiga batang sentimen: negatif (merah), netral (abu), positif (biru)
let bars: [(CGFloat, UInt32)] = [(250, 0xEC4647), (160, 0x9A9A9A), (300, 0x257DE0)]
let barW: CGFloat = 104, gap: CGFloat = 46
let startX = bubble.midX - (barW * 3 + gap * 2) / 2
let baseY = bubble.minY + 75
for (i, b) in bars.enumerated() {
    let r = NSRect(x: startX + CGFloat(i) * (barW + gap), y: baseY, width: barW, height: b.0)
    rgb(b.1).setFill()
    NSBezierPath(roundedRect: r, xRadius: 26, yRadius: 26).fill()
}

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("ikon:", out)
