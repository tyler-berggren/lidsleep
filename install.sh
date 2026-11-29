#!/bin/bash
# lidsleep installer: a terminal toggle for whether closing the lid sleeps your Mac, and a menu
# bar icon that shows when it won't. macOS only. https://github.com/tyler-berggren/lidsleep
#
#   ./install.sh                   install or update (safe to re-run)
#   ./install.sh --no-menubar      the `lidsleep` command only, without Hammerspoon or the icon
#   ./install.sh --show <when>     "awake" (default): an icon only while lid sleep is off;
#                                  "always": an icon in both states
#   ./install.sh --login           open Hammerspoon, and with it the icon, at login (it never
#                                  changes the lid setting); --no-login to stop
#   ./install.sh --passwordless    let you switch lid sleep without typing your password: a sudo
#                                  rule for exactly `pmset -a disablesleep 0` and `1`, for your
#                                  user only (asks for your password once, to add it)
#   ./install.sh --password        remove that rule: switching asks for your password again
#   ./install.sh --status          what's installed, and the current state
#   ./install.sh --uninstall       remove the command, the Hammerspoon hook, the module link and
#                                  the sudo rule (keeps Hammerspoon, your settings, and the lid
#                                  setting itself)
#
# What it does:
#   - links ~/.local/bin/lidsleep to the lidsleep script in this folder (BIN_DIR to change it)
#   - installs Hammerspoon with Homebrew when it's missing
#   - links ~/.hammerspoon/lidsleep.lua to lidsleep.lua in this folder, so a `git pull` updates it
#   - adds a marked block to ~/.hammerspoon/init.lua that loads it
#   - writes "show" to ~/.config/lidsleep/config.json when you pass --show

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLI_SRC="$HERE/lidsleep"
MODULE_SRC="$HERE/lidsleep.lua"
BIN_DIR="${BIN_DIR:-$HOME/.local/bin}"
CLI_LINK="$BIN_DIR/lidsleep"
HS_DIR="$HOME/.hammerspoon"
HS_INIT="$HS_DIR/init.lua"
HS_LINK="$HS_DIR/lidsleep.lua"
CONFIG="$HOME/.config/lidsleep/config.json"
BEGIN="-- BEGIN:lidsleep (managed by lidsleep install.sh)"
END="-- END:lidsleep"
BREW_BIN="/opt/homebrew/bin"                 # Apple silicon
[ -d "$BREW_BIN" ] || BREW_BIN="/usr/local/bin"  # Intel

say()  { printf '%s\n' "$*"; }
warn() { printf '! %s\n' "$*" >&2; }
usage() { sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; }

SUDOERS="/etc/sudoers.d/lidsleep"

# The rule names the full path and both exact argument lists, so it allows nothing else: not
# other pmset settings, not other values.
add_sudo_rule() {
  local user tmp
  user="$(id -un)"
  tmp="$(mktemp)"
  printf '%s\n' \
    "# Added by lidsleep install.sh --passwordless (https://github.com/tyler-berggren/lidsleep)." \
    "# Lets $user switch sleep on lid close without a password, and nothing else." \
    "# Remove with: ./install.sh --password, or: sudo rm $SUDOERS" \
    "$user ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1" > "$tmp"
  /usr/sbin/visudo -cqf "$tmp" || { rm -f "$tmp"; warn "The sudo rule didn't validate; nothing was changed."; exit 1; }
  say "Adding $SUDOERS (sudo asks for your password this once)..."
  sudo /usr/bin/install -m 0440 -o root -g wheel "$tmp" "$SUDOERS" || { rm -f "$tmp"; exit 1; }
  rm -f "$tmp"
  # A broken sudoers file would lock sudo out entirely, so check the whole set and undo on failure.
  if ! sudo /usr/sbin/visudo -cq; then
    sudo rm -f "$SUDOERS"
    warn "sudo's configuration didn't validate with the rule; removed it again."
    exit 1
  fi
}

