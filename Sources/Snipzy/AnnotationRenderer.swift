import AppKit

/// Draws annotations over an image; shared by the editor canvas and the CLI so both render identically.
struct AnnotationRenderer {
    let image: NSImage
    let bitmap: NSBitmapImageRep?

    init(image: NSImage) {
        self.image = image
        bitmap = image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))
    }

    func pngData(_ annotations: [Annotation]) -> Data? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let pixelSize = bitmap.map { CGSize(width: $0.pixelsWide, height: $0.pixelsHigh) } ?? size
        let representation = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(pixelSize.width),
            pixelsHigh: Int(pixelSize.height),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bitmapFormat: [],
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
        guard let representation else { return nil }
        let context = NSGraphicsContext(bitmapImageRep: representation)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let renderRect = CGRect(origin: .zero, size: pixelSize)
        NSBezierPath(rect: renderRect).addClip()
        image.draw(in: renderRect, from: .zero, operation: .sourceOver, fraction: 1)
        for annotation in annotations { draw(annotation, in: renderRect) }
        context?.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        return representation.representation(using: .png, properties: [:])
    }

    static func point(_ normalized: CGPoint, in rect: CGRect) -> CGPoint {
        CGPoint(x: rect.minX + normalized.x * rect.width, y: rect.minY + normalized.y * rect.height)
    }

    static func textAttributes(_ annotation: Annotation, scale: CGFloat) -> [NSAttributedString.Key: Any] {
        [.font: NSFont.systemFont(ofSize: max(1, annotation.fontSize * scale), weight: .bold), .foregroundColor: annotation.color]
    }

    func draw(_ annotation: Annotation, in rect: CGRect) {
        let start = Self.point(annotation.start, in: rect)
        let end = Self.point(annotation.end, in: rect)
        let renderScale = rect.width / max(1, image.size.width)
        let lineWidth = annotation.lineWidth * renderScale
        switch annotation.tool {
        case .pen, .highlighter:
            guard let first = annotation.points.first else { return }
            let path = NSBezierPath()
            path.move(to: Self.point(first, in: rect))
            for item in annotation.points.dropFirst() { path.line(to: Self.point(item, in: rect)) }
            annotation.color.setStroke()
            path.lineWidth = lineWidth
            path.lineCapStyle = .round
            path.stroke()
        case .line:
            annotation.color.setStroke()
            let path = NSBezierPath()
            path.move(to: start)
            path.line(to: end)
            path.lineWidth = lineWidth
            path.lineCapStyle = .round
            path.stroke()
        case .arrow:
            drawArrow(from: start, to: end, color: annotation.color, width: lineWidth)
        case .rectangle:
            annotation.color.setStroke()
            let path = NSBezierPath(rect: CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y)))
            path.lineWidth = lineWidth
            path.stroke()
        case .ellipse:
            annotation.color.setStroke()
            let path = NSBezierPath(ovalIn: CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y)))
            path.lineWidth = lineWidth
            path.stroke()
        case .text:
            NSString(string: annotation.text).draw(at: start, withAttributes: Self.textAttributes(annotation, scale: renderScale))
        case .pixelate:
            drawPixelation(in: CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y)), imageRect: rect)
        case .ocr, .move:
            break
        }
    }

    private func drawArrow(from start: CGPoint, to end: CGPoint, color: NSColor, width: CGFloat) {
        color.setStroke()
        let path = NSBezierPath()
        path.move(to: start)
        path.line(to: end)
        path.lineWidth = width
        path.lineCapStyle = .round
        path.stroke()
        let angle = atan2(end.y - start.y, end.x - start.x)
        let headLength = max(12, width * 4)
        let left = CGPoint(x: end.x - headLength * cos(angle - .pi / 6), y: end.y - headLength * sin(angle - .pi / 6))
        let right = CGPoint(x: end.x - headLength * cos(angle + .pi / 6), y: end.y - headLength * sin(angle + .pi / 6))
        let head = NSBezierPath()
        head.move(to: left)
        head.line(to: end)
        head.line(to: right)
        head.lineWidth = width
        head.stroke()
    }

    private func drawPixelation(in rect: CGRect, imageRect: CGRect) {
        guard let bitmap, imageRect.width > 0, imageRect.height > 0, rect.width > 0, rect.height > 0 else { return }
        let columns = max(1, Int(rect.width / 10))
        let rows = max(1, Int(rect.height / 10))
        let blockWidth = rect.width / CGFloat(columns)
        let blockHeight = rect.height / CGFloat(rows)
        for row in 0..<rows {
            for column in 0..<columns {
                let x = rect.minX + CGFloat(column) * blockWidth + blockWidth / 2
                let y = rect.minY + CGFloat(row) * blockHeight + blockHeight / 2
                let imageX = min(bitmap.pixelsWide - 1, max(0, Int(((x - imageRect.minX) / imageRect.width) * CGFloat(bitmap.pixelsWide))))
                let imageY = min(bitmap.pixelsHigh - 1, max(0, Int(((y - imageRect.minY) / imageRect.height) * CGFloat(bitmap.pixelsHigh))))
                (bitmap.colorAt(x: imageX, y: imageY) ?? .systemGray).setFill()
                NSBezierPath(rect: CGRect(x: rect.minX + CGFloat(column) * blockWidth, y: rect.minY + CGFloat(row) * blockHeight, width: blockWidth + 1, height: blockHeight + 1)).fill()
            }
        }
    }
}
