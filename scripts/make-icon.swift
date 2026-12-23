// Draws the Sidetrack app icon and writes Resources/AppIcon.icns and Resources/AppIcon.png.
// Run from anywhere: swift scripts/make-icon.swift
import AppKit

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let resources = root.appendingPathComponent("Resources")

// Geometry in a 1024 unit canvas, matching the macOS icon grid (824 tile, 100 margin).
let canvas: CGFloat = 1024
let margin: CGFloat = 100
let tile = CGRect(x: margin, y: margin, width: canvas - 2 * margin, height: canvas - 2 * margin)
let radius = tile.width * 0.225

let lilac = NSColor(srgbRed: 0.75, green: 0.52, blue: 1.00, alpha: 1)
let violet = NSColor(srgbRed: 0.60, green: 0.35, blue: 0.94, alpha: 1)

/// Rounded rect with continuous (squircle style) corners, the curve Apple uses for app icons.
func continuousRect(_ r: CGRect, radius: CGFloat) -> CGPath {
    let p = CGMutablePath()
    let k = radius
    let (minX, minY, maxX, maxY) = (r.minX, r.minY, r.maxX, r.maxY)
    // Offsets from a corner, walking from one edge into the corner and out along the next.
    let a: CGFloat = 1.528665, b: CGFloat = 1.088493, c: CGFloat = 0.868407
    let d: CGFloat = 0.631494, e: CGFloat = 0.074911, f: CGFloat = 0.372824, g: CGFloat = 0.168069

    p.move(to: CGPoint(x: minX + a * k, y: maxY))
    // Top edge to top right corner.
    p.addLine(to: CGPoint(x: maxX - a * k, y: maxY))
    p.addCurve(to: CGPoint(x: maxX - d * k, y: maxY - e * k),
               control1: CGPoint(x: maxX - b * k, y: maxY), control2: CGPoint(x: maxX - c * k, y: maxY))
    p.addCurve(to: CGPoint(x: maxX - e * k, y: maxY - d * k),
               control1: CGPoint(x: maxX - f * k, y: maxY - g * k), control2: CGPoint(x: maxX - g * k, y: maxY - f * k))
    p.addCurve(to: CGPoint(x: maxX, y: maxY - a * k),
               control1: CGPoint(x: maxX, y: maxY - c * k), control2: CGPoint(x: maxX, y: maxY - b * k))
    // Right edge to bottom right corner.
    p.addLine(to: CGPoint(x: maxX, y: minY + a * k))
    p.addCurve(to: CGPoint(x: maxX - e * k, y: minY + d * k),
               control1: CGPoint(x: maxX, y: minY + b * k), control2: CGPoint(x: maxX, y: minY + c * k))
    p.addCurve(to: CGPoint(x: maxX - d * k, y: minY + e * k),
               control1: CGPoint(x: maxX - g * k, y: minY + f * k), control2: CGPoint(x: maxX - f * k, y: minY + g * k))
    p.addCurve(to: CGPoint(x: maxX - a * k, y: minY),
               control1: CGPoint(x: maxX - c * k, y: minY), control2: CGPoint(x: maxX - b * k, y: minY))
    // Bottom edge to bottom left corner.
    p.addLine(to: CGPoint(x: minX + a * k, y: minY))
    p.addCurve(to: CGPoint(x: minX + d * k, y: minY + e * k),
               control1: CGPoint(x: minX + b * k, y: minY), control2: CGPoint(x: minX + c * k, y: minY))
    p.addCurve(to: CGPoint(x: minX + e * k, y: minY + d * k),
               control1: CGPoint(x: minX + f * k, y: minY + g * k), control2: CGPoint(x: minX + g * k, y: minY + f * k))
    p.addCurve(to: CGPoint(x: minX, y: minY + a * k),
               control1: CGPoint(x: minX, y: minY + c * k), control2: CGPoint(x: minX, y: minY + b * k))
    // Left edge to top left corner.
    p.addLine(to: CGPoint(x: minX, y: maxY - a * k))
    p.addCurve(to: CGPoint(x: minX + e * k, y: maxY - d * k),
               control1: CGPoint(x: minX, y: maxY - b * k), control2: CGPoint(x: minX, y: maxY - c * k))
    p.addCurve(to: CGPoint(x: minX + d * k, y: maxY - e * k),
               control1: CGPoint(x: minX + g * k, y: maxY - f * k), control2: CGPoint(x: minX + f * k, y: maxY - g * k))
    p.addCurve(to: CGPoint(x: minX + a * k, y: maxY),
               control1: CGPoint(x: minX + c * k, y: maxY), control2: CGPoint(x: minX + b * k, y: maxY))
    p.closeSubpath()
    return p
}

/// Fraction of the symbol image's width that is actually inked. SF Symbol images carry side padding,
/// so sizing by the image frame would make the glyph look smaller than intended.
func inkWidthFraction(_ image: NSImage) -> CGFloat {
    let w = Int(image.size.width.rounded(.up)), h = Int(image.size.height.rounded(.up))
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
    NSGraphicsContext.restoreGraphicsState()
    var minX = w, maxX = -1
    for x in 0..<w {
        for y in 0..<h where rep.colorAt(x: x, y: y)!.alphaComponent > 0.1 {
            minX = min(minX, x); maxX = max(maxX, x); break
        }
    }
    return maxX >= minX ? CGFloat(maxX - minX + 1) / CGFloat(w) : 1
}

