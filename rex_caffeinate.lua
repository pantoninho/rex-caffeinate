-- rex_caffeinate.lua
--
-- Rex actions to control the rex-caffeinate "agent-awake" watcher.
-- Load from ~/.config/rex/init.lua with:
--
--   require("rex_caffeinate")
--
-- Then control it as a Rex command or from the command palette:
--
--   rex do caffeinate_start    start the background watcher
--   rex do caffeinate_stop     stop it (and release any hold)
--   rex do caffeinate_status   show state
--   rex do caffeinate_off      temporary veto: keep the watcher, don't hold
--   rex do caffeinate_on       clear the veto

local HOME = os.getenv("HOME")
local LABEL = os.getenv("REX_CAFFEINATE_LABEL") or "com.rex-caffeinate.agent-awake"
local PLIST = HOME .. "/Library/LaunchAgents/" .. LABEL .. ".plist"
local OFF = HOME .. "/.config/rex/agent-awake.off"
local LOG = HOME .. "/Library/Logs/rex-agent-awake.log"

local function exists(path)
  local f = io.open(path, "r")
  if f then f:close(); return true end
  return false
end

local function launchctl(...)
  return rex.exec({ "launchctl", ... })
end

local function uid()
  local r = rex.exec{ "id", "-u" }
  if r and r.ok and r.stdout then
    local u = r.stdout:match("%d+")
    if u then return tonumber(u) end
  end
  return 0
end

local function loaded()
  local r = launchctl("list")
  return r and r.ok and r.stdout and r.stdout:find(LABEL, 1, true) ~= nil
end

local function log_tail()
  local r = rex.exec{ "tail", "-n", "6", LOG }
  if r and r.ok and r.stdout then return r.stdout end
  return "(no log yet)"
end

rex.action{
  name  = "caffeinate_start",
  title = "Start Agent Sleep Prevention",
  run   = function()
    if not exists(PLIST) then
      return "not installed — run install.sh from the repository first"
    end
    os.remove(OFF)
    if loaded() then
      return "already running"
    end
    local r = launchctl("bootstrap", "gui/" .. uid(), PLIST)
    if r and r.ok then
      return "started agent sleep prevention"
    end
    return "failed to start: " .. tostring(r and r.stderr or "unknown error")
  end,
}

rex.action{
  name  = "caffeinate_stop",
  title = "Stop Agent Sleep Prevention",
  run   = function()
    if not loaded() then
      return "not running"
    end
    local r = launchctl("bootout", "gui/" .. uid() .. "/" .. LABEL)
    if r and r.ok then
      return "stopped agent sleep prevention"
    end
    return "failed to stop: " .. tostring(r and r.stderr or "unknown error")
  end,
}

rex.action{
  name  = "caffeinate_off",
  title = "Agent Sleep Prevention: Temporary Veto",
  run   = function()
    rex.exec{ "mkdir", "-p", HOME .. "/.config/rex" }
    local f = io.open(OFF, "w")
    if f then f:close() end
    return "holding suppressed — run caffeinate_on to resume"
  end,
}

rex.action{
  name  = "caffeinate_on",
  title = "Agent Sleep Prevention: Clear Veto",
  run   = function()
    os.remove(OFF)
    return "holding resumed"
  end,
}

rex.action{
  name  = "caffeinate_status",
  title = "Agent Sleep Prevention Status",
  run   = function()
    local lines = {}
    lines[#lines + 1] = "service: " .. (loaded() and "running" or "not running")
    lines[#lines + 1] = "veto:    " .. (exists(OFF) and "on (holding suppressed)" or "off")
    lines[#lines + 1] = "log:"
    lines[#lines + 1] = log_tail()
    return table.concat(lines, "\n")
  end,
}
