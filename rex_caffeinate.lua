-- rex_caffeinate.lua
--
-- Rex actions to control the rex-caffeinate "agent-awake" watcher.
-- Load from ~/.config/rex/init.lua with:
--
--   require("rex_caffeinate")
--
-- Then control it as a Rex command or from the command palette:
--
--   rex do caffeinate_agents_enable     start the watcher
--   rex do caffeinate_agents_disable    stop it (releases any hold)
--   rex do caffeinate_agents_status     show state
--   rex do caffeinate_agents_restart    restart the watcher

local HOME = os.getenv("HOME")
local LABEL = os.getenv("REX_CAFFEINATE_LABEL") or "com.rex-caffeinate.agent-awake"
local PLIST = HOME .. "/Library/LaunchAgents/" .. LABEL .. ".plist"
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

-- Show a macOS notification so palette invocations have visible feedback.
-- Failure is ignored so a notification problem never breaks the action.
local function notify(text)
  pcall(function()
    rex.exec({ "osascript", "-e",
      string.format('display notification %q with title %q', text, "rex-caffeinate") },
      { timeout = 10 })
  end)
end

rex.action{
  name     = "caffeinate_agents_enable",
  title    = "Caffeinate Agents Enable",
  category = "Caffeinate",
  run      = function()
    if not exists(PLIST) then
      notify("Not installed — run install.sh first")
      return "not installed — run install.sh from the repository first"
    end
    if loaded() then
      notify("Caffeinate Agents already enabled")
      return "already enabled"
    end
    local r = launchctl("bootstrap", "gui/" .. uid(), PLIST)
    if r and r.ok then
      notify("Caffeinate Agents enabled")
      return "enabled"
    end
    notify("Failed to enable Caffeinate Agents")
    return "failed to enable: " .. tostring(r and r.stderr or "unknown error")
  end,
}

rex.action{
  name     = "caffeinate_agents_disable",
  title    = "Caffeinate Agents Disable",
  category = "Caffeinate",
  run      = function()
    if not loaded() then
      notify("Caffeinate Agents already disabled")
      return "already disabled"
    end
    local r = launchctl("bootout", "gui/" .. uid() .. "/" .. LABEL)
    if r and r.ok then
      notify("Caffeinate Agents disabled")
      return "disabled"
    end
    notify("Failed to disable Caffeinate Agents")
    return "failed to disable: " .. tostring(r and r.stderr or "unknown error")
  end,
}

rex.action{
  name     = "caffeinate_agents_status",
  title    = "Caffeinate Agents Status",
  category = "Caffeinate",
  run      = function()
    local summary = "service: " .. (loaded() and "running" or "not running")
    notify("Caffeinate Agents — " .. summary)
    local lines = {}
    lines[#lines + 1] = summary
    lines[#lines + 1] = "log:"
    lines[#lines + 1] = log_tail()
    return table.concat(lines, "\n")
  end,
}

rex.action{
  name        = "caffeinate_agents_restart",
  title       = "Caffeinate Agents Restart",
  description = "Stop and start the watcher",
  category    = "Caffeinate",
  run         = function()
    if not exists(PLIST) then
      notify("Not installed — run install.sh first")
      return "not installed — run install.sh from the repository first"
    end
    launchctl("bootout", "gui/" .. uid() .. "/" .. LABEL)
    local r = launchctl("bootstrap", "gui/" .. uid(), PLIST)
    if r and r.ok then
      notify("Caffeinate Agents restarted")
      return "restarted"
    end
    notify("Failed to restart Caffeinate Agents")
    return "failed to restart: " .. tostring(r and r.stderr or "unknown error")
  end,
}
