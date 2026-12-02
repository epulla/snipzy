import AppKit

enum CLIError: Error, Equatable {
    /// Bad arguments or spec; exit 2.
    case usage(String)
    /// Valid request that could not be completed; exit 1.
    case failure(String)
}

@MainActor
enum CLI {
    static let commands: Set<String> = ["capture", "ocr", "annotate", "help", "--help", "-h"]

    /// The cask's `snipzy` symlink is always the CLI; the app binary only when given a known command (e.g. `swift run`).
    static func isInvocation(_ arguments: [String]) -> Bool {
        URL(fileURLWithPath: arguments.first ?? "").lastPathComponent == "snipzy"
            || arguments.dropFirst().first.map(commands.contains) == true
    }

    static let help = """
    Usage: snipzy <command> [options]

    Commands:
      capture (--display N | --rect x,y,w,h | --window <app> | --interactive) -o <out.png> [--json] [--no-history]
      ocr <image> [--json]                                     Print recognized text (--json: lines with pixel boxes)
      annotate <image> --spec <file|-> -o <out.png> [--json] [--open] [--no-history]   Draw annotations from a JSON spec
      help                                                     Show this help

    Run `snipzy <command> --help` for details. Coordinates are image pixels, origin top-left.
    """

    static let captureHelp = """
    Usage: snipzy capture (--display N | --rect x,y,w,h | --window <app> | --interactive) -o <out.png> [--json] [--no-history]

      --display N        Whole display N (1 = main)
      --rect x,y,w,h     Screen area in points, origin top-left of the main display
      --window <app>     Frontmost on-screen window of the app, matched by name (e.g. "Safari")
      --interactive      Let the user drag a region; exit 1 if cancelled

    Needs Screen Recording permission for the app running snipzy (your terminal or agent host).
    --json prints {"path": "<absolute output path>"} instead of the bare path.
    The capture is added to Snipzy's History unless --no-history.
    """

    static let ocrHelp = """
    Usage: snipzy ocr <image> [--json]

    Prints recognized text, top to bottom. --json prints
    [{"text", "x", "y", "w", "h", "confidence"}] with boxes in image pixels, origin top-left.
    """

    static let annotateHelp = """
    Usage: snipzy annotate <image> --spec <file|-> -o <out.png> [--json] [--open] [--no-history]

    Draws annotations from a JSON spec (`-` reads stdin) and writes a PNG.
    Coordinates are image pixels, origin top-left. Width and size are image points, like the editor.

    {"annotations": [
      {"tool": "arrow", "from": [40, 40], "to": [300, 180], "color": "#ff3b30", "width": 4},
      {"tool": "line", "from": [x, y], "to": [x, y]},
      {"tool": "rectangle", "rect": [x, y, w, h]},
      {"tool": "ellipse", "rect": [x, y, w, h]},
      {"tool": "pixelate", "rect": [x, y, w, h]},
      {"tool": "pen", "points": [[x, y], ...]},
      {"tool": "highlighter", "points": [[x, y], ...]},
      {"tool": "text", "at": [x, y], "text": "Click here", "size": 22}
    ]}

    Defaults match the editor: color system red, width 3, text size 22. "at" is the text's top-left.
    Coordinates must lie inside the image; width and size at most the image's longer side.
    --json prints {"path": "<absolute output path>"} instead of the bare path.
    --open also opens the result in the Snipzy editor.
    The result goes to Snipzy's History, replacing the entry <image> came from (so capture → annotate
    stays one entry) or adding a new one; --no-history skips this.
    """

    static func run(_ arguments: [String], stdin: FileHandle = .standardInput) async -> Int32 {
        do {
            let output = try await execute(arguments, stdin: stdin)
            print(output)
            return 0
        } catch let CLIError.usage(message) {
            FileHandle.standardError.write(Data("snipzy: \(message)\n".utf8))
            return 2
        } catch let CLIError.failure(message) {
            FileHandle.standardError.write(Data("snipzy: \(message)\n".utf8))
            return 1
        } catch {
            FileHandle.standardError.write(Data("snipzy: \(error.localizedDescription)\n".utf8))
            return 1
        }
    }

