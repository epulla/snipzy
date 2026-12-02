import AppKit
import Testing
@testable import Snipzy

@MainActor @Suite
struct AppDelegateTests {
    @Test
    func editMenuActionsUseResponderChain() {
        let editMenu = AppDelegate.makeMainMenu().items[1].submenu!
        let actions: [Selector] = [#selector(NSText.copy(_:)), #selector(NSText.paste(_:)), #selector(NSText.selectAll(_:)), Selector(("undo:")), Selector(("redo:"))]

        for action in actions {
            let item = editMenu.items.first { $0.action == action }
            #expect(item != nil)
            #expect(item?.target == nil)
        }
    }

    @Test
    func externalReplaceDetachesEditorsAndForgetsSessionState() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let history = CaptureHistory(directory: directory)
        let session = HistorySession(history: history)
        let image = NSImage(size: NSSize(width: 10, height: 10))
        let id = try #require(history.add(Data([1])))
        let other = try #require(history.add(Data([2])))
        let canvas = EditorCanvas(image: image)
        canvas.addText("old", at: CGPoint(x: 0.5, y: 0.5))
        session.store(id, image: image, annotations: canvas.annotations)
        let stale = EditorWindowController(image: image, session: session)
        stale.historyID = id
        let unrelated = EditorWindowController(image: image, session: session)
        unrelated.historyID = other

        AppDelegate.detach(id, from: [stale, unrelated], session: session)

        #expect(stale.historyID == nil)
        #expect(unrelated.historyID == other)
        #expect(session.state(for: id)?.annotations.isEmpty != false)
    }

    @Test
    func newCaptureReplacesOnlyUnannotatedEditors() {
        let image = NSImage(size: NSSize(width: 10, height: 10))
        let canvas = EditorCanvas(image: image)
        canvas.addText("keep", at: CGPoint(x: 0.5, y: 0.5))
        let plain = EditorWindowController(image: image)
        let annotated = EditorWindowController(image: image, annotations: canvas.annotations)
        let drawMode = EditorWindowController(image: image, drawOn: CGRect(x: 0, y: 0, width: 10, height: 10))

        #expect(AppDelegate.staleEditors([plain, annotated, drawMode]) == [plain])
    }

    @Test
    func newContentReusesNewestRegularEditor() {
        let image = NSImage(size: NSSize(width: 10, height: 10))
        let canvas = EditorCanvas(image: image)
        canvas.addText("keep", at: CGPoint(x: 0.5, y: 0.5))
        let annotated = EditorWindowController(image: image, annotations: canvas.annotations)
        let drawMode = EditorWindowController(image: image, drawOn: CGRect(x: 0, y: 0, width: 10, height: 10))

        #expect(AppDelegate.reusableEditor([annotated, drawMode]) === annotated)
        #expect(AppDelegate.reusableEditor([drawMode]) == nil)
    }
}
