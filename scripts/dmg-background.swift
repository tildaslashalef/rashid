// Draws the disk image's window background: a pale stone gradient, a
// soft glow behind each icon, and an arrow from the app to Applications.
// It is light because Finder draws the icon names in the system's text
// colour, black in light mode, and a disk image cannot change that.
//
//   swift scripts/dmg-background.swift <out.png> <scale>
//
// The layout matches scripts/dmg.sh: a 640×400 window, icons centred at
// (170, 190) and (470, 190).
import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 3, let scale = Double(arguments[2]) else {
    FileHandle.standardError.write(Data("usage: dmg-background.swift <out.png> <scale>\n".utf8))
    exit(2)
}

let size = CGSize(width: 640, height: 400)
let pixels = (width: Int(size.width * scale), height: Int(size.height * scale))
let space = CGColorSpace(name: CGColorSpace.displayP3)!
guard let context = CGContext(
    data: nil, width: pixels.width, height: pixels.height, bitsPerComponent: 8, bytesPerRow: 0,
    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else { exit(1) }

context.scaleBy(x: scale, y: scale)
// Draw with the origin at the top left, as Finder lays the icons out.
context.translateBy(x: 0, y: size.height)
context.scaleBy(x: 1, y: -1)

func color(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, a])!
}

let background = CGGradient(
    colorsSpace: space,
    colors: [color(0.98, 0.985, 0.985), color(0.86, 0.90, 0.91)] as CFArray,
    locations: [0, 1]
)!
context.drawLinearGradient(
    background, start: .zero, end: CGPoint(x: size.width * 0.3, y: size.height),
    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
)

for (center, tint) in [(CGPoint(x: 170, y: 190), color(0.35, 0.78, 0.85, 0.30)),
                       (CGPoint(x: 470, y: 190), color(0.30, 0.50, 0.58, 0.16))] {
    let glow = CGGradient(colorsSpace: space, colors: [tint, color(0, 0, 0, 0)] as CFArray, locations: [0, 1])!
    context.drawRadialGradient(glow, startCenter: center, startRadius: 0, endCenter: center, endRadius: 130, options: [])
}

// The arrow: a short tapered stroke with an open head.
context.setStrokeColor(color(0.05, 0.35, 0.42, 0.60))
context.setLineWidth(3)
context.setLineCap(.round)
context.setLineJoin(.round)
context.move(to: CGPoint(x: 262, y: 190))
context.addLine(to: CGPoint(x: 376, y: 190))
context.move(to: CGPoint(x: 362, y: 178))
context.addLine(to: CGPoint(x: 378, y: 190))
context.addLine(to: CGPoint(x: 362, y: 202))
context.strokePath()

// The hint under the icons, centred.
let text = NSAttributedString(string: "Drag Rashid to Applications", attributes: [
    .font: NSFont.systemFont(ofSize: 13, weight: .medium),
    .foregroundColor: NSColor(srgbRed: 0.05, green: 0.30, blue: 0.36, alpha: 0.85),
])
NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
let width = text.size().width
text.draw(at: CGPoint(x: (size.width - width) / 2, y: 330))

guard let image = context.makeImage(),
      let destination = CGImageDestinationCreateWithURL(
          URL(fileURLWithPath: arguments[1]) as CFURL, "public.png" as CFString, 1, nil)
else { exit(1) }
CGImageDestinationAddImage(destination, image, [kCGImagePropertyDPIWidth: 72 * scale, kCGImagePropertyDPIHeight: 72 * scale] as CFDictionary)
exit(CGImageDestinationFinalize(destination) ? 0 : 1)
