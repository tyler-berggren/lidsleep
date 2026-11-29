-- lidsleep — a menu bar icon that shows when your Mac will stay awake with the lid closed.
--
-- A Hammerspoon module, installed by install.sh. https://github.com/tyler-berggren/lidsleep
--
--   lid sleep off   a coffee cup in the menu bar: closing the lid will NOT sleep the Mac
--   lid sleep on    no icon (the macOS default), or a dim ☾ with "show": "always"
--   click the icon  see the state and switch it (macOS asks for your password, unless
--                   install.sh --passwordless added a sudo rule for it); also in its menu:
--                   "Show this icon while lid sleep is on" (the "show" setting) and
--                   "Open at login" (Hammerspoon's own; it never changes the lid setting)
--
-- It reads `pmset -g` every few seconds and after the Mac wakes, so a change made in a
-- terminal (`lidsleep`, `sudo pmset -a disablesleep 1`) shows up on its own.
--
-- Settings: ~/.config/lidsleep/config.json (every key optional)
--   show       "awake" (default): an icon only while lid sleep is off; "always": an icon in
--              both states
--   awakeIcon  the icon while lid sleep is off: "cup" (default, a drawn coffee cup) or any text,
--              such as an emoji
--   sleepIcon  the icon while lid sleep is on, with "show": "always": "moon" (default) or any text
--   interval   seconds between checks; default 5
--   iconSize   font size for a text icon; default 18
--   iconOffset points to move a text icon down (negative: up) if it sits off-centre; default 0

require("hs.ipc") -- lets `hs -c` (and install.sh --status) talk to Hammerspoon

local M = {}

local HOME = os.getenv("HOME")
M.configPath = HOME .. "/.config/lidsleep/config.json"

local defaults = { show = "awake", awakeIcon = "cup", sleepIcon = "moon", interval = 5, iconSize = 18, iconOffset = 0 }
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
  cfg.iconSize = tonumber(cfg.iconSize) or defaults.iconSize
  cfg.iconOffset = tonumber(cfg.iconOffset) or defaults.iconOffset
end

-- Change one setting in config.json, keeping the rest of the file. nil removes the key (back to
-- the default). Writes through a symlink, e.g. to a dotfiles repo.
local function configSet(key, value)
  local data = {}
  local f = io.open(M.configPath, "r")
  if f then
    local ok, d = pcall(hs.json.decode, f:read("*a"))
    f:close()
    if ok and type(d) == "table" then data = d end
  end
  data[key] = value
  os.execute("/bin/mkdir -p '" .. HOME .. "/.config/lidsleep'")
  local out = io.open(M.configPath, "w")
  if not out then hs.alert.show("lidsleep: couldn't save " .. M.configPath); return end
  out:write(next(data) and hs.json.encode(data, true) or "{}", "\n")
  out:close()
  cfg[key] = value == nil and defaults[key] or value
end

-- Hammerspoon runs lidsleep, so opening at login is Hammerspoon's own setting (it applies to
-- everything else Hammerspoon runs too). It only starts the icon; it never changes the lid setting.
local function toggleLogin()
  hs.autoLaunch(not hs.autoLaunch())
end

local function toggleAlwaysShow()
  configSet("show", cfg.show ~= "always" and "always" or nil)
  M.refresh()
end

-- Ask for the admin password with the macOS dialog. osascript runs as its own task, so
-- Hammerspoon (and other modules' hotkeys) keep working while the dialog is up.
local function setWithPassword(value)
  local cmd = "do shell script \"/usr/bin/pmset -a disablesleep " .. value .. "\" with administrator privileges"
  hs.task.new("/usr/bin/osascript", function(code, _, err)
    switching = false
    if code ~= 0 and not (err or ""):match("%-128") then -- -128: the user clicked Cancel
      hs.alert.show("lidsleep: couldn't change the setting")
      print("lidsleep: " .. (err or ""))
    end
    M.refresh()
  end, { "-e", cmd }):start()
end

local function setDisabled(value)
  switching = true
  -- Without a password when install.sh --passwordless added the sudo rule for this exact command;
  -- sudo -n fails at once otherwise, and the password dialog takes over.
  hs.task.new("/usr/bin/sudo", function(code)
    if code == 0 then
      switching = false
      M.refresh()
    else
      setWithPassword(value)
    end
  end, { "-n", "/usr/bin/pmset", "-a", "disablesleep", tostring(value) }):start()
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
    { title = "-" },
    { title = "Show this icon while lid sleep is on", checked = cfg.show == "always",
      fn = toggleAlwaysShow },
    { title = "Open at login", checked = hs.autoLaunch(), fn = toggleLogin },
  }
