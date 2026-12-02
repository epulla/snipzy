import AppKit
import Testing
@testable import Snipzy

@MainActor
@Suite
struct EditorTests {
    @Test
    func annotationHistorySupportsUndoAndRedo() {
        let canvas = EditorCanvas(image: testImage())
        canvas.addText("hello", at: CGPoint(x: 0.25, y: 0.25))

        #expect(canvas.annotations.count == 1)
        #expect(canvas.annotations[0].tool.rawValue == AnnotationTool.text.rawValue)
        #expect(canvas.annotations[0].text == "hello")

        canvas.undo()
        #expect(canvas.annotations.isEmpty)

        canvas.redo()
        #expect(canvas.annotations.count == 1)
        #expect(canvas.annotations[0].text == "hello")
    }

    @Test
    func emptyTextDoesNotCreateAnnotationOrHistoryEntry() {
        let canvas = EditorCanvas(image: testImage())
        canvas.addText("", at: CGPoint(x: 0.5, y: 0.5))

        #expect(canvas.annotations.isEmpty)
        canvas.undo()
        #expect(canvas.annotations.isEmpty)
    }

    @Test
    func rendererProducesPNGBeforeAndAfterAnnotation() throws {
        let canvas = EditorCanvas(image: testImage())
        let original = try #require(canvas.renderedPNGData())

        canvas.addText("rendered", at: CGPoint(x: 0.2, y: 0.2))
        let annotated = try #require(canvas.renderedPNGData())

        #expect(!original.isEmpty)
        #expect(!annotated.isEmpty)
        #expect(original != annotated)
        #expect(NSImage(data: annotated) != nil)
    }

    @Test
    func defaultFileNameUsesSnipzyDateTime() {
        var components = DateComponents(year: 2026, month: 10, day: 28, hour: 9, minute: 5, second: 7)
        components.calendar = Calendar.current
        let date = components.date!

        #expect(EditorWindowController.defaultFileName(date: date) == "snipzy-2026-10-28_09-05-07.png")
    }

    @Test
    func editorWindowStartsWithCanvasAsInitialFirstResponder() throws {
        let controller = EditorWindowController(image: testImage())
        let canvas = try canvas(of: controller)

        #expect(controller.window?.initialFirstResponder === canvas)
    }

    @Test
    func discardButtonClosesEditorAndFiresOnClose() throws {
        let controller = EditorWindowController(image: testImage())
        var didClose = false
        controller.onClose = { _ in didClose = true }
        controller.showWindow(nil)
        let window = try #require(controller.window)
        let contentView = try #require(window.contentView)
        let toolbar = try #require(contentView.subviews.compactMap { $0 as? NSStackView }.first)
        let button = try #require(toolbar.arrangedSubviews.compactMap { $0 as? NSButton }.first { $0.title == "Discard" || $0.accessibilityLabel() == "Discard" })

        button.performClick(nil)

        #expect(!window.isVisible)
        #expect(didClose)
    }

    @Test
    func annotatedEditorCloseRequestsDiscardConfirmation() throws {
        var confirmationCount = 0
        let controller = EditorWindowController(image: testImage(), confirmDiscard: { _, completion in
            confirmationCount += 1
            completion(false)
        })
        let canvas = try canvas(of: controller)
        canvas.addText("annotation", at: CGPoint(x: 0.5, y: 0.5))
        let window = try #require(controller.window)

        #expect(!controller.windowShouldClose(window))
        #expect(confirmationCount == 1)
    }

    @Test
    func discardInRealSheetClosesWindow() throws {
        var didClose = false
        let controller = EditorWindowController(image: testImage())
        controller.onClose = { _ in
            didClose = true
            NSApplication.shared.setActivationPolicy(.accessory)
        }
        controller.showWindow(nil)
        let window = try #require(controller.window)
        let canvas = try canvas(of: controller)
        canvas.addText("annotation", at: CGPoint(x: 0.5, y: 0.5))

        window.performClose(nil)

        let sheetDeadline = Date().addingTimeInterval(2)
        while window.attachedSheet == nil && Date() < sheetDeadline {
            RunLoop.main.run(until: min(sheetDeadline, Date().addingTimeInterval(0.01)))
        }
        let sheet = try #require(window.attachedSheet)
        let contentView = try #require(sheet.contentView)
        var views = [contentView]
        var discardButton: NSButton?
        while let view = views.popLast() {
            if let button = view as? NSButton, button.title == "Discard" {
                discardButton = button
                break
            }
            views.append(contentsOf: view.subviews)
        }
        try #require(discardButton).performClick(nil)

        let closeDeadline = Date().addingTimeInterval(2)
        while window.isVisible && Date() < closeDeadline {
            RunLoop.main.run(until: min(closeDeadline, Date().addingTimeInterval(0.01)))
        }

        #expect(!window.isVisible)
        #expect(didClose)
    }

    @Test
    func emptyEditorClosesWithoutDiscardConfirmation() throws {
        var confirmationCount = 0
        var didClose = false
        let controller = EditorWindowController(image: testImage(), confirmDiscard: { _, _ in confirmationCount += 1 })
        controller.onClose = { _ in didClose = true }
        controller.showWindow(nil)
        let window = try #require(controller.window)

        window.performClose(nil)

        #expect(confirmationCount == 0)
        #expect(!window.isVisible)
        #expect(didClose)
    }

    @Test
    func lineDragCreatesRenderedLine() throws {
        let controller = EditorWindowController(image: testImage())
        let canvas = try canvas(of: controller)
        controller.window?.setContentSize(NSSize(width: 900, height: 650))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let baseline = try #require(canvas.renderedPNGData())
        canvas.setTool(.line)
        let window = try #require(controller.window)
        let start = canvas.convert(canvas.viewPoint(for: CGPoint(x: 0.2, y: 0.2)), to: nil)
        let end = canvas.convert(canvas.viewPoint(for: CGPoint(x: 0.8, y: 0.8)), to: nil)
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let drag = try #require(NSEvent.mouseEvent(with: .leftMouseDragged, location: end, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let up = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: end, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        canvas.mouseDown(with: down)
        canvas.mouseDragged(with: drag)
        canvas.mouseUp(with: up)
        #expect(canvas.annotations[0].tool == .line)
        #expect(canvas.renderedPNGData() != baseline)
    }

    @Test
    func copyCommandUsesInjectedClipboardWriter() throws {
        let pasteboard = RecordingPasteboard()
        let controller = EditorWindowController(image: testImage(), pasteboard: pasteboard)
        let canvas = try canvas(of: controller)
        var rendered: Data?
        controller.onRendered = { rendered = $0 }

        canvas.commandHandler?(.copy)

        #expect(pasteboard.writeCount == 1)
        #expect(!pasteboard.pngData.isEmpty)
        #expect(!pasteboard.tiffData.isEmpty)
        #expect(rendered == pasteboard.pngData)
    }

    @Test
    func copyWhileTypingIncludesPendingText() throws {
        let pasteboard = RecordingPasteboard()
        let controller = EditorWindowController(image: testImage(), pasteboard: pasteboard)
        let canvas = try canvas(of: controller)
        let baseline = try #require(canvas.renderedPNGData())
        controller.window?.setContentSize(NSSize(width: 900, height: 650))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        canvas.setTool(.text)
        let window = try #require(controller.window)
        let location = canvas.convert(canvas.viewPoint(for: CGPoint(x: 0.2, y: 0.2)), to: nil)
        let event = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: location, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        canvas.mouseDown(with: event)
        let field = try #require(canvas.subviews.compactMap { $0 as? NSTextField }.first)
        field.stringValue = "hi"

        canvas.commandHandler?(.copy)

        #expect(canvas.annotations.count == 1)
        #expect(canvas.annotations[0].text == "hi")
        #expect(canvas.subviews.compactMap { $0 as? NSTextField }.isEmpty)
        #expect(pasteboard.pngData != baseline)
    }

