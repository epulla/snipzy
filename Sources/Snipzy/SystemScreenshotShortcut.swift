import Foundation

/// macOS's own Cmd-Shift-4 screenshot shortcuts race Snipzy's hotkey, and macOS updates can turn them back on.
enum SystemScreenshotShortcut {
    private static var domain: CFString { "com.apple.symbolichotkeys" as CFString }
    private static var key: CFString { "AppleSymbolicHotKeys" as CFString }
    /// Symbolic hotkey IDs for Cmd-Shift-4 (save area) and Ctrl-Cmd-Shift-4 (copy area), with their default modifier masks.
    private static let modifiersByID = ["30": 1_179_648, "31": 1_441_792]

    /// A missing entry means macOS uses its default, which is on.
    static func isEnabled(in hotKeys: [String: Any]?) -> Bool {
        modifiersByID.keys.contains { id in
            ((hotKeys?[id] as? [String: Any])?["enabled"] as? Bool) ?? true
        }
    }

    static func isEnabled() -> Bool {
        isEnabled(in: current())
    }

    static func disabled(_ hotKeys: [String: Any]?) -> [String: Any] {
        var hotKeys = hotKeys ?? [:]
        for (id, modifiers) in modifiersByID {
            hotKeys[id] = ["enabled": false, "value": ["parameters": [52, 21, modifiers], "type": "standard"]]
        }
        return hotKeys
    }

    static func disable() {
        CFPreferencesSetAppValue(key, disabled(current()) as CFDictionary, domain)
        CFPreferencesAppSynchronize(domain)
        // Makes the change take effect without logging out.
        let activate = Process()
        activate.executableURL = URL(fileURLWithPath: "/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings")
        activate.arguments = ["-u"]
        guard (try? activate.run()) != nil else { return }
        activate.waitUntilExit()
    }

    private static func current() -> [String: Any]? {
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyAppValue(key, domain) as? [String: Any]
    }
}
