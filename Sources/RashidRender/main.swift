// Draws the brand files from the mark's own code.
//
//   RashidRender icon <dir>    Rashid.iconset in <dir>, for iconutil
//   RashidRender brand <dir>   SVGs, the menu bar glyph, and a sheet of
//                              every icon at every size on light and dark
import AppKit
import CoreText
import RashidBrand

func image(width: Int, height: Int, _ draw: (CGContext) -> Void) -> CGImage {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    draw(context)
    return context.makeImage()!
}

func write(_ image: CGImage, to url: URL) throws {
    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: url)
}

func icon(_ size: Int, _ look: Mark.Look = .dark) -> CGImage {
    image(width: size, height: size) { Mark.drawIcon(in: $0, size: CGFloat(size), look: look, small: size <= 32) }
}

func renderIcon(into dir: URL) throws {
    let set = dir.appending(path: "Rashid.iconset")
    try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
    for points in [16, 32, 128, 256, 512] {
        try write(icon(points), to: set.appending(path: "icon_\(points)x\(points).png"))
        try write(icon(points * 2), to: set.appending(path: "icon_\(points)x\(points)@2x.png"))
    }
}

func renderBrand(into dir: URL) throws {
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try Mark.svg(letter: "#eef3f4", cursor: "#6fd4e1").write(to: dir.appending(path: "mark-on-dark.svg"), atomically: true, encoding: .utf8)
    try Mark.svg(letter: "#181e23", cursor: "#006273").write(to: dir.appending(path: "mark-on-light.svg"), atomically: true, encoding: .utf8)
    try Mark.svg(letter: "currentColor", cursor: "currentColor").write(to: dir.appending(path: "mark-mono.svg"), atomically: true, encoding: .utf8)
    for (name, size) in [("menubar", 18), ("menubar@2x", 36)] {
        let black = CGColor(gray: 0, alpha: 1)
        try write(image(width: size, height: size) { Mark.drawGlyph(in: $0, size: CGFloat(size), letter: black, cursor: black, inset: CGFloat(size) / 18) },
                  to: dir.appending(path: "\(name).png"))
    }

    // The sheet: each look in a row on light, then on dark.
    let sizes = [512, 128, 64, 32, 16], rowHeight = 560, width = 1000
    let looks = Mark.Look.allCases
    try write(image(width: width * 2, height: rowHeight * looks.count) { context in
        for (row, look) in looks.enumerated() {
            for (side, ground) in [CGColor(srgbRed: 0.93, green: 0.94, blue: 0.95, alpha: 1), CGColor(srgbRed: 0.11, green: 0.12, blue: 0.14, alpha: 1)].enumerated() {
                let origin = CGPoint(x: side * width, y: (looks.count - 1 - row) * rowHeight)
                context.setFillColor(ground)
                context.fill(CGRect(origin: origin, size: CGSize(width: width, height: rowHeight)))
                var x = origin.x + 24
                for size in sizes {
                    context.interpolationQuality = .none
                    context.draw(icon(size, look), in: CGRect(x: x, y: origin.y + CGFloat(rowHeight - size) / 2, width: CGFloat(size), height: CGFloat(size)))
                    x += CGFloat(size) + 28
                }
                let color = side == 0 ? CGColor(gray: 0, alpha: 1) : CGColor(gray: 1, alpha: 1)
                let glyph = image(width: 36, height: 36) { Mark.drawGlyph(in: $0, size: 36, letter: color, cursor: color, inset: 2) }
                context.draw(glyph, in: CGRect(x: x + 20, y: origin.y + CGFloat(rowHeight) / 2 - 18, width: 36, height: 36))
            }
        }
    }, to: dir.appending(path: "sheet.png"))
}

let arguments = CommandLine.arguments
guard arguments.count == 3, ["icon", "brand"].contains(arguments[1]) else {
    FileHandle.standardError.write(Data("usage: RashidRender icon|brand <dir>\n".utf8))
    exit(2)
}
let target = URL(fileURLWithPath: arguments[2])
if arguments[1] == "icon" { try renderIcon(into: target) } else { try renderBrand(into: target) }
