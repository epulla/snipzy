import AppKit
import Testing
@testable import Snipzy

@MainActor
@Suite
struct CLITests {
    @Test
    func specConvertsTopLeftPixelsToNormalizedAnnotationsWithEditorDefaults() throws {
        let spec = Data("""
        {"annotations": [
          {"tool": "arrow", "from": [50, 50], "to": [150, 100], "color": "#00ff0080", "width": 4},
          {"tool": "rectangle", "rect": [20, 40, 100, 60]},
          {"tool": "highlighter", "points": [[0, 0], [200, 100]]}
        ]}
        """.utf8)
        let annotations = try AnnotationSpec.annotations(from: spec, renderer: AnnotationRenderer(image: testImage()))

        #expect(annotations.map(\.tool) == [.arrow, .rectangle, .highlighter])
        #expect(annotations[0].start == CGPoint(x: 0.25, y: 0.5))
        #expect(annotations[0].end == CGPoint(x: 0.75, y: 0))
        #expect(annotations[0].lineWidth == 4)
        #expect(annotations[0].color.alphaComponent == 128.0 / 255)
        #expect(annotations[1].start == CGPoint(x: 0.1, y: 0.6))
        #expect(annotations[1].end == CGPoint(x: 0.6, y: 0))
        #expect(annotations[1].color == .systemRed)
        #expect(annotations[1].lineWidth == 3)
        #expect(annotations[2].points == [CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 0)])
        #expect(annotations[2].lineWidth == 12)
        #expect(annotations[2].color.alphaComponent == 0.35)
    }

