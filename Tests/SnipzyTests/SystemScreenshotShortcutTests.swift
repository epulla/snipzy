import Testing
@testable import Snipzy

@Suite
struct SystemScreenshotShortcutTests {
    @Test
    func missingEntriesCountAsEnabled() {
        #expect(SystemScreenshotShortcut.isEnabled(in: nil))
        #expect(SystemScreenshotShortcut.isEnabled(in: ["30": ["enabled": false]]))
    }

    @Test
    func enabledEntryCountsAsEnabled() {
        #expect(SystemScreenshotShortcut.isEnabled(in: ["30": ["enabled": false], "31": ["enabled": true]]))
    }

    @Test
    func disabledKeepsOtherHotKeysAndTurnsBothOff() {
        let hotKeys = SystemScreenshotShortcut.disabled(["64": ["enabled": true], "30": ["enabled": true]])

        #expect(!SystemScreenshotShortcut.isEnabled(in: hotKeys))
        #expect((hotKeys["64"] as? [String: Any])?["enabled"] as? Bool == true)
    }
}
