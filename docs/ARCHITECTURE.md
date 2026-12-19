# Whisky Claude — Architecture Reference

Whisky Claude is a forked + modified Notchy.app that puts a Claude mascot in the macOS notch,
animates it on Claude Code activity, and supports a single-slap trigger to open a new Claude terminal session.
License: AGPL-3.0 (since v1.3.0), see LICENSE. Upstream Notchy portions remain MIT — attribution in NOTICE.

This document describes what the codebase actually contains. For the implementation plan that produced
it, see `docs/plans/2026-05-21-whisky-claude-fork.md`. For session-startup guidance, see `CLAUDE.md`.

---

## Source tree

```
WhiskyClaude/
├── WhiskyClaudeApp.swift       — @main SwiftUI App; NSApplicationDelegateAdaptor → AppDelegate. Body is an empty Settings scene.
├── AppDelegate.swift           — Owns NSStatusItem (via MenuBarIcon), MascotWindow, EventWatcher, ClapDetector,
│                                 KeywordRecognizer, SleepBlocker. Entry point for slap/wake-word → openClaudeInTerminal().
├── ClapDetector.swift          — SharedMicCapture + SNClassifySoundRequest (version1 classifier).
│                                 Broad percussive label set (knock, thump, drum, tap, tapping_hand, clapping).
│                                 One qualifying hit above threshold + 1.5 s cooldown fires onDoubleClap (the callback;
│                                 semantics are single-slap). Sensitivity slider maps 0..1 → threshold 0.35..0.80.
├── ClawdMascot.swift           — GIF mascot renderer. Loads clawd-*.gif asset sets, cycles animation frames,
│                                 switches pose on state changes (idle / working / waitingForInput / taskCompleted).
├── EventWatcher.swift          — DispatchSource on ~/.claude/pet-events/. Scans + deletes JSON files on .write.
│                                 Hosts AttentionState with idle-drift timers.
├── KeywordRecognizer.swift     — On-device wake-word detection via Apple Speech framework.
│                                 Recognizes "hey claude" / "hey whisky"; fires onWakeWord → openClaudeInTerminal().
│                                 Gated by SettingsManager.wakeWordEnabled (default OFF).
├── MascotWindow.swift          — Borderless NSPanel at statusBar level over the notch. Hosts ClawdMascot.
│                                 Anchored below menu bar; passes mouse clicks through.
├── MenuBarIcon.swift           — NSStatusItem ownership. Static Claude logo; menu: Open Terminal / Settings / Quit.
├── SettingsManager.swift       — @Observable UserDefaults-backed flags: mascotEnabled, soundsEnabled,
│                                 keepAwakeEnabled, clapTriggerEnabled, clapSensitivity, wakeWordEnabled,
│                                 attentionSoundURL, doneSoundURL.
├── SettingsWindow.swift        — 3 tabs (About, General, Voice). Singleton NSWindowController.
├── SharedMicCapture.swift      — Shared AVAudioEngine + input tap; feeds both ClapDetector and KeywordRecognizer
│                                 from a single audio session to avoid TCC double-prompt.
├── SleepBlocker.swift          — IOPMAssertion wrapper; prevents system idle sleep while enabled.
├── SoundPlayer.swift           — AVAudioPlayer wrapper. Plays .wav files from Bundle or a user-supplied URL.
│                                 1 s debounce to prevent double-fires. Gated by SettingsManager.soundsEnabled.
├── Uninstaller.swift           — Removes /Applications/Whisky Claude.app, unregisters Login Item, reverses
│                                 hook patches in ~/.claude/settings.json (backs up first).
└── WhiskyClaudeApp.swift       — (see top entry)
```

---

## External IPC: ~/.claude/pet-events/

Whisky Claude reacts to Claude Code activity in external terminal sessions through a file-based event queue.

### Event JSON schema

```json
{
  "type": "attention",
  "ts":   "2026-05-21T14:32:00Z",
  "session_id": "...",
  "message": "..."
}
```

### Flow

- **Writer**: `~/.claude/scripts/whisky-claude-event.sh <event_type>` — reads the Claude Code hook JSON payload from stdin,
  writes a UUID-named `.json` file to `~/.claude/pet-events/`.
- **Watcher**: `EventWatcher.swift` opens the directory with `DispatchSource.makeFileSystemObjectSource(..., eventMask: [.write])`.
  On each write event it scans all `.json` files (sorted by mtime), decodes, calls `AttentionState.shared.apply(type:)`,
  then deletes each file.
- **Mapping** (in `AttentionState.apply`):
  - `"thinking"` / `"working"` → `.working`
  - `"attention"` → `.waitingForInput`
  - `"done"` → `.taskCompleted`
  - anything else → `.idle`
- **Idle drift**: attention/done auto-return to `.idle` after 5 s; working/thinking after 30 s.
- **State changes**: `AttentionState` posts a notification that drives mascot animation and
  sound through `AppDelegate`. At app startup the watcher discards leftover events rather than
  replaying old notifications.

