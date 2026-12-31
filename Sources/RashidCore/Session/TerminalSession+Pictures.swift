import CoreGraphics
import Foundation
import GhosttyVt

/// Pictures that programs draw with the kitty graphics protocol. The library
/// receives, stores, scrolls and places them.
extension TerminalSession {
    /// Turns the protocol on. Pictures come only in what the program prints:
    /// a name of a file would let it have files read for it.
    func allowPictures() {
        var limit: UInt64 = 128 << 20
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_KITTY_IMAGE_STORAGE_LIMIT, &limit)
    }

    private var pictureStore: GhosttyKittyGraphics? {
        var store: GhosttyKittyGraphics?
        return ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_KITTY_GRAPHICS, &store) == GHOSTTY_SUCCESS ? store : nil
    }

    /// Moves pictures that play to the frame that is due. Returns how long
    /// until the next one, or nil when none plays.
    func playPictures() -> Duration? {
        guard !screen.pictures.isEmpty, let store = pictureStore else { return nil }
        let now = DispatchTime.now().uptimeNanoseconds / 1_000_000
        var next: UInt64 = 0
        guard ghostty_kitty_graphics_animation_tick(store, now, &next) == GHOSTTY_SUCCESS else { return nil }
        return .milliseconds(next > now ? Int(min(next - now, 60_000)) : 10)
    }

    /// Reads where the pictures are, when that changed.
    func readPictures(above: Int) {
        var generation: UInt64 = 0
        ghostty_render_state_get(renderState, GHOSTTY_RENDER_STATE_DATA_IMAGE_PLACEMENTS_GENERATION, &generation)
        guard generation != picturesGeneration || above != picturesAbove else { return }
        (picturesGeneration, picturesAbove) = (generation, above)

        var known: [UInt32: PictureImage] = [:]
        var found: [ScreenPicture] = []
        ghostty_render_state_get(renderState, GHOSTTY_RENDER_STATE_DATA_IMAGE_ITERATOR, &pictureIterator)
        while ghostty_render_state_image_iterator_next(pictureIterator) {
            func read<T: BitwiseCopyable>(_ key: GhosttyRenderStateImageData, _ empty: T) -> T {
                var value = empty
                ghostty_render_state_image_get(pictureIterator, key, &value)
                return value
            }
            func number(_ key: GhosttyRenderStateImageData) -> Int { Int(read(key, UInt32(0))) }
            guard read(GHOSTTY_RENDER_STATE_IMAGE_DATA_PROTOCOL, GHOSTTY_IMAGE_PROTOCOL_KITTY) == GHOSTTY_IMAGE_PROTOCOL_KITTY else { continue }
            let id = read(GHOSTTY_RENDER_STATE_IMAGE_DATA_IMAGE_ID, UInt32(0))
            let version = read(GHOSTTY_RENDER_STATE_IMAGE_DATA_IMAGE_GENERATION, UInt64(0))
            if known[id] == nil { known[id] = images[id]?.generation == version ? images[id] : image(id, generation: version) }
            guard let image = known[id] else { continue }
            let layer = read(GHOSTTY_RENDER_STATE_IMAGE_DATA_LAYER, GHOSTTY_IMAGE_LAYER_ABOVE_TEXT)
            found.append(ScreenPicture(
                image: image, layer: ScreenPicture.Layer(rawValue: Int(layer.rawValue)) ?? .aboveText, order: Int(read(GHOSTTY_RENDER_STATE_IMAGE_DATA_Z, Int32(0))),
                row: Int(read(GHOSTTY_RENDER_STATE_IMAGE_DATA_VIEWPORT_ROW, Int32(0))) + above,
                column: Int(read(GHOSTTY_RENDER_STATE_IMAGE_DATA_VIEWPORT_COL, Int32(0))),
                rows: number(GHOSTTY_RENDER_STATE_IMAGE_DATA_GRID_ROWS), columns: number(GHOSTTY_RENDER_STATE_IMAGE_DATA_GRID_COLS),
                frame: CGRect(x: number(GHOSTTY_RENDER_STATE_IMAGE_DATA_CELL_OFFSET_X), y: number(GHOSTTY_RENDER_STATE_IMAGE_DATA_CELL_OFFSET_Y),
                              width: number(GHOSTTY_RENDER_STATE_IMAGE_DATA_PIXEL_WIDTH), height: number(GHOSTTY_RENDER_STATE_IMAGE_DATA_PIXEL_HEIGHT)),
                source: CGRect(x: number(GHOSTTY_RENDER_STATE_IMAGE_DATA_SOURCE_X), y: number(GHOSTTY_RENDER_STATE_IMAGE_DATA_SOURCE_Y),
                               width: number(GHOSTTY_RENDER_STATE_IMAGE_DATA_SOURCE_WIDTH), height: number(GHOSTTY_RENDER_STATE_IMAGE_DATA_SOURCE_HEIGHT))))
        }
        // Only what is in view is kept twice; the library has them all.
        images = known
        screen.pictures = found.sorted { ($0.layer.rawValue, $0.order) < ($1.layer.rawValue, $1.order) }
    }

    /// Copies a picture's pixels out of the library.
    private func image(_ id: UInt32, generation: UInt64) -> PictureImage? {
        guard let store = pictureStore, let picture = ghostty_kitty_graphics_image(store, id) else { return nil }
        var width: UInt32 = 0, height: UInt32 = 0
        var format = GHOSTTY_KITTY_IMAGE_FORMAT_RGBA
        var bytes = GhosttyString()
        ghostty_kitty_graphics_image_get(picture, GHOSTTY_KITTY_GRAPHICS_IMAGE_DATA_WIDTH, &width)
        ghostty_kitty_graphics_image_get(picture, GHOSTTY_KITTY_GRAPHICS_IMAGE_DATA_HEIGHT, &height)
        ghostty_kitty_graphics_image_get(picture, GHOSTTY_KITTY_GRAPHICS_IMAGE_DATA_FORMAT, &format)
        guard ghostty_kitty_graphics_image_get(picture, GHOSTTY_KITTY_GRAPHICS_IMAGE_DATA_PIXELS, &bytes) == GHOSTTY_SUCCESS, let start = bytes.ptr else { return nil }
        let (depth, alpha, isGray): (Int, CGImageAlphaInfo, Bool)
        switch format {
        case GHOSTTY_KITTY_IMAGE_FORMAT_RGB: (depth, alpha, isGray) = (3, .none, false)
        case GHOSTTY_KITTY_IMAGE_FORMAT_RGBA: (depth, alpha, isGray) = (4, .last, false)
        case GHOSTTY_KITTY_IMAGE_FORMAT_GRAY: (depth, alpha, isGray) = (1, .none, true)
        case GHOSTTY_KITTY_IMAGE_FORMAT_GRAY_ALPHA: (depth, alpha, isGray) = (2, .last, true)
        default: return nil
        }
        let (columns, rows) = (Int(width), Int(height))
        guard PictureDecoder.isReasonable(width: columns, height: rows), bytes.len >= columns * rows * depth,
              let data = CGDataProvider(data: Data(bytes: start, count: columns * rows * depth) as CFData),
              let space = CGColorSpace(name: isGray ? CGColorSpace.genericGrayGamma2_2 : CGColorSpace.sRGB),
              let image = CGImage(width: columns, height: rows, bitsPerComponent: 8, bitsPerPixel: depth * 8, bytesPerRow: columns * depth, space: space,
                                  bitmapInfo: CGBitmapInfo(rawValue: alpha.rawValue), provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        return PictureImage(image: image, generation: generation)
    }
}
