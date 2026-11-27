#!/usr/bin/env bash
set -euo pipefail

LABEL="${REX_CAFFEINATE_LABEL:-com.rex-caffeinate.agent-awake}"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
SCRIPT_DEST="$HOME/.config/rex/agent-awake.lua"
ACTIONS_DEST="$HOME/.config/rex/rex_caffeinate.lua"

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$PLIST" "$SCRIPT_DEST" "$ACTIONS_DEST"

# Remove the shell CLI symlink if we installed it.
if command -v brew >/dev/null 2>&1; then
  rm -f "$(brew --prefix)/bin/rex-caffeinate"
else
  rm -f "$HOME/.local/bin/rex-caffeinate"
fi

echo "uninstalled $LABEL"
echo "left $HOME/.config/rex/init.lua and agent-awake.json (and agent-awake.off) in place; remove them if you like."