---

## Hook installation

`scripts/install-hooks.sh` idempotently merges four hooks into `~/.claude/settings.json`. It never replaces an
event’s array: it replaces only the commands generated for Whisky Claude’s private
helper. A matching legacy shared handler stays in place and counts as existing
coverage. Both uninstallers preserve those legacy handlers, shared event files,
and logs. Invalid settings stop the shell uninstall before removing the private
helper.

| Hook | Helper argument | maps to |
|---|---|---|
| `UserPromptSubmit` | `thinking` | `.working` |
| `PreToolUse` | `working` | `.working` |
| `Notification` (matcher `permission_prompt\|idle_prompt`) | `attention` | `.waitingForInput` |
| `Stop` | `done` | `.taskCompleted` |

New handlers run async (`"async": true`). The full installer deploys the helper before registering the hooks. For a hooks-only install, copy the bundled helper to `~/.claude/scripts/whisky-claude-event.sh` and make it executable before running `scripts/install-hooks.sh`. Changed settings are backed up first.

---

## Slap-trigger pipeline

- Opt-in. Default OFF. Enable via Settings → Voice tab.
- `ClapDetector.shared.start()` uses `SharedMicCapture` (shared AVAudioEngine) to install a tap (~185ms buffers at 44.1kHz).
- Each buffer is handed to `SNAudioStreamAnalyzer` running `SNClassifySoundRequest(classifierIdentifier: .version1)`.
- On each `SNClassificationResult`, the detector checks for any label in the broad percussive set
  `{"knock", "thump, thud", "drum", "tap", "tapping_(hand)", "clapping"}` with `confidence >= confidenceThreshold`.
  The wide label set captures a single hard desk-slap regardless of exact classifier label.
- Sensitivity slider (0..1) maps to confidence threshold 0.35..0.80 via `confidenceThreshold = 0.35 + 0.45 * sensitivity`.
- **One** qualifying match, subject to a 1.5 s cooldown from the last fire, invokes `onDoubleClap` (the callback name
  is kept for compatibility; the trigger is a single slap, not two claps).
- `onDoubleClap` → `AppDelegate.openClaudeInTerminal()` (opens Terminal.app via AppleScript; no embedded panel).
- All classification is on-device. No audio is persisted, buffered across calls, or transmitted.
- `ClapDetector.stop()` removes the tap. `SettingsManager.clapTriggerEnabled` drives start/stop.

---

## Notch geometry

`MascotWindow.swift` hosts the mascot in a transparent, nonactivating AppKit panel, anchored
below the menu bar on the built-in display. It reads the display’s auxiliary areas to find the
notch span; without them it uses a fixed seat distance. The two seats are outside the notch.
The panel repositions when display geometry changes and passes mouse clicks through. The old
notch pill is not part of the current tree.

---

## Build + install

**Debug build** (no codesign required):
```
xcodebuild -project WhiskyClaude.xcodeproj -scheme WhiskyClaude -configuration Debug \
    -derivedDataPath build \
    CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO build
```
Output: `build/Build/Products/Debug/WhiskyClaude.app`. The app target requires macOS 26.0.

**Release + install + Login Item**: `scripts/install.sh` — builds Release, copies to `/Applications/Whisky Claude.app` and registers the Login Item through System Events.

**Uninstall**: `scripts/uninstall.sh` — removes from `/Applications`, unregisters Login Item.

**Hook regression test:** `bash tests/install-hooks.test.sh` checks hook installation and
removal using scratch settings; it requires Bash and `jq`. Run it only in a disposable
environment that does not have the app installed: the test calls the shell uninstaller, whose
app location remains `/Applications/Whisky Claude.app` even with scratch `HOME`.
The shell test does not cover the macOS UI or Sparkle updates.

---

## What was removed from upstream Notchy

| Feature | Commit |
|---|---|
| XcodeDetector + Xcode project auto-detection | `8479044` |
| CheckpointManager + Cmd+S git snapshots | `5287400` |
| `face.imageset` asset | `2e64519` |
| Horizontal pill expansion on hover (`hoverGrowX` was > 0 upstream) | `a733396` |
| Original Notchy mascot / bot face art | `b1c8ca8` |

## Sounds

```
WhiskyClaude/Sounds/
├── waitingForInput.wav   — plays on .waitingForInput (custom attention sound)
└── taskCompleted.wav     — plays on .taskCompleted (custom done sound)
```

`SoundPlayer` uses `AVAudioPlayer`, gated by `SettingsManager.soundsEnabled` and a 1 s debounce
to prevent double-fires. Sounds are loaded from `Bundle.main` unless overridden by a user-supplied URL
(Settings → General → custom sound picker).

---

## Open items

- Production codesign + notarization — the scripts use their configured local signing identity if available, otherwise an ad-hoc signature.
