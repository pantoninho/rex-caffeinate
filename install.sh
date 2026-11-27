#!/usr/bin/env bash
set -euo pipefail

LABEL="${REX_CAFFEINATE_LABEL:-com.rex-caffeinate.agent-awake}"
DEST_DIR="$HOME/.config/rex"
SCRIPT_DEST="$DEST_DIR/agent-awake.lua"
ACTIONS_DEST="$DEST_DIR/rex_caffeinate.lua"
INIT_LUA="$DEST_DIR/init.lua"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG_DIR="$HOME/Library/Logs"
LOG_FILE="$LOG_DIR/rex-agent-awake.log"

here="$(cd "$(dirname "$0")" && pwd)"

if ! command -v rex >/dev/null 2>&1; then
  echo "error: 'rex' not found on PATH" >&2
  echo "install the Rex CLI first, then re-run this script." >&2
  exit 1
fi
REX_BIN="$(command -v rex)"

mkdir -p "$DEST_DIR" "$LOG_DIR" "$(dirname "$PLIST")"
cp "$here/agent-awake.lua" "$SCRIPT_DEST"
cp "$here/rex_caffeinate.lua" "$ACTIONS_DEST"
chmod 644 "$SCRIPT_DEST" "$ACTIONS_DEST"

# Wire the Rex actions into init.lua so `rex do caffeinate-*` works.
require_line='require("rex_caffeinate")'
if [ -f "$INIT_LUA" ]; then
  if ! grep -qF 'require("rex_caffeinate")' "$INIT_LUA"; then
    printf '\n%s\n' "$require_line" >> "$INIT_LUA"
  fi
else
  printf '%s\n' "$require_line" > "$INIT_LUA"
fi

# Install the shell CLI (optional convenience) to the Homebrew bin if present.
if command -v brew >/dev/null 2>&1; then
  bin_dir="$(brew --prefix)/bin"
else
  bin_dir="$HOME/.local/bin"
fi
mkdir -p "$bin_dir"
ln -sf "$here/rex-caffeinate" "$bin_dir/rex-caffeinate"

# launchd does not expand ~, so substitute absolute paths here at install time.
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>$REX_BIN</string>
    <string>do</string>
    <string>$SCRIPT_DEST</string>
    <string>--all</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>AbandonProcessGroup</key>
  <false/>
  <key>EnvironmentVariables</key>
  <dict>
    <key>REX_BIN</key>
    <string>$REX_BIN</string>
  </dict>
  <key>StandardOutPath</key>
  <string>$LOG_FILE</string>
  <key>StandardErrorPath</key>
  <string>$LOG_FILE</string>
</dict>
</plist>
EOF

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"

# Reload config so the caffeinate-* actions become available.
rex config reload >/dev/null 2>&1 || true

echo "installed: $SCRIPT_DEST"
echo "actions:   $ACTIONS_DEST (loaded via $INIT_LUA)"
echo "cli:       $bin_dir/rex-caffeinate"
echo "launched:  $LABEL"
echo "logs:      $LOG_FILE"
echo
echo "control with:"
echo "  rex do caffeinate_agents_enable / caffeinate_agents_disable / caffeinate_agents_status / caffeinate_agents_restart"
echo "  rex-caffeinate toggle|start|stop|restart|status|log"
echo
echo "configure by creating $DEST_DIR/agent-awake.json (see README)."