has_sudo_rule() { [ -e "$SUDOERS" ]; }

config_set() {  # config_set <key> <value>; value "default" removes the key
  mkdir -p "$(dirname "$CONFIG")"
  /usr/bin/python3 -I - "$CONFIG" "$1" "$2" <<'PY'
import json, os, sys
path, key, value = sys.argv[1:4]
real = os.path.realpath(path)  # write through a symlink, e.g. to a dotfiles repo
cfg = json.load(open(real)) if os.path.exists(real) else {}
if value == "default":
    cfg.pop(key, None)
else:
    cfg[key] = value
with open(real, "w") as f:
    json.dump(cfg, f, indent=2)
    f.write("\n")
PY
}

remove_block() {
  [ -f "$HS_INIT" ] || return 0
  /usr/bin/awk -v b="$BEGIN" -v e="$END" '
    $0 == b { skip = 1; next }
    $0 == e { skip = 0; next }
    !skip' "$HS_INIT" > "$HS_INIT.tmp" && mv "$HS_INIT.tmp" "$HS_INIT"
}

reload_hammerspoon() {
  if pgrep -x Hammerspoon >/dev/null; then
    "$BREW_BIN/hs" -t 5 -c 'hs.timer.doAfter(0.2, hs.reload)' >/dev/null 2>&1 || { killall Hammerspoon; sleep 1; open -a Hammerspoon; }
  else
    open -a Hammerspoon
  fi
}

link() {  # link <src> <dest>: leave a different real file alone; replace links and identical copies
  if [ -e "$2" ] && [ ! -L "$2" ] && ! cmp -s "$1" "$2"; then
    warn "$2 exists and differs from this folder's version. Move it aside and re-run."
    exit 1
  fi
  mkdir -p "$(dirname "$2")"
  ln -sfn "$1" "$2"
}

# Hammerspoon's own "Launch Hammerspoon at login" (the same switch as in its Preferences).
set_login() {  # set_login true|false
  [ -d /Applications/Hammerspoon.app ] || { warn "Hammerspoon isn't installed; run ./install.sh first."; exit 1; }
  pgrep -x Hammerspoon >/dev/null || { open -a Hammerspoon; sleep 2; }
  "$BREW_BIN/hs" -t 5 -c "hs.autoLaunch($1)" >/dev/null 2>&1 \
    || { warn "Couldn't reach Hammerspoon. Set it in Hammerspoon > Preferences > Launch Hammerspoon at login."; exit 1; }
}

login_state() {
  pgrep -x Hammerspoon >/dev/null || { echo "unknown (Hammerspoon not running)"; return; }
  case "$("$BREW_BIN/hs" -t 5 -c 'return tostring(hs.autoLaunch())' 2>/dev/null | tail -1)" in
    true) echo "on (Hammerspoon opens at login)" ;;
    false) echo "off (--login to turn on)" ;;
    *) echo "unknown" ;;
  esac
}