/// The "pencil.and.outline" symbol (a circle drawn by a pencil) in white, scaled so its inked width is `width` units.
func glyphSymbol(weight: NSFont.Weight, width: CGFloat) -> NSImage {
    let config = NSImage.SymbolConfiguration(pointSize: 512, weight: weight)
    guard let base = NSImage(systemSymbolName: "pencil.and.outline", accessibilityDescription: nil)?
        .withSymbolConfiguration(config) else { fatalError("SF Symbol 'pencil.and.outline' not found") }
    let scale = width / (base.size.width * inkWidthFraction(base))
    let size = NSSize(width: base.size.width * scale, height: base.size.height * scale)
    return NSImage(size: size, flipped: false) { rect in
        base.draw(in: rect)
        NSColor.white.set()
        rect.fill(using: .sourceAtop)
        return true
    }
}

/// Renders the icon at `pixels` square. Small sizes get a heavier, slightly larger glyph so it stays legible.
func render(pixels: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: pixels, height: pixels)
    let gc = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = gc
    let ctx = gc.cgContext
    ctx.scaleBy(x: CGFloat(pixels) / canvas, y: CGFloat(pixels) / canvas)
    ctx.interpolationQuality = .high

    let shape = continuousRect(tile, radius: radius)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!

    // Soft drop shadow under the tile, like other Dock icons.
    if pixels >= 64 {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24,
                      color: NSColor(white: 0, alpha: 0.28).cgColor)
        ctx.addPath(shape)
        ctx.setFillColor(violet.cgColor)
        ctx.fillPath()
        ctx.restoreGState()
    }

    // Tile: vertical gradient, lilac at the top to violet at the bottom.
    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    let fill = CGGradient(colorsSpace: space, colors: [lilac.cgColor, violet.cgColor] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(fill, start: CGPoint(x: tile.midX, y: tile.maxY),
                           end: CGPoint(x: tile.midX, y: tile.minY), options: [])

    // Glassy highlight on the top half, fading out by the middle.
    let shine = CGGradient(colorsSpace: space,
                           colors: [NSColor(white: 1, alpha: 0.30).cgColor,
                                    NSColor(white: 1, alpha: 0.08).cgColor,
                                    NSColor(white: 1, alpha: 0).cgColor] as CFArray,
                           locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(shine, start: CGPoint(x: tile.midX, y: tile.maxY),
                           end: CGPoint(x: tile.midX, y: tile.midY), options: [])
    ctx.restoreGState()

    // Hairline rim that catches light along the top edge.
    if pixels >= 128 {
        ctx.saveGState()
        ctx.addPath(shape)
        ctx.clip()
        ctx.addPath(continuousRect(tile.insetBy(dx: 2, dy: 2), radius: radius - 2))
        ctx.setLineWidth(4)
        ctx.replacePathWithStrokedPath()
        ctx.clip()
        let rim = CGGradient(colorsSpace: space,
                             colors: [NSColor(white: 1, alpha: 0.45).cgColor, NSColor(white: 1, alpha: 0).cgColor] as CFArray,
                             locations: [0, 1])!
        ctx.drawLinearGradient(rim, start: CGPoint(x: tile.midX, y: tile.maxY),
                               end: CGPoint(x: tile.midX, y: tile.midY), options: [])
        ctx.restoreGState()
    }

    // Center glyph.
    let small = pixels <= 32
    let glyphWidth = tile.width * (pixels <= 16 ? 0.66 : small ? 0.60 : 0.55)
    let glyph = glyphSymbol(weight: pixels <= 16 ? .heavy : small ? .bold : .semibold, width: glyphWidth)
    let glyphRect = CGRect(x: tile.midX - glyph.size.width / 2, y: tile.midY - glyph.size.height / 2,
                           width: glyph.size.width, height: glyph.size.height)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 16, color: NSColor(white: 0, alpha: small ? 0 : 0.18).cgColor)
    glyph.draw(in: glyphRect)
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func png(_ rep: NSBitmapImageRep) -> Data { rep.representation(using: .png, properties: [:])! }

let fm = FileManager.default
try fm.createDirectory(at: resources, withIntermediateDirectories: true)
let iconset = fm.temporaryDirectory.appendingPathComponent("Sidetrack-\(UUID().uuidString).iconset")
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: iconset) }

var cache: [Int: Data] = [:]
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = points * scale
        let data = cache[px] ?? png(render(pixels: px))
        cache[px] = data
        let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        try data.write(to: iconset.appendingPathComponent(name))
    }
}
try cache[1024]!.write(to: resources.appendingPathComponent("AppIcon.png"))

let icns = resources.appendingPathComponent("AppIcon.icns")
let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", icns.path]
try task.run()
task.waitUntilExit()
guard task.terminationStatus == 0 else { fatalError("iconutil failed with status \(task.terminationStatus)") }
print("Wrote \(icns.path) and AppIcon.png")
