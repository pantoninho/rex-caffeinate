#!/usr/bin/env bash
set -euo pipefail

LABEL="${REX_CAFFEINATE_LABEL:-com.rex-caffeinate.agent-awake}"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
SCRIPT_DEST="$HOME/.config/rex/agent-awake.lua"

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$PLIST" "$SCRIPT_DEST"

echo "uninstalled $LABEL"
echo "left ~/.config/rex/agent-awake.json (and agent-awake.off) in place; remove them if you like."