    @Test
    func typedTextWithoutReturnKeepsEditorFromClosingAsStale() throws {
        let controller = EditorWindowController(image: testImage())
        let canvas = try canvas(of: controller)
        controller.window?.setContentSize(NSSize(width: 900, height: 650))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        canvas.setTool(.text)
        let window = try #require(controller.window)
        let location = canvas.convert(canvas.viewPoint(for: CGPoint(x: 0.2, y: 0.2)), to: nil)
        let event = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: location, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        canvas.mouseDown(with: event)
        let field = try #require(canvas.subviews.compactMap { $0 as? NSTextField }.first)
        #expect(AppDelegate.staleEditors([controller]) == [controller])

        field.stringValue = "hi"

        #expect(AppDelegate.staleEditors([controller]).isEmpty)
    }

    @Test
    func copyReplacesTrackedHistoryEntryWithoutDuplicate() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let history = CaptureHistory(directory: directory)
        let original = try #require(EditorCanvas(image: testImage()).renderedPNGData())
        let controller = EditorWindowController(image: testImage(), pasteboard: RecordingPasteboard())
        controller.historyID = history.add(original)
        controller.historyRevision = original
        AppDelegate.trackHistory(controller, in: history)
        let canvas = try canvas(of: controller)
        canvas.addText("note", at: CGPoint(x: 0.5, y: 0.5))

        canvas.commandHandler?(.copy)

