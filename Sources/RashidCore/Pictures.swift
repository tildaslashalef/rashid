import Accelerate
import CoreGraphics
import Foundation
import GhosttyVt
import ImageIO
import UniformTypeIdentifiers

/// The pixels of a picture that a program sent, ready to draw.
public final class PictureImage: @unchecked Sendable {
    public let image: CGImage
    /// Changes when the program sends other pixels under the same number.
    let generation: UInt64

    init(image: CGImage, generation: UInt64) { (self.image, self.generation) = (image, generation) }
}

/// A picture, or a part of one, at its place on the screen.
public struct ScreenPicture: Equatable, Sendable {
    public enum Layer: Int, Sendable { case belowBackground, belowText, aboveText }

    public var image: PictureImage
    public var layer: Layer
    public var order: Int
    /// Its first cell. The row counts from the first in the screen's rows,
    /// and both can be negative when it is only partly in view.
    public var row, column: Int
    /// How many cells it covers.
    public var rows, columns: Int
    /// From the corner of its first cell, and its size, in pixels.
    public var frame: CGRect
    /// The part of the image to draw, in the image's pixels.
    public var source: CGRect

    public static func == (a: ScreenPicture, b: ScreenPicture) -> Bool {
        a.image === b.image && a.layer == b.layer && a.order == b.order && a.row == b.row && a.column == b.column && a.rows == b.rows
            && a.columns == b.columns && a.frame == b.frame && a.source == b.source
    }
}

extension Screen {
    /// Pictures can be on any of the rows of a line.
    func hasPicture(in rows: ClosedRange<Int>) -> Bool {
        pictures.contains { $0.row <= rows.upperBound && $0.row + $0.rows > rows.lowerBound }
    }
}

enum PictureDecoder {
    /// More than any screen has, and small enough to hold.
    private static let longestSide = 10_000
    private static let mostPixels = 40_000_000

    /// Gives the library the Mac's own way to read a PNG. Once, before the
    /// first terminal: the library reads this from any thread.
    static let ready: Void = {
        let decode: GhosttySysDecodePngFn = { _, allocator, data, count, out in
            guard let data, let out, let pixels = PictureDecoder.pixels(ofPNG: Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: data), count: count, deallocator: .none)),
                  let memory = ghostty_alloc(allocator, pixels.data.count) else { return false }
            pixels.data.copyBytes(to: memory, count: pixels.data.count)
            out.pointee.width = UInt32(pixels.width)
            out.pointee.height = UInt32(pixels.height)
            out.pointee.data = memory
            out.pointee.data_len = pixels.data.count
            return true
        }
        ghostty_sys_set(GHOSTTY_SYS_OPT_DECODE_PNG, unsafeBitCast(decode, to: UnsafeRawPointer.self))
    }()

    static func isReasonable(width: Int, height: Int) -> Bool {
        (1...longestSide).contains(width) && (1...longestSide).contains(height) && width * height <= mostPixels
    }

    /// Red, green, blue and alpha of each pixel. Only of a PNG: programs say
    /// that is what they send, and other formats are more code to trust.
    static func pixels(ofPNG data: Data) -> (width: Int, height: Int, data: Data)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetType(source) as String? == UTType.png.identifier,
              let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = facts[kCGImagePropertyPixelWidth] as? Int, let height = facts[kCGImagePropertyPixelHeight] as? Int, isReasonable(width: width, height: height),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        var pixels = Data(count: width * height * 4)
        let isDrawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            var place = vImage_Buffer(data: buffer.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width * 4)
            return vImageUnpremultiplyData_RGBA8888(&place, &place, vImage_Flags(kvImageNoFlags)) == kvImageNoError
        }
        return isDrawn ? (width, height, pixels) : nil
    }
}
