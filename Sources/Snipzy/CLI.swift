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

    static let help = """
    Usage: snipzy <command> [options]

    Commands:
      annotate <image> --spec <file|-> -o <out.png> [--json]   Draw annotations from a JSON spec
      help                                                     Show this help

    Run `snipzy <command> --help` for details. Coordinates are image pixels, origin top-left.
    """

    static let annotateHelp = """
    Usage: snipzy annotate <image> --spec <file|-> -o <out.png> [--json]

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
    --json prints {"path": "<absolute output path>"} instead of the bare path.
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

    static func execute(_ arguments: [String], stdin: FileHandle) async throws -> String {
        guard let command = arguments.first else { return help }
        let rest = arguments.dropFirst()
        switch command {
        case "annotate":
            let options = try Options(rest, valued: ["--spec", "-o"], flags: ["--json", "--help"])
            if options.flags.contains("--help") { return annotateHelp }
            guard options.positional.count == 1, let specPath = options.values["--spec"], let outputPath = options.values["-o"] else {
                throw CLIError.usage("annotate needs <image>, --spec and -o\n\n\(annotateHelp)")
            }
            guard let image = NSImage(contentsOf: URL(fileURLWithPath: options.positional[0])), image.isValid else {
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
            return try write(png, to: outputPath, json: options.flags.contains("--json"))
        case "help", "--help", "-h":
            return help
        default:
            throw CLIError.usage("unknown command \"\(command)\"\n\n\(help)")
        }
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
                guard let value = iterator.next() else { throw CLIError.usage("\(argument) needs a value") }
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
