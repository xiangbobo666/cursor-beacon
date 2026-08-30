import AppKit

enum CursorActivator {
    static let bundleIDs = [
        "com.todesktop.230313mzl4w4u92",
        "com.cursor.Cursor",
    ]

    @discardableResult
    static func activate(workspaceHint: String? = nil) -> Bool {
        let brought = bringAppForward()
        if let hint = workspaceHint, !hint.isEmpty {
            raiseWindow(containing: hint)
        }
        return brought
    }

    @discardableResult
    static func bringAppForward() -> Bool {
        let running = NSWorkspace.shared.runningApplications
        if let match = running.first(where: { app in
            guard let id = app.bundleIdentifier else { return false }
            return bundleIDs.contains(id)
        }) {
            return match.activate()
        }
        if let match = running.first(where: { $0.localizedName == "Cursor" }) {
            return match.activate()
        }
        for id in bundleIDs {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                return true
            }
        }
        return false
    }

    /// Best-effort: raise a Cursor window whose title contains the workspace folder name.
    /// Needs Accessibility permission for System Events; otherwise Cursor just comes to the front.
    static func raiseWindow(containing hint: String) {
        let escaped = hint
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let source = """
        tell application "System Events"
          if not (exists process "Cursor") then return
          tell process "Cursor"
            set frontmost to true
            repeat with w in windows
              try
                if (name of w as text) contains "\(escaped)" then
                  perform action "AXRaise" of w
                  return
                end if
              end try
            end repeat
          end tell
        end tell
        """
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
    }
}
