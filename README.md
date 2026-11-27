# rex-caffeinate

Keep your Mac awake **only while an agent is actively working** in Rex, and let
it sleep again the moment the work stops. Screen sleep is left alone by default.

Built on Rex's [Program Status Protocol](https://www.superlogical.com/rex/docs/build/program-status.md)
(OSC 7501) — the same signal Rex itself uses to show working/blocked indicators
on tabs. No per-agent hooks, no polling of processes.

## How it works

A terminal holds a *set* of status records, not one. A main agent and its
subagents report independently:

```
root            state=blocked   (main agent waiting on you)
└── build/frontend  state=working   (subagent still running)
```

The watcher holds the sleep assertion while **any record, root or child, is
`working`**. `idle`, `done`, `error`, and `blocked` (by default) release only
that record's contribution — a child still `working` keeps the Mac awake even if
its parent reports `blocked`.

```sh
rex do agent-awake.lua --all
```

Under the hood it starts `caffeinate -i` while working, and stops it when the
last working record goes away.

## Install (background agent)

```sh
./install.sh
```

This copies the script to `~/.config/rex/agent-awake.lua`, writes a launchd
agent that runs it with `--all`, and loads it. It survives reboots and restarts
on crash. Uninstall with:

```sh
./uninstall.sh
```

## Configuration

Optional, at `~/.config/rex/agent-awake.json`. Every field is optional.

```json
{
  "mode": "sleep",
  "battery_floor": 15,
  "treat_blocked_as_active": false,
  "deadman_seconds": 1800,
  "notify": false
}
```

| Key | Default | Meaning |
| --- | --- | --- |
| `mode` | `sleep` | `sleep` keeps the system awake but lets the screen sleep (`caffeinate -i`). `display` keeps both awake (`caffeinate -di`). |
| `battery_floor` | `15` | On battery, don't hold at or below this percentage. `0` disables. |
| `treat_blocked_as_active` | `false` | When `true`, also hold through `blocked` (an agent waiting on you). Conservative fallback for agents that misreport subagent work as `blocked`. |
| `deadman_seconds` | `1800` | `caffeinate` auto-expires after this many seconds; the watcher refreshes it on a timer. `0` disables the timeout. |
| `notify` | `false` | macOS notification on hold/release. |

## Emergency stop

Create the veto file (checked before every hold) or set the env var:

```sh
touch ~/.config/rex/agent-awake.off   # stop holding; delete the file to resume
REX_AGENT_AWAKE=off rex do agent-awake.lua --all
```

## Limitations

- **macOS only** today (uses `caffeinate`). Linux (`systemd-inhibit`) and
  Windows are planned.
- **Lid-closed operation is intentionally out of scope.** This prevents idle
  sleep with the lid open; it does not fight macOS's clamshell behavior.
- Only agents that emit OSC 7501 status are detected. Claude Code, Codex, and Pi
  do. For others, a process-name fallback is planned.
- Agents already running *before* the watcher starts are not seen until their
  next status report. Startup seeding is planned.

## Roadmap

- Seed status from existing terminals on startup
- `/caffeinate`-style controls (`status`, `stop`, `mode`)
- Process-name fallback for agents that don't emit OSC 7501
- Linux (`systemd-inhibit`) and Windows support

## License

MIT — see [LICENSE](LICENSE).
