import AppKit
import Foundation

/// Removes Whisky Claude's own settings registrations and private helper.
/// Shared event files, logs, and ambiguous legacy hooks are left alone.
enum Uninstaller {

    /// Presents an NSAlert confirmation, then runs the uninstall sequence
    /// if the user confirms. Called from Settings > About.
    static func confirmAndUninstall() {
        let alert = NSAlert()
        alert.messageText = "Uninstall Whisky Claude?"
        alert.informativeText = """
        This will:
          • Remove the app from /Applications
          • Remove the Claude Code hooks (Stop / Notification / PreToolUse / UserPromptSubmit)
          • Remove the private Whisky Claude event helper
          • Remove the Login Item registration
          • Quit the app

        Other Claude Code settings, legacy hooks, event files, and logs are preserved.
        """
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Uninstall")
        alert.addButton(withTitle: "Cancel")
        // Make Cancel the default to avoid accidental destructive Enter-press.
        alert.buttons[1].keyEquivalent = "\r"
        alert.buttons[0].keyEquivalent = ""

        // Bring the alert to the front (we're an LSUIElement app — no
        // activation by default).
        NSApp.activate(ignoringOtherApps: true)

        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else { return }

        runUninstall()
    }

    /// The actual sequence. Public for testing / scripted use; the normal
    /// entry point is `confirmAndUninstall()`.
    static func runUninstall() {
        var errors: [String] = []

        // Only remove our helper after settings were successfully updated.
        do {
            try removeClaudeCodeHooks()
            let helperPath = NSString(string: "~/.claude/scripts/whisky-claude-event.sh").expandingTildeInPath
            tryRemove(path: helperPath, label: "private helper script", errors: &errors)
        } catch {
            errors.append("hooks: \(error.localizedDescription)")
        }

        // 5. Login Item
        removeLoginItem(errors: &errors)

        // 6. Sleep assertion
        SleepBlocker.shared.stop()

        // 7. UserDefaults
        if let bundleId = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleId)
        }

        // 8. App bundle + quit
        // Schedule the app-removal + quit on a background task so the user sees
        // a confirmation dialog FIRST, then the app exits cleanly. If we delete
        // the bundle while it's still running, AppKit can get unhappy.
        let appPath = "/Applications/Whisky Claude.app"
        // Show summary BEFORE we exit so user knows what happened.
        showCompletionAlert(errors: errors)

        // Schedule the actual app-removal + termination as the very last act.
        // Async on main so the alert dismisses fully before the process exits.
        DispatchQueue.main.async {
            // rm -rf in shell — Foundation's removeItem on the running app's
            // own bundle works on macOS (the binary is mmapped but the dir
            // entries can be unlinked).
            do {
                try FileManager.default.removeItem(atPath: appPath)
                NSLog("[WhiskyClaude] removed \(appPath)")
            } catch {
                NSLog("[WhiskyClaude] failed to remove \(appPath): \(error)")
            }
            NSApp.terminate(nil)
        }
    }

    // MARK: - Step helpers

    /// Remove Whisky Claude's hook handlers from ~/.claude/settings.json.
    /// Preserves any other hooks the user has configured, even in the same
    /// event arrays.
    private static func removeClaudeCodeHooks() throws {
        let settingsPath = NSString(string: "~/.claude/settings.json").expandingTildeInPath
        let url = URL(fileURLWithPath: settingsPath).resolvingSymlinksInPath()
        guard FileManager.default.fileExists(atPath: settingsPath) else { return }

        let data = try Data(contentsOf: url)
        guard var json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "Uninstaller", code: 1, userInfo: [NSLocalizedDescriptionKey: "settings.json is not a JSON object"])
        }

        let helper = NSString(string: "~/.claude/scripts/whisky-claude-event.sh").expandingTildeInPath
        let quoted = "'" + helper.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let ourCommands = Set(["done", "attention", "working", "thinking"].map { quoted + " " + $0 })
        var changed = false

        if var hooks = json["hooks"] as? [String: Any] {
            for event in Array(hooks.keys) {
                guard let groups = hooks[event] as? [[String: Any]] else { continue }
                var kept: [[String: Any]] = []
                for var group in groups {
                    if let inner = group["hooks"] as? [[String: Any]] {
                        let others = inner.filter { hook in
                            guard hook["type"] as? String == "command", let command = hook["command"] as? String else { return true }
                            return !ourCommands.contains(command)
                        }
                        if others.count != inner.count {
                            changed = true
                            if others.isEmpty { continue }
                            group["hooks"] = others
                        }
                    }
                    kept.append(group)
                }
                if kept.isEmpty {
                    hooks.removeValue(forKey: event)
                } else {
                    hooks[event] = kept
                }
            }
            if hooks.isEmpty {
                json.removeValue(forKey: "hooks")
            } else {
                json["hooks"] = hooks
            }
        }

        guard changed else { return }
        let backupURL = url.appendingPathExtension("bak.\(Int(Date().timeIntervalSince1970)).\(UUID().uuidString)")
        try FileManager.default.copyItem(at: url, to: backupURL)
        let out = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
        try out.write(to: url, options: .atomic)
    }

    private static func tryRemove(path: String, label: String, errors: inout [String]) {
        guard FileManager.default.fileExists(atPath: path) else { return }
        do {
            try FileManager.default.removeItem(atPath: path)
            NSLog("[WhiskyClaude] uninstaller: removed \(label) at \(path)")
        } catch {
            NSLog("[WhiskyClaude] uninstaller: failed to remove \(label): \(error)")
            errors.append("\(label): \(error.localizedDescription)")
        }
    }

    private static func removeLoginItem(errors: inout [String]) {
        let script = """
        tell application "System Events"
            if exists login item "Whisky Claude" then
                delete login item "Whisky Claude"
            end if
        end tell
        """
        var asError: NSDictionary?
        guard let appleScript = NSAppleScript(source: script) else {
            errors.append("login item: failed to create AppleScript")
            return
        }
        appleScript.executeAndReturnError(&asError)
        if let asError {
            // Common case: the user denied Automation permission for our app.
            // The Login Item just stays registered — System Settings can clear it.
            let msg = (asError[NSAppleScript.errorMessage] as? String) ?? "unknown"
            NSLog("[WhiskyClaude] uninstaller: login item removal AppleScript error: \(msg)")
            errors.append("login item: \(msg) — remove manually via System Settings > General > Login Items")
        }
    }

    /// Shows a brief modal summary of any errors. If nothing failed, returns
    /// immediately without bothering the user.
    private static func showCompletionAlert(errors: [String]) {
        if errors.isEmpty {
            let alert = NSAlert()
            alert.messageText = "Whisky Claude uninstalled"
            alert.informativeText = "Goodbye 👋"
            alert.runModal()
            return
        }
        let alert = NSAlert()
        alert.messageText = "Uninstalled with warnings"
        alert.informativeText = "Most cleanup steps completed, but:\n\n" +
            errors.map { "  • \($0)" }.joined(separator: "\n")
        alert.alertStyle = .warning
        alert.runModal()
    }
}