    static func execute(_ arguments: [String], stdin: FileHandle, captureService: CaptureService = CaptureService(), history: CaptureHistory = CaptureHistory()) async throws -> String {
        guard let command = arguments.first else { return help }
        let rest = arguments.dropFirst()
        switch command {
        case "capture":
            let options = try Options(rest, valued: ["--display", "--rect", "--window", "-o"], flags: ["--interactive", "--json", "--no-history", "--help"])
            if options.flags.contains("--help") { return captureHelp }
            guard options.positional.isEmpty, let outputPath = options.values["-o"] else {
                throw CLIError.usage("capture needs one mode and -o\n\n\(captureHelp)")
            }
            let arguments = try captureArguments(options) {
                CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
            }
            let captured: CapturedImage
            do {
                captured = try captureService.capture(arguments: arguments)
            } catch CaptureError.cancelled {
                throw CLIError.failure("capture cancelled or produced no image (check Screen Recording permission)")
            }
            let printed = try write(captured.pngData, to: outputPath, json: options.flags.contains("--json"))
            if !options.flags.contains("--no-history") { try record(captured.pngData, replacingEntryOf: nil, in: history, output: outputPath) }
            return printed
        case "ocr":
            let options = try Options(rest, valued: [], flags: ["--json", "--help"])
            if options.flags.contains("--help") { return ocrHelp }
            guard options.positional.count == 1 else { throw CLIError.usage("ocr needs one <image>\n\n\(ocrHelp)") }
            guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: options.positional[0]) as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                throw CLIError.failure("cannot read image \(options.positional[0])")
            }
            let recognizer = VisionTextRecognizer()
            let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
            guard options.flags.contains("--json") else { return try await recognizer.recognizeText(in: image, region: unit) }
            let lines = try await recognizer.lines(in: image, region: unit).map {
                OCRLine(box: $0.box, text: $0.text, confidence: $0.confidence, width: image.width, height: image.height)
            }.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            return String(decoding: try encoder.encode(lines), as: UTF8.self)
        case "annotate":
            let options = try Options(rest, valued: ["--spec", "-o"], flags: ["--json", "--open", "--no-history", "--help"])
            if options.flags.contains("--help") { return annotateHelp }
            guard options.positional.count == 1, let specPath = options.values["--spec"], let outputPath = options.values["-o"] else {
                throw CLIError.usage("annotate needs <image>, --spec and -o\n\n\(annotateHelp)")
            }
            // Bytes read before writing output, so an in-place annotate still finds its History entry.
            guard let source = FileManager.default.contents(atPath: options.positional[0]), let image = NSImage(data: source), image.isValid else {
                throw CLIError.failure("cannot read image \(options.positional[0])")
            }
            let spec: Data
            if specPath == "-" {
                spec = stdin.readDataToEndOfFile()
            } else {
                guard let data = FileManager.default.contents(atPath: specPath) else { throw CLIError.failure("cannot read spec \(specPath)") }
                spec = data
            }
            let renderer = AnnotationRenderer(image: image)
            guard let png = renderer.pngData(try AnnotationSpec.annotations(from: spec, renderer: renderer)) else {
                throw CLIError.failure("could not render image")
            }
            let printed = try write(png, to: outputPath, json: options.flags.contains("--json"))
            if !options.flags.contains("--no-history") {
                try record(png, replacingEntryOf: source, in: history, output: outputPath)
            }
            if options.flags.contains("--open") { try await openInEditor(URL(fileURLWithPath: outputPath).standardizedFileURL) }
            return printed
        case "help", "--help", "-h":
            return help
        default:
            throw CLIError.usage("unknown command \"\(command)\"\n\n\(help)")
        }
    }

    static func captureArguments(_ options: Options, windows: () -> [[String: Any]]) throws -> [String] {
        let modes = ["--display", "--rect", "--window"].filter { options.values[$0] != nil } + (options.flags.contains("--interactive") ? ["--interactive"] : [])
        guard modes.count == 1 else { throw CLIError.usage("capture needs exactly one of --display, --rect, --window, --interactive") }
        switch modes[0] {
        case "--display":
            guard let display = Int(options.values["--display"]!), display >= 1 else { throw CLIError.usage("--display must be a number >= 1") }
            return ["-x", "-D", String(display)]
        case "--rect":
            let parts = options.values["--rect"]!.split(separator: ",", omittingEmptySubsequences: false).map { Double($0.trimmingCharacters(in: .whitespaces)) }
            let rect = parts.compactMap { $0 }
            guard parts.count == 4, rect.count == 4, rect.allSatisfy(\.isFinite), rect[2] > 0, rect[3] > 0 else { throw CLIError.usage("--rect must be x,y,w,h with w, h > 0") }
            return ["-x", "-R", rect.map { String(format: "%g", $0) }.joined(separator: ",")]
        case "--window":
            let name = options.values["--window"]!
            guard let id = windowID(owner: name, in: windows()) else { throw CLIError.failure("no on-screen window for app \"\(name)\"") }
            return ["-x", "-l", String(id)]
        default:
            return ["-i", "-s", "-x"]
        }
    }

    /// Window list is front to back, so the first normal-layer match is the app's frontmost window.
    static func windowID(owner: String, in windows: [[String: Any]]) -> Int? {
        windows.first {
            ($0[kCGWindowLayer as String] as? Int) == 0
                && ($0[kCGWindowOwnerName as String] as? String)?.caseInsensitiveCompare(owner) == .orderedSame
        }?[kCGWindowNumber as String] as? Int
    }

    /// Hands the file to this app bundle (or the installed Snipzy) without waiting for the editor.
    private static func openInEditor(_ url: URL) async throws {
        let bundle = Bundle.main.bundleURL
        guard let app = bundle.pathExtension == "app" ? bundle : NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.epulla.snipzy") else {
            throw CLIError.failure("saved \(url.path) but Snipzy.app was not found to open it")
        }
        do {
            _ = try await NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        } catch {
            throw CLIError.failure("saved \(url.path) but could not open it in Snipzy: \(error.localizedDescription)")
        }
    }

    /// Saves to History and tells the running app; the output file stays even if History fails.
    private static func record(_ png: Data, replacingEntryOf source: Data?, in history: CaptureHistory, output: String) throws {
        let saved: (id: String, replaced: Bool)
        do {
            saved = try history.save(png, replacingEntryMatching: source)
        } catch {
            throw CLIError.failure("saved \(output) but could not update History: \(error.localizedDescription)")
        }
        DistributedNotificationCenter.default().postNotificationName(.captureHistoryDidChangeExternally, object: nil, userInfo: saved.replaced ? ["id": saved.id] : nil, deliverImmediately: true)
    }

    private static func write(_ png: Data, to path: String, json: Bool) throws -> String {
        let url = URL(fileURLWithPath: path).standardizedFileURL
        do {
            try png.write(to: url, options: .atomic)
        } catch {
            throw CLIError.failure("cannot write \(url.path): \(error.localizedDescription)")
        }
        guard json else { return url.path }
        let object = try JSONSerialization.data(withJSONObject: ["path": url.path], options: [.withoutEscapingSlashes])
        return String(decoding: object, as: UTF8.self)
    }
}

