// Draws the app icon: a speech bubble with a sound wave. Run `swift scripts/make-icon.swift` after changing it.
import AppKit

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let c = NSGraphicsContext.current!.cgContext
    c.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)

    let teal = NSColor(srgbRed: 0.04, green: 0.36, blue: 0.38, alpha: 1)
    teal.setFill()
    NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186).fill()

    NSColor.white.setFill()
    NSBezierPath(roundedRect: NSRect(x: 232, y: 350, width: 560, height: 420), xRadius: 130, yRadius: 130).fill()
    let tail = NSBezierPath()
    tail.move(to: NSPoint(x: 340, y: 400))
    tail.line(to: NSPoint(x: 340, y: 236))
    tail.line(to: NSPoint(x: 520, y: 360))
    tail.close()
    tail.fill()

    // The tallest bar stands out: the moment someone says your name.
    for (i, height) in [90.0, 170, 270, 130, 80].enumerated() {
        (i == 2 ? NSColor(srgbRed: 0.96, green: 0.52, blue: 0.16, alpha: 1) : teal).setFill()
        NSBezierPath(roundedRect: NSRect(x: 330 + Double(i) * 80, y: 560 - height / 2, width: 44, height: height), xRadius: 22, yRadius: 22).fill()
    }
    return rep.representation(using: .png, properties: [:])!
}

let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
let set = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: set.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: set.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
let tool = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"), arguments: ["-c", "icns", set.path, "-o", resources.appendingPathComponent("AppIcon.icns").path])
tool.waitUntilExit()
try FileManager.default.removeItem(at: set)
exit(tool.terminationStatus)
