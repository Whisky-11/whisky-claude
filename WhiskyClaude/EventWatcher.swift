import Foundation
import Combine

// MARK: - Notification name

extension Notification.Name {
    /// Fired whenever the AttentionState changes. Kept as "NotchStatusChanged"
    /// for backward-compat with any external integrators / install scripts.
    static let WhiskyClaudeNotchStatusChanged = Notification.Name("WhiskyClaudeNotchStatusChanged")
    /// Fired when the user toggles the mascot visibility setting.
    static let WhiskyClaudeMascotVisibilityChanged = Notification.Name("WhiskyClaudeMascotVisibilityChanged")
}

// MARK: - Attention kind

/// Mascot attention state, driven by external Claude Code hook events.
enum AttentionKind: Equatable {
    case idle
    case working
    case waitingForInput
    case taskCompleted
}

// MARK: - Event watcher

/// Watches ~/.claude/pet-events/ for new JSON event files written by Claude Code hooks.
/// Each event sets `AttentionState.shared.current`, then the file is deleted.
final class EventWatcher {
    static let shared = EventWatcher()

    private let dir: URL
    private var source: DispatchSourceFileSystemObject?
    private let queue = DispatchQueue(label: "WhiskyClaude.eventWatcher")

    private struct Event: Decodable {
        let type: String
        let message: String?
    }

    private init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        dir = home.appendingPathComponent(".claude/pet-events", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    func start() {
        stop()
        // Discard any leftover events from a previous run. These are stale —
        // firing apply() on them would play sounds on app launch which the
        // user doesn't want. We only want to react to events that arrive
        // AFTER the watcher is live.
        discardStaleFiles()

        let fd = open(dir.path, O_EVTONLY)
        guard fd >= 0 else {
            NSLog("[WhiskyClaude] EventWatcher: open() failed: \(String(cString: strerror(errno)))")
            return
        }
        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write], queue: queue
        )
        src.setEventHandler { [weak self] in self?.scan() }
        // Each source owns the descriptor it opened, even if a new source starts first.
        src.setCancelHandler { [fd] in _ = close(fd) }
        source = src
        src.resume()
        NSLog("[WhiskyClaude] EventWatcher: watching \(dir.path)")
    }

    /// Delete every .json file in the events dir without firing apply().
    /// Called once on start() so leftover events from a previous session
    /// don't replay their sounds at launch.
    private func discardStaleFiles() {
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil
        ) else { return }
        let stale = contents.filter { $0.pathExtension == "json" }
        for file in stale {
            try? FileManager.default.removeItem(at: file)
        }
        if !stale.isEmpty {
            NSLog("[WhiskyClaude] EventWatcher: discarded \(stale.count) stale event(s) at startup")
        }
    }

    func stop() {
        source?.cancel()
        source = nil
    }

    private func scan() {
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.contentModificationDateKey]
        ) else { return }
        let files = contents
            .filter { $0.pathExtension == "json" }
            .sorted {
                let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return a < b
            }
        for file in files {
            do {
                let data = try Data(contentsOf: file)
                let event = try JSONDecoder().decode(Event.self, from: data)
                NSLog("[WhiskyClaude] EventWatcher: dispatching apply(\(event.type)) from \(file.lastPathComponent)")
                DispatchQueue.main.async {
                    AttentionState.shared.apply(type: event.type)
                }
            } catch {
                NSLog("[WhiskyClaude] EventWatcher: failed to decode \(file.lastPathComponent): \(error)")
            }
            try? FileManager.default.removeItem(at: file)
        }
    }
}

// MARK: - Attention state

/// Singleton state driven by external file events. Posts
/// `.WhiskyClaudeNotchStatusChanged` whenever the state changes so that
/// AppDelegate can animate the menu bar icon and play sounds.
@Observable
final class AttentionState {
    static let shared = AttentionState()
    private(set) var current: AttentionKind = .idle
    private var idleTimer: Timer?

    private init() {}

    func apply(type: String) {
        let state: AttentionKind
        switch type {
        case "thinking", "working": state = .working
        case "attention":           state = .waitingForInput
        case "done":                state = .taskCompleted
        default:                    state = .idle
        }
        NSLog("[WhiskyClaude] AttentionState.apply type=\(type) → \(state)")
        self.current = state
        scheduleIdleDrift()
        NotificationCenter.default.post(name: .WhiskyClaudeNotchStatusChanged, object: nil)
    }

    private func scheduleIdleDrift() {
        idleTimer?.invalidate()
        // Attention + done drift back to idle fast (after the user has noticed);
        // working/thinking hold longer because they're transient during normal use.
        let delay: TimeInterval = (current == .waitingForInput || current == .taskCompleted) ? 5 : 30
        idleTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            self?.current = .idle
            NotificationCenter.default.post(name: .WhiskyClaudeNotchStatusChanged, object: nil)
        }
    }
}
