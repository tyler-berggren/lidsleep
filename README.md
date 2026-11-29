# lidsleep

**Choose whether closing your MacBook's lid puts it to sleep, and see at a glance when it won't.**

macOS sleeps a MacBook the moment you close the lid, unless an external display, keyboard and
power are all connected. That gets in the way when you want a long job to keep running with the
lid shut: a build, a download, an agent working through a task, music playing to a speaker.

macOS has a setting for this, `pmset disablesleep`, but no button for it and no sign that it's on.
lidsleep adds both:

```
 lidsleep   ──►  close the lid, the Mac keeps running   ──►  ☕︎ in the menu bar
 lidsleep   ──►  back to normal: the lid sleeps the Mac ──►  icon gone
```

- **One command that toggles.** `lidsleep` switches to the other state and says which it's in
  now. `lidsleep on`, `off` and `status` are there for scripts.
- **A menu bar icon**, a coffee cup, while the Mac will stay awake with the lid closed, so you don't leave it
  on by accident and run the battery flat in a bag. Click it to switch back.
- **Follows changes made anywhere.** The icon checks the setting every few seconds and after the
  Mac wakes, so it's right whether you switched it from the icon's menu, the terminal or `pmset` itself.
- **Nothing running in the background but a timer.** The icon is a small
  [Hammerspoon](https://www.hammerspoon.org) module; the command is a bash script.

---

## Contents

- [Requirements](#requirements)
- [Install](#install)
- [Using it](#using-it)
- [Switching without a password](#switching-without-a-password)
- [Settings](#settings)
- [How it works](#how-it-works)
- [Things to know](#things-to-know)
- [Uninstall](#uninstall)
- [Files](#files)

---

## Requirements

| | |
|---|---|
| **macOS** | A MacBook. Tested on macOS 27; `pmset disablesleep` has been around for many releases. |
| **[Homebrew](https://brew.sh)** | Only for the menu bar icon: the installer uses it to install Hammerspoon. With `--no-menubar` you need nothing but macOS. |
| **An admin account** | Changing the setting asks for your password (sudo in the terminal, a macOS dialog from the menu bar), unless you [switch without a password](#switching-without-a-password). |

## Install

```bash
git clone https://github.com/tyler-berggren/lidsleep.git ~/dev/lidsleep
cd ~/dev/lidsleep
./install.sh
```

The installer is safe to re-run, and does this:

1. Links `~/.local/bin/lidsleep` to the script in this folder, so a `git pull` updates it. Set
   `BIN_DIR` to put it somewhere else.
2. Installs **Hammerspoon** with Homebrew, if it's missing.
3. Links `~/.hammerspoon/lidsleep.lua` to the module in this folder, and adds a marked block to
   `~/.hammerspoon/init.lua` that loads it. Anything else in your `init.lua` is left alone.
4. Starts or reloads Hammerspoon.

The module needs no Accessibility or other permissions.

To have the icon there after a restart, and to keep it in the menu bar while lid sleep is on, so
you can switch from there both ways without the terminal:

```bash
./install.sh --login --show always
```

Both are also in the icon's menu (see [Using it](#using-it)). Opening at login only starts the
icon; it never changes the lid setting.

Just the command, no Hammerspoon:

```bash
./install.sh --no-menubar
```

Check everything at once:

```bash
./install.sh --status
```

```
command:  /Users/you/.local/bin/lidsleep -> /Users/you/dev/lidsleep/lidsleep
module:   /Users/you/.hammerspoon/lidsleep.lua -> /Users/you/dev/lidsleep/lidsleep.lua
init.lua: hooked
config:   { "show": "always"}
login:    on (Hammerspoon opens at login)
password: asked each time you switch (--passwordless to change)
state:    Lid sleep: ON — Mac sleeps normally when the lid closes
running:  lid sleep ON (normal); icon shown; show always; every 5s; open at login on
```

## Using it

In a terminal:

```bash
lidsleep           # switch: stay awake with the lid closed, or back to normal
lidsleep off       # stay awake with the lid closed, whatever the state now
lidsleep on        # back to normal, whatever the state now
lidsleep status    # exits 0 when the lid sleeps the Mac, 1 when it stays awake
```

Switching asks for your password (sudo), then prints the new state:

```
Lid sleep: OFF — Mac stays awake with the lid closed
```

In the menu bar, the coffee cup means lid sleep is off. With **Show this icon while lid sleep is
on** ticked, a dim crescent takes its place while lid sleep is on, so the icon is always there to
switch from. Its menu:

| Item | |
|---|---|
| **Sleep when the lid closes (normal)** | Lid sleep on. macOS asks for your password, unless you [switch without one](#switching-without-a-password). |
| **Stay awake with the lid closed** | Lid sleep off. Same. |
| **Show this icon while lid sleep is on** | The `show` setting: ticked is `"always"`, unticked is `"awake"`. Unticked, the icon goes away while lid sleep is on, and the terminal is the way back. |
| **Open at login** | Hammerspoon's own *Launch at login*, so it applies to anything else you run in Hammerspoon too. It starts the icon; it never changes the lid setting. `./install.sh --login` / `--no-login` set it too. |

## Switching without a password

```bash
./install.sh --passwordless
```

This adds a sudo rule, `/etc/sudoers.d/lidsleep`, that lets your user run exactly
`/usr/bin/pmset -a disablesleep 0` and `/usr/bin/pmset -a disablesleep 1` without a password, and
nothing else: no other pmset setting, no other value, no other user. It asks for your password
once, to add the rule, and checks sudo's whole configuration afterwards, taking the rule out
again if anything fails to validate. From then on `lidsleep`, `lidsleep on`/`off` and the menu bar
icon switch straight away.

The trade-off: any program running as you can now turn sleep off or on without asking. That's all
it can do with the rule, but it could, say, keep a closed MacBook awake in a bag. To put the
password back:

```bash
./install.sh --password
```

## Settings

`~/.config/lidsleep/config.json`, every key optional. Reload Hammerspoon after changing it
(Hammerspoon menu → Reload Config, or re-run `./install.sh`).

| Key | Default | |
|---|---|---|
| `show` | `"awake"` | `"awake"`: an icon only while lid sleep is off. `"always"`: an icon in both states (a dim crescent while it's on), so you can switch either way from the menu bar. The icon's menu and `./install.sh --show always` set it. |
| `awakeIcon` | `"cup"` | The icon while lid sleep is off: `"cup"`, a coffee cup drawn at the height of the system icons, or any text, such as an emoji. |
| `sleepIcon` | `"moon"` | The icon while lid sleep is on, with `"show": "always"`: `"moon"`, a crescent, or any text. |
| `interval` | `5` | Seconds between checks. |
| `iconSize` | `18` | Font size for a text icon. |
| `iconOffset` | `0` | Points to move a text icon down (negative: up) if it sits off-centre. |

```json
{ "show": "always", "awakeIcon": "👁" }
```

The drawn icons follow the menu bar's colour like the system's own; an emoji keeps its colours.

## How it works

Both halves use the same system setting. `sudo pmset -a disablesleep 1` stops the Mac sleeping,
including on lid close; `0` puts it back. `pmset -g` reports `SleepDisabled 1` while it's on.

The command reads and sets it directly. The Hammerspoon module runs `pmset -g` every `interval`
seconds and when the Mac wakes or unlocks, as a background task so Hammerspoon never waits on it,
and shows or hides the icon.

Switching, from either half, first tries `sudo -n /usr/bin/pmset -a disablesleep <0|1>`, which
succeeds without a password only when the `--passwordless` rule is there and fails at once
otherwise. Then the command falls back to plain `sudo`, and the menu to
`osascript ... with administrator privileges`, which is where its password dialog comes from.

## Things to know

- **The battery.** With lid sleep off, a closed MacBook keeps running on battery until it's flat.
  That's what the icon is for.
- **Heat.** A closed MacBook cools less well. Don't run it hard inside a bag or sleeve.
- **It's every kind of sleep.** `disablesleep` stops idle sleep too, not only lid sleep. The
  display still turns off on its own schedule.
- **Sleeping on purpose.** Apple menu → Sleep still works while lid sleep is off.

## Uninstall

```bash
./install.sh --uninstall
```

This removes the command link, the module link, the block in `~/.hammerspoon/init.lua` and the
`--passwordless` sudo rule, if you added it (sudo asks for your password for that). It
doesn't change the lid setting, and prints what it is, so run `lidsleep on` first if you want the
normal behaviour back. Hammerspoon and `~/.config/lidsleep/` are left in place.

## Files

| Path | What |
|---|---|
| `lidsleep` | The command: toggle, `status`, `on`, `off`. |
| `lidsleep.lua` | The Hammerspoon module: the menu bar icon and its menu. |
| `install.sh` | Install, update, settings, status, uninstall. |
| `~/.config/lidsleep/config.json` | Your settings. |

---

Works alongside [dictate-around](https://github.com/tyler-berggren/dictate-around), which also
runs in Hammerspoon; each installer manages only its own block in `init.lua`.

MIT licensed. See [LICENSE](LICENSE).
