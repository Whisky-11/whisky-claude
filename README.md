# Whisky Claude

> A native macOS companion for [Claude Code](https://claude.com/claude-code). **Clawd**, the Claude Code pixel pet, lives beside the notch on your MacBook — it idles when nothing's happening, hunches over a laptop and types while Claude is working, perks up when Claude needs your input, and celebrates when a task finishes. It also plays a sound when Claude needs your attention.

![macOS 26+](https://img.shields.io/badge/macOS-26%2B-blue) ![Swift 5](https://img.shields.io/badge/Swift-5-orange) ![License: AGPL v3](https://img.shields.io/badge/License-AGPL%20v3-blue)

> [!NOTE]
> **The mascot art ships with this repo** — clone and build and Clawd is there.
> As of v1.3.0 Whisky Claude is **AGPL-3.0**, not MIT. It moved licence
> specifically so the Clawd frames ([clawd-on-desk](https://github.com/rullerzhou-afk/clawd-on-desk),
> AGPL-3.0) could be distributed with the app instead of leaving everyone with an
> empty notch. See [NOTICE](NOTICE) for full attribution.

---

## What it does

When you run `claude` in any terminal — Terminal.app, iTerm, Warp, whatever — Whisky Claude reacts via Claude Code's hook system:

| Claude Code event | What happens |
|---|---|
| Working (Claude is thinking / running tools) | Clawd hunches over a laptop and **types** (cycling typing / thinking / debugging poses) |
| Notification (Claude needs your input) | Clawd switches to its **notification** pose + a dramatic spin/scale pop + **plays an attention sound** |
| Stop (Claude finished its turn) | Clawd does its **happy** pose + a celebratory bounce + **plays a done sound** |
| Idle | Clawd lives its life — paces between the left and right side of the notch and cycles through its idle repertoire (reading, juggling, sweeping, grooving…) |

Plus:

- **Slap the Mac** — a single hard desk-slap triggers "Open Claude in Terminal" (Settings → Voice → enable). On-device via SoundAnalysis; no audio is stored or transmitted.
- **"Hey Claude" / "Hey Whisky"** wake words — on-device via Apple's `Speech` framework. Audio never leaves your Mac.
- **Pick your own sounds** — Settings → General lets you replace the bundled attention + done audio with any local file (`.mp3` / `.wav` / `.m4a` / `.aiff` / `.caf`). Preview button next to each picker so you can audition before saving.
- **Keeps your Mac awake** so long-running Claude Code sessions don't get interrupted by system idle sleep. (Display sleep still respected.)
- **Menu bar icon** — static Claude logo; click for Open Terminal / Settings / Quit.

## Privacy

- **The only network use is update checks.** Sparkle fetches the appcast (`appcast.xml` on GitHub) to look for new versions, and downloads an update only when one is available — turn automatic checks off in Settings. Everything else runs locally; no telemetry, no analytics.
- **Microphone audio** (used only when the slap trigger or wake-word recognizer is enabled — **both off by default**) is analyzed in-buffer via a shared audio session and immediately discarded. It is never saved to disk, never sent anywhere.
- **Claude Code hooks** write event payloads to `~/.claude/pet-events/`. The app consumes and removes event files while it is running; it discards leftover events at startup.
- Sandboxing intentionally disabled — needs to read `~/.claude/pet-events/` and post an `IOPMAssertion`.

## Install

**Latest packaged release:** [v1.3.0](https://github.com/voidengineer-911/whisky-claude/releases/tag/v1.3.0).
The default branch has unreleased fixes for hook installation, shared-helper ownership, event-watcher restarts, and duplicate
build artifacts. To use them before the next packaged release, build from current source below.

For a source build, you need macOS 26+, Xcode with the macOS 26 SDK, `jq`, and an existing
Claude Code `~/.claude/settings.json` file. Git is needed to clone the repository.

```bash
git clone https://github.com/voidengineer-911/whisky-claude.git
cd whisky-claude
./scripts/install.sh
```

The installer:
1. Builds the Release config and signs with a stable self-signed certificate if one is installed in your login keychain (falls back to ad-hoc otherwise — see [Persistent permissions](#persistent-permissions) below)
2. Detects a change of signing identity vs the previously-installed copy and resets stale TCC grants only when needed
3. Copies the app to `/Applications/Whisky Claude.app`
4. Installs its private event helper at `~/.claude/scripts/whisky-claude-event.sh`, without replacing the shared legacy helper.
5. Wires the 4 hooks (`Stop`, `Notification`, `PreToolUse`, `UserPromptSubmit`) into `~/.claude/settings.json` — safely, preserving any other hooks you already have
6. Registers as a macOS Login Item so it auto-starts at login
7. Cleans up build artifacts so they don't appear as duplicate apps in Spotlight

### Hook helper ownership

New installs use `~/.claude/scripts/whisky-claude-event.sh`. An existing
`wc-event.sh` registration is left alone when it already covers the same event
and matcher. The app still reads the same event directory, so other senders can
continue to work. The installer checks that Claude settings are valid before building or replacing the app.

### Persistent permissions (v1.2.0+)

By default `./scripts/install.sh` ad-hoc-signs the binary, which means every reinstall produces a new code signature — and macOS keys TCC grants (Accessibility, Microphone, Speech Recognition) to that signature. Result: you re-grant after every reinstall.

To make grants survive reinstalls, drop a stable self-signed code-signing certificate into your login keychain named **"Ahmad Sharaf Code Signing"** (rename to taste; just update the `SIGN_ID` variable in `scripts/install.sh` to match). One-time setup with OpenSSL + `security import`:

```bash
# 1. Generate a self-signed RSA key + cert (valid 10 years)
openssl req -x509 -newkey rsa:2048 -keyout codesign.key -out codesign.crt \
  -days 3650 -nodes -subj "/CN=Ahmad Sharaf Code Signing"
# 2. Bundle into PKCS#12
openssl pkcs12 -export -inkey codesign.key -in codesign.crt \
  -out codesign.p12 -passout pass:
# 3. Import into login keychain
security import codesign.p12 -k ~/Library/Keychains/login.keychain-db -P "" -T /usr/bin/codesign
# 4. Mark it trusted for code signing
security set-key-partition-list -S apple-tool:,apple:,codesign: -s \
  -k "" ~/Library/Keychains/login.keychain-db
```

Reinstalling with the same identity can preserve macOS permissions. Changing the signing identity or system privacy settings can require a new grant.

The installer also handles the migration: if you've already installed Whisky Claude with ad-hoc signing and then add a stable cert, the next install detects the DR change and calls `tccutil reset` for every relevant TCC bucket so you get one clean round of prompts. Subsequent installs using the same identity generally do not need that reset.

### Uninstall

Either:
- **From the app**: Menu bar icon → Settings → About → "Uninstall Whisky Claude…"
- **From the shell**: `./scripts/uninstall.sh`

Both paths remove the exact Whisky Claude hook registrations and its private
helper. They preserve ambiguous legacy hooks, other tools’ helpers, shared event
files, and logs. Your settings are backed up if the hooks change. The shell
uninstaller also supports `--hooks-only` to remove just the hook setup without
touching the app bundle or login item.

## Updating

Whisky Claude updates itself via [Sparkle](https://sparkle-project.org). It checks
for new versions in the background, and you can check anytime from the menu bar
icon → **Check for Updates…**. Toggle the background checks in Settings → General.
Sparkle verifies the update archive and replaces the app bundle. It does not rerun the source
installer or update user-level Claude hooks; follow the release notes if those need attention.

The packaged build is not Apple-notarized. macOS may warn or block its first launch, depending
on your settings. Building from source is an alternative.

Maintainers: see [`docs/RELEASING.md`](docs/RELEASING.md) to cut a release.

## How it works

```
┌─ Claude Code session anywhere ──────────────────┐
│  Hook fires                                     │
│  (Stop / Notification / PreToolUse / UserPrompt)│
│                  │                              │
│                  ▼                              │
│  ~/.claude/scripts/whisky-claude-event.sh        │
│  (writes event JSON atomically via mv)          │
│                  │                              │
│                  ▼                              │
│  ~/.claude/pet-events/<uuid>.json               │
└─────────────────────────────────────────────────┘
                   │
                   ▼
┌─ Whisky Claude ─────────────────────────────────┐
│  EventWatcher  (DispatchSource on the dir)      │
│       │                                         │
│       ▼                                         │
│  AttentionState.apply  →  NotificationCenter    │
│       │           │                │            │
│       ▼           ▼                ▼            │
│  MascotWindow  SoundPlayer    MenuBarIcon       │
│  .triggerBounce  .play            (static)      │
└─────────────────────────────────────────────────┘
```

The mascot is a borderless AppKit panel positioned just below the menu bar on the built-in
display. It uses the display’s notch geometry when available, and a fallback seat distance
otherwise. It passes mouse clicks through to the windows underneath.

More detail in [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md).

## Requirements

- macOS 26 (Tahoe) or later — the app's deployment target
- A built-in display; there is a fallback position for built-in displays without a notch
- For wake words: microphone + Speech Recognition permission (macOS prompts on first use)
- **To open Terminal as a new tab in your existing window** (vs. a new window every time): Accessibility permission. The first time you click "Open Claude in Terminal" or say the wake word, Whisky Claude shows a one-shot dialog with a button that deep-links to System Settings → Privacy & Security → Accessibility. Without it, Terminal still opens — just as a new window. With ad-hoc signing the binary's signature changes on every reinstall (you'd re-grant each time); see [Persistent permissions](#persistent-permissions) above for the stable-cert setup that can preserve grants across reinstalls.

## Settings

Click the menu bar icon → **Settings…**

- **General** — toggle the mascot, sounds, "keep Mac awake", **and pick custom audio files** for attention + done events (with a one-click preview button)
- **Voice** — opt into wake words (“hey Claude” / “hey Whisky”) or the single-slap trigger, and adjust slap sensitivity
- **About** — version info, links, and the uninstall button

## Credits

Whisky Claude is a heavily modified fork of [**Notchy**](https://github.com/adamlyttleapps/notchy) by [Adam Lyttle](https://github.com/adamlyttleapps), licensed under MIT. Many architectural decisions (NSPanel-over-notch, status item ownership, SwiftUI hosted in AppKit) came from his work. The mascot, choreography, voice triggers, Claude Code integration, and uninstall flow are original.

The mascot is **Clawd**, the Claude Code pixel pet by Anthropic. The animation
frames come from [**clawd-on-desk**](https://github.com/rullerzhou-afk/clawd-on-desk)
(AGPL-3.0) and **are distributed with this repo** under that same licence — which is
why Whisky Claude is AGPL-3.0 rather than MIT. "Claude" and "Clawd" are trademarks of
Anthropic; this project is independent and not affiliated with or endorsed by them.

## Related tool

[Claude Kit](https://github.com/voidengineer-911/mypovonai-claude-kit) is a separate toolkit for worktrees and guardrails. Whisky Claude does not require it.

## Contributing

Bug reports and PRs welcome. See the [architecture reference](docs/ARCHITECTURE.md) for the build and test commands.

## License

[**AGPL-3.0**](LICENSE). Changed from MIT in v1.3.0 so the Clawd mascot art (AGPL-3.0) could ship with the app.

Upstream Notchy portions remain MIT © Adam Lyttle and are available under MIT from the upstream project — the notice is preserved in [NOTICE](NOTICE), along with mascot attribution and trademark notices.