struct Options {
    var positional: [String] = []
    var values: [String: String] = [:]
    var flags: Set<String> = []

    init(_ arguments: ArraySlice<String>, valued: Set<String>, flags allowed: Set<String>) throws {
        var iterator = arguments.makeIterator()
        while let argument = iterator.next() {
            if valued.contains(argument) {
                // Options are never values (`--spec --open`), while `--rect -100,0,10,10` still works.
                guard let value = iterator.next(), !value.hasPrefix("--"), !valued.contains(value), !allowed.contains(value) else { throw CLIError.usage("\(argument) needs a value") }
                values[argument] = value
            } else if allowed.contains(argument) {
                flags.insert(argument)
            } else if argument.hasPrefix("-"), argument != "-" {
                throw CLIError.usage("unknown option \(argument)")
            } else {
                positional.append(argument)
            }
        }
    }
}

struct OCRLine: Encodable {
    let text: String
    let x: Int
    let y: Int
    let w: Int
    let h: Int
    let confidence: Float

    /// Converts Vision's normalized, bottom-left box to image pixels, origin top-left.
    init(box: CGRect, text: String, confidence: Float, width: Int, height: Int) {
        self.text = text
        self.confidence = confidence
        x = Int((box.minX * CGFloat(width)).rounded())
        y = Int(((1 - box.maxY) * CGFloat(height)).rounded())
        w = Int((box.width * CGFloat(width)).rounded())
        h = Int((box.height * CGFloat(height)).rounded())
    }
}
