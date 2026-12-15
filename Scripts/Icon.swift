import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1])
for side in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let size = side * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let context = NSGraphicsContext.current!.cgContext
        context.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
        let mask = NSBezierPath(roundedRect: NSRect(x: 88, y: 88, width: 848, height: 848), xRadius: 195, yRadius: 195)
        let grad = NSGradient(starting: NSColor(srgbRed: 0.26, green: 0.47, blue: 0.34, alpha: 1),
                              ending: NSColor(srgbRed: 0.09, green: 0.23, blue: 0.17, alpha: 1))!
        grad.draw(in: mask, angle: -80)
        context.translateBy(x: 149, y: 885)
        context.scaleBy(x: 7.15, y: -7.15)
        ClockArt(context: context).dial()
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        let name = "icon_\(side)x\(side)\(suffix).png"
        try rep.representation(using: .png, properties: [:])!.write(to: output.appending(path: name))
    }
}