        let entries = history.entries()
        #expect(entries.count == 1)
        #expect(entries.first?.id == controller.historyID)
        #expect(try Data(contentsOf: try #require(entries.first).url) != original)
    }

    @Test
    func drawModeEnterAddsOneHistoryEntryPassedToEditor() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let history = CaptureHistory(directory: directory)
        let draw = EditorWindowController(image: testImage(), pasteboard: RecordingPasteboard(), drawOn: CGRect(x: 0, y: 0, width: 100, height: 100))
        AppDelegate.trackHistory(draw, in: history)
        var passedID: String?
        draw.onOpenInEditor = { _, _, id in passedID = id }
        draw.showWindow(nil)
        try canvas(of: draw).addText("note", at: CGPoint(x: 0.5, y: 0.5))

        try press(keyCode: 36, characters: "\r", in: draw)

        #expect(history.entries().map(\.id) == [try #require(passedID)])
    }

    @Test
    func canvasCopySelectorUsesInjectedClipboardWriter() throws {
        let pasteboard = RecordingPasteboard()
        let controller = EditorWindowController(image: testImage(), pasteboard: pasteboard)
        let canvas = try canvas(of: controller)

        canvas.copy(nil)

        #expect(pasteboard.writeCount == 1)
    }

    @Test
    func returnCommitsTextAndEscapeDiscards() throws {
        let controller = EditorWindowController(image: testImage())
        let canvas = try canvas(of: controller)
        controller.window?.setContentSize(NSSize(width: 900, height: 650))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        canvas.setTool(.text)
        let window = try #require(controller.window)
        let firstLocation = canvas.convert(canvas.viewPoint(for: CGPoint(x: 0.2, y: 0.2)), to: nil)
        let firstEvent = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: firstLocation, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        canvas.mouseDown(with: firstEvent)
        let firstField = try #require(canvas.subviews.compactMap { $0 as? NSTextField }.first)
        firstField.stringValue = "a"
        _ = firstField.delegate?.control?(firstField, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))

        #expect(canvas.annotations.count == 1)
        #expect(canvas.subviews.compactMap { $0 as? NSTextField }.isEmpty)

        let secondLocation = canvas.convert(canvas.viewPoint(for: CGPoint(x: 0.7, y: 0.7)), to: nil)
        let secondEvent = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: secondLocation, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        canvas.mouseDown(with: secondEvent)
        let secondField = try #require(canvas.subviews.compactMap { $0 as? NSTextField }.first)
        secondField.stringValue = "b"
        _ = secondField.delegate?.control?(secondField, textView: NSTextView(), doCommandBy: #selector(NSResponder.cancelOperation(_:)))

        #expect(canvas.annotations.count == 1)
        #expect(canvas.subviews.compactMap { $0 as? NSTextField }.isEmpty)
    }

    @Test
    func textToolDragMovesExistingText() throws {
        let controller = EditorWindowController(image: testImage())
        let canvas = try canvas(of: controller)
        controller.window?.setContentSize(NSSize(width: 900, height: 650))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        canvas.addText("move", at: CGPoint(x: 0.2, y: 0.2))
        canvas.setTool(.text)
        let window = try #require(controller.window)
        let start = canvas.viewPoint(for: CGPoint(x: 0.2, y: 0.2))
        let downLocation = canvas.convert(CGPoint(x: start.x + 3, y: start.y + 3), to: nil)
        let endLocation = canvas.convert(canvas.viewPoint(for: CGPoint(x: 0.5, y: 0.5)), to: nil)
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: downLocation, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let drag = try #require(NSEvent.mouseEvent(with: .leftMouseDragged, location: endLocation, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let up = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: endLocation, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        canvas.mouseDown(with: down)
        canvas.mouseDragged(with: drag)
        canvas.mouseUp(with: up)

        #expect(abs(canvas.annotations[0].start.x - 0.5) < 0.02)
        #expect(abs(canvas.annotations[0].start.y - 0.5) < 0.02)
        #expect(canvas.annotations.count == 1)
        #expect(canvas.subviews.compactMap { $0 as? NSTextField }.isEmpty)
        canvas.undo()
        #expect(abs(canvas.annotations[0].start.x - 0.2) < 0.02)
        #expect(abs(canvas.annotations[0].start.y - 0.2) < 0.02)
    }

    @Test(arguments: [AnnotationTool.rectangle, .arrow, .line, .pen, .text])
    func moveToolDragsAnyAnnotation(tool: AnnotationTool) throws {
        let controller = EditorWindowController(image: testImage())
        let canvas = try canvas(of: controller)
        controller.window?.setContentSize(NSSize(width: 900, height: 650))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let window = try #require(controller.window)
        let start = CGPoint(x: 0.2, y: 0.2)
        let end = CGPoint(x: 0.4, y: 0.4)
        if tool == .text {
            canvas.addText("move", at: start)
        } else {
            canvas.setTool(tool)
            let downLocation = canvas.convert(canvas.viewPoint(for: start), to: nil)
            let endLocation = canvas.convert(canvas.viewPoint(for: end), to: nil)
            let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: downLocation, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            let drag = try #require(NSEvent.mouseEvent(with: .leftMouseDragged, location: endLocation, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            let up = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: endLocation, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            canvas.mouseDown(with: down)
            canvas.mouseDragged(with: drag)
            canvas.mouseUp(with: up)
        }
        let original = canvas.annotations[0]
        let hit = tool == .text ? CGPoint(x: start.x + 0.01, y: start.y + 0.01) : CGPoint(x: 0.3, y: 0.3)
        let destination = CGPoint(x: hit.x + 0.1, y: hit.y + 0.1)
        canvas.setTool(.move)
        let downLocation = canvas.convert(canvas.viewPoint(for: hit), to: nil)
        let endLocation = canvas.convert(canvas.viewPoint(for: destination), to: nil)
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: downLocation, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let drag = try #require(NSEvent.mouseEvent(with: .leftMouseDragged, location: endLocation, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let up = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: endLocation, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        canvas.mouseDown(with: down)
        canvas.mouseDragged(with: drag)
        canvas.mouseUp(with: up)

        let moved = canvas.annotations[0]
        #expect(abs(moved.start.x - original.start.x - 0.1) < 0.02)
        #expect(abs(moved.start.y - original.start.y - 0.1) < 0.02)
        #expect(abs(moved.end.x - original.end.x - 0.1) < 0.02)
        #expect(abs(moved.end.y - original.end.y - 0.1) < 0.02)
        if tool == .pen {
            #expect(moved.points.count == original.points.count)
            for (point, oldPoint) in zip(moved.points, original.points) {
                #expect(abs(point.x - oldPoint.x - 0.1) < 0.02)
                #expect(abs(point.y - oldPoint.y - 0.1) < 0.02)
            }
        }
        canvas.undo()
        #expect(canvas.annotations[0].start == original.start)
        #expect(canvas.annotations[0].end == original.end)
        #expect(canvas.annotations[0].points == original.points)
    }

    @Test
    func movingRectangleDoesNotSelectText() throws {
        let controller = EditorWindowController(image: testImage())
        let canvas = try canvas(of: controller)
        controller.window?.setContentSize(NSSize(width: 900, height: 650))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let window = try #require(controller.window)
        canvas.setTool(.rectangle)
        let start = canvas.convert(canvas.viewPoint(for: CGPoint(x: 0.2, y: 0.2)), to: nil)
        let end = canvas.convert(canvas.viewPoint(for: CGPoint(x: 0.4, y: 0.4)), to: nil)
        canvas.mouseDown(with: try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        canvas.mouseDragged(with: try #require(NSEvent.mouseEvent(with: .leftMouseDragged, location: end, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        canvas.mouseUp(with: try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: end, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))

        canvas.setTool(.move)
        let moveStart = canvas.convert(canvas.viewPoint(for: CGPoint(x: 0.3, y: 0.3)), to: nil)
        let moveEnd = canvas.convert(canvas.viewPoint(for: CGPoint(x: 0.5, y: 0.5)), to: nil)
        canvas.mouseDown(with: try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: moveStart, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        canvas.mouseDragged(with: try #require(NSEvent.mouseEvent(with: .leftMouseDragged, location: moveEnd, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        canvas.mouseUp(with: try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: moveEnd, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))

        #expect(canvas.selectedTextIndex == nil)
    }

    @Test
    func moveToolDragOnEmptyAreaDoesNotCreateAnnotation() throws {
        let controller = EditorWindowController(image: testImage())
        let canvas = try canvas(of: controller)
        controller.window?.setContentSize(NSSize(width: 900, height: 650))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let window = try #require(controller.window)
        canvas.setTool(.move)
        let start = canvas.convert(canvas.viewPoint(for: CGPoint(x: 0.1, y: 0.1)), to: nil)
        let end = canvas.convert(canvas.viewPoint(for: CGPoint(x: 0.3, y: 0.3)), to: nil)
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let drag = try #require(NSEvent.mouseEvent(with: .leftMouseDragged, location: end, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let up = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: end, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        canvas.mouseDown(with: down)
        canvas.mouseDragged(with: drag)
        canvas.mouseUp(with: up)

        #expect(canvas.annotations.isEmpty)
        #expect(!canvas.annotations.contains { $0.tool == .move })
    }

    @Test
    func cursorFollowsToolAndPosition() throws {
        let controller = EditorWindowController(image: testImage())
        let canvas = try canvas(of: controller)
        controller.window?.setContentSize(NSSize(width: 900, height: 650))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let inside = canvas.viewPoint(for: CGPoint(x: 0.5, y: 0.5))
        canvas.setTool(.pen)
        let pen = canvas.cursor(at: inside)
        canvas.setTool(.highlighter)
        let highlighter = canvas.cursor(at: inside)
        #expect(pen !== NSCursor.arrow)
        #expect(pen !== NSCursor.iBeam)
        #expect(pen !== NSCursor.crosshair)
        #expect(highlighter === NSCursor.crosshair)
        for tool in [AnnotationTool.highlighter, .line, .arrow, .rectangle, .ellipse, .pixelate, .ocr] {
            canvas.setTool(tool)
            #expect(canvas.cursor(at: inside) === NSCursor.crosshair)
        }

        canvas.setTool(.text)
        #expect(canvas.cursor(at: inside) === NSCursor.iBeam)
        canvas.addText("x", at: CGPoint(x: 0.2, y: 0.2))
        let point = canvas.viewPoint(for: CGPoint(x: 0.2, y: 0.2))
        #expect(canvas.cursor(at: CGPoint(x: point.x + 3, y: point.y + 3)) === NSCursor.openHand)
        canvas.setTool(.move)
        #expect(canvas.cursor(at: inside) === NSCursor.openHand)
        #expect(canvas.cursor(at: CGPoint(x: 10, y: 300)) === NSCursor.arrow)
    }

    @Test
    func penCursorHotspotIsOnGlyphTip() throws {
        let controller = EditorWindowController(image: testImage())
        let canvas = try canvas(of: controller)
        controller.window?.setContentSize(NSSize(width: 900, height: 650))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let point = canvas.viewPoint(for: CGPoint(x: 0.5, y: 0.5))

        canvas.setTool(.pen)
        let cursor = canvas.cursor(at: point)
        #expect(cursor.image.size == CGSize(width: 24, height: 24))
        #expect(cursor.hotSpot.y < 12)
        let representation = try #require(cursor.image.representations.compactMap { $0 as? NSBitmapImageRep }.first)
        let pixelX = Int(cursor.hotSpot.x * 2)
        let pixelY = Int(cursor.hotSpot.y * 2)
        #expect((representation.colorAt(x: pixelX, y: pixelY)?.alphaComponent ?? 0) > 0.5)
    }

    @Test(arguments: [false, true])
    func shortcutBadgesMatchToolAndActionKeys(drawMode: Bool) throws {
        let controller = EditorWindowController(image: testImage(), drawOn: drawMode ? CGRect(x: 0, y: 0, width: 900, height: 650) : nil)
        defer { controller.close() }
        let actions = (drawMode ? ["↩"] : []) + ["Z", "⇧Z", "C", "S", "W", "?"]
        #expect(controller.shortcutBadges.map(\.key) == AnnotationTool.allCases.map { $0.shortcut.uppercased() } + actions)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        for badge in controller.shortcutBadges.map(\.view) {
            badge.isHidden = false
            let content = try #require(controller.window?.contentView)
            let hit = content.hitTest(badge.convert(NSPoint(x: badge.bounds.midX, y: badge.bounds.midY), to: content.superview))
            #expect(hit is NSButton)
        }
    }

    @Test
    func holdingCommandShowsBadgesUntilAnotherKey() async throws {
        let controller = EditorWindowController(image: testImage())
        defer { controller.close() }
        controller.badgeDelay = .milliseconds(10)
        let window = try #require(controller.window)
        func key(_ type: NSEvent.EventType, _ flags: NSEvent.ModifierFlags, _ characters: String = "") throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: type == .keyDown ? 8 : 55))
        }

        controller.handleBadgeEvent(try key(.flagsChanged, .command))
        controller.handleBadgeEvent(try key(.keyDown, .command, "c"))
        try await Task.sleep(for: .milliseconds(100))
        #expect(!controller.badgesVisible)

        controller.handleBadgeEvent(try key(.flagsChanged, []))
        controller.handleBadgeEvent(try key(.flagsChanged, .command))
        for _ in 0..<200 where !controller.badgesVisible { try await Task.sleep(for: .milliseconds(10)) }
        #expect(controller.badgesVisible)

        controller.handleBadgeEvent(try key(.flagsChanged, []))
        #expect(!controller.badgesVisible)

        for extra: NSEvent.ModifierFlags in [.shift, .function] {
            controller.handleBadgeEvent(try key(.flagsChanged, []))
            controller.handleBadgeEvent(try key(.flagsChanged, [.command, extra]))
            if extra == .shift { controller.handleBadgeEvent(try key(.keyDown, [.command, .shift], "z")) }
            controller.handleBadgeEvent(try key(.flagsChanged, .command))
            try await Task.sleep(for: .milliseconds(100))
            #expect(!controller.badgesVisible)
        }
    }

    @Test
    func renderSkipsTextBeingEdited() throws {
        let controller = EditorWindowController(image: testImage())
        let canvas = try canvas(of: controller)
        controller.window?.setContentSize(NSSize(width: 900, height: 650))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let baseline = try #require(canvas.renderedPNGData())
        canvas.addText("edit me", at: CGPoint(x: 0.2, y: 0.2))
        canvas.setTool(.text)
        let window = try #require(controller.window)
        let location = canvas.convert(canvas.viewPoint(for: CGPoint(x: 0.2, y: 0.2)), to: nil).applying(CGAffineTransform(translationX: 4, y: 4))
        let click = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: location, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 2, pressure: 1))
        canvas.mouseDown(with: click)

        #expect(canvas.renderedPNGData() == baseline)
    }

    @Test
    func ocrDragReportsRegionWithoutAnnotationOrHistory() throws {
        let controller = EditorWindowController(image: testImage())
        let canvas = try canvas(of: controller)
        controller.window?.setContentSize(NSSize(width: 900, height: 650))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        canvas.addText("keep", at: CGPoint(x: 0.2, y: 0.2))
        let before = try #require(canvas.renderedPNGData())
        canvas.setTool(.ocr)
        var reported: CGRect?
        canvas.ocrHandler = { reported = $0 }
        let window = try #require(controller.window)
        let start = canvas.convert(canvas.viewPoint(for: CGPoint(x: 0.1, y: 0.1)), to: nil)
        let end = canvas.convert(canvas.viewPoint(for: CGPoint(x: 0.6, y: 0.7)), to: nil)
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let drag = try #require(NSEvent.mouseEvent(with: .leftMouseDragged, location: end, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let up = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: end, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        canvas.mouseDown(with: down)
        canvas.mouseDragged(with: drag)
        canvas.mouseUp(with: up)

        let region = try #require(reported)
        #expect(abs(region.origin.x - 0.1) < 0.02)
        #expect(abs(region.origin.y - 0.1) < 0.02)
        #expect(abs(region.width - 0.5) < 0.02)
        #expect(abs(region.height - 0.6) < 0.02)
        #expect(canvas.annotations.count == 1)
        #expect(canvas.ocrSelection != nil)
        #expect(canvas.renderedPNGData() == before)
        canvas.undo()
        #expect(canvas.annotations.isEmpty)
    }

    @Test
    func ocrRegionTreatsClickAsWholeImageAndStandardizesDrag() {
        let whole = EditorCanvas.ocrRegion(from: CGPoint(x: 0.4, y: 0.4), to: CGPoint(x: 0.4, y: 0.4))
        #expect(whole == CGRect(x: 0, y: 0, width: 1, height: 1))
        let thin = EditorCanvas.ocrRegion(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 0.5, y: 0.005))
        #expect(thin == CGRect(x: 0, y: 0, width: 1, height: 1))
        let region = EditorCanvas.ocrRegion(from: CGPoint(x: 0.6, y: 0.7), to: CGPoint(x: 0.1, y: 0.2))
        #expect(abs(region.origin.x - 0.1) < 0.0001)
        #expect(abs(region.origin.y - 0.2) < 0.0001)
        #expect(abs(region.width - 0.5) < 0.0001)
        #expect(abs(region.height - 0.5) < 0.0001)
    }

    @Test
    func ocrResultCopiesOnlyOnCopyButton() async throws {
        let (controller, pasteboard) = try await runOCR(result: .success("hello"))
        #expect(pasteboard.strings.isEmpty)
        #expect(pasteboard.writeCount == 0)
        #expect(controller.ocrResult?.text == "hello")
        #expect(controller.ocrResult?.canCopy == true)
        let result = try #require(controller.ocrResult)
        result.view.layoutSubtreeIfNeeded()
        let scroll = try #require(result.view.subviews.compactMap { $0 as? NSScrollView }.first)
        let textView = try #require(scroll.documentView as? NSTextView)
        #expect(textView.frame.width > 0)
        controller.ocrResult?.copyText()
        #expect(pasteboard.strings == ["hello"])
    }

    @Test
    func ocrEmptyResultShowsNoTextAndDisablesCopy() async throws {
        let (controller, pasteboard) = try await runOCR(result: .success("   "))
        #expect(controller.ocrResult?.text == "No text found")
        #expect(controller.ocrResult?.canCopy == false)
        controller.ocrResult?.copyText()
        #expect(pasteboard.strings.isEmpty)
    }

    @Test
    func ocrFailureShowsErrorWithoutCopy() async throws {
        let (controller, pasteboard) = try await runOCR(result: .failure(StubError()))
        #expect(controller.ocrResult?.text == "stub failure")
        #expect(controller.ocrResult?.canCopy == false)
        #expect(pasteboard.strings.isEmpty)
    }

    @Test
    func helpTogglesPopoverAndQuestionMarkOpensIt() throws {
        let controller = EditorWindowController(image: testImage())
        controller.toggleHelp()
        let help = try #require(controller.helpPopover?.contentViewController as? HelpViewController)
        let fitting = help.view.fittingSize
        #expect(help.preferredContentSize == fitting)
        controller.toggleHelp()
        #expect(controller.helpPopover == nil)

        let canvas = try canvas(of: controller)
        let window = try #require(controller.window)
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.shift], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "?", charactersIgnoringModifiers: "?", isARepeat: false, keyCode: 44))
        canvas.keyDown(with: event)
        #expect(controller.helpPopover != nil)

        let toolbar = try #require(window.contentView?.subviews.compactMap { $0 as? NSStackView }.first)
        #expect(toolbar.arrangedSubviews.compactMap { $0 as? NSButton }.contains { $0.bezelStyle == .helpButton })
    }

    @Test
    func helpPopoverExposesAccessibleDedicationLink() throws {
        let help = HelpViewController()
        help.loadViewIfNeeded()

        let row = try #require(help.view.subviews.compactMap { $0 as? NSStackView }.first { $0.arrangedSubviews.contains { ($0 as? NSButton)?.title == "Doménica Soria" } })
        let label = try #require(row.arrangedSubviews.first as? NSTextField)
        let link = try #require(row.arrangedSubviews.last as? NSButton)
        #expect(label.stringValue == "Dedicated to my beloved queen,")
        #expect(link.attributedTitle.attribute(.font, at: 0, effectiveRange: nil) as? NSFont == label.font)
        #expect(link.isEnabled)
        #expect(link.accessibilityLabel() == "Doménica Soria")
        #expect(link.accessibilityRole() == .link)
        #expect(HelpViewController.dedicationURL.absoluteString == "https://www.linkedin.com/in/dom%C3%A9nica-soria-40bb12184/")
    }

    @Test
    func toolbarTooltipsTrackHoverAndStayInsideWindow() throws {
        let controller = EditorWindowController(image: testImage())
        controller.window?.setContentSize(NSSize(width: 900, height: 650))
        let content = try #require(controller.window?.contentView)
        content.layoutSubtreeIfNeeded()
        let toolbar = try #require(content.subviews.compactMap { $0 as? NSStackView }.first)
        let controls = toolbar.arrangedSubviews.compactMap { $0 as? NSControl }
        #expect(controls.count == 20)
        #expect((controls.first as? NSButton)?.identifier?.rawValue == "move")
        let iconButtons = controls.compactMap { $0 as? NSButton }.dropLast()
        #expect(iconButtons.allSatisfy { $0 is HoverButton })
        #expect(iconButtons.allSatisfy { $0.imagePosition == .imageOnly && $0.image?.accessibilityDescription == $0.title })
        #expect(controls.allSatisfy { control in control.trackingAreas.contains { $0.owner === controller && $0.options.contains(.activeAlways) } })

        let help = try #require(controls.last)
        controller.showTooltip("Help", shortcut: "?", for: help)
        let tooltip = try #require(controller.tooltip)
        #expect(content.bounds.contains(tooltip.frame))
        #expect(tooltip.frame.maxY <= help.convert(help.bounds, to: content).minY)
    }

    @Test
    func colorDotsFollowColorWell() throws {
        let controller = EditorWindowController(image: testImage())
        let content = try #require(controller.window?.contentView)
        let toolbar = try #require(content.subviews.compactMap { $0 as? NSStackView }.first)
        let colorWell = try #require(toolbar.arrangedSubviews.compactMap { $0 as? NSColorWell }.first)
        let color = NSColor.systemBlue
        colorWell.color = color
        colorWell.sendAction(colorWell.action, to: colorWell.target)

        #expect(controller.colorDots.allSatisfy { $0.color == color })
    }

    @Test
    func textSizeControlsUseRenderScaleAndStoreImageSize() throws {
        let controller = EditorWindowController(image: testImage())
        let canvas = try canvas(of: controller)
        controller.window?.setContentSize(NSSize(width: 900, height: 650))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        canvas.setTextSize(40)
        canvas.setTool(.text)
        let window = try #require(controller.window)
        let location = canvas.convert(canvas.viewPoint(for: CGPoint(x: 0.2, y: 0.2)), to: nil)
        let event = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: location, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        canvas.mouseDown(with: event)
        let field = try #require(canvas.subviews.compactMap { $0 as? NSTextField }.first)

        #expect(field.font?.pointSize == canvas.textSize * canvas.renderScale)
        field.stringValue = "scaled"
        _ = field.delegate?.control?(field, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
        #expect(canvas.annotations.last?.fontSize == 40)
    }

    @Test
    func textClickSelectsAndSecondClickEdits() throws {
        let controller = EditorWindowController(image: testImage())
        let canvas = try canvas(of: controller)
        controller.window?.setContentSize(NSSize(width: 900, height: 650))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        canvas.addText("hello", at: CGPoint(x: 0.2, y: 0.2))
        canvas.setTool(.text)
        try click(canvas, at: CGPoint(x: 0.2, y: 0.2))
        #expect(canvas.selectedTextIndex == 0)
        #expect(canvas.subviews.compactMap { $0 as? NSTextField }.isEmpty)
        try click(canvas, at: CGPoint(x: 0.2, y: 0.2))
        #expect(canvas.subviews.compactMap { $0 as? NSTextField }.first?.stringValue == "hello")
    }

    @Test
    func dragOnSelectedTextMovesWithoutEditing() throws {
        let controller = EditorWindowController(image: testImage())
        let canvas = try canvas(of: controller)
        controller.window?.setContentSize(NSSize(width: 900, height: 650))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        canvas.addText("hello", at: CGPoint(x: 0.2, y: 0.2))
        canvas.setTool(.text)
        try click(canvas, at: CGPoint(x: 0.2, y: 0.2))
        let window = try #require(controller.window)
        let start = canvas.convert(canvas.viewPoint(for: CGPoint(x: 0.2, y: 0.2)), to: nil)
        let end = canvas.convert(canvas.viewPoint(for: CGPoint(x: 0.5, y: 0.5)), to: nil)
        canvas.mouseDown(with: try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        canvas.mouseDragged(with: try #require(NSEvent.mouseEvent(with: .leftMouseDragged, location: end, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        canvas.mouseUp(with: try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: end, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        #expect(abs(canvas.annotations[0].start.x - 0.5) < 0.02)
        #expect(canvas.subviews.compactMap { $0 as? NSTextField }.isEmpty)
    }

    @Test
    func doubleClickEditsText() throws {
        let controller = EditorWindowController(image: testImage())
        let canvas = try canvas(of: controller)
        controller.window?.setContentSize(NSSize(width: 900, height: 650))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        canvas.addText("hello", at: CGPoint(x: 0.2, y: 0.2))
        canvas.setTool(.text)
        try click(canvas, at: CGPoint(x: 0.2, y: 0.2), clickCount: 2)
        #expect(canvas.subviews.compactMap { $0 as? NSTextField }.first?.stringValue == "hello")
    }

    @Test
    func editingTextReplacesAndUndoRestores() throws {
        let controller = EditorWindowController(image: testImage())
        let canvas = try canvas(of: controller)
        controller.window?.setContentSize(NSSize(width: 900, height: 650))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        canvas.addText("old", at: CGPoint(x: 0.2, y: 0.2))
        canvas.setTool(.text)
        try click(canvas, at: CGPoint(x: 0.2, y: 0.2), clickCount: 2)
        let field = try #require(canvas.subviews.compactMap { $0 as? NSTextField }.first)
        field.stringValue = "new"
        _ = field.delegate?.control?(field, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
        #expect(canvas.annotations[0].text == "new")
        canvas.undo()
        #expect(canvas.annotations[0].text == "old")
    }

    @Test
    func editingEmptyTextRemovesAndUndoRestores() throws {
        let controller = EditorWindowController(image: testImage())
        let canvas = try canvas(of: controller)
        controller.window?.setContentSize(NSSize(width: 900, height: 650))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        canvas.addText("old", at: CGPoint(x: 0.2, y: 0.2))
        canvas.setTool(.text)
        try click(canvas, at: CGPoint(x: 0.2, y: 0.2), clickCount: 2)
        let field = try #require(canvas.subviews.compactMap { $0 as? NSTextField }.first)
        field.stringValue = ""
        _ = field.delegate?.control?(field, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
        #expect(canvas.annotations.isEmpty)
        canvas.undo()
        #expect(canvas.annotations[0].text == "old")
    }

    @Test
    func selectedTextSizeChangeUpdatesAnnotation() throws {
        let controller = EditorWindowController(image: testImage())
        let canvas = try canvas(of: controller)
        controller.window?.setContentSize(NSSize(width: 900, height: 650))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        canvas.addText("hello", at: CGPoint(x: 0.2, y: 0.2))
        canvas.setTool(.text)
        try click(canvas, at: CGPoint(x: 0.2, y: 0.2))
        let toolbar = try #require(controller.window?.contentView?.subviews.compactMap { $0 as? NSStackView }.first)
        let sizeField = try #require(toolbar.arrangedSubviews.compactMap { $0 as? NSTextField }.first { $0.formatter != nil })
        sizeField.doubleValue = 44
        sizeField.sendAction(sizeField.action, to: sizeField.target)
        #expect(canvas.annotations[0].fontSize == 44)
    }

    @Test
    func colorWellUsesMinimalStyle() throws {
        let controller = EditorWindowController(image: testImage())
        let toolbar = try #require(controller.window?.contentView?.subviews.compactMap { $0 as? NSStackView }.first)
        let colorWell = try #require(toolbar.arrangedSubviews.compactMap { $0 as? NSColorWell }.first)
        #expect(colorWell.colorWellStyle == .minimal)
    }

    @Test
    func escapeClosesDrawModeButNotEditorWindow() throws {
        let editor = EditorWindowController(image: testImage())
        editor.showWindow(nil)
        try press(keyCode: 53, characters: "\u{1b}", in: editor)
        #expect(editor.window?.isVisible == true)
        editor.window?.close()

        let draw = EditorWindowController(image: testImage(), drawOn: CGRect(x: 0, y: 0, width: 100, height: 100))
        var didClose = false
        draw.onClose = { _ in didClose = true }
        draw.showWindow(nil)
        #expect(draw.isDrawMode)
        #expect(draw.window?.canBecomeKey == true)
        #expect(draw.window?.styleMask.contains(.titled) == false)
        try press(keyCode: 53, characters: "\u{1b}", in: draw)
        #expect(draw.window?.isVisible == false)
        #expect(didClose)
    }

    @Test
    func editorStartsWithPassedAnnotations() throws {
        let source = EditorCanvas(image: testImage())
        source.addText("kept", at: CGPoint(x: 0.3, y: 0.3))

        let controller = EditorWindowController(image: testImage(), annotations: source.annotations)

        #expect(try canvas(of: controller).annotations.map(\.text) == ["kept"])
    }

    @Test
    func enterInDrawModeCopiesOpensEditorAndCloses() throws {
        let pasteboard = RecordingPasteboard()
        let draw = EditorWindowController(image: testImage(), pasteboard: pasteboard, drawOn: CGRect(x: 0, y: 0, width: 100, height: 100))
        var opened: [Annotation]?
        draw.onOpenInEditor = { _, annotations, _ in opened = annotations }
        draw.showWindow(nil)
        try canvas(of: draw).addText("note", at: CGPoint(x: 0.5, y: 0.5))

        try press(keyCode: 36, characters: "\r", in: draw)

        #expect(opened?.map(\.text) == ["note"])
        #expect(pasteboard.writeCount == 1)
        #expect(draw.window?.isVisible == false)
    }

    @Test
    func drawModeToolbarSitsBelowNotch() throws {
        for screen in NSScreen.screens {
            let draw = EditorWindowController(image: testImage(), drawOn: screen.frame)
            let contentView = try #require(draw.window?.contentView)
            contentView.layoutSubtreeIfNeeded()
            let bar = try #require(contentView.subviews.first { $0 is NSVisualEffectView })
            #expect(bar.frame.maxY <= contentView.bounds.height - screen.safeAreaInsets.top - 12)
        }
    }

    @Test
    func drawModeToolbarDragsByGripAndBackground() throws {
        let draw = EditorWindowController(image: testImage(), drawOn: CGRect(x: 0, y: 0, width: 1600, height: 1000))
        let bar = try toolbarBar(of: draw)
        let stack = try #require(bar.subviews.first as? NSStackView)
        let grip = try #require(stack.arrangedSubviews.first as? GripView)
        let spacer = try #require(stack.arrangedSubviews.first { type(of: $0) == NSView.self })
        for handle in [grip, spacer] {
            let start = bar.frame.origin
            try drag(in: draw, from: handle.convert(CGPoint(x: handle.bounds.midX, y: handle.bounds.midY), to: nil), by: CGVector(dx: 40, dy: -30))
            #expect(bar.frame.origin == CGPoint(x: start.x + 40, y: start.y - 30))
        }
        let tool = try #require(buttons(in: bar).first { $0.identifier?.rawValue == AnnotationTool.pen.rawValue })
        let center = tool.convert(CGPoint(x: tool.bounds.midX, y: tool.bounds.midY), to: nil)
        #expect(draw.window?.contentView?.hitTest(center) === tool)
    }

    @Test
    func drawModeToolbarDragStaysOnScreenBelowNotch() throws {
        let draw = EditorWindowController(image: testImage(), drawOn: CGRect(x: 0, y: 0, width: 1600, height: 1000))
        let bar = try toolbarBar(of: draw)
        bar.topInset = 32
        let bounds = try #require(draw.window?.contentView?.bounds)
        for delta in [CGVector(dx: -5000, dy: 0), CGVector(dx: 5000, dy: 0), CGVector(dx: 0, dy: 5000), CGVector(dx: 0, dy: -5000)] {
            let grip = try #require((bar.subviews.first as? NSStackView)?.arrangedSubviews.first)
            try drag(in: draw, from: grip.convert(CGPoint(x: grip.bounds.midX, y: grip.bounds.midY), to: nil), by: delta)
            #expect(bar.frame.minX >= 0 && bar.frame.maxX <= bounds.maxX && bar.frame.minY >= 0)
            #expect(bar.frame.maxY <= bounds.maxY - 32)
        }
    }

    @Test
    func drawModeToolbarShowsOpenHandThenClosedHandWhileDragging() throws {
        let draw = EditorWindowController(image: testImage(), drawOn: CGRect(x: 0, y: 0, width: 1600, height: 1000))
        let bar = try toolbarBar(of: draw)
        let window = try #require(draw.window)
        let event = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: CGPoint(x: bar.frame.minX + 4, y: bar.frame.midY), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        #expect(bar.cursor == .openHand)
        bar.mouseDown(with: event)
        #expect(bar.cursor == .closedHand)
        bar.mouseUp(with: event)
        #expect(bar.cursor == .openHand)
    }

    @Test
    func drawModeDiscardButtonExitsWithoutConfirmation() throws {
        var confirmations = 0
        let draw = EditorWindowController(image: testImage(), drawOn: CGRect(x: 0, y: 0, width: 100, height: 100), confirmDiscard: { _, _ in confirmations += 1 })
        draw.showWindow(nil)
        try canvas(of: draw).addText("note", at: CGPoint(x: 0.5, y: 0.5))
        let discard = try #require(buttons(in: draw.window?.contentView).first { $0.title == "Discard" })

        discard.performClick(nil)

        #expect(draw.window?.isVisible == false)
        #expect(confirmations == 0)
    }

    @Test
    func drawModeOpenInEditorButtonMatchesEnter() throws {
        let draw = EditorWindowController(image: testImage(), drawOn: CGRect(x: 0, y: 0, width: 100, height: 100))
        var opened = false
        draw.onOpenInEditor = { _, _, _ in opened = true }
        draw.showWindow(nil)
        #expect(!buttons(in: EditorWindowController(image: testImage()).window?.contentView).contains { $0.title == "Open in editor" })
        let open = try #require(buttons(in: draw.window?.contentView).first { $0.title == "Open in editor" })

        open.performClick(nil)

        #expect(opened)
        #expect(draw.window?.isVisible == false)
    }

    @Test
    func autoCopyCopiesAfterEachCompletedEditOnlyWhenEnabled() throws {
        let pasteboard = RecordingPasteboard()
        var enabled = false
        let controller = EditorWindowController(image: testImage(), pasteboard: pasteboard, autoCopy: { enabled })
        let canvas = try canvas(of: controller)

        canvas.addText("off", at: CGPoint(x: 0.2, y: 0.2))
        #expect(pasteboard.writeCount == 0)

        enabled = true
        canvas.addText("on", at: CGPoint(x: 0.4, y: 0.4))
        canvas.undo()
        canvas.redo()
        canvas.removeAnnotation(at: 0)
        #expect(pasteboard.writeCount == 4)
    }

    @Test
    func drawModeNeverAutoCopies() throws {
        let pasteboard = RecordingPasteboard()
        let draw = EditorWindowController(image: testImage(), pasteboard: pasteboard, drawOn: CGRect(x: 0, y: 0, width: 100, height: 100), autoCopy: { true })

        try canvas(of: draw).addText("note", at: CGPoint(x: 0.5, y: 0.5))

        #expect(pasteboard.writeCount == 0)
    }

    @Test
    func loadSwapsImageAndResetsEditState() {
        let canvas = EditorCanvas(image: testImage())
        canvas.addText("old", at: CGPoint(x: 0.5, y: 0.5))
        let other = testImage()

        canvas.load(image: other, annotations: [])

        #expect(canvas.image === other)
        #expect(canvas.annotations.isEmpty)
        #expect(!canvas.isModified)
        canvas.undo()
        #expect(canvas.annotations.isEmpty)
    }

    @Test
    func switchingEntriesKeepsAnnotationsEditableAndRendersHistory() throws {
        let (session, ids, directory) = try historySession(count: 2)
        defer { try? FileManager.default.removeItem(at: directory) }
        let controller = EditorWindowController(image: testImage(), pasteboard: RecordingPasteboard(), session: session)
        controller.historyID = ids[0]
        controller.historyRevision = session.history.contents(of: ids[0])
        AppDelegate.trackHistory(controller, in: session.history)
        let canvas = try canvas(of: controller)
        let url = try #require(session.history.entries().first { $0.id == ids[0] }).url
        let original = try Data(contentsOf: url)
        canvas.addText("note", at: CGPoint(x: 0.5, y: 0.5))

        controller.showEntry(ids[1])
        #expect(canvas.annotations.isEmpty)
        #expect(try Data(contentsOf: url) != original)

        controller.showEntry(ids[0])
        #expect(canvas.annotations.map(\.text) == ["note"])
        canvas.updateText(at: 0, text: "edited")
        #expect(canvas.annotations.map(\.text) == ["edited"])
    }

    @Test
    func arrowKeysStepThroughHistoryAndClampAtEnds() throws {
        let (session, ids, directory) = try historySession(count: 3)
        defer { try? FileManager.default.removeItem(at: directory) }
        let controller = EditorWindowController(image: testImage(), pasteboard: RecordingPasteboard(), session: session)
        controller.historyID = ids[0]
        controller.historyRevision = session.history.contents(of: ids[0])

        try press(keyCode: 125, characters: "\u{F701}", in: controller)
        try press(keyCode: 125, characters: "\u{F701}", in: controller)
        #expect(controller.historyID == ids[2])
        try press(keyCode: 125, characters: "\u{F701}", in: controller)
        #expect(controller.historyID == ids[2])
        try press(keyCode: 126, characters: "\u{F700}", in: controller)
        try press(keyCode: 126, characters: "\u{F700}", in: controller)
        #expect(controller.historyID == ids[0])
        try press(keyCode: 126, characters: "\u{F700}", in: controller)
        #expect(controller.historyID == ids[0])
        try press(keyCode: 123, characters: "\u{F702}", in: controller)
        try press(keyCode: 33, characters: "[", modifiers: .command, in: controller)
        #expect(controller.historyID == ids[0])
    }

    @Test
    func arrowKeysIgnoredWhileTyping() throws {
        let (session, ids, directory) = try historySession(count: 2)
        defer { try? FileManager.default.removeItem(at: directory) }
        let controller = EditorWindowController(image: testImage(), pasteboard: RecordingPasteboard(), session: session)
        controller.historyID = ids[0]
        controller.historyRevision = session.history.contents(of: ids[0])
        controller.window?.setContentSize(NSSize(width: 900, height: 650))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let canvas = try canvas(of: controller)
        canvas.setTool(.text)
        try click(canvas, at: CGPoint(x: 0.2, y: 0.2))
        #expect(!canvas.subviews.compactMap { $0 as? NSTextField }.isEmpty)

        try press(keyCode: 125, characters: "\u{F701}", in: controller)

        #expect(controller.historyID == ids[0])
        #expect(!canvas.subviews.compactMap { $0 as? NSTextField }.isEmpty)
    }

    @Test
    func historyPanelListsEntriesAndRefreshesOnNewCapture() throws {
        let (session, ids, directory) = try historySession(count: 2)
        let suite = "SnipzyPanel-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suite)
        }
        let controller = EditorWindowController(image: testImage(), pasteboard: RecordingPasteboard(), session: session, defaults: defaults)
        controller.historyID = ids[1]
        controller.historyRevision = session.history.contents(of: ids[1])
        let panel = try #require(controller.historyPanel)
        #expect(panel.isHidden)
        controller.toggleHistoryPanel()
        #expect(defaults.bool(forKey: EditorWindowController.historyPanelKey))
        func rows() -> [NSButton] { buttons(in: panel.documentView).filter { !($0 is GhostButton) } }
        func arrow(_ title: String) throws -> NSButton { try #require(buttons(in: controller.window?.contentView).first { $0 is GhostButton && $0.title == title }) }
        #expect(!panel.isHidden)
        #expect(rows().map { $0.identifier?.rawValue } == ids)
        #expect(rows().map { $0.accessibilityValue() as? String } == [nil, "Current"])

        let png = try #require(EditorCanvas(image: testImage()).renderedPNGData())
        let newID = try #require(session.history.add(png))
        #expect(rows().first?.identifier?.rawValue == newID)

        #expect(try arrow("Newer capture").isHidden == false)
        #expect(try arrow("Older capture").isHidden)
        rows()[1].performClick(nil)
        #expect(controller.historyID == ids[0])
        try arrow("Older capture").performClick(nil)
        #expect(controller.historyID == ids[1])
        try arrow("Newer capture").performClick(nil)
        #expect(controller.historyID == ids[0])

        controller.toggleHistoryPanel()
        #expect(panel.isHidden)
        #expect(try arrow("Older capture").isHidden == false)
        #expect(!defaults.bool(forKey: EditorWindowController.historyPanelKey))
    }

    @Test
    func canvasArrowsFloatOverImageWithoutRenderingOrBlockingClicks() throws {
        let (session, ids, directory) = try historySession(count: 3)
        defer { try? FileManager.default.removeItem(at: directory) }
        let controller = EditorWindowController(image: testImage(), pasteboard: RecordingPasteboard(), session: session)
        controller.historyID = ids[1]
        controller.historyRevision = session.history.contents(of: ids[1])
        controller.window?.setContentSize(NSSize(width: 900, height: 650))
        let contentView = try #require(controller.window?.contentView)
        contentView.layoutSubtreeIfNeeded()
        let canvas = try canvas(of: controller)
        let arrows = buttons(in: contentView).compactMap { $0 as? GhostButton }
        let baseline = try #require(EditorCanvas(image: testImage()).renderedPNGData())

        #expect(arrows.count == 2)
        for arrow in arrows {
            #expect(canvas.frame.contains(arrow.frame))
            #expect(abs(arrow.frame.midX - canvas.frame.midX) < 1)
            #expect(arrow.alphaValue == GhostButton.idleAlpha)
            #expect(contentView.hitTest(CGPoint(x: arrow.frame.midX, y: arrow.frame.midY)) === arrow)
        }
        #expect(contentView.hitTest(CGPoint(x: canvas.frame.midX, y: canvas.frame.midY)) === canvas)
        #expect(canvas.renderedPNGData() == baseline)
    }

    @Test
    func trashDeletesEntryAndMovesCurrentToOlderElseNewerElseDetaches() throws {
        let (session, ids, directory) = try historySession(count: 4)
        let suite = "SnipzyPanel-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suite)
        }
        let controller = EditorWindowController(image: testImage(), pasteboard: RecordingPasteboard(), session: session, defaults: defaults)
        controller.historyID = ids[1]
        controller.historyRevision = session.history.contents(of: ids[1])
        AppDelegate.trackHistory(controller, in: session.history)
        controller.toggleHistoryPanel()
        let panel = try #require(controller.historyPanel)
        func trash(_ id: String) throws -> NSButton {
            try #require(buttons(in: panel.documentView).first { $0 is GhostButton && $0.identifier?.rawValue == id })
        }
        try canvas(of: controller).addText("note", at: CGPoint(x: 0.5, y: 0.5))
        try canvas(of: controller).commandHandler?(.copy)

        controller.window?.setContentSize(NSSize(width: 900, height: 650))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let trashes = try ids.map(trash)
        #expect(trashes.allSatisfy { $0.alphaValue == 0 })
        #expect(Set(trashes.map { $0.convert($0.bounds, to: panel).maxX }).count == 1)
        for trash in trashes {
            let row = try #require(trash.superview)
            let top = row.isFlipped ? trash.frame.minY : row.bounds.maxY - trash.frame.maxY
            #expect(top == 6)
            #expect(row.bounds.maxX - trash.frame.maxX == 6)
        }

        try trash(ids[1]).performClick(nil)
        #expect(controller.historyID == ids[2])
        #expect(session.state(for: ids[1]) == nil)

        try trash(ids[3]).performClick(nil)
        #expect(controller.historyID == ids[2])
        #expect(session.history.entries().map(\.id) == [ids[0], ids[2]])

        try trash(ids[2]).performClick(nil)
        #expect(controller.historyID == ids[0])

        try trash(ids[0]).performClick(nil)
        #expect(session.history.entries().isEmpty)
        #expect(controller.historyID == nil)
        #expect(try canvas(of: controller).image.size.width > 0)
    }

    @Test
    func panelVisibilityRestoresFromDefaults() throws {
        let (session, _, directory) = try historySession(count: 1)
        let suite = "SnipzyPanel-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suite)
        }
        defaults.set(true, forKey: EditorWindowController.historyPanelKey)

        let controller = EditorWindowController(image: testImage(), session: session, defaults: defaults)

        #expect(controller.historyPanel?.isHidden == false)
    }

    @Test
    func copyKeepsSessionInSyncWithoutSwitching() throws {
        let (session, ids, directory) = try historySession(count: 1)
        defer { try? FileManager.default.removeItem(at: directory) }
        let controller = EditorWindowController(image: testImage(), pasteboard: RecordingPasteboard(), session: session)
        controller.historyID = ids[0]
        controller.historyRevision = session.history.contents(of: ids[0])
        AppDelegate.trackHistory(controller, in: session.history)
        try canvas(of: controller).addText("note", at: CGPoint(x: 0.5, y: 0.5))

        try canvas(of: controller).commandHandler?(.copy)

        #expect(session.state(for: ids[0])?.annotations.map(\.text) == ["note"])
    }

    @Test
    func reopenAfterSwitchAndCopyRestoresLatestEdits() throws {
        let (session, ids, directory) = try historySession(count: 2)
        defer { try? FileManager.default.removeItem(at: directory) }
        let controller = EditorWindowController(image: testImage(), pasteboard: RecordingPasteboard(), session: session)
        controller.historyID = ids[0]
        controller.historyRevision = session.history.contents(of: ids[0])
        AppDelegate.trackHistory(controller, in: session.history)
        let canvas = try canvas(of: controller)
        canvas.addText("note", at: CGPoint(x: 0.5, y: 0.5))
        controller.showEntry(ids[1])
        controller.showEntry(ids[0])
        canvas.updateText(at: 0, text: "edited")
        canvas.commandHandler?(.copy)

        #expect(session.state(for: ids[0])?.annotations.map(\.text) == ["edited"])
    }

    @Test
    func uncopiedEditsAreNotKeptInSession() throws {
        let (session, ids, directory) = try historySession(count: 2)
        defer { try? FileManager.default.removeItem(at: directory) }
        let controller = EditorWindowController(image: testImage(), pasteboard: RecordingPasteboard(), session: session, autoCopy: { false })
        controller.historyID = ids[0]
        controller.historyRevision = session.history.contents(of: ids[0])
        AppDelegate.trackHistory(controller, in: session.history)
        try canvas(of: controller).addText("draft", at: CGPoint(x: 0.5, y: 0.5))

        #expect(session.state(for: ids[0])?.annotations.isEmpty == true)
    }

    @Test
    func historyControlsOnlyWithSession() throws {
        let (session, _, directory) = try historySession(count: 1)
        defer { try? FileManager.default.removeItem(at: directory) }
        let plain = EditorWindowController(image: testImage())
        let draw = EditorWindowController(image: testImage(), session: session, drawOn: CGRect(x: 0, y: 0, width: 100, height: 100))

        #expect(plain.historyPanel == nil)
        #expect(draw.historyPanel == nil)
        #expect(!buttons(in: plain.window?.contentView).contains { $0.accessibilityHelp() == "History" })
    }

    /// Entries newest first, matching `CaptureHistory.entries()` order.
    private func historySession(count: Int) throws -> (HistorySession, [String], URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let history = CaptureHistory(directory: directory)
        let png = try #require(EditorCanvas(image: testImage()).renderedPNGData())
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let ids = try (0..<count).map { try #require(history.add(png, date: date.addingTimeInterval(Double($0)))) }
        return (HistorySession(history: history), ids.reversed(), directory)
    }

    private func buttons(in view: NSView?) -> [NSButton] {
        guard let view else { return [] }
        return ((view as? NSButton).map { [$0] } ?? []) + view.subviews.flatMap { buttons(in: $0) }
    }

    private func press(keyCode: UInt16, characters: String, modifiers: NSEvent.ModifierFlags = [], in controller: EditorWindowController) throws {
        let window = try #require(controller.window)
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode))
        try canvas(of: controller).keyDown(with: event)
    }

    private func toolbarBar(of controller: EditorWindowController) throws -> DraggableBar {
        let contentView = try #require(controller.window?.contentView)
        contentView.layoutSubtreeIfNeeded()
        return try #require(contentView.subviews.compactMap { $0 as? DraggableBar }.first)
    }

    private func drag(in controller: EditorWindowController, from location: CGPoint, by delta: CGVector) throws {
        let window = try #require(controller.window)
        let end = CGPoint(x: location.x + delta.dx, y: location.y + delta.dy)
        let target = try #require(window.contentView?.hitTest(location))
        func event(_ type: NSEvent.EventType, _ point: CGPoint) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        target.mouseDown(with: try event(.leftMouseDown, location))
        target.mouseDragged(with: try event(.leftMouseDragged, end))
        target.mouseUp(with: try event(.leftMouseUp, end))
        window.contentView?.layoutSubtreeIfNeeded()
    }

    private func canvas(of controller: EditorWindowController) throws -> EditorCanvas {
        try #require(controller.window?.contentView?.subviews.compactMap { $0 as? EditorCanvas }.first)
    }

    private func click(_ canvas: EditorCanvas, at normalized: CGPoint, clickCount: Int = 1) throws {
        let window = try #require(canvas.window)
        let location = canvas.convert(canvas.viewPoint(for: normalized), to: nil)
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: location, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clickCount, pressure: 1))
        let up = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: location, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clickCount, pressure: 1))
        canvas.mouseDown(with: down)
        canvas.mouseUp(with: up)
    }

    private func runOCR(result: Result<String, StubError>) async throws -> (EditorWindowController, RecordingPasteboard) {
        let pasteboard = RecordingPasteboard()
        let controller = EditorWindowController(image: testImage(), pasteboard: pasteboard, recognizer: StubRecognizer(result: result))
        let canvas = try canvas(of: controller)
        canvas.ocrHandler?(CGRect(x: 0, y: 0, width: 1, height: 1))
        await controller.ocrTask?.value
        return (controller, pasteboard)
    }

    private func testImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 100, height: 100))
        image.lockFocus()
        NSColor.white.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 100, height: 100)).fill()
        image.unlockFocus()
        return image
    }
}

private struct StubRecognizer: TextRecognizing {
    let result: Result<String, StubError>

    func recognizeText(in image: CGImage, region: CGRect) async throws -> String {
        try result.get()
    }
}

private struct StubError: LocalizedError, Sendable {
    var errorDescription: String? { "stub failure" }
}

private final class RecordingPasteboard: ImagePasting {
    var writeCount = 0
    var strings: [String] = []
    var pngData = Data()
    var tiffData = Data()

    @discardableResult
    func write(string: String) -> Bool {
        strings.append(string)
        return true
    }

    @discardableResult
    func write(pngData: Data, tiffData: Data) -> Bool {
        writeCount += 1
        self.pngData = pngData
        self.tiffData = tiffData
        return true
    }
}
