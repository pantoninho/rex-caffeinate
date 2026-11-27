-- agent-awake.lua
--
-- Keep this Mac awake while any agent reports "working" via the Rex
-- Program Status Protocol (OSC 7501), and let it sleep again when the
-- last one stops.
--
-- Run manually:
--   rex do agent-awake.lua --all
--
-- Or install as a background launchd agent:
--   ./install.sh
--
-- Configuration (all fields optional):
--   ~/.config/rex/agent-awake.json   (see README for the schema)
--
-- Emergency stop (an absolute veto, checked before every hold):
--   touch ~/.config/rex/agent-awake.off
--   REX_AGENT_AWAKE=off  (or set it in the launchd environment)

local HOME = os.getenv("HOME")
local CONFIG_PATH = HOME .. "/.config/rex/agent-awake.json"
local OFF_PATH    = HOME .. "/.config/rex/agent-awake.off"
local CAFFEINATE  = "/usr/bin/caffeinate"
local TERMINAL    = "com.superlogical.terminal"
-- The rex CLI binary. Set by install.sh in the launchd plist environment; in a
-- terminal, PATH lookup finds it.
local REX_BIN     = os.getenv("REX_BIN") or "rex"

local defaults = {
  mode                    = "sleep", -- "sleep" (screen may sleep) | "display"
  battery_floor           = 15,      -- release at/below this % while on battery; 0 = off
  treat_blocked_as_active = false,   -- also hold through "blocked" (waiting on user)
  deadman_seconds         = 1800,    -- caffeinate auto-expires after this; 0 = off
  notify                  = false,   -- macOS notification on hold/release
}

-- ---------------------------------------------------------------------------
-- Config
-- ---------------------------------------------------------------------------

local function load_config()
  local cfg = {}
  local f = io.open(CONFIG_PATH, "r")
  if f then
    local text = f:read("*a")
    f:close()
    local decoded, err = rex.json.decode(text)
    if type(decoded) ~= "table" then
      rex.log("warn", "agent-awake: ignoring invalid config: " .. tostring(err))
      decoded = {}
    end
    for k, v in pairs(decoded) do cfg[k] = v end
  end
  for k, v in pairs(defaults) do
    if cfg[k] == nil then cfg[k] = v end
  end
  if cfg.mode ~= "display" then cfg.mode = "sleep" end
  return cfg
end

local cfg = load_config()

-- ---------------------------------------------------------------------------
-- State
--
-- `active` holds one entry per live status record, keyed by
-- block_id .. "/" .. status_id, where status_id is "" for the root record.
-- The invariant is: hold caffeinate while `active` is non-empty.
-- A parent reporting "idle"/"blocked" does not hide a child record that is
-- still "working", because each record is tracked independently.
-- ---------------------------------------------------------------------------

local active = {} -- key -> { block_id = ..., state = ..., app = ... }
local hold   = nil -- caffeinate handle from rex.exec.start, or nil
local own_pid = nil -- this rex do process's PID, for caffeinate -w

local function is_active(state)
  if state == "working" then return true end
  if cfg.treat_blocked_as_active and state == "blocked" then return true end
  return false
end

local function count_active()
  local n = 0
  for _ in pairs(active) do n = n + 1 end
  return n
end

-- ---------------------------------------------------------------------------
-- macOS helpers
-- ---------------------------------------------------------------------------

local function notify(title, text)
  if not cfg.notify then return end
  pcall(function()
    rex.exec{ "osascript", "-e",
      string.format('display notification %q with title %q', text, title) }
  end)
end

-- Returns on_battery, percent_or_nil. Best effort; nil,nil on any failure.
local function battery()
  local r = rex.exec{ "pmset", "-g", "batt" }
  if not r or not r.ok or not r.stdout then return nil, nil end
  local on_battery = r.stdout:find("Battery Power", 1, true) ~= nil
  local pct = r.stdout:match("(%d+)%%")
  return on_battery, pct and tonumber(pct) or nil
end

