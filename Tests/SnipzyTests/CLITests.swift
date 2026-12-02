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

        let printed = try await CLI.execute(["annotate", input.path, "--spec", "-", "-o", output.path, "--json"], stdin: stdin.fileHandleForReading)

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
