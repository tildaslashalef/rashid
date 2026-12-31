import Foundation
import GhosttyVt
import Synchronization

extension TerminalSession {
    // MARK: Snapshot

    /// How long a program may keep the screen from changing (mode 2026).
    private static let longestHold = Duration.milliseconds(200)

    /// The screen now. Nil while a program is in the middle of a change it
    /// asked not to be shown; another update follows.
    public func snapshot() -> Screen? {
        lock.withLock {
            updatePending.store(false, ordering: .releasing)
            if let since = heldSince, since.duration(to: .now) < Self.longestHold {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in self?.notify() }
                return nil
            }
            let next = playPictures()
            guard ghostty_render_state_update(renderState, terminal) == GHOSTTY_SUCCESS else { return nil }
            readRows()
            readCursor()
            readPictures(above: screen.above)
            screen.nextFrame = next
            var bar = GhosttyTerminalScrollbar()
            ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_SCROLLBAR, &bar)
            screen.firstRow = countDropped() + Int(bar.offset) - screen.above
            var pointer = GHOSTTY_MOUSE_SHAPE_TEXT
            ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_MOUSE_SHAPE, &pointer)
            screen.pointer = PointerShape(rawValue: Int(pointer.rawValue)) ?? .text
            readCommands(offset: Int(bar.offset))
            ghostty_render_state_clean(renderState)
            return screen
        }
    }

    /// Lets an update go without a snapshot, for a screen that nobody sees.
    /// The next change is told of again.
    public func skipUpdate() {
        updatePending.store(false, ordering: .releasing)
        lock.withLock { _ = countDropped() }
    }

    private func readRows() {
        var dirty = GHOSTTY_RENDER_STATE_DIRTY_FALSE
        var overscan = GhosttyRenderStateOverscan()
        var columns: UInt16 = 0, rows: UInt16 = 0
        ghostty_render_state_get(renderState, GHOSTTY_RENDER_STATE_DATA_DIRTY, &dirty)
        ghostty_render_state_get(renderState, GHOSTTY_RENDER_STATE_DATA_OVERSCAN, &overscan)
        ghostty_render_state_get(renderState, GHOSTTY_RENDER_STATE_DATA_COLS, &columns)
        ghostty_render_state_get(renderState, GHOSTTY_RENDER_STATE_DATA_ROWS, &rows)
        let above = Int(overscan.above), count = above + Int(rows)
        let fits = screen.columns == Int(columns) && screen.above == above && screen.rows.count == count
        if fits, dirty == GHOSTTY_RENDER_STATE_DIRTY_FALSE { return }
        let everything = !fits || dirty == GHOSTTY_RENDER_STATE_DIRTY_FULL
        if !fits {
            screen.columns = Int(columns)
            screen.above = above
            screen.rows = Array(repeating: ScreenRow(cells: Array(repeating: Cell(), count: Int(columns))), count: count)
            screen.selections = Array(repeating: nil, count: count)
        }
        ghostty_render_state_get(renderState, GHOSTTY_RENDER_STATE_DATA_ROW_ITERATOR, &rowIterator)
        while ghostty_render_state_row_iterator_next(rowIterator) {
            var y: Int32 = 0
            var isDirty = false
            ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_VIEWPORT_Y, &y)
            ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_DIRTY, &isDirty)
            let index = Int(y) + above
            guard everything || isDirty, screen.rows.indices.contains(index) else { continue }
            screen.rows[index] = readRow(columns: Int(columns))
            var selection = GhosttyRenderStateRowSelection()
            selection.size = MemoryLayout<GhosttyRenderStateRowSelection>.size
            let selected = ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_SELECTION, &selection) == GHOSTTY_SUCCESS
            screen.selections[index] = selected && selection.start_x <= selection.end_x ? Int(selection.start_x)...Int(selection.end_x) : nil
        }
    }

    private func readRow(columns: Int) -> ScreenRow {
        var raw: GhosttyRow = 0
        ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_RAW, &raw)
        var wraps = false, continues = false
        ghostty_row_get(raw, GHOSTTY_ROW_DATA_WRAP, &wraps)
        ghostty_row_get(raw, GHOSTTY_ROW_DATA_WRAP_CONTINUATION, &continues)
        ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_CELLS, &rowCells)

        var cells: [Cell] = []
        cells.reserveCapacity(columns)
        while ghostty_render_state_row_cells_next(rowCells) { cells.append(readCell()) }
        while cells.count < columns { cells.append(Cell()) }
        return ScreenRow(cells: cells, wraps: wraps, continues: continues)
    }

    private func readCell() -> Cell {
        var raw: GhosttyCell = 0
        ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_RAW, &raw)
        guard raw != 0 else { return Cell() }
        var cell = Cell()
        var tag = GHOSTTY_CELL_CONTENT_CODEPOINT
        var wide = GHOSTTY_CELL_WIDE_NARROW
        var styled = false
        var role = GHOSTTY_CELL_SEMANTIC_OUTPUT
        ghostty_cell_get(raw, GHOSTTY_CELL_DATA_CONTENT_TAG, &tag)
        ghostty_cell_get(raw, GHOSTTY_CELL_DATA_WIDE, &wide)
        ghostty_cell_get(raw, GHOSTTY_CELL_DATA_HAS_STYLING, &styled)
        ghostty_cell_get(raw, GHOSTTY_CELL_DATA_SEMANTIC_CONTENT, &role)
        cell.width = wide == GHOSTTY_CELL_WIDE_WIDE ? .wide : wide == GHOSTTY_CELL_WIDE_SPACER_TAIL ? .tail : .narrow
        cell.role = role == GHOSTTY_CELL_SEMANTIC_PROMPT ? .prompt : role == GHOSTTY_CELL_SEMANTIC_INPUT ? .input : .output

        if tag == GHOSTTY_CELL_CONTENT_CODEPOINT || tag == GHOSTTY_CELL_CONTENT_CODEPOINT_GRAPHEME {
            ghostty_cell_get(raw, GHOSTTY_CELL_DATA_CODEPOINT, &cell.scalar)
        }
        // It keeps a place for a part of a picture, and shows nothing itself.
        if cell.scalar == 0x10EEEE { cell.scalar = 0; tag = GHOSTTY_CELL_CONTENT_CODEPOINT }
        if tag == GHOSTTY_CELL_CONTENT_CODEPOINT_GRAPHEME {
            var scalars = [UInt32](repeating: 0, count: 16)
            let count = scalars.withUnsafeMutableBufferPointer { buffer in
                var out = GhosttyCodepointBuffer(ptr: buffer.baseAddress, cap: buffer.count, len: 0)
                ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_GRAPHEMES_BUF, &out)
                return min(out.len, out.cap)
            }
            if count > 1 { cell.marks = Array(scalars[1..<count]) }
        }
        if cell.scalar >= 0xFB50, let letters = Script.letters(ofForm: cell.scalar) {
            cell.scalar = letters[0]
            cell.marks = letters.dropFirst() + cell.marks
        }
        var color = GhosttyColorRgb()
        if styled || tag == GHOSTTY_CELL_CONTENT_BG_COLOR_PALETTE || tag == GHOSTTY_CELL_CONTENT_BG_COLOR_RGB {
            if ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_BG_COLOR, &color) == GHOSTTY_SUCCESS {
                cell.background = RGB(color.r, color.g, color.b)
            }
        }
        if styled {
            if ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_FG_COLOR, &color) == GHOSTTY_SUCCESS {
                cell.foreground = RGB(color.r, color.g, color.b)
            }
            var style = GhosttyStyle()
            ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_STYLE, &style)
            cell.style = Cell.Style(rawValue: style.flags & 0xFF)
            cell.underline = UInt8(style.flags >> 8 & 0x7)
        }
        return cell
    }

    private func readCursor() {
        var cursor = GhosttyRenderStateCursor()
        cursor.size = MemoryLayout<GhosttyRenderStateCursor>.size
        guard ghostty_render_state_get(renderState, GHOSTTY_RENDER_STATE_DATA_CURSOR, &cursor) == GHOSTTY_SUCCESS, cursor.viewport_has_value else {
            screen.cursor = nil
            return
        }
        let shape: CursorShape? = switch cursor.visual_style {
        case GHOSTTY_CURSOR_STYLE_BAR: .bar
        case GHOSTTY_CURSOR_STYLE_UNDERLINE: .underline
        case GHOSTTY_CURSOR_STYLE_BLOCK_HOLLOW: .hollow
        default: .block
        }
        screen.cursor = Cursor(row: Int(cursor.viewport_y) + screen.above, column: Int(cursor.viewport_x), shape: shape ?? .block, visible: cursor.visible)
    }

    /// The cursor's shape until a program asks for another.
    public func setCursorShape(_ shape: CursorShape) {
        lock.withLock {
            var style = switch shape {
            case .bar: GHOSTTY_CURSOR_STYLE_BAR
            case .underline: GHOSTTY_CURSOR_STYLE_UNDERLINE
            default: GHOSTTY_CURSOR_STYLE_BLOCK
            }
            ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_DEFAULT_CURSOR_STYLE, &style)
        }
        notify()
    }
}
