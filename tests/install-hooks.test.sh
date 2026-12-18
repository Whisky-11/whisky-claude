#!/bin/bash
# Tests for scripts/install-hooks.sh + the hook-removal step of scripts/uninstall.sh.
# Runs entirely inside a scratch HOME (with a space and a quote in its path),
# so it never touches the real ~/.claude. Needs bash + jq.
#   bash tests/install-hooks.test.sh

set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
SCRATCH="$(mktemp -d)"
trap 'rm -rf "$SCRATCH"' EXIT
export HOME="$SCRATCH/home dir/it's me"
mkdir -p "$HOME/.claude/scripts"
cp "$REPO/scripts/dot-claude/wc-event.sh" "$HOME/.claude/scripts/wc-event.sh"
chmod +x "$HOME/.claude/scripts/wc-event.sh"
S="$HOME/.claude/settings.json"

# Stub the macOS-only commands uninstall.sh calls, so it runs on any box.
STUB="$SCRATCH/bin"; mkdir -p "$STUB"
for c in osascript sleep; do printf '#!/bin/sh\nexit 0\n' > "$STUB/$c"; chmod +x "$STUB/$c"; done
# uuidgen ships with macOS; provide one where it's missing (e.g. Linux CI).
command -v uuidgen >/dev/null 2>&1 || { printf '#!/bin/sh\nod -An -N16 -tx1 /dev/urandom | tr -d " \\n"\n' > "$STUB/uuidgen"; chmod +x "$STUB/uuidgen"; }
export PATH="$STUB:$PATH"

fail=0
check() { # check <description> <jq boolean expr>
    if jq -e "$2" "$S" >/dev/null; then echo "  ok   $1"; else echo "  FAIL $1"; fail=1; fi
}

# User's own settings: a Stop hook, a PreToolUse hook (with matcher) that shares
# a matcher group with a legacy Whisky Claude handler, a legacy unquoted
# Whisky Claude entry from the old installer, and an unrelated top-level key.
cat > "$S" <<JSON
{
  "model": "opus",
  "hooks": {
    "Stop": [
      {"hooks": [{"type": "command", "command": "say done"}]},
      {"hooks": [{"type": "command", "command": "/old/home/.claude/scripts/wc-event.sh done"}]}
    ],
    "PreToolUse": [
      {"matcher": "Bash", "hooks": [
        {"type": "command", "command": "/usr/local/bin/guard.sh"},
        {"type": "command", "command": "/old/home/.claude/scripts/wc-event.sh working"}
      ]}
    ],
    "SessionStart": [{"hooks": [{"type": "command", "command": "echo hi"}]}]
  }
}
JSON

echo "install #1"
bash "$REPO/scripts/install-hooks.sh" >/dev/null
echo "install #2 (idempotency)"
bash "$REPO/scripts/install-hooks.sh" >/dev/null
cp "$S" "$SCRATCH/after-install.json"

ours='[.. | objects | select(has("command")) | .command | select(contains("wc-event.sh"))]'
check "user Stop hook survives"            '[.hooks.Stop[].hooks[].command] | index("say done") != null'
check "user PreToolUse hook + matcher survive" '.hooks.PreToolUse[0] == {"matcher":"Bash","hooks":[{"type":"command","command":"/usr/local/bin/guard.sh"}]}'
check "unrelated event untouched"          '.hooks.SessionStart == [{"hooks":[{"type":"command","command":"echo hi"}]}]'
check "unrelated top-level key untouched"  '.model == "opus"'
check "exactly 4 Whisky Claude handlers"   "$ours | length == 4"
for ev in Stop Notification PreToolUse UserPromptSubmit; do
    check "one $ev handler, no duplicates" "[.hooks.$ev[].hooks[] | select(.command | contains(\"wc-event.sh\"))] | length == 1"
done
check "handlers are async"                 '[.. | objects | select((.command? // "") | contains("wc-event.sh")) | .async] | all(. == true)'
check "Notification matcher limited"       '.hooks.Notification[-1].matcher == "permission_prompt|idle_prompt"'

# The generated command must survive a real shell with this awkward HOME.
cmd=$(jq -r '.hooks.Stop[-1].hooks[0].command' "$S")
echo '{"session_id":"t"}' | bash -c "$cmd" && ls "$HOME/.claude/pet-events/"*.json >/dev/null 2>&1 \
    && echo "  ok   generated command runs with spaces/quotes in HOME" \
    || { echo "  FAIL generated command did not run"; fail=1; }

echo "uninstall"
bash "$REPO/scripts/uninstall.sh" >/dev/null 2>&1 || true
check "no Whisky Claude handlers left"     "$ours | length == 0"
check "user Stop hook still there"         '.hooks.Stop == [{"hooks":[{"type":"command","command":"say done"}]}]'
check "user PreToolUse hook still there"   '.hooks.PreToolUse == [{"matcher":"Bash","hooks":[{"type":"command","command":"/usr/local/bin/guard.sh"}]}]'
check "emptied events dropped"             '(.hooks | has("Notification") | not) and (.hooks | has("UserPromptSubmit") | not)'
check "unrelated event untouched"          '.hooks.SessionStart == [{"hooks":[{"type":"command","command":"echo hi"}]}]'

# A settings file that only ever had our hooks uninstalls to no "hooks" key at all.
echo '{"model":"opus"}' > "$S"
cp "$REPO/scripts/dot-claude/wc-event.sh" "$HOME/.claude/scripts/wc-event.sh"   # uninstall removed it
bash "$REPO/scripts/install-hooks.sh" >/dev/null
bash "$REPO/scripts/uninstall.sh" >/dev/null 2>&1 || true
check "empty hooks object removed"         '. == {"model":"opus"}'

# Malformed settings.json must be left as-is by uninstall, not truncated.
printf '{not json' > "$S"
bash "$REPO/scripts/uninstall.sh" >/dev/null 2>&1 || true
if [ "$(cat "$S")" = '{not json' ]; then echo "  ok   malformed settings left unchanged"; else echo "  FAIL malformed settings were modified"; fail=1; fi

[ "$fail" -eq 0 ] && echo "PASS" || { echo "FAILED"; exit 1; }
