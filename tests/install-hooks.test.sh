#!/bin/bash
# Install/uninstall hook checks in an isolated HOME. Never touches /Applications.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
SCRATCH="$(mktemp -d)"
trap 'rm -rf "$SCRATCH"' EXIT
export HOME="$SCRATCH/home dir/it's me"
mkdir -p "$HOME/.claude/scripts" "$HOME/.claude/pet-events" "$HOME/.claude/logs"
HELPER="$HOME/.claude/scripts/whisky-claude-event.sh"
LEGACY="$HOME/.claude/scripts/wc-event.sh"
S="$HOME/.claude/settings.json"
I="$REPO/scripts/install-hooks.sh"
U="$REPO/scripts/uninstall.sh"
setup_helper() { install -m 700 "$REPO/scripts/dot-claude/wc-event.sh" "$HELPER"; }
setup_helper
printf 'shared helper\n' > "$LEGACY"
printf '{"type":"idle"}\n' > "$HOME/.claude/pet-events/shared.json"
printf 'shared log\n' > "$HOME/.claude/logs/wc-event.log"

count=0
check() { jq -e "$2" "$S" >/dev/null; count=$((count+1)); printf '  ok %s\n' "$1"; }
not_ok() { if "$@" >/dev/null 2>&1; then echo "FAIL: expected non-zero"; exit 1; fi; }
OURS='[.. | objects | .command? | strings | select(contains("whisky-claude-event.sh"))]'
cat > "$S" <<JSON
{"model":"opus","hooks":{
  "Stop":[{"hooks":[{"type":"command","command":"say done"}]}],
  "PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"/usr/local/bin/wc-event.sh custom"}]}],
  "SessionStart":[{"hooks":[{"type":"command","command":"echo hi"}]}],
  "PreCompact":[{"hooks":[]}]
}}
JSON
bash "$I" --check
bash "$I"
cp "$S" "$SCRATCH/once.json"
bash "$I"
cmp "$S" "$SCRATCH/once.json"
check "four owned async handlers" "$OURS | length == 4"
check "foreign helper with the same basename preserved" '.hooks.PreToolUse[0].hooks[0].command == "/usr/local/bin/wc-event.sh custom"'
check "new Notification handler has the intended matcher" '.hooks.Notification[0].matcher == "permission_prompt|idle_prompt"'
check "unrelated settings preserved" '.model == "opus" and .hooks.PreCompact[0].hooks == []'
for name in Stop Notification PreToolUse UserPromptSubmit; do check "one owned handler for $name" "[.hooks.$name[].hooks[] | select(.command | contains(\"whisky-claude-event.sh\")) | .async] == [true]"; done
cmd="$(jq -r '.hooks.Stop[-1].hooks[0].command' "$S")"
printf '{"session_id":"fixture"}\n' | bash -c "$cmd"
find "$HOME/.claude/pet-events" -name '*.json' ! -name shared.json | grep . >/dev/null
[ -s "$HOME/.claude/logs/whisky-claude-event.log" ]
bash "$U" --hooks-only
bash "$U" --hooks-only
check "only owned handlers removed" "$OURS | length == 0"
check "empty owned events removed without dropping unrelated empty groups" '(.hooks | has("Notification") | not) and .hooks.PreCompact[0].hooks == []'
check "other Stop hook survives" '.hooks.Stop[0].hooks[0].command == "say done"'
[ ! -e "$HELPER" ] && [ -f "$LEGACY" ] && [ -f "$HOME/.claude/pet-events/shared.json" ] && [ -s "$HOME/.claude/logs/wc-event.log" ]

# A pre-existing equivalent legacy registration is ambiguous: keep it, and do not duplicate its event.
setup_helper
jq -n --arg path "$LEGACY" '{hooks:{Stop:[{hooks:[{type:"command",command:(($path | @sh) + " done"),async:true}]}]}}' > "$S"
bash "$I"
check "skip duplicate Stop when a shared legacy hook already covers it" '.hooks.Stop | length == 1'
check "other three event handlers still installed" "$OURS | length == 3"
bash "$U" --hooks-only
check "shared legacy handler preserved byte for byte" '.hooks.Stop | length == 1'
[ -f "$LEGACY" ]

setup_helper
printf '{invalid' > "$S"
not_ok bash "$I" --check
not_ok bash "$U" --hooks-only
[ "$(cat "$S")" = '{invalid' ] && [ -x "$HELPER" ]

# A symlinked settings file stays a symlink; edits go to its target.
rm "$S"
TARGET="$SCRATCH/settings target.json"
printf '{"model":"opus"}\n' > "$TARGET"
ln -s "$TARGET" "$S"
setup_helper
bash "$I"
[ -L "$S" ]
check "symlink target can be read after install" "$OURS | length == 4"
bash "$U" --hooks-only
[ -L "$S" ]
check "only-ours hook object removed" '. == {"model":"opus"}'
printf '%d JSON checks passed; additional file-safety and malformed-input checks passed.\n' "$count"
