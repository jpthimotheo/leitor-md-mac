import AppKit

// Gera o AppIcon.iconset: quadrado arredondado laranja com "M" e seta para baixo.
let out = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func draw(_ size: Int) -> Data {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let inset = s * 0.1
    let rect = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let path = NSBezierPath(roundedRect: rect, xRadius: s * 0.18, yRadius: s * 0.18)
    NSColor(red: 0xF3 / 255, green: 0x47 / 255, blue: 0, alpha: 1).setFill()
    path.fill()

    let font = NSFont.systemFont(ofSize: s * 0.42, weight: .heavy)
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
    let m = NSAttributedString(string: "M", attributes: attrs)
    let ms = m.size()
    m.draw(at: NSPoint(x: rect.midX - ms.width / 2 - s * 0.08, y: rect.midY - ms.height / 2))

    // Seta para baixo
    NSColor.white.setFill()
    let ax = rect.midX + s * 0.2
    let w = s * 0.07
    let top = rect.midY + s * 0.14
    let bottom = rect.midY - s * 0.15
    NSBezierPath(rect: NSRect(x: ax - w / 2, y: bottom + s * 0.06, width: w, height: top - bottom - s * 0.06)).fill()
    let head = NSBezierPath()
    head.move(to: NSPoint(x: ax - s * 0.1, y: bottom + s * 0.08))
    head.line(to: NSPoint(x: ax + s * 0.1, y: bottom + s * 0.08))
    head.line(to: NSPoint(x: ax, y: bottom - s * 0.02))
    head.close()
    head.fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try! draw(base).write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base).png"))
    try! draw(base * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base)@2x.png"))
}