MENUBAR=1; SHOW=""; LOGIN=""
while [ $# -gt 0 ]; do
  case "$1" in
    --status)
      [ -L "$CLI_LINK" ] && say "command:  $CLI_LINK -> $(readlink "$CLI_LINK")" || say "command:  not linked"
      [ -L "$HS_LINK" ] && say "module:   $HS_LINK -> $(readlink "$HS_LINK")" || say "module:   not linked"
      grep -qxF -e "$BEGIN" "$HS_INIT" 2>/dev/null && say "init.lua: hooked" || say "init.lua: not hooked"
      [ -f "$CONFIG" ] && say "config:   $(tr -d '\n' < "$CONFIG" | tr -s ' ')" || say "config:   none (icon only while lid sleep is off)"
      say "login:    $(login_state)"
      has_sudo_rule && say "password: not needed to switch ($SUDOERS)" || say "password: asked each time you switch (--passwordless to change)"
      say "state:    $("$CLI_SRC" status || true)"
      if pgrep -x Hammerspoon >/dev/null; then
        say "running:  $("$BREW_BIN/hs" -t 5 -c 'return package.loaded["lidsleep"] and package.loaded["lidsleep"].status() or "module not loaded"' 2>&1)"
      else
        say "running:  Hammerspoon is not running"
      fi
      exit 0 ;;
    --uninstall)
      remove_block
      [ -L "$HS_LINK" ] && rm "$HS_LINK"
      [ -L "$CLI_LINK" ] && rm "$CLI_LINK"
      pgrep -x Hammerspoon >/dev/null && reload_hammerspoon
      if has_sudo_rule; then
        say "Removing $SUDOERS (sudo may ask for your password)..."
        sudo rm -f "$SUDOERS"
      fi
      say "Removed the lidsleep command, hook and module link."
      say "Left in place: Hammerspoon, $CONFIG, and the lid setting as it is now:"
      say "  $("$CLI_SRC" status || true)"
      exit 0 ;;
    --passwordless)
      [ "$(uname)" = "Darwin" ] || { warn "lidsleep is macOS only."; exit 1; }
      add_sudo_rule
      say "Done: lidsleep, lidsleep on/off and the menu bar icon switch without a password now."
      exit 0 ;;
    --password)
      if has_sudo_rule; then
        say "Removing $SUDOERS (sudo may ask for your password)..."
        sudo rm -f "$SUDOERS"
        say "Done: switching asks for your password again."
      else
        say "No sudo rule to remove: switching already asks for your password."
      fi
      exit 0 ;;
    --login)    LOGIN=true; shift ;;
    --no-login) LOGIN=false; shift ;;
    --no-menubar) MENUBAR=""; shift ;;
    --show)
      SHOW="${2:?--show needs awake, always or default}"
      case "$SHOW" in awake|always|default) ;; *) warn "--show takes awake, always or default"; exit 1 ;; esac
      shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) usage; exit 1 ;;
  esac
done

[ "$(uname)" = "Darwin" ] || { warn "lidsleep is macOS only."; exit 1; }
[ -f "$CLI_SRC" ] && [ -f "$MODULE_SRC" ] || { warn "Missing files in $HERE"; exit 1; }

# 1. The command
chmod +x "$CLI_SRC"
link "$CLI_SRC" "$CLI_LINK"
say "Linked $CLI_LINK -> $CLI_SRC"
case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) warn "$BIN_DIR is not on your PATH. Add to your shell profile: export PATH=\"$BIN_DIR:\$PATH\"" ;;
esac

[ -n "$SHOW" ] && config_set show "$SHOW"

if [ -z "$MENUBAR" ]; then
  say ""
  say "lidsleep is installed (command only). Run: lidsleep"
  exit 0
fi

# 2. Hammerspoon
if [ ! -d /Applications/Hammerspoon.app ]; then
  command -v brew >/dev/null || { warn "The menu bar icon runs in Hammerspoon, which needs Homebrew to install: https://brew.sh"; warn "Install Homebrew and re-run, or re-run with --no-menubar. The lidsleep command already works."; exit 1; }
  brew install --cask hammerspoon
fi

# 3. Module link and init.lua hook
link "$MODULE_SRC" "$HS_LINK"
remove_block
printf '%s\nlidsleep = require("lidsleep")\n%s\n' "$BEGIN" "$END" >> "$HS_INIT"

reload_hammerspoon

[ -n "$LOGIN" ] && { sleep 2; set_login "$LOGIN"; }

say ""
say "lidsleep is installed. Run: lidsleep"
say "The menu bar shows a coffee cup while lid sleep is off (the Mac stays awake with the lid closed)."
say "Its menu can keep the icon showing while lid sleep is on, and open it at login."
say "Open at login: $(login_state)"
say ""
say "Check it any time: $0 --status"
