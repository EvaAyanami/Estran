// Draws AppIcon.svg at every size macOS asks for, then packs an .icns file.
// Usage: swift Scripts/make-icon.swift AppIcon.svg AppIcon.icns
import AppKit

let input = URL(filePath: CommandLine.arguments[1]), output = URL(filePath: CommandLine.arguments[2])
guard let image = NSImage(contentsOf: input) else { fatalError("cannot read \(input.path)") }
let iconset = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: iconset.appending(path: name))
    }
}
let pack = Process()
pack.executableURL = URL(filePath: "/usr/bin/iconutil")
pack.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try pack.run()
pack.waitUntilExit()
try FileManager.default.removeItem(at: iconset)
exit(pack.terminationStatus)
