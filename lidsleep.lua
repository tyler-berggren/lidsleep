-- lidsleep — a menu bar icon that shows when your Mac will stay awake with the lid closed.
--
-- A Hammerspoon module, installed by install.sh. https://github.com/tyler-berggren/lidsleep
--
--   lid sleep off   ☕︎ in the menu bar: closing the lid will NOT sleep the Mac
--   lid sleep on    no icon (the macOS default), or a dim ☾ with "show": "always"
--   click the icon  see the state and switch it; macOS asks for your password
--
-- It reads `pmset -g` every few seconds and after the Mac wakes, so a change made in a
-- terminal (`lidsleep off`, `sudo pmset -a disablesleep 1`) shows up on its own.
--
-- Settings: ~/.config/lidsleep/config.json (every key optional)
--   show       "awake" (default): an icon only while lid sleep is off; "always": an icon in
--              both states
--   awakeIcon  menu bar text while lid sleep is off; default "☕︎"
--   sleepIcon  menu bar text while lid sleep is on, with "show": "always"; default "☾"
--   interval   seconds between checks; default 5

require("hs.ipc") -- lets `hs -c` (and install.sh --status) talk to Hammerspoon

local M = {}

local HOME = os.getenv("HOME")
M.configPath = HOME .. "/.config/lidsleep/config.json"

local defaults = { show = "awake", awakeIcon = "☕︎", sleepIcon = "☾", interval = 5 }
local cfg = {}
local item = nil         -- the hs.menubar item, while one is shown
local disabled = nil     -- true: lid sleep off (stays awake); false: on; nil: not read yet
local checking = false
local switching = false
local timer, wakeWatcher

local function loadConfig()
  cfg = {}
  for k, v in pairs(defaults) do cfg[k] = v end
  local f = io.open(M.configPath, "r")
  if not f then return end
  local ok, data = pcall(hs.json.decode, f:read("*a"))
  f:close()
  if ok and type(data) == "table" then
    for k, v in pairs(data) do cfg[k] = v end
  else
    print("lidsleep: couldn't read " .. M.configPath .. "; using defaults")
  end
  cfg.interval = tonumber(cfg.interval) or defaults.interval
  if cfg.interval < 1 then cfg.interval = 1 end
end

local function setDisabled(value)
  switching = true
  if item then item:setTitle("…") end
  local cmd = "do shell script \"/usr/bin/pmset -a disablesleep " .. value .. "\" with administrator privileges"
  -- osascript runs as its own task, so Hammerspoon (and other modules' hotkeys) keep working
  -- while the password dialog is up.
  hs.task.new("/usr/bin/osascript", function(code, _, err)
    switching = false
    if code ~= 0 and not (err or ""):match("%-128") then -- -128: the user clicked Cancel
      hs.alert.show("lidsleep: couldn't change the setting")
      print("lidsleep: " .. (err or ""))
    end
    M.refresh()
  end, { "-e", cmd }):start()
end

local function menu()
  local state = disabled and "Lid sleep is OFF: the Mac stays awake with the lid closed"
    or "Lid sleep is ON: closing the lid sleeps the Mac"
  return {
    { title = state, disabled = true },
    { title = "-" },
    { title = "Sleep when the lid closes (normal)", checked = disabled == false,
      disabled = switching or disabled == false, fn = function() setDisabled(0) end },
    { title = "Stay awake with the lid closed", checked = disabled == true,
      disabled = switching or disabled == true, fn = function() setDisabled(1) end },
  }
end

local function render()
  local want = disabled == true or (disabled == false and cfg.show == "always")
  if not want then
    if item then item:delete(); item = nil end
    return
  end
  if not item then
    item = hs.menubar.new()
    item:setMenu(menu)
  end
  if disabled then
    item:setTitle(cfg.awakeIcon)
    item:setTooltip("lidsleep: the Mac stays awake with the lid closed")
  else
    item:setTitle(hs.styledtext.new(cfg.sleepIcon, { color = { white = 0.5, alpha = 0.6 } }))
    item:setTooltip("lidsleep: closing the lid sleeps the Mac")
  end
end

-- Read the current setting without blocking Hammerspoon.
function M.refresh()
  if checking then return end
  checking = true
  hs.task.new("/usr/bin/pmset", function(code, out)
    checking = false
    if code ~= 0 then return end
    local v = (out or ""):match("SleepDisabled%s+(%d)")
    disabled = (v == "1")
    render()
  end, { "-g" }):start()
end

function M.status()
  local state = disabled == nil and "not read yet"
    or (disabled and "lid sleep OFF (stays awake)" or "lid sleep ON (normal)")
  return string.format("%s; icon %s; show %s; every %ss", state,
    item and "shown" or "hidden", cfg.show, cfg.interval)
end

function M.start()
  M.stop()
  loadConfig()
  timer = hs.timer.doEvery(cfg.interval, M.refresh)
  wakeWatcher = hs.caffeinate.watcher.new(function(event)
    if event == hs.caffeinate.watcher.systemDidWake or event == hs.caffeinate.watcher.screensDidUnlock then
      M.refresh()
    end
  end):start()
  M.refresh()
end

function M.stop()
  if timer then timer:stop(); timer = nil end
  if wakeWatcher then wakeWatcher:stop(); wakeWatcher = nil end
  if item then item:delete(); item = nil end
end

M.start()

return M
