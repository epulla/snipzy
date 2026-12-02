import AppKit

/// CLI annotation spec: image pixels, origin top-left; converted to the editor's normalized, bottom-left annotations.
struct AnnotationSpec: Decodable {
    struct Item: Decodable {
        let tool: String
        let from: [Double]?
        let to: [Double]?
        let rect: [Double]?
        let points: [[Double]]?
        let at: [Double]?
        let text: String?
        let color: String?
        let width: Double?
        let size: Double?
    }

    let annotations: [Item]

    static func annotations(from data: Data, renderer: AnnotationRenderer) throws -> [Annotation] {
        let spec: AnnotationSpec
        do {
            spec = try JSONDecoder().decode(AnnotationSpec.self, from: data)
        } catch let DecodingError.typeMismatch(_, context), let DecodingError.valueNotFound(_, context), let DecodingError.keyNotFound(_, context) {
            throw CLIError.usage("spec \(path(context.codingPath)): \(context.debugDescription)")
        } catch {
            throw CLIError.usage("spec is not valid JSON")
        }
        let pixels = renderer.bitmap.map { CGSize(width: $0.pixelsWide, height: $0.pixelsHigh) } ?? renderer.image.size
        guard pixels.width > 0, pixels.height > 0 else { throw CLIError.failure("image has no pixels") }
        let scale = pixels.width / max(1, renderer.image.size.width)
        return try spec.annotations.enumerated().map { index, item in
            do {
                return try item.annotation(pixels: pixels, scale: scale)
            } catch let CLIError.usage(message) {
                throw CLIError.usage("annotations[\(index)]: \(message)")
            }
        }
    }

    private static func path(_ codingPath: [any CodingKey]) -> String {
        codingPath.map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" }.joined().trimmingPrefix(".").description
    }
}

private extension AnnotationSpec.Item {
    func annotation(pixels: CGSize, scale: CGFloat) throws -> Annotation {
        let maxStroke = max(pixels.width, pixels.height) / scale
        func point(_ value: [Double]?, _ field: String) throws -> CGPoint {
            guard let value, value.count == 2 else { throw CLIError.usage("\"\(field)\" must be [x, y]") }
            // Bounds keep JSON from driving unbounded drawing work (e.g. huge pixelate grids).
            guard (0...pixels.width).contains(value[0]), (0...pixels.height).contains(value[1]) else {
                throw CLIError.usage("\"\(field)\" must lie within the \(Int(pixels.width))x\(Int(pixels.height)) image")
            }
            return CGPoint(x: value[0] / pixels.width, y: 1 - value[1] / pixels.height)
        }
        func corners() throws -> (CGPoint, CGPoint) {
            guard let rect, rect.count == 4, rect[2] > 0, rect[3] > 0 else { throw CLIError.usage("\"rect\" must be [x, y, w, h] with w, h > 0") }
            return (try point([rect[0], rect[1]], "rect"), try point([rect[0] + rect[2], rect[1] + rect[3]], "rect"))
        }
        func positive(_ value: Double?, _ field: String, default fallback: CGFloat) throws -> CGFloat {
            guard let value else { return fallback }
            guard value > 0, value <= maxStroke else { throw CLIError.usage("\"\(field)\" must be > 0 and <= \(Int(maxStroke))") }
            return value
        }

        let baseColor = try color.map(Self.parseColor) ?? .systemRed
        let strokeWidth = try positive(width, "width", default: 3)
        switch tool {
        case "arrow", "line":
            return Annotation(tool: AnnotationTool(rawValue: tool)!, start: try point(from, "from"), end: try point(to, "to"), points: [], text: "", color: baseColor, lineWidth: strokeWidth)
        case "rectangle", "ellipse", "pixelate":
            let (start, end) = try corners()
            return Annotation(tool: AnnotationTool(rawValue: tool)!, start: start, end: end, points: [], text: "", color: baseColor, lineWidth: strokeWidth)
        case "pen", "highlighter":
            guard let points, !points.isEmpty else { throw CLIError.usage("\"points\" must be a non-empty list of [x, y]") }
            let normalized = try points.map { try point($0, "points") }
            // Same stroke the editor's highlighter produces from the toolbar width and color.
            let highlighter = tool == "highlighter"
            return Annotation(tool: AnnotationTool(rawValue: tool)!, start: normalized[0], end: normalized[normalized.count - 1], points: normalized, text: "",
                              color: highlighter ? baseColor.withAlphaComponent(0.35) : baseColor, lineWidth: highlighter ? max(12, strokeWidth * 4) : strokeWidth)
        case "text":
            guard let text, !text.isEmpty else { throw CLIError.usage("\"text\" must be a non-empty string") }
            let topLeft = try point(at, "at")
            var annotation = Annotation(tool: .text, start: topLeft, end: topLeft, points: [], text: text, color: baseColor, lineWidth: strokeWidth, fontSize: try positive(size, "size", default: 22))
            // Spec gives the text's top-left; the renderer draws from its bottom-left.
            let height = NSString(string: text).size(withAttributes: AnnotationRenderer.textAttributes(annotation, scale: scale)).height
            annotation.start.y -= height / pixels.height
            annotation.end = annotation.start
            return annotation
        default:
            throw CLIError.usage("unknown tool \"\(tool)\" (use arrow, rectangle, ellipse, line, pen, highlighter, text, pixelate)")
        }
    }

    static func parseColor(_ hex: String) throws -> NSColor {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6 || digits.count == 8, let value = UInt64(digits, radix: 16) else {
            throw CLIError.usage("\"color\" must be #rrggbb or #rrggbbaa")
        }
        let rgba = digits.count == 6 ? value << 8 | 0xff : value
        func channel(_ shift: UInt64) -> CGFloat { CGFloat((rgba >> shift) & 0xff) / 255 }
        return NSColor(srgbRed: channel(24), green: channel(16), blue: channel(8), alpha: channel(0))
    }
}
