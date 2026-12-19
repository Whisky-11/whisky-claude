#!/bin/bash
# Install or remove Whisky Claude's exact hook registrations, preserving other hooks.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETTINGS="$HOME/.claude/settings.json"
HELPER="$HOME/.claude/scripts/whisky-claude-event.sh"
LEGACY="$HOME/.claude/scripts/wc-event.sh"

mode=install
preflight=0
case "${1:-}" in
  "") ;;
  --check) preflight=1 ;;
  --remove) mode=remove ;;
  *) echo "Usage: $0 [--check|--remove]" >&2; exit 2 ;;
esac
if [ ! -f "$SETTINGS" ]; then
  if [ "$mode" = remove ]; then exit 0; fi
  echo "ERROR: $SETTINGS does not exist. Run Claude Code once first." >&2
  exit 1
fi
command -v jq >/dev/null || { echo "ERROR: jq is required to manage Claude hooks." >&2; exit 1; }
SETTINGS="$(realpath "$SETTINGS")"
transform() { jq --arg helper "$HELPER" --arg legacy "$LEGACY" --arg mode "$mode" -f "$HERE/manage-hooks.jq" "$SETTINGS"; }
if [ "$preflight" = 1 ]; then transform >/dev/null; exit; fi
if [ "$mode" = install ] && [ ! -x "$HELPER" ]; then
  echo "ERROR: executable helper not found at $HELPER" >&2
  exit 1
fi

# Write near the actual settings file (including symlink targets) for an atomic
# rename, and keep the permissions of the original.
tmp=$(mktemp "$SETTINGS.tmp.XXXXXX")
trap 'rm -f "$tmp"' EXIT
cp -p "$SETTINGS" "$tmp"
transform > "$tmp"
if cmp -s "$SETTINGS" "$tmp"; then exit 0; fi
backup="$(mktemp "$SETTINGS.bak.$(date +%s).XXXXXX")"
cp -p "$SETTINGS" "$backup"
mv "$tmp" "$SETTINGS"
echo "✓ Whisky Claude hooks updated. Backup: $backup"