local function vetoed()
  if os.getenv("REX_AGENT_AWAKE") == "off" then return true end
  local f = io.open(OFF_PATH, "r")
  if f then f:close(); return true end
  return false
end

local function below_battery_floor()
  if cfg.battery_floor <= 0 then return false end
  local on_battery, pct = battery()
  return on_battery == true and pct ~= nil and pct <= cfg.battery_floor
end

-- ---------------------------------------------------------------------------
-- Hold management
-- ---------------------------------------------------------------------------

local function caffeinate_args()
  local args = { CAFFEINATE }
  if cfg.mode == "display" then
    args[#args + 1] = "-di"
  else
    args[#args + 1] = "-i"
  end
  -- Die when this watcher process exits, so a crash or Ctrl-C can't leave
  -- caffeinate running. (detach=true below otherwise lets it outlive us.)
  if own_pid then
    args[#args + 1] = "-w"
    args[#args + 1] = tostring(own_pid)
  end
  if cfg.deadman_seconds > 0 then
    args[#args + 1] = "-t"
    args[#args + 1] = tostring(cfg.deadman_seconds)
  end
  return args
end

-- Detect our own PID (declared above) so caffeinate -w can bind to us.
local function detect_own_pid()
  local r = rex.exec{ "sh", "-c", "echo $PPID" }
  if r and r.ok and r.stdout then
    local pid = r.stdout:match("%d+")
    if pid then own_pid = tonumber(pid) end
  end
end

detect_own_pid()

local function start_hold()
  if hold then return end
  if vetoed() then
    rex.log("info", "agent-awake: hold suppressed (off flag or REX_AGENT_AWAKE=off)")
    return
  end
  if below_battery_floor() then
    rex.log("info", "agent-awake: hold suppressed (battery floor)")
    return
  end
  -- detach = true keeps caffeinate alive after this handler/timer returns;
  -- without it Rex stops the command as soon as start_hold() returns, which
  -- would release the hold immediately.
  hold = rex.exec.start(caffeinate_args(), { detach = true })
  if not hold then
    rex.log("warn", "agent-awake: failed to start caffeinate")
    return
  end
  rex.log("info", "agent-awake: holding sleep (" .. cfg.mode .. ")")
  notify("rex-agent-awake", "Keeping this Mac awake")
end

local function stop_hold(reason)
  if not hold then return end
  hold:kill()
  hold = nil
  rex.log("info", "agent-awake: released sleep (" .. tostring(reason) .. ")")
  notify("rex-agent-awake", "Sleep allowed again")
end

-- Restart caffeinate so its -t deadman timer starts fresh. The new instance
-- is started before the old one is killed, so there is no gap in the hold.
local function refresh_hold()
  if not hold then return end
  local old = hold
  local new = rex.exec.start(caffeinate_args(), { detach = true })
  if new then
    hold = new
    old:kill()
  else
    hold = old
    rex.log("warn", "agent-awake: failed to refresh caffeinate")
  end
end

local function recompute()
  if count_active() > 0 then
    start_hold()
  else
    stop_hold("no agents working")
  end
end

-- ---------------------------------------------------------------------------
-- Events (all sessions; --all scope)
-- ---------------------------------------------------------------------------

rex.on("terminal.program_status_changed", function(ctx, ev)
  local key = ctx.block_id .. "/" .. ev.id
  if is_active(ev.record.state) then
    active[key] = {
      block_id = ctx.block_id,
      state    = ev.record.state,
      app      = ev.record.app,
    }
  else
    active[key] = nil
  end
  recompute()
end)

rex.on("terminal.program_status_removed", function(ctx, ev)
  for _, id in ipairs(ev.ids or {}) do
    active[ctx.block_id .. "/" .. id] = nil
  end
  recompute()
end)

-- A closed terminal drops its records; release anything we tracked for it.
rex.on("block_closed", function(ctx, ev)
  local prefix = ev.block_id .. "/"
  for key in pairs(active) do
    if key:sub(1, #prefix) == prefix then
      active[key] = nil
    end
  end
  recompute()
end)

-- ---------------------------------------------------------------------------
-- Periodic reconciliation
--
-- Re-reads the current status of every tracked block, so a missed or
-- out-of-order event can't pin the machine awake. Also re-attempts the hold
-- when it was suppressed by the battery floor or the veto flag, and refreshes
-- the deadman timer.
-- ---------------------------------------------------------------------------

local function reconcile()
  local blocks = {}
  for key in pairs(active) do
    blocks[key:match("^(.-)/")] = true
  end

  for block_id in pairs(blocks) do
    local ok, res = pcall(rex.block.call, TERMINAL, "program_status",
                          { block_id = block_id })

    if not ok or type(res) ~= "table" or type(res.records) ~= "table" then
      -- Block is gone or unreadable: drop everything tracked for it.
      for key in pairs(active) do
        if key:sub(1, #block_id) == block_id then active[key] = nil end
      end
    else
      local working = {}
      for _, rec in ipairs(res.records) do
        if is_active(rec.state) then
          working[block_id .. "/" .. (rec.id or "")] = true
        end
      end
      for key in pairs(active) do
        if key:sub(1, #block_id) == block_id and not working[key] then
          active[key] = nil
        end
      end
      for key in pairs(working) do
        active[key] = active[key] or { block_id = block_id }
      end
    end
  end
end

-- ---------------------------------------------------------------------------
-- Startup seeding
--
-- Event handlers only see reports that arrive after they are registered, so
-- agents already working when this watcher starts would be missed until their
-- next report. Seed from every terminal's current program_status instead.
-- The installed launchd job runs with --all, so seeding all sessions matches
-- what the handlers listen to.
-- ---------------------------------------------------------------------------

local function seed_block(bid)
  -- The in-process rex.block.call returns empty program_status records under
  -- a launchd connection, so read them through a fresh CLI invocation, which
  -- connects and reads the records reliably.
  local r = rex.exec{ REX_BIN, "block", "call", "-b", bid, "program_status" }
  if not r or not r.ok or not r.stdout then return end
  local data = rex.json.decode(r.stdout)
  if type(data) ~= "table" or type(data.records) ~= "table" then return end
  for _, rec in ipairs(data.records) do
    if is_active(rec.state) then
      local id = rec.id or ""
      active[bid .. "/" .. id] = {
        block_id = bid,
        state    = rec.state,
        app      = rec.app,
      }
    end
  end
end

local function seed_session(sid)
  -- A session's blocks can only be listed after the stream is attached to
  -- that session, so attach first (attach also returns the current view).
  local attached = rex.session.attach{ session_id = sid }
  if type(attached) ~= "table" then return end
  local res = rex.session.list_blocks{ session_id = sid }
  if type(res) ~= "table" or type(res.blocks) ~= "table" then return end
  for _, b in ipairs(res.blocks) do
    if b.creator_name == TERMINAL and b.block_id then
      seed_block(b.block_id)
    end
  end
end

local function seed()
  local res = rex.call("session.list")
  if type(res) ~= "table" or type(res.sessions) ~= "table" then return end
  for _, s in ipairs(res.sessions) do
    if s.session_id then seed_session(s.session_id) end
  end
  -- Attaching to individual sessions above may have narrowed event scope;
  -- restore the all-sessions scope the --all flag gave us.
  rex.call("session.attach_all", { event_scope = "all" })
  rex.log("info", "agent-awake: seeded " .. count_active() .. " active record(s)")
  recompute()
end

local tick_seconds = 60
if cfg.deadman_seconds > 0 then
  tick_seconds = math.max(60, math.floor(cfg.deadman_seconds / 2))
end

rex.every(tick_seconds, function()
  reconcile()
  recompute()
  if cfg.deadman_seconds > 0 and hold then
    refresh_hold()
  end
end)

seed()

rex.log("info", "agent-awake: watching all sessions (mode=" .. cfg.mode .. ")")
