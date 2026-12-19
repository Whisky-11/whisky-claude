# Security policy

## What Whisky Claude touches on your system

| Path | What | Reversible by uninstall? |
|---|---|---|
| `/Applications/Whisky Claude.app` | App bundle | yes |
| `~/.claude/settings.json` | Adds up to four app-owned handlers, preserving existing unrelated or equivalent legacy handlers | yes |
| `~/.claude/scripts/whisky-claude-event.sh` | Whisky Claude’s private event helper | removed only after successfully updating hooks |
| `~/.claude/pet-events/` | IPC dir; transient JSON files (removed after consumption or discarded at app startup) | directory retained |
| `~/.claude/logs/whisky-claude-event.log` | Hook invocation log, mode 0600, rotated at ~1MB (timestamp, event type, payload size, session_id, hook_event_name, tool_name — never payload contents) | retained |
| macOS Login Item: "Whisky Claude" | Auto-launches the app on login | yes |
| `IOPMAssertion` (`kIOPMAssertPreventUserIdleSystemSleep`) | Held while the app runs; released on quit | yes (automatic) |
| `UserDefaults` for `com.ahmadsharaf.WhiskyClaude` | Settings persistence | yes |

Microphone access and Speech Recognition access are only requested when the user opts in via Settings → Voice. Both are off by default.

## Threat model

Whisky Claude assumes you trust the code in your `~/.claude/` directory — Claude Code itself, your custom hooks, etc. Its hook helper script is **only ever invoked by Claude Code as a hook**, and writes a small JSON envelope to a directory only the app reads.

The mascot window is click-through: pointer events go to the windows underneath.

## What we don't do

- No network calls other than Sparkle update checks (it fetches `appcast.xml` from GitHub and downloads an update only when one is available; automatic checks can be turned off in Settings).
- No telemetry, no analytics, no crash reporting.
- No clipboard reading except two user-triggered actions: "Open Claude in Terminal" (new-tab path) temporarily puts the `cd … && claude` command on the clipboard to paste it, then restores your previous clipboard; "Decode Stealth Clipboard" rewrites the clipboard text in place when you choose it.
- No keystroke logging.
- Audio buffers from the microphone are analyzed in-place by Apple's frameworks and discarded — they are never persisted or transmitted.
- Hook payload contents are never logged. `~/.claude/logs/whisky-claude-event.log` (0600, size-capped) records only metadata — timestamp, event type, payload byte count, session_id, hook_event_name and tool_name. The pet-event file the app consumes carries the event type, session_id and the Notification `message` (capped at 500 characters), and is removed after the app consumes it.
- Speech recognition for wake words runs on-device only; if on-device recognition isn't available the wake word stays off rather than using Apple's servers. Transcripts are never logged.

## Reporting a vulnerability

If you believe you've found a security issue, please open a private security advisory at https://github.com/voidengineer-911/whisky-claude/security/advisories/new. Don't file it as a public issue.

We aim to acknowledge within a few days. For low-severity issues a regular PR is fine.

## Verifying a build

The release script uses its configured local signing identity when available, otherwise it ad-hoc signs. The app is **not** Developer ID signed or Apple-notarized.

To inspect your installed app’s signing identity:

```bash
# Inspect the installed bundle’s signature metadata.
codesign -dv "/Applications/Whisky Claude.app" 2>&1 | grep -E "Authority|Identifier"
# Expected bundle identifier: com.ahmadsharaf.WhiskyClaude. An ad-hoc signature has no authority; a locally signed build may show one.

```

This inspects signing metadata; it does not guarantee byte-for-byte correspondence with source. To build locally, follow the [source install instructions](README.md#install).
