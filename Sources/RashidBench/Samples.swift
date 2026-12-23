import Foundation

/// Numbers that look random and are the same every time (SplitMix64), so two
/// runs, also of two versions, read the same bytes.
struct Repeatable: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Writes logs and JSON as a developer who works in Arabic sees them.
struct Samples {
    var megabytes: Int
    private var random = Repeatable(state: 7)

    init(megabytes: Int) { self.megabytes = max(1, megabytes) }

    private static let cities = ["القاهرة", "الإسكندرية", "أسوان", "الأقصر", "بورسعيد", "الفيوم", "دمياط", "سيوة"]
    private static let words = "النيل يجري من الجنوب إلى الشمال والمدينة لا تنام على ضفاف النهر والقطار يصل في موعده بعد تحديث الخدمة ومراجعة الطلب وحفظ الملف"
        .split(separator: " ").map(String.init)
    private static let marked = ["العَرَبِيَّةُ لُغَةٌ جَمِيلَةٌ", "أُمُّ الدُّنْيَا", "مِصْرُ هِبَةُ النِّيلِ"]
    private static let services = ["auth", "payments", "search", "orders", "gateway"]

    mutating func write(to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try fill(folder.appending(path: "server.log"), megabytes) { samples in (0..<40000).map { samples.logLine($0, hasColor: false) }.joined() }
        try fill(folder.appending(path: "server-color.log"), max(1, megabytes / 4)) { samples in (0..<40000).map { samples.logLine($0, hasColor: true) }.joined() }
        try fill(folder.appending(path: "records.json"), megabytes) { samples in (0..<8000).map { samples.record($0, isPretty: true) }.joined() }
        // One line that never ends: the hardest to wrap, order and find in.
        try fill(folder.appending(path: "one-line.json"), max(1, megabytes / 10)) { samples in (0..<8000).map { samples.record($0, isPretty: false) }.joined() }
        try fill(folder.appending(path: "full-screen.txt"), max(1, megabytes / 5)) { samples in (0..<200).map { samples.fullScreen($0) }.joined() }
        try fill(folder.appending(path: "arabic.txt"), 1) { samples in (0..<4000).map { _ in samples.arabic(8...40) + "\n" }.joined() }
    }

    /// Many different lines, then the same again.
    private mutating func fill(_ file: URL, _ megabytes: Int, _ block: (inout Samples) -> String) throws {
        let data = Data(block(&self).utf8)
        FileManager.default.createFile(atPath: file.path, contents: nil)
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        var size = 0
        while size < megabytes << 20 {
            try handle.write(contentsOf: data)
            size += data.count
        }
        print("\(file.lastPathComponent): \(size >> 20) MB")
    }

    private mutating func one(_ choices: [String]) -> String { choices.randomElement(using: &random)! }
    private mutating func number(_ limit: Int) -> Int { Int.random(in: 0..<limit, using: &random) }
    private mutating func arabic(_ count: ClosedRange<Int>) -> String {
        (0..<Int.random(in: count, using: &random)).map { _ in one(Self.words) }.joined(separator: " ")
    }

    private mutating func logLine(_ index: Int, hasColor: Bool) -> String {
        let (level, color) = [("INFO ", 32), ("INFO ", 32), ("DEBUG", 36), ("WARN ", 33), ("ERROR", 31)].randomElement(using: &random)!
        let text = switch index % 5 {
        case 0: "GET /api/v2/orders/\(number(1_000_000)) 200 \(number(900))ms"
        case 1: "تم حفظ الطلب رقم \(number(1_000_000)) من \(one(Self.cities)) بنجاح"
        case 2: "failed to open /srv/data/\(one(Self.services))/ملف-\(number(999)).txt: لا يوجد ملف بهذا الاسم"
        case 3: "user=\(number(100_000)) city=\(one(Self.cities)) note=\"\(arabic(3...13))\""
        default: one(Self.marked) + " " + arabic(4...23)
        }
        let time = String(format: "2026-12-23T%02d:%02d:%02d.%03dZ", index / 3_600_000 % 24, index / 60000 % 60, index / 1000 % 60, index % 1000)
        return "\(time) \(hasColor ? "\u{1B}[1;\(color)m\(level)\u{1B}[0m" : level) [\(one(Self.services))] \(text)\n"
    }

    /// What an editor, a monitor or an agent does with a screen of 120 × 40:
    /// draws all of it again, scrolls a part, and changes a few cells.
    private mutating func fullScreen(_ index: Int) -> String {
        let columns = 120, rows = 40
        func at(_ row: Int, _ column: Int = 1) -> String { "\u{1B}[\(row);\(column)H" }
        // All at once (synchronized output), on the other screen.
        var out = "\u{1B}[?1049h\u{1B}[?25l\u{1B}[?2026h" + at(1) + "\u{1B}[7m Rashid  \(index) \u{1B}[K\u{1B}[0m"
        for row in 2..<rows {
            out += at(row) + "\u{1B}[2m\(row)\u{1B}[0m │ "
            if row % 5 == 0 { out += "\u{1B}[3\(1 + number(6))m\(arabic(4...12))" } else {
                var width = 6
                while width < columns - 12 {
                    let word = one(["let", "total", "return", "price", "self.items", "== nil", "func", "await", "0x7F", "}"])
                    out += "\u{1B}[38;5;\(17 + number(200))m\(word) "
                    width += word.count + 1
                }
            }
            out += "\u{1B}[0m\u{1B}[K"
        }
        out += "\u{1B}[?2026l"
        // A part scrolls, with a new line at its end each time.
        out += "\u{1B}[3;\(rows - 2)r" + at(rows - 2)
        for _ in 0..<12 { out += "\n\r+ \(number(2) == 0 ? arabic(3...10) : "GET /api/orders/\(number(1_000_000)) 200")\u{1B}[K" }
        out += "\u{1B}[r"
        // A spinner, a clock and a bar.
        for step in 0..<20 { out += at(rows) + "\u{1B}[36m\(["⠋", "⠙", "⠹", "⠸"][step % 4])\u{1B}[0m \(number(100))% " + String(repeating: "█", count: step) + "\u{1B}[K" + at(1, 100) + "\(number(60))s" }
        return out + "\u{1B}[?25h\u{1B}[?1049l"
    }

    private mutating func record(_ index: Int, isPretty: Bool) -> String {
        let fields = [
            "\"id\": \(index)", "\"name\": \"\(one(Self.cities))\"", "\"title\": \"\(arabic(4...4))\"", "\"active\": \(number(10) < 7)",
            "\"tags\": [\"جديد\", \"sale\", \"شحن مجاني\"]", "\"path\": \"/users/أحمد/مستندات/\(index).json\"", "\"description\": \"\(arabic(8...40))\"",
            "\"location\": {\"lat\": 30.0444, \"lon\": 31.2357, \"city\": \"Cairo\", \"district\": \"\(one(Self.cities))\"}",
        ]
        return isPretty ? "  {\n    " + fields.joined(separator: ",\n    ") + "\n  },\n" : "{" + fields.joined(separator: ",") + "},"
    }
}