end

-- Icons are drawn into images the height of the menu bar's own icons (18 points), as templates
-- so macOS colours them for a light or dark menu bar. Menu bar text would be drawn at the small
-- menu bar font size instead, which leaves a symbol like ☕︎ half the height of its neighbours.
-- Shapes are drawn at 2x on a 36 x 36 canvas, i.e. in 18-point units times S.
local S = 2
local INK = { white = 0, alpha = 1 }

local shapes = {
  cup = function(alpha)
    local ink = { white = 0, alpha = alpha }
    local line = function(x1, y1, x2, y2, x3, y3)  -- a soft S-curve of steam
      return { type = "segments", action = "stroke", strokeColor = ink, strokeWidth = 1.4 * S,
               strokeCapStyle = "round", closed = false,
               coordinates = { { x = x1 * S, y = y1 * S }, { x = x2 * S, y = y2 * S }, { x = x3 * S, y = y3 * S } },
               curved = true }
    end
    return {
      -- body: a mug with rounded bottom corners
      { type = "rectangle", action = "fill", fillColor = ink,
        frame = { x = 1.5 * S, y = 7.5 * S, w = 11 * S, h = 9 * S },
        roundedRectRadii = { xRadius = 2.5 * S, yRadius = 2.5 * S } },
      -- handle
      { type = "oval", action = "stroke", strokeColor = ink, strokeWidth = 1.6 * S,
        frame = { x = 10.5 * S, y = 9 * S, w = 6 * S, h = 5.5 * S } },
      -- steam
      line(4.5, 5.5, 5.5, 3.5, 4.5, 1.5),
      line(7.5, 5.5, 8.5, 3.5, 7.5, 1.5),
      line(10.5, 5.5, 11.5, 3.5, 10.5, 1.5),
    }
  end,
  moon = function(alpha)
    return {
      { type = "circle", action = "fill", fillColor = { white = 0, alpha = alpha },
        center = { x = 9 * S, y = 9 * S }, radius = 7 * S },
      -- bite out of it, leaving a crescent
      { type = "circle", action = "fill", fillColor = INK, compositeRule = "destinationOut",
        center = { x = 12.5 * S, y = 6.5 * S }, radius = 6.5 * S },
    }
  end,
}

local iconCache = {}
local function icon(name, dim)
  local key = name .. (dim and ":dim" or "") .. ":" .. cfg.iconSize .. ":" .. cfg.iconOffset
  if iconCache[key] then return iconCache[key] end
  local alpha = dim and 0.45 or 1
  local c, w
  if shapes[name] then
    w = 18
    c = hs.canvas.new({ x = 0, y = 0, w = w * S, h = 18 * S })
    for i, el in ipairs(shapes[name](alpha)) do c[i] = el end
  else
    -- Any other value is text, such as an emoji, drawn at iconSize.
    local styled = hs.styledtext.new(name, {
      font = { size = cfg.iconSize * S },
      color = { white = 0, alpha = alpha },
      paragraphStyle = { alignment = "center" },
    })
    local tw = hs.drawing.getTextDrawingSize(styled).w / S
    w = math.max(18, math.ceil(tw) + 2)
    c = hs.canvas.new({ x = 0, y = 0, w = w * S, h = 18 * S })
    -- Text sits low in its line box; lift it so the glyph is centred.
    c[1] = { type = "text", text = styled,
             frame = { x = 0, y = (cfg.iconOffset - cfg.iconSize * 0.22) * S, w = w * S, h = 24 * S } }
  end
  local img = c:imageFromCanvas()
  c:delete()
  img:size({ w = w, h = 18 })
  -- Emoji keep their colours; everything else follows the menu bar's colour.
  img:template(shapes[name] ~= nil or not name:find("[\240-\244]"))
  iconCache[key] = img
  return img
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
    item:setIcon(icon(cfg.awakeIcon, false), true)
    item:setTooltip("lidsleep: the Mac stays awake with the lid closed")
  else
    item:setIcon(icon(cfg.sleepIcon, true), true)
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

M.menu = menu  -- the icon's menu, as a table (for scripting and tests)

function M.status()
  local state = disabled == nil and "not read yet"
    or (disabled and "lid sleep OFF (stays awake)" or "lid sleep ON (normal)")
  return string.format("%s; icon %s; show %s; every %ss; open at login %s", state,
    item and "shown" or "hidden", cfg.show, cfg.interval, hs.autoLaunch() and "on" or "off")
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
