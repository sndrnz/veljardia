import AppKit

// Renders Ardia's icon (as Finder shows it, so a custom icon chosen in Ardia's settings
// counts) with a badge in a profile's theme gradient and icon, as an .iconset folder.
// Usage: make-icon <out.iconset> <ardia.app> <#rrggbb,#rrggbb,...> <angle> <color name> <icon> <profile name>
//   gradient: the theme's colours in order; one colour fills the badge evenly.
//   angle: CSS-style degrees (135 runs from top left to bottom right).
//   color name: used when there is no gradient ("green", "purple"...).
//   icon: "symbol:<SF Symbol name>" or any text (an emoji, a letter); empty uses the name's first letter.
let args = CommandLine.arguments
guard args.count == 8 else {
    FileHandle.standardError.write(Data("usage: make-icon <out.iconset> <ardia.app> <#a,#b,...> <angle> <color> <icon> <name>\n".utf8))
    exit(2)
}
let (outDir, ardiaPath, gradientSpec, angleSpec, colorName, iconSpec, profileName) =
    (args[1], args[2], args[3], args[4], args[5], args[6], args[7])

func hexColor(_ hex: String) -> NSColor? {
    let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
    guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
    return NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255,
                   blue: CGFloat(v & 0xff) / 255, alpha: 1)
}

let named: [String: NSColor] = [
    "red": .systemRed, "orange": .systemOrange, "yellow": .systemYellow, "green": .systemGreen,
    "mint": .systemMint, "teal": .systemTeal, "cyan": .systemCyan, "blue": .systemBlue,
    "indigo": .systemIndigo, "purple": .systemPurple, "pink": .systemPink, "brown": .systemBrown,
    "gray": .systemGray, "grey": .systemGray,
]

let base = NSWorkspace.shared.icon(forFile: ardiaPath)

func render(_ px: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: px, height: px)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    // Ardia's icon and the system colours come out as the current system appearance shows them.
    do {
        var colours = gradientSpec.split(separator: ",").compactMap { hexColor(String($0)) }
        if colours.isEmpty { colours = [(named[colorName.lowercased()] ?? .systemGray).usingColorSpace(.sRGB)!] }
        let luminance = colours.map { 0.2126 * $0.redComponent + 0.7152 * $0.greenComponent + 0.0722 * $0.blueComponent }
            .reduce(0, +) / CGFloat(colours.count)
        let ink: NSColor = luminance > 0.7 ? NSColor.black.withAlphaComponent(0.78) : .white

        let s = CGFloat(px)
        base.draw(in: NSRect(x: 0, y: 0, width: s, height: s), from: .zero, operation: .sourceOver, fraction: 1)

        // Badge: a white-rimmed disc centred on the bottom-right corner arc of the standard
        // macOS icon shape (824 pt square at 100 pt inset, ~185 pt corner radius, on a
        // 1024 grid). It must stay inside that shape: anything sticking out makes macOS
        // shrink the whole icon onto a grey plate. Below 64 px a symbol is unreadable, so
        // the badge is just a colour dot there.
        let tiny = px < 64
        let d = s * 0.345
        let centre = NSPoint(x: s * (924 - 185) / 1024, y: s * (100 + 185) / 1024)
        let badge = NSRect(x: centre.x - d / 2, y: centre.y - d / 2, width: d, height: d)
        NSColor.white.setFill()
        NSBezierPath(ovalIn: badge).fill()
        let disc = badge.insetBy(dx: d * 0.055, dy: d * 0.055)
        if colours.count == 1 {
            colours[0].setFill()
            NSBezierPath(ovalIn: disc).fill()
        } else {
            // CSS angles run clockwise from "to top"; AppKit's counter-clockwise from the x axis.
            NSGradient(colors: colours)!.draw(in: NSBezierPath(ovalIn: disc), angle: 90 - (Double(angleSpec) ?? 135))
        }

        // Glyph: the profile's SF Symbol, or text (an emoji or the name's first letter).
        let box = disc.insetBy(dx: disc.width * 0.22, dy: disc.height * 0.22)
        if tiny {
        } else if iconSpec.hasPrefix("symbol:"),
           let symbol = NSImage(systemSymbolName: String(iconSpec.dropFirst(7)), accessibilityDescription: nil)?
               .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: box.height, weight: .semibold)
                   .applying(NSImage.SymbolConfiguration(paletteColors: [ink]))) {
            let scale = min(box.width / symbol.size.width, box.height / symbol.size.height)
            let size = NSSize(width: symbol.size.width * scale, height: symbol.size.height * scale)
            symbol.draw(in: NSRect(x: box.midX - size.width / 2, y: box.midY - size.height / 2,
                                   width: size.width, height: size.height))
        } else {
            let text = iconSpec.isEmpty || iconSpec.hasPrefix("symbol:")
                ? String(profileName.prefix(1)).uppercased()
                : String(iconSpec.split(separator: ":").last ?? Substring(iconSpec))
            let font = NSFont.systemFont(ofSize: box.height * 0.95, weight: .bold)
            let str = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: ink])
            let b = str.size()
            str.draw(at: NSPoint(x: box.midX - b.width / 2, y: box.midY - b.height / 2))
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
for pt in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(pt)x\(pt).png" : "icon_\(pt)x\(pt)@2x.png"
        let png = render(pt * scale).representation(using: .png, properties: [:])!
        try png.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name))
    }
}
