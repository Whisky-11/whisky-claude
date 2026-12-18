#!/bin/bash
# Whisky Claude — reverse install.sh.
# 1. Quit running instance
# 2. Remove /Applications/Whisky Claude.app
# 3. Remove Whisky Claude's own hook handlers (preserve any others)
# 4. Remove pet-event helper
# 5. Remove Login Item

set -uo pipefail

TARGET_NAME="Whisky Claude"
INSTALL_PATH="/Applications/${TARGET_NAME}.app"
SETTINGS="$HOME/.claude/settings.json"

echo "→ quitting app"
osascript -e "tell application \"${TARGET_NAME}\" to quit" 2>/dev/null || true
sleep 0.5

echo "→ removing app bundle"
rm -rf "$INSTALL_PATH"

echo "→ removing hooks from settings.json"
if [ -f "$SETTINGS" ]; then
    cp "$SETTINGS" "$SETTINGS.bak.$(date +%s)"
    tmp=$(mktemp "$SETTINGS.tmp.XXXXXX")
    # Remove ONLY Whisky Claude's own handlers (any hook whose command
    # references wc-event.sh), in every event. Matcher groups left with no
    # handlers are dropped, then events left with no groups, then an empty
    # "hooks" object. Everything else the user configured is preserved.
    if jq '
        def is_ours: ((.command? // "") | type == "string" and contains("wc-event.sh"));
        def strip_ours:
          map(if (.hooks | type) == "array"
              then .hooks |= map(select(is_ours | not))
              else . end)
          | map(select(((.hooks | type) == "array" and (.hooks | length) == 0) | not));
        if (.hooks | type) == "object" then
          .hooks |= (with_entries(if (.value | type) == "array"
                                  then .value |= strip_ours else . end)
                     | with_entries(select((.value | type) != "array"
                                           or (.value | length) > 0)))
          | if .hooks == {} then del(.hooks) else . end
        else . end' "$SETTINGS" > "$tmp"; then
        mv "$tmp" "$SETTINGS"
    else
        rm -f "$tmp"
        echo "  ✗ could not parse $SETTINGS — left unchanged; remove the wc-event.sh hooks by hand" >&2
    fi
fi

echo "→ removing pet-event helper"
rm -f ~/.claude/scripts/wc-event.sh

echo "→ removing Login Item"
osascript <<EOF 2>/dev/null || true
tell application "System Events"
    if exists login item "${TARGET_NAME}" then delete login item "${TARGET_NAME}"
end tell
EOF

# pet-events directory is intentionally left alone (could contain unprocessed
# events from other tools); remove manually if you want.

echo "✓ Whisky Claude uninstalled."
