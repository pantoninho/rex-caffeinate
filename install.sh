#!/usr/bin/env bash
set -euo pipefail

LABEL="${REX_CAFFEINATE_LABEL:-com.rex-caffeinate.agent-awake}"
DEST_DIR="$HOME/.config/rex"
SCRIPT_DEST="$DEST_DIR/agent-awake.lua"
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
chmod 644 "$SCRIPT_DEST"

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
  <key>StandardOutPath</key>
  <string>$LOG_FILE</string>
  <key>StandardErrorPath</key>
  <string>$LOG_FILE</string>
</dict>
</plist>
EOF

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"

echo "installed: $SCRIPT_DEST"
echo "launched:  $LABEL"
echo "logs:      $LOG_FILE"
echo
echo "configure by creating $DEST_DIR/agent-awake.json (see README)."