    @Test(arguments: [
        ("{\"annotations\": [{\"tool\": \"star\"}]}", "annotations[0]: unknown tool"),
        ("{\"annotations\": [{\"tool\": \"text\", \"at\": [1, 2]}, {\"tool\": \"arrow\", \"from\": [1], \"to\": [2, 3]}]}", "annotations[0]: \"text\""),
        ("{\"annotations\": [{\"tool\": \"line\", \"from\": [0, 0], \"to\": [1, 1]}, {\"tool\": \"arrow\", \"from\": [1], \"to\": [2, 3]}]}", "annotations[1]: \"from\""),
        ("{\"annotations\": [{\"tool\": \"pixelate\", \"rect\": [0, 0, 0, 10]}]}", "annotations[0]: \"rect\""),
        ("{\"annotations\": [{\"tool\": \"pixelate\", \"rect\": [0, 0, 1e300, 10]}]}", "annotations[0]: \"rect\" must lie within the 200x100 image"),
        ("{\"annotations\": [{\"tool\": \"line\", \"from\": [0, 0], \"to\": [1, 1], \"width\": 1e9}]}", "annotations[0]: \"width\""),
        ("{\"annotations\": [{\"tool\": \"pen\", \"points\": [[1, 1]], \"color\": \"red\"}]}", "annotations[0]: \"color\""),
        ("{\"annotations\": [{\"tool\": \"pen\", \"points\": \"x\"}]}", "spec annotations[0].points"),
        ("not json", "spec is not valid JSON")
    ])
    func invalidSpecThrowsUsageNamingTheField(json: String, message: String) {
        #expect {
            _ = try AnnotationSpec.annotations(from: Data(json.utf8), renderer: AnnotationRenderer(image: testImage()))
        } throws: { error in
            guard case let CLIError.usage(text) = error else { return false }
            return text.hasPrefix(message)
        }
    }

    @Test
    func annotateWritesSameImageAsEditorFromStdin() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("in.png")
        let output = directory.appendingPathComponent("out.png")
        try #require(AnnotationRenderer(image: testImage()).pngData([])).write(to: input)
        let stdin = Pipe()
        stdin.fileHandleForWriting.write(Data("{\"annotations\": [{\"tool\": \"arrow\", \"from\": [50, 50], \"to\": [150, 100]}]}".utf8))
        try stdin.fileHandleForWriting.close()

        let printed = try await CLI.execute(["annotate", input.path, "--spec", "-", "-o", output.path, "--json", "--no-history"], stdin: stdin.fileHandleForReading)

        let image = try #require(NSImage(contentsOf: input))
        let canvas = EditorCanvas(image: image, annotations: [
            Annotation(tool: .arrow, start: CGPoint(x: 0.25, y: 0.5), end: CGPoint(x: 0.75, y: 0), points: [], text: "", color: .systemRed, lineWidth: 3)
        ])
        #expect(printed == "{\"path\":\"\(output.path)\"}")
        #expect(try Data(contentsOf: output) == canvas.renderedPNGData())
    }

    @Test(arguments: [
        ["annotate", "in.png", "--spec", "s.json"],
        ["annotate", "in.png", "--spec", "s.json", "-o", "o.png", "--bogus"],
        ["annotate", "in.png", "-o"],
        ["annotate", "in.png", "-o", "o.png", "--spec", "--json"],
        ["annotate", "in.png", "-o", "o.png", "--spec", "--bogus"],
        ["bogus"]
    ])
    func badArgumentsThrowUsage(arguments: [String]) async {
        await #expect {
            _ = try await CLI.execute(arguments, stdin: .nullDevice)
        } throws: { error in
            guard case CLIError.usage = error else { return false }
            return true
        }
    }

    @Test(arguments: [
        (["--display", "2"], ["-x", "-D", "2"]),
        (["--rect", "-100,20.5,300,200"], ["-x", "-R", "-100,20.5,300,200"]),
        (["--window", "safari"], ["-x", "-l", "42"]),
        (["--interactive"], ["-i", "-s", "-x"])
    ])
    func captureModesMapToScreencaptureArguments(mode: [String], expected: [String]) throws {
        let windows: [[String: Any]] = [
            [kCGWindowLayer as String: 25, kCGWindowOwnerName as String: "Safari", kCGWindowNumber as String: 7],
            [kCGWindowLayer as String: 0, kCGWindowOwnerName as String: "Finder", kCGWindowNumber as String: 9],
            [kCGWindowLayer as String: 0, kCGWindowOwnerName as String: "Safari", kCGWindowNumber as String: 42],
            [kCGWindowLayer as String: 0, kCGWindowOwnerName as String: "Safari", kCGWindowNumber as String: 43]
        ]
        let options = try Options(ArraySlice(mode), valued: ["--display", "--rect", "--window"], flags: ["--interactive"])
        let arguments = try CLI.captureArguments(options) { windows }
        #expect(arguments == expected)
    }

    @Test(arguments: [
        [String](),
        ["--display", "1", "--interactive"],
        ["--display", "0"],
        ["--rect", "1,2,3"],
        ["--rect", "1,,2,3,4"],
        ["--rect", "a,1,2,3"],
        ["--rect", "0,0,0,10"]
    ])
    func invalidCaptureModesThrowUsage(mode: [String]) throws {
        let options = try Options(ArraySlice(mode), valued: ["--display", "--rect", "--window"], flags: ["--interactive"])
        #expect {
            _ = try CLI.captureArguments(options) { [] }
        } throws: { error in
            guard case CLIError.usage = error else { return false }
            return true
        }
    }

    @Test(arguments: [
        (["/opt/homebrew/bin/snipzy"], true),
        (["/opt/homebrew/bin/snipzy", "bogus"], true),
        (["/Applications/Snipzy.app/Contents/MacOS/Snipzy", "annotate"], true),
        (["/Applications/Snipzy.app/Contents/MacOS/Snipzy"], false),
        (["/Applications/Snipzy.app/Contents/MacOS/Snipzy", "-NSDocumentRevisionsDebugMode", "YES"], false)
    ])
    func cliRunsForSnipzySymlinkOrKnownCommand(arguments: [String], expected: Bool) {
        #expect(CLI.isInvocation(arguments) == expected)
    }

    @Test
    func captureRunsScreencaptureWithModeAndWritesOutput() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("shot.png")
        let runner = RecordingRunner()

        let history = CaptureHistory(directory: directory.appendingPathComponent("History"))

        let printed = try await CLI.execute(["capture", "--display", "2", "-o", output.path], stdin: .nullDevice, captureService: CaptureService(runner: runner, temporaryDirectory: directory), history: history)

        #expect(runner.arguments.dropLast() == ["-x", "-D", "2"])
        #expect(printed == output.path)
        #expect(try history.entries().map { try Data(contentsOf: $0.url) } == [Data(contentsOf: output)])
    }

    @Test
    func annotateReplacesItsSourceHistoryEntryUnlessNoHistory() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let history = CaptureHistory(directory: directory.appendingPathComponent("History"))
        let shot = directory.appendingPathComponent("shot.png")
        let spec = directory.appendingPathComponent("spec.json")
        try #require(AnnotationRenderer(image: testImage()).pngData([])).write(to: shot)
        try Data("{\"annotations\": [{\"tool\": \"line\", \"from\": [0, 0], \"to\": [100, 50]}]}".utf8).write(to: spec)
        let id = try #require(history.add(try Data(contentsOf: shot)))
        let annotated = directory.appendingPathComponent("a.png")

        _ = try await CLI.execute(["annotate", shot.path, "--spec", spec.path, "-o", annotated.path], stdin: .nullDevice, history: history)
        _ = try await CLI.execute(["annotate", annotated.path, "--spec", spec.path, "-o", annotated.path], stdin: .nullDevice, history: history)
        _ = try await CLI.execute(["annotate", shot.path, "--spec", spec.path, "-o", directory.appendingPathComponent("c.png").path, "--no-history"], stdin: .nullDevice, history: history)

        #expect(history.entries().map(\.id) == [id])
        #expect(try Data(contentsOf: history.entries()[0].url) == Data(contentsOf: annotated))
    }

    @Test
    func historyFailureExitsWithErrorButKeepsOutput() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let blocked = directory.appendingPathComponent("History")
        try Data().write(to: blocked)
        let shot = directory.appendingPathComponent("shot.png")
        let spec = directory.appendingPathComponent("spec.json")
        let output = directory.appendingPathComponent("out.png")
        try #require(AnnotationRenderer(image: testImage()).pngData([])).write(to: shot)
        try Data("{\"annotations\": []}".utf8).write(to: spec)

        await #expect {
            _ = try await CLI.execute(["annotate", shot.path, "--spec", spec.path, "-o", output.path], stdin: .nullDevice, history: CaptureHistory(directory: blocked))
        } throws: { error in
            guard case let CLIError.failure(message) = error else { return false }
            return message.hasPrefix("saved \(output.path) but could not update History")
        }
        #expect(FileManager.default.fileExists(atPath: output.path))
    }

    @Test
    func missingWindowFails() throws {
        let options = try Options(["--window", "Nope"], valued: ["--window"], flags: [])
        #expect(throws: CLIError.failure("no on-screen window for app \"Nope\"")) {
            try CLI.captureArguments(options) { [] }
        }
    }

    @Test
    func ocrLineConvertsVisionBoxToTopLeftPixels() {
        let line = OCRLine(box: CGRect(x: 0.1, y: 0.6, width: 0.5, height: 0.2), text: "hi", confidence: 1, width: 200, height: 100)
        #expect([line.x, line.y, line.w, line.h] == [Int]([20, 20, 100, 20]))
    }

    private func testImage() -> NSImage {
        // Explicit 1x bitmap so pixel coordinates don't depend on the test machine's screen scale.
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 200, pixelsHigh: 100, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor.white.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 200, height: 100)).fill()
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: NSSize(width: 200, height: 100))
        image.addRepresentation(bitmap)
        return image
    }
}
