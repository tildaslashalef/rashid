// Runs a development build through the steps of the README's demo and records
// its window as video, on a plain ground, with a caption under it. The steps
// say what to do: "window" is the window to record, the first "pause" starts
// the recording, each one sets the caption, and "pause end" ends it.
//
//   demo <Rashid> <steps> <out.mkv>
//
// scripts/demo.sh builds it and makes the GIF. Recording needs the permission
// for Screen & System Audio Recording, for the terminal this runs in.
import AppKit
import ScreenCaptureKit

let arguments = CommandLine.arguments
guard arguments.count == 4 else {
    FileHandle.standardError.write(Data("usage: demo <Rashid> <steps> <out.mkv>\n".utf8))
    exit(2)
}

func fail(_ text: String) -> Never {
    FileHandle.standardError.write(Data("demo: \(text)\n".utf8))
    app.terminate()
    exit(1)
}

/// Puts the window's newest picture on the ground and hands it to ffmpeg.
final class Recorder: @unchecked Sendable {
    static let framesPerSecond = 20, scale = 1.25
    static let side = 28.0, under = 60.0
    private let queue = DispatchQueue(label: "demo")
    private let context: CGContext, window: CGSize
    private let encoder = Process(), input = Pipe()
    private var picture: CGImage?, caption = "", isRecording = false
    private var timer: DispatchSourceTimer?, pictures: Task<Void, Never>?

    init(window: CGSize, to file: String) throws {
        self.window = window
        // ffmpeg wants even numbers.
        let width = Int((window.width + Self.side * 2) * Self.scale) / 2 * 2, height = Int((window.height + Self.side + Self.under) * Self.scale) / 2 * 2
        context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        context.interpolationQuality = .high
        encoder.executableURL = URL(filePath: "/usr/bin/env")
        encoder.arguments = ["ffmpeg", "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "\(width)x\(height)", "-r", "\(Self.framesPerSecond)", "-i", "-",
                             "-c:v", "ffv1", file]
        encoder.standardInput = input
        try encoder.run()
    }

    func start(_ number: CGWindowID) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let shown = content.windows.first(where: { $0.windowID == number }) else { fail("no window \(number)") }
        let settings = SCStreamConfiguration()
        (settings.width, settings.height) = (Int(window.width * 2), Int(window.height * 2))
        settings.colorSpaceName = CGColorSpace.sRGB
        settings.backgroundColor = .clear
        settings.showsCursor = false
        settings.ignoreShadowsSingleWindow = true
        let filter = SCContentFilter(desktopIndependentWindow: shown)
        // One picture after another: a stream would put the system's sign for
        // sharing over the window's buttons.
        let first = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: settings)
        queue.sync { picture = first }
        pictures = Task.detached { [self] in
            while !Task.isCancelled {
                if let new = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: settings) { queue.sync { picture = new } }
                try? await Task.sleep(for: .milliseconds(15))
            }
        }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 1 / Double(Self.framesPerSecond), leeway: .milliseconds(2))
        timer.setEventHandler { [self] in if isRecording { write() } }
        timer.resume()
        self.timer = timer
    }

    func say(_ text: String) { queue.async { (self.caption, self.isRecording) = (text, true) } }

    func finish() {
        pictures?.cancel()
        queue.sync {
            timer?.cancel()
            try? input.fileHandleForWriting.close()
        }
        encoder.waitUntilExit()
        if encoder.terminationStatus != 0 { fail("ffmpeg failed") }
    }

    private func write() {
        guard let picture else { return }
        let size = CGSize(width: Double(context.width) / Self.scale, height: Double(context.height) / Self.scale)
        context.saveGState()
        context.scaleBy(x: Self.scale, y: Self.scale)
        // One flat color: a GIF has few, and the text needs them.
        context.setFillColor(CGColor(srgbRed: 0.07, green: 0.20, blue: 0.24, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        context.draw(picture, in: CGRect(x: Self.side, y: Self.under, width: window.width, height: window.height))
        let text = NSAttributedString(string: caption, attributes: [.font: NSFont.systemFont(ofSize: 17, weight: .medium), .foregroundColor: NSColor(srgbRed: 0.93, green: 0.96, blue: 0.96, alpha: 1)])
        let line = CTLineCreateWithAttributedString(text)
        context.textPosition = CGPoint(x: (size.width - CTLineGetTypographicBounds(line, nil, nil, nil)) / 2, y: 24)
        CTLineDraw(line, context)
        context.restoreGState()
        input.fileHandleForWriting.write(Data(bytes: context.data!, count: context.bytesPerRow * context.height))
    }
}

setvbuf(stdout, nil, _IOLBF, 0)
// Connects to the window server, which ScreenCaptureKit needs.
_ = NSApplication.shared
let app = Process(), output = Pipe()
app.executableURL = URL(filePath: arguments[1])
app.arguments = ["--script", arguments[2]]
app.standardOutput = output
try app.run()

var recorder: Recorder?
for try await line in output.fileHandleForReading.bytes.lines {
    let words = line.split(separator: " ", maxSplits: 1).map(String.init)
    guard words.count == 2 else { continue }
    switch words[0] {
    case "window":
        guard let number = CGWindowID(words[1]), let facts = (CGWindowListCopyWindowInfo(.optionIncludingWindow, number) as? [[String: Any]])?.first,
              let bounds = (facts[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }) else { fail("no window to record") }
        do {
            let new = try Recorder(window: bounds.size, to: arguments[3])
            try await new.start(number)
            recorder = new
        } catch { fail("can't record: \(error.localizedDescription)") }
    case "pause":
        if words[1] == "end" { recorder?.finish(); recorder = nil } else { recorder?.say(words[1]) }
        print(words[1])
    default: break
    }
}
app.waitUntilExit()
