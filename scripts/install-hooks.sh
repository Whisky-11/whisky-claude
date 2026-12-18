#!/bin/bash
# Idempotently install Whisky Claude hooks into ~/.claude/settings.json.
# Safe to re-run. Creates a timestamped backup of settings.json before modifying.
#
# Merge, never replace: for each of the 4 events we first drop any existing
# Whisky Claude handler (any hook whose command references wc-event.sh — this
# also cleans up entries written by older installers), then APPEND one fresh
# matcher group. Every other hook the user has configured is left untouched.

set -euo pipefail

SETTINGS="$HOME/.claude/settings.json"
HELPER="$HOME/.claude/scripts/wc-event.sh"

if [ ! -f "$HELPER" ]; then
    echo "ERROR: helper script not installed at $HELPER" >&2
    echo "Copy first: cp scripts/dot-claude/wc-event.sh ~/.claude/scripts/" >&2
    exit 1
fi

if [ ! -f "$SETTINGS" ]; then
    echo "ERROR: $SETTINGS does not exist. Run Claude Code at least once first." >&2
    exit 1
fi

# Backup before modifying
cp "$SETTINGS" "$SETTINGS.bak.$(date +%s)"

# Write the temp file next to settings.json so the final mv is an atomic
# rename on the same filesystem.
tmp=$(mktemp "$SETTINGS.tmp.XXXXXX")
trap 'rm -f "$tmp"' EXIT

# $HELPER is passed with --arg (never spliced into the jq program) and
# shell-quoted with @sh, so a HOME containing spaces or quotes still yields a
# valid command line. `async: true` runs the helper in the background so the
# pet never delays Claude Code (see https://code.claude.com/docs/en/hooks,
# "Command hook fields"). Notification is limited to the two notification
# types that mean "Claude is waiting on you": permission_prompt, idle_prompt.
jq --arg helper "$HELPER" '
  def is_ours: ((.command? // "") | type == "string" and contains("wc-event.sh"));
  def strip_ours:
    map(if (.hooks | type) == "array"
        then .hooks |= map(select(is_ours | not))
        else . end)
    | map(select(((.hooks | type) == "array" and (.hooks | length) == 0) | not));
  def entry($arg; $matcher):
    (if $matcher == null then {} else {matcher: $matcher} end)
    + {hooks: [{type: "command",
                command: (($helper | @sh) + " " + $arg),
                async: true}]};
  def wire($event; $arg; $matcher):
    .[$event] = (((.[$event] // []) | strip_ours) + [entry($arg; $matcher)]);

  .hooks = ((.hooks // {})
    | wire("Stop";             "done";      null)
    | wire("Notification";     "attention"; "permission_prompt|idle_prompt")
    | wire("PreToolUse";       "working";   null)
    | wire("UserPromptSubmit"; "thinking";  null))
' "$SETTINGS" > "$tmp"
mv "$tmp" "$SETTINGS"
trap - EXIT

echo "✓ Whisky Claude hooks installed in $SETTINGS"
echo "  Backup: $SETTINGS.bak.*"
echo "  Hook invocations log: ~/.claude/logs/wc-event.log"
