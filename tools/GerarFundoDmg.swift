import AppKit

// Gera o fundo da janela do DMG (660x420, com versão @2x): seta indicando
// "arraste o app para a pasta Aplicativos". Uso: swift tools/GerarFundoDmg.swift <saida.png>
let out = CommandLine.arguments[1]

func draw(scale: CGFloat) -> Data {
    let w = 660 * scale, h = 420 * scale
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w), pixelsHigh: Int(h),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: 660, height: 420)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    NSColor(white: 0.975, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: 660, height: 420).fill()

    let titulo = "Arraste o Leitor Markdown para a pasta Aplicativos"
    let p = NSMutableParagraphStyle(); p.alignment = .center
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 17, weight: .semibold),
        .foregroundColor: NSColor(white: 0.2, alpha: 1), .paragraphStyle: p]
    titulo.draw(in: NSRect(x: 0, y: 340, width: 660, height: 30), withAttributes: attrs)

    // Seta entre os dois ícones (centros em x=180 e x=480, y=200 a partir do topo)
    let y: CGFloat = 420 - 200
    let laranja = NSColor(red: 0xF3 / 255, green: 0x47 / 255, blue: 0, alpha: 1)
    laranja.setStroke(); laranja.setFill()
    let linha = NSBezierPath()
    linha.lineWidth = 5
    linha.lineCapStyle = .round
    let dash: [CGFloat] = [2, 12]
    linha.setLineDash(dash, count: 2, phase: 0)
    linha.move(to: NSPoint(x: 270, y: y))
    linha.line(to: NSPoint(x: 378, y: y))
    linha.stroke()
    let ponta = NSBezierPath()
    ponta.move(to: NSPoint(x: 372, y: y + 14))
    ponta.line(to: NSPoint(x: 394, y: y))
    ponta.line(to: NSPoint(x: 372, y: y - 14))
    ponta.close()
    ponta.fill()

    let rodape = "Depois, abra o app pela pasta Aplicativos."
    let attrs2: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor(white: 0.45, alpha: 1), .paragraphStyle: p]
    rodape.draw(in: NSRect(x: 0, y: 46, width: 660, height: 20), withAttributes: attrs2)

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

try! draw(scale: 1).write(to: URL(fileURLWithPath: out))
try! draw(scale: 2).write(to: URL(fileURLWithPath: out.replacingOccurrences(of: ".png", with: "@2x.png")))
