#!/bin/bash
# Remove only Whisky Claude's own app and hook setup. Preserve shared state.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_NAME="Whisky Claude"
INSTALL_PATH="/Applications/${TARGET_NAME}.app"

case "${1:-}" in
  ""|--hooks-only) ;;
  *) echo "Usage: $0 [--hooks-only]" >&2; exit 2 ;;
esac

# Keep the helper usable if settings could not be read or changed.
"$HERE/install-hooks.sh" --remove
rm -f "$HOME/.claude/scripts/whisky-claude-event.sh"
if [ "${1:-}" = --hooks-only ]; then exit 0; fi

echo "→ quitting app"
osascript -e "tell application \"${TARGET_NAME}\" to quit" 2>/dev/null || true
sleep 0.5
echo "→ removing app bundle"
rm -rf "$INSTALL_PATH"

echo "→ removing Login Item"
osascript <<APPLE 2>/dev/null || echo "  Remove the Login Item in System Settings if it is still listed." >&2
tell application "System Events"
    if exists login item "${TARGET_NAME}" then delete login item "${TARGET_NAME}"
end tell
APPLE

echo "✓ Whisky Claude uninstalled. Shared events, logs and legacy hooks were kept."
