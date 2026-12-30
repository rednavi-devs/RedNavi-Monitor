import AppKit
import Foundation

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: generate_icon.swift <output_iconset_dir>\n", stderr)
    exit(2)
}

let outDir = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    guard let ctx = NSGraphicsContext.current?.cgContext else { return nil }

    let inset = s * 0.08
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let corner = s * 0.22
    let bgPath = NSBezierPath(roundedRect: rect, xRadius: corner, yRadius: corner)
    bgPath.addClip()

    // Deep obsidian to crimson gradient
    let colors = [
        NSColor(red: 0.09, green: 0.10, blue: 0.14, alpha: 1.0).cgColor,
        NSColor(red: 0.17, green: 0.08, blue: 0.12, alpha: 1.0).cgColor,
        NSColor(red: 0.48, green: 0.10, blue: 0.13, alpha: 1.0).cgColor
    ] as CFArray
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 0.58, 1.0])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: s), end: CGPoint(x: s, y: 0), options: [])

    // Subtle rim border
    ctx.setStrokeColor(NSColor(red: 1.0, green: 0.35, blue: 0.30, alpha: 0.42).cgColor)
    ctx.setLineWidth(max(1.5, s * 0.015))
    let rimPath = NSBezierPath(roundedRect: rect.insetBy(dx: s * 0.01, dy: s * 0.01), xRadius: corner, yRadius: corner)
    rimPath.stroke()

    // GPU chip silhouette
    let chipSize = s * 0.46
    let chipRect = CGRect(x: (s - chipSize) / 2, y: (s - chipSize) / 2 + s * 0.03, width: chipSize, height: chipSize)
    let chipPath = NSBezierPath(roundedRect: chipRect, xRadius: s * 0.06, yRadius: s * 0.06)
    ctx.setFillColor(NSColor(white: 0.06, alpha: 0.55).cgColor)
    chipPath.fill()
    ctx.setStrokeColor(NSColor(red: 0.96, green: 0.34, blue: 0.28, alpha: 0.95).cgColor)
    ctx.setLineWidth(max(1.5, s * 0.028))
    chipPath.stroke()

    // Pins around the chip
    ctx.setStrokeColor(NSColor(white: 0.95, alpha: 0.55).cgColor)
    ctx.setLineWidth(max(1.0, s * 0.02))
    let pinLen = s * 0.07
    for i in 0..<4 {
        let offset = chipRect.minX + chipSize * (0.2 + CGFloat(i) * 0.2)
        // Top & bottom
        ctx.move(to: CGPoint(x: offset, y: chipRect.maxY + s * 0.015))
        ctx.addLine(to: CGPoint(x: offset, y: chipRect.maxY + pinLen))
        ctx.move(to: CGPoint(x: offset, y: chipRect.minY - s * 0.015))
        ctx.addLine(to: CGPoint(x: offset, y: chipRect.minY - pinLen))
        // Left & right
        let yOff = chipRect.minY + chipSize * (0.2 + CGFloat(i) * 0.2)
        ctx.move(to: CGPoint(x: chipRect.minX - s * 0.015, y: yOff))
        ctx.addLine(to: CGPoint(x: chipRect.minX - pinLen, y: yOff))
        ctx.move(to: CGPoint(x: chipRect.maxX + s * 0.015, y: yOff))
        ctx.addLine(to: CGPoint(x: chipRect.maxX + pinLen, y: yOff))
    }
    ctx.strokePath()

    // Telemetry heartbeat waveform inside chip
    let wave = NSBezierPath()
    let wy = chipRect.midY
    wave.move(to: CGPoint(x: chipRect.minX + chipSize * 0.12, y: wy))
    wave.line(to: CGPoint(x: chipRect.minX + chipSize * 0.30, y: wy))
    wave.line(to: CGPoint(x: chipRect.minX + chipSize * 0.42, y: wy + chipSize * 0.22))
    wave.line(to: CGPoint(x: chipRect.minX + chipSize * 0.56, y: wy - chipSize * 0.22))
    wave.line(to: CGPoint(x: chipRect.minX + chipSize * 0.68, y: wy + chipSize * 0.10))
    wave.line(to: CGPoint(x: chipRect.minX + chipSize * 0.88, y: wy))
    wave.lineWidth = max(1.5, s * 0.032)
    wave.lineJoinStyle = .round
    wave.lineCapStyle = .round
    NSColor(red: 0.28, green: 0.90, blue: 0.72, alpha: 1.0).setStroke()
    wave.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in specs {
    if let data = renderIcon(size: px) {
        try data.write(to: outDir.appendingPathComponent(filename))
    }
}
