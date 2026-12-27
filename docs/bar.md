# The bar (fili-bar)

The bar is the thin line at the top of every screen. In the interface it is called **Passerelle**; `fili-bar` is its name in the repository, the code and the commands. It is part of the *fili-shell* (Quickshell, QML) and is made of **modules**: small independent items, each one a folder.

Idle, a module shows little or nothing: indicators such as alerts, the timer or the recording mark only appear when they have something to say.

## Default layout

Left, from the edge: `logo`, `workspaces` (the numbers of the workspaces of the screen, always shown, where the taskbar shows its own only while Mod is held or on hover; `[modules.workspaces] enabled = false` removes it), `appmenu`. Right, in reading order: `status`, `tray`, `recorder`, `media`, `resources`, `agent`, `audio`, `keyboard`, `display`, `bluetooth`, `network`, `mail`, `notifications`, `clock`, `power`.

| Module | Shows | Click |
|---|---|---|
| `logo` | Filigrane logo | menu; middle click: About |
| `workspaces` | workspaces of the screen | go to one; wheel: previous / next |
| `appmenu` | name and menus of the active application | open a menu (see below) |
| `status` | screen recording, incoming SSH, airplane mode, VPN, pending updates (each hidden when idle) | recording: stop; airplane: turn off; updates: run them |
| `tray` | the drawer chevron and the backup while it runs | drawer panel: what is not in the bar |
| `recorder` | Cassette (k7), the sound recorder: in the drawer at rest, `REC` in the bar while it records | panel: input and output (each one optional), start / stop, Open Cassette (the window: recordings and player); middle: start / stop; right: menu (open Cassette, start / stop, recordings folder) |
| `baladeur` | "Artist - Title" of Baladeur (fili-music) with previous / next buttons, while it runs (it stays alive when its window is closed) | panel: the player and the whole queue (filter, volume dial, actions); middle: play / pause; wheel: previous / next; right: menu (open Baladeur, play / pause, previous / next) |
| `media` | current player | play / pause; middle: next; wheel: previous / next; right: menu (player window, controls) |
| `resources` | CPU and memory; temperature and disk only when high | monitor panel; right: menu (open the process monitor) |
| `agent` | the AI agent (waiting, done) | sessions panel; right: menu (open the agent, choose it) |
| `audio` | output volume | sound panel; middle: mute; wheel: volume; right: menu (open the mixer, mute) |
| `keyboard` | layout | panel; middle: next layout |
| `display` | screens | panel; wheel: brightness |
| `bluetooth` | adapter and devices | panel; right: menu (open the Bluetooth manager) |
| `network` | Wi-Fi; hover: throughput per application | panel; right: network menu |
| `mail` | unread mail over every account (Facteur); hidden when there is none | open Facteur; right: menu (open Facteur) |
| `notifications` | notification count | history; right: do not disturb |
| `clock` | date and time | pinned calendar |
| `power` | battery | panel (power mode: power-saver, balanced, performance, `fili-power-profile`; caffeine; system actions); right: system menu |

**One rule for every module**: click = the panel (the main action when there is no panel), right click = the module's menu (a small panel, `BarModule.contextMenu(items)`; its first row opens the module's application when it has one), middle click = a quick action also shown in the tooltip, wheel = the module's value. The application is also reachable from the panel itself (the cover of Baladeur, "Open Cassette", "Open" of Messages).

A click that opens a panel opens a **fili-panel** under the item. `Esc`, a click elsewhere or another click closes it. `Mod+A` opens the panels from the keyboard, and the arrows move from one module to the next, in the order of the bar.

### The drawer

An element is **either in the bar or in the drawer**, never both. The chevron of the `tray` module opens the drawer panel, so the bar does not move. It lists:

- the alerts with nothing new (mail, messages...): click for the panel of the module, else its application;
- the modules resting in the drawer (`tray = "idle"` or `"always"`, or moved there by a squeezed bar);
- the backup while it is at rest (click: back up now);
- the system tray icons of the applications (right click: their menu).

### A bar that adapts to its screen

When the right row no longer fits next to the left one, the bar **squeezes** itself one level at a time, per screen, and goes back as soon as there is room again (a column never squeezes). Each module says in its `module.toml` what it gives up and at which level:

| Level | What happens |
|---|---|
| 1 | `media`: the title goes, the icon stays (title and artist stay in the card) |
| 2 | `clock`: the time alone, the date stays in the card and the calendar; `agent`: icon alone |
| 3 | `resources`, `keyboard`, `display` move into the drawer |
| 4 | `audio`, `network`, `bluetooth`, `power`: icon alone |

`compact_at = N` is the level from which a module shows its compact form (`display = "icon"` for `BarItem` and `BarScript`; a module with its own layout reads `compact`), `drawer_at = N` the level from which it goes into the drawer. Both work in a `module.toml` and in `[modules.<name>]`; a module without them never changes. What you set yourself (`display = "value"`, `tray = "idle"`) wins over the squeeze. The application menu is the last to give way: the right row squeezes to leave it all its titles (up to 480 px), then it keeps at least 200 px and truncates its titles with `…`.

The clock has one option of its own: `world`, a list of time zones shown at the bottom of its calendar, with the day when it is not today here and the gap with the local time (`[modules.clock]` then `world = ["America/New_York=New York", "Asia/Tokyo"]`, `ZONE` or `ZONE=Label`).

The `status` module is a single icon for the indicators (recording, SSH, airplane mode, VPN, updates): it shows the most urgent one, with a count when several are active, and nothing while none is. A click opens a panel with one row per indicator and its action.

### The application menu

`appmenu` is the global menu: the name of the active application in bold, then its menus, like the classic Mac OS X menu bar. It reads the application's menu bar through AT-SPI (GTK, Qt) or, for applications that export none, a hand-written fallback in `dotfiles/config/filigrane/appmenu/<app_id>.json` (personal ones in `users/<login>/dotfiles/config/filigrane/appmenu/`). Menus that do not fit move into a `…` title. `Mod+F10` gives the menu the keyboard focus.

## The taskbar (Quai)

A second bar, **fili-taskbar** (shown as **Quai** to the user), runs along the bottom of every screen (`bar/FiliTaskbar.qml`, logic in `bar/TaskbarLayout.qml`). It lists **every window of that screen grouped by workspace**, in the order niri lays them out (columns left to right), so that one glance tells what runs where, including the windows scrolled out of view.

| Action | Result |
|---|---|
| click on a window | focus it, whatever its workspace |
| middle click | close it |
| click on a workspace number | go to the workspace |
| click on a merged icon or a folded workspace | list of its windows |
| hover | fili-tooltip: application, titles, urgent windows, "Tab 2 of 3" |

**Tabs.** The windows of a column in tabbed display (niri's `Mod+W`) carry a thin line along the outer edge of their icons, one segment per tab, joining them visually (the focus mark says which one is active; the tooltip says "Tab 2 of 3"; the active tab is the last focused of the column). niri does not report tabbed columns, so they are recognised by their height: two or more windows of one column, each taller than 3/4 of the screen (`Niri.isTall`, `TaskbarLayout.tabbed`). Merged icons (squeeze level 1) show none.

**Numbers.** Every window has a number, shown in place of its icon while **Mod+Shift** is held. **Mod** alone shows the workspace numbers and highlights the active workspace: its number in the accent, its windows on a lighter ground. With Shift the workspace numbers leave, so only one series of digits shows. Both wait 0.3 s, so a shortcut does not make the Quai blink; `fili-modwatch` reads the keyboards for that, which needs the group `input`: the lowest free number (1, 2, 3...) when it opens, the same on every screen, kept while the window lives and given back when it closes. They are saved in `~/.local/state/filigrane/window-numbers.json`, so reloading the shell does not renumber. A merged icon shows `3+2` (its first number and how many more); the hover and the list show them all.

To go to a window by its number, hold **Mod+Shift**, type the whole number (one or more digits) and release: the focus goes to the window. Esc cancels, Backspace erases a digit, Enter validates at once. niri cannot bind modifiers alone, so the digits are bound (`fili-shell taskbar N`): the keypad (`Mod+Alt+KP_0..9`, with or without NumLock) in the distribution, and the number row of layouts that type symbols (bépo) in the layer of the user, e.g. `Mod+Shift+quotedbl` for the 1. The bar of the focused screen takes the keyboard to see the release; if a key is missed, the mode validates by itself 1.2 s after the last digit.

Like the fili-bar it squeezes itself per screen, one level at a time while its row does not fit: 0 icon and title of every window; 1 the windows of one application in a workspace merge into one icon with a count (the lone windows keep their titles); 2 the title of the focused window only; 3 the workspaces that are not shown on their screen fold into a label and a count.

Settings, all optional, in `fili-bar.toml`:

```toml
[taskbar]
enabled = true     # false: no taskbar
scale = 100        # size of the bar, its text and its icons, in percent (80 to 160)
edge = "bottom"    # "bottom" (default) or "top"; if the fili-bar is on that edge, the taskbar takes the other one
screens = "all"    # "all" or a list of output names, like [bar] screens
autohide = false   # true: hidden until the pointer touches its edge; it then takes no room (windows use the whole screen)
background = "solid"  # "solid" (default) | "translucent" | "transparent"
hints = true       # false: no keyboard shortcuts in the room the windows leave
```

**Shortcut hints.** (switch in Settings > Quai; another set every five minutes, a different one on each screen) At the right end of a horizontal Quai, the most useful shortcuts show in the room the windows leave, as many as fit whole. The windows come first: nothing shows while a title is shortened, icons are merged or a workspace is folded.

**Workspaces and titles.** The number of each workspace stands just before its windows (`1 | window | window | 2 | window`), empty workspaces included (on a single screen only the workspaces in use: with numbered workspaces, an empty one that is not shown is removed, and the pinned ones come back when a second screen is plugged in; empty workspaces cannot be reached either: the up/down keys and the wheel skip them (`fili-workspace`), and closing the last window of one, or a touchpad swipe onto one, goes to the nearest one in use); it shows while Mod is held or on hover (a left or right Quai behaves the same). The number and the windows of the active workspace sit on a faint lighter ground. The last workspace takes all the room left on the Quai (its ground runs to the end; a click or the wheel there acts on it). The workspaces of the screen come in alphanumeric order of their names (`2` before `10`), the unnamed ones last, so a workspace keeps its place whatever niri's order. The titles of the windows share the room: they shrink down to 120 px, then the windows of one application merge into one icon (so a bar that fills up gathers its windows first), the remaining titles shrink down to 64 px, then only the focused one keeps its title, then the other workspaces fold.

**Edge.** `edge` is `top`, `bottom`, `left` or `right`. On the left or the right the Quai is a narrow column (as wide as the Quai is high on the top or the bottom: `taskbar_height` of the theme, 32): one icon over its number per window. It never shares the edge of the fili-bar (it takes the opposite one) and keeps clear of its corner.

**Text over a see-through background.** With a `translucent` or `transparent` background (of the fili-bar or of the Quai) the text colour follows what is behind: `bar-luma` measures the wallpaper under each edge (ImageMagick, once per wallpaper), and the bar uses dark text over a light wallpaper, light text over a dark one (the logo changes with it). A transparent bar has no line on its inner edge.

**Right click** on the background of the fili-bar or of the Quai opens the same panel for both: edge, background, screens (and hiding for the Quai), with a gear to its page of Settings (Bar, Quai).

With `autohide` only a 2 px line stays on the edge; the pointer on it, the number mode (Mod+Shift+number), an open menu or list, and the half second after the pointer left show the bar. `background` is the same choice as `[bar] background` for the fili-bar. All of it is in **Settings > Bar** (the fili-bar background, then the Quai: shown, edge, hiding, background, screens), and from the command line: `fili-bar background transparent`, `fili-bar taskbar autohide true`, `fili-bar taskbar` (shows the settings).

Its height is `taskbar_height` of the theme (32 by default) times `scale` (Settings > Quai > Size, or `fili-bar taskbar scale 120`; the text and the icons follow) and is added to `FiliTheme.barMargin`, so the full-screen shell windows stay clear of it.

## Choosing and ordering modules

Every module folder has a manifest, `module.toml`:

```toml
title = "Clock"
description = "Date, time and calendar"
side = "right"   # "left" or "right" (default)
order = 120      # position in the row, smaller = more to the left (default 50)
```

The default rows are the manifests of each side sorted by `order`. A module with a manifest joins its row by itself, so a personal module needs nothing else: `order = 1` puts it first of the right row. The manifests are read once when the shell starts.

To change the defaults, create `~/.config/filigrane/fili-bar.toml` (re-read as soon as it changes). `dotfiles/config/filigrane/fili-bar.toml` lists every option with its comment, all commented out at their defaults:

```toml
[bar]
edge = "top"         # "top" (default), "bottom", "left" or "right"
background = "solid"  # "solid" (default) | "translucent" | "transparent": on the left and the right the bar is a narrow column
screens = "all"      # "all" (default) or a list of output names, e.g. ["eDP-1", "DP-6"]

[modules]
left  = ["logo", "workspaces", "appmenu"]
right = ["mail", "...", "clock", "power"]

[modules.clock]      # overrides the manifest of one module
side = "left"
order = 5
enabled = false
display = "icon"     # "both" (default), "icon" or "value"
tray = "idle"        # "never" (default), "idle" or "always"
show = "always"      # "active" (hidden while empty) or "always"
```

- `edge` puts the bar on one edge of the screen; a column stacks the modules, folds the application menu into one button and shows the clock as time over date. `screens` limits the bar to some outputs (names as in `niri msg outputs`); a list that matches no connected screen gives every screen a bar, so the bar never disappears.
- A name is a folder of `bar/modules/`: `my-thing` loads `my-thing/MyThingModule.qml`.
- An explicit `left` / `right` list is the exact order of the bar, left to right, and wins over `order`.
- `"..."` stands for the default modules of that row that are not listed yet.
- `[modules.<name>]` overrides `side`, `order` and `enabled` (`false` removes the module, in the lists too).
- `display`: the icon alone or the value alone (a module without icon always shows its value). `tray`: `idle` keeps the module in the drawer at rest and in the bar while it has something to say, `always` keeps it in the drawer. `show`: `always` keeps a module that is empty in the bar (when its code allows it). These three also work in a `module.toml`, and apply to `BarItem` and `BarScript` modules.
- Names that are invalid (anything but lowercase letters, digits and hyphens) and duplicates are ignored. A module that does not exist leaves a loading error in the log and no gap in the bar.

Your own `fili-bar.toml` belongs to the [personal layer](configuration.md): `users/<login>/dotfiles/config/filigrane/fili-bar.toml`.

## The `fili-bar` command

```
fili-bar list                          modules: name, side, order, state, kind, title
fili-bar enable NAME | disable NAME    show or hide a module
fili-bar move NAME left|right [ORDER]  side and position
fili-bar edge [top|bottom|left|right]   edge of the screen the bar sits on
fili-bar screens [all|NAME...]         screens that get a bar
fili-bar new NAME [--qml]              skeleton of a plugin (script, or QML module)
fili-bar check                         check the running bars: bar-stats feed, every module loaded, fed, not empty
fili-bar check DIR|NAME                check a manifest and its script
fili-bar install URL [--commit REV]    clone a plugin (a repository `fili-bar-NAME` installs as `NAME`); shows its manifest, then --yes
fili-bar setup NAME                    run the install.sh of a plugin again
fili-bar autostart [--force]           start the autostart commands of the enabled plugins (niri runs it at login)
fili-bar remove NAME                   remove a plugin (to the trash)
fili-bar sync                          clone the pinned plugins of bar-plugins.toml (new machine)
```

`enable`, `disable` and `move` write `[modules.<name>]` in `~/.config/filigrane/fili-bar.toml`, which the bar re-reads at once. Plugins you add live in `~/.local/share/filigrane/bar/plugins/<name>/`, never in the repository, and are linked into `~/.config/quickshell/bar/modules/<name>`. `install` records `name = "url@commit"` in `~/.config/filigrane/bar-plugins.toml`, so `sync` brings the same commits back on another machine. A manifest with an `api` newer than the bar's is refused. A plugin is code with your rights, without a sandbox: read what `install` shows, and the script, before saying `--yes`. A new plugin shows after the shell restarts.

### Settings > Passerelle

A right click on the bar background opens a panel with the edge and the screens (also `fili-bar edge` and `fili-bar screens`), and a shortcut to **Réglages › Passerelle**. That pane (`fili-shell settings bar`, or the foot of a panel) is declared by the shell (`~/.local/share/filigrane/shell/settings/bar.toml`, docs/api.md "Settings"): the edge, the background, a switch to show or hide each module, arrows to move it up or down its row and to the other side. It runs `fili-bar` (`list --json`, `enable`/`disable`, `step`, `flip`), so it writes the same `fili-bar.toml`. An explicit `left` / `right` list in that file wins over the order set there, and the pane says so.

## Shipped by an application

A Filigrane application brings everything it adds to the desktop in **its own repository** and installs it with its package, so
updating the application is updating one package. Nothing of it lives in this repository. The application's `make install`
(and `make install-data`, which installs everything but the programs) puts the following in `$(DATADIR)/filigrane/shell/`
(`/usr/share/filigrane/shell/` for a package, `~/.local/share/filigrane/shell/` for a build from source by `bootstrap.sh`):

```
shell/fili-bar/<module>/   module.toml, <Name>Module.qml, <Name>Panel.qml, i18n/fr.json   a module of the bar (optional)
shell/appmenu/<app_id>.json                                                               the fallback menu of the global menu
shell/lia/<app_id>.md                                                                     the hidden brief of Lia for this application
```

The launcher (`data/<app_id>.desktop`) and the icon go to the usual `applications/` and `icons/` directories. One application
may ship several module folders; a module folder is named after the module, which is the name the bar and `fili-bar.toml` use.

`fili-bar link-system` (run by `fili-bar autostart`, so at each login, and by `bootstrap.sh`) links each shipped module folder
into `~/.config/quickshell/bar/modules/` and each shipped menu into `~/.config/filigrane/appmenu/`. `fili-bar list` marks such a
module `(app)`. Precedence: **a module of the repository, a plugin, or a file of your own with the same name always wins**; the
command never replaces them. It also forgets the links of what a package no longer ships, so removing the package removes the
module and the menu from the bar. `FILI_SHELL_DIRS` (colon separated) replaces the two directories, for tests.

The brief of Lia is read by `fili-ai` from `agents/lia/<app_id>.md` of the repository when it exists (programs that have no
repository of their own), else from the shipped `lia/<app_id>.md` (the last shipped folder wins); `~/.config/filigrane/lia/<app_id>.md`
adds personal lines. The menu check of each application (`scripts/check-shell-menu.py`, run by its `make test` or `make check`)
verifies that the shipped menu agrees with the window and that the brief exists. The shell bench (`tests/fili-shell/run.sh`)
loads the modules and menus shipped by the pinned applications, like a machine where the packages are installed
(`FILI_SRC_<APP>=~/Projects/<app>` for a local checkout).

What stays in this repository: the shell itself, the generic modules (clock, audio, network…), `_default.json`, the menus of
programs that are not Filigrane applications (`foot.json`, `google-chrome.json`), and the menu and launcher of Lia
(`apps/fili-ai-daemon`).

## The module contract

A module of the distribution is **self-contained**: everything it is lives in its folder, in the same shape as a module shipped by an application (so one can leave for its own repository with a `git mv`):

```
bar/modules/<name>/
  module.toml          manifest: title, side, order, group, uses, squeeze levels
  <Name>Module.qml     the item of the bar
  <Name>Panel.qml      its panel (optional)
  i18n/<language>.json the translations of the texts only this module shows
```

What a module may rely on, without declaring it (the **public API** of the shell): `BarModule`, `BarItem`, `BarScript`, `BarLabel`, `BarRow`, `BarHover`, `BarState`, `BarWatched`, `BarTone`; `FiliTheme`, `FiliI18n`, `FiliShell`, `FiliInfo`, `FiliPanel`, `FiliTooltip`, `Niri`, `AiState` (what the shell knows of the assistant: open, focused, attention, busy; `show()`/`hide()`); the controls of `qs.controls` (`Panel*`); the Qt and Quickshell modules. Anything else of the shell (`FiliHotkeys`, `FiliAbout`, `FiliNotification`...) is named in `uses = ["..."]` of its manifest, which makes the coupling visible and reviewable. `group` (`desktop`, `system`, `connectivity`, `sound`, `time`, `ai`) says which domain the module belongs to; `fili-bar list` shows it. The folders stay flat: the group is data, not a directory.

A text only one module shows is translated in the `i18n/` of that module; a text shared by several modules or by the shell (and by `bar-stats`, which reads the shell catalog) stays in `dotfiles/config/quickshell/i18n/`. `scripts/check-i18n.sh` checks both, and `tests/fili-shell/check-module-contract.py` checks the imports, `uses` and the manifest. A module that is not essential to a Filigrane machine (`resources`) is the first candidate to become an optional package that ships its own folder (see "Shipped by an application").

## Notifications of a module

A notification carrying the hint `x-fili-panel` (the panel name of a module) is shown under that module instead of the
corner of the screen; a click on it, or its `reply` action, opens the panel instead of the application. The view reads the
hint `x-fili-panel-arg` in `FiliPanel.arg`. Without such a module in the bar (hidden, disabled, another desktop) it is an
ordinary notification.

```sh
notify-send --hint=string:x-fili-panel:messages --hint=string:x-fili-panel-arg:21 'Anna' 'On my way'
```

## Writing a module

A module is a folder `bar/modules/<name>/` with `<Name>Module.qml` and, if it opens a panel, `<Name>Panel.qml` next to it. Add a `module.toml` (see above) so it is placed without a `fili-bar.toml`. A personal module (an account, a third-party service) goes in `users/<login>/dotfiles/config/quickshell/bar/modules/<name>/`, never in the distribution. After adding a file, run `./bootstrap.sh --fili-shell` (files are linked one by one, a new one is not seen before) and restart Quickshell if it is already running.

The root of the module is one of:

- **`BarModule`**: the base. A bar window and an optional panel (`panel: "name"`, `panelSource: Qt.resolvedUrl("<Name>Panel.qml")`, `togglePanel()` on click).
- **`BarItem`**: a glyph and a value, in the standard look: slate icon or label, then the value in mist. A state colours the whole module.
- **`BarScript`**: an item fed by a script. The script prints one JSON line `{"text": "...", "class": "...", "tooltip": "..."}` (the protocol of the custom Waybar modules); an empty `text` hides the module. An optional `"stack": [["5h", "34%", false], ["7d", "12%", false]]` draws up to two small lines (name, value, warning) after the icon.

`BarScript` properties:

| Property | Role |
|---|---|
| `cmd` | script to run; its output is the state |
| `interval` | seconds between two runs; `0` once (then on signal); `-1` resident, one line per update |
| `signal` | refreshed by `fili-shell bar refresh N` |
| `stat` | no script: state written by `bar-stats` (`stat NAME JSON`) |
| `value` | no script: state bound to a `{text, class, tooltip}` object |
| `colors`, `color` | colour per `class`, default colour |
| `click`, `rclick`, `mclick`, `scrollUp`, `scrollDown` | commands run on each gesture |
| `title`, `hint`, `tipCmd` | tooltip title, hint line, command run on hover only |

Give the module an `objectName`: the tests find it by that name. Prefer `bar refresh N` over a short `interval`: nothing runs until something changes.

Example, a module of a personal layer (unread watch reports):

```qml
import QtQuick
import qs
import qs.bar

BarScript {
    objectName: "news"
    title: FiliI18n.tr("News")
    cmd: FiliTheme.bin + "/bar-news"
    interval: 3600
    signal: 15
    color: FiliTheme.brume2
    click: FiliTheme.bin + "/bar-news open"
}
```

### A script plugin, without QML

The simplest module is a folder with a `module.toml` and a script, no QML. A manifest with a `cmd` is loaded by the generic `ScriptModule`:

```toml
# bar/modules/uptime/module.toml
title = "Uptime"
side = "right"
order = 35
cmd = "./uptime.sh"
interval = 60
click = "foot -e htop"
```

```sh
#!/bin/sh
# uptime.sh: one JSON line per run
printf '{"text": " %s", "tooltip": "%s"}\n' "$(uptime -p | sed 's/up //')" "$(uptime -s)"
```

| Key | Role |
|---|---|
| `cmd` | command that prints the state (run in the folder of the module) |
| `interval` | seconds between two runs; `0` (default): once, then on signal; `-1`: resident, one line per update |
| `signal` | refreshed by `fili-shell signal N` |
| `click`, `rclick`, `mclick`, `scroll_up`, `scroll_down` | commands run by the mouse |
| `title`, `hint` | name and help line of the tooltip |

The output protocol is the one of `BarScript` above (`text`, `class`, `tooltip`); an empty `text` hides the module. `side`, `order`, `display`, `tray` and `show` work as for any module. A plugin runs with your rights: read its script before adding it.

### Packages a plugin needs

A plugin lists the xbps packages it depends on in its manifest:

```toml
packages = ["socat", "go"]
```

`fili-bar install` shows them, with the ones that are missing; with `--yes` it installs the missing ones with `sudo xbps-install -y` before running `install.sh`. `fili-bar setup NAME` and `fili-bar sync` do the same on another machine. Name only what the plugin needs; the Filigrane rule applies: if a package is heavy, say so in the README of the plugin (the user sees the list before saying `--yes`).

### `extras/`: small files shipped with the plugin

A plugin may ship small configuration files in `extras/config/PATH`: a fallback app menu for a web app (`filigrane/appmenu/APP_ID.json`), an icon (`webapps/icons/NAME.png`), a launcher menu entry (`menu/entries.d/NAME`, same `Label | mode | command` format as `menu/entries`). `fili-bar install` lists them before you say `--yes`, then links each file to `~/.config/PATH` (`fili-bar sync` does the same on another machine). A file you already have at that place is never replaced, and `fili-bar remove` removes only the links it made.

### `install.sh`: first-run setup

A plugin may ship an optional `install.sh` at its root: the steps that make it work (build a daemon, store a credential in the keyring, copy `config.example.toml` to the options file, run `rclone config`). `fili-bar install` shows it with the manifest, runs it with `--yes` once the plugin is in place, and `fili-bar sync` runs it for every plugin it clones on a new machine. `fili-bar setup NAME` runs it again.

- It runs with `sh`, in the folder of the plugin, with `FILI_BAR_PLUGIN` (the name) and `FILI_BAR_OPTIONS` (the options file) in the environment.
- It must be idempotent: running it twice changes nothing.
- It never writes a secret in the plugin folder (credentials go to the keyring or to a file under `~/.config`), and never calls `sudo` without saying so on screen.
- A failure is reported and the plugin stays installed; fix it, then `fili-bar setup NAME`.

### Starting a daemon at login

A plugin that needs a background process lists its commands in the manifest:

```toml
autostart = ["./bin/my-daemon", "while :; do other-tool; sleep 30; done"]
```

niri runs `fili-bar autostart` at login (once per session; `--force` runs it again). Each command starts detached, in the folder of the plugin, through `sh -c`; a disabled plugin (`fili-bar disable NAME`) starts nothing. The commands must tolerate a second instance (a lock, as `flock -n` in a script) and restart themselves if they should survive a crash. The key is optional and ignored by a bar that does not know it.

A program that is not tied to a bar module (a daemon you want at every login, such as the headless Proton Bridge) does not need a plugin: add it on the **Login** page of Settings, by picking an installed application there, or with `fili-login add NAME COMMAND` (also `list`, `edit`, `remove`, `enable`, `disable`, `run`). The items live in `~/.config/filigrane/login.toml` (personal ones in `users/<login>/dotfiles/config/filigrane/`), and niri runs `fili-login start` at login, once per session. The same rules apply: the command must tolerate a second instance and restart itself if it should survive a crash; it cannot contain a double quote or a backslash.

### Translations and options of a plugin

- **Translations**: write the plugin in English. To translate it, add `i18n/<language>.json` in its folder (`{"English text": "translation"}`, `%1`, `%2` for arguments, same format as the catalogs of the shell). The shell merges them with its own catalog, which wins on a clash; the bar reads them when it starts and when the language changes. In a QML module, texts go through `FiliI18n.tr("...")`.
- **Options**: the user's options for a plugin are in `~/.config/filigrane/bar/<name>.toml` (optional; the plugin documents its keys). A script plugin finds the path in `FILI_BAR_OPTIONS`; a QML module reads it with a `FileView` on `BarLayout.options("<name>")` and `FiliTheme.parseToml`.

### Alerts

An alert (new mail, unread messages, next event) is an `AlertModule` of a few lines. It reads `~/.local/state/alerts/<kind>` (one line per item, fields separated by a tab; added with `bar-alert push`) and optionally `<kind>.count`, the real number of unread items, which wins. It shows in the bar while there is something to read and, at rest, is listed in the drawer panel. A click runs `bar-alert open <kind> [URL]`.

```qml
import QtQuick
import qs
import qs.bar.modules.alert

AlertModule {
    kind: "mail"
    title: "My Mail"
    url: "https://mail.example.org"
    glyph: ""
    accent: FiliTheme.voile
}
```

`render: (rows, now) => ({ text, rows })` gives a kind its own format and expiry (the calendar uses it); returning `null` means nothing is left.

### Pitfalls

- A module is loaded **by its file**. It sees the other files of its folder only if `BarLayout.qml` imports that folder; a module with helpers next to it (`appmenu`, `audio`, `clock`, `alert`) needs a line there. Otherwise rely on `qs`, `qs.bar` and `qs.controls` only.
- Text is in English in the code; translations go in the `i18n/<language>.json` of the module (shared texts: `dotfiles/config/quickshell/i18n/<language>.json`) and `FiliI18n.tr("...")`.
- Colours, sizes and fonts come from `FiliTheme`, never hard-coded. The interface rules are in the `filigrane-ui` skill (`agents/skills/filigrane-ui/`).
- The bar must stay light: no resident process per module, no polling when a signal will do. Measure with `tests/fili-shell/bench.sh`.

## Status of the plugin interface

The interface is `api = 1` (the manifest keys, `BarModule` / `BarItem` / `BarScript`, `FiliTheme`, `FiliI18n`, `qs.controls`). It lives in this repository with the bar and is tested with it (`tests/fili-shell/run.sh`). It is not frozen yet: a change that breaks plugins raises the `api` number and is written in the changelog.

The bar stays in this repository, like the rest of the fili-shell, until three things are true: the interface has stayed at `api = 1` for a while, at least one plugin lives outside this repository, and this guide is complete. Then the bar can move to its own repository pinned here (as Casier is) and an index of plugin URLs (`filigrane-os/fili-bar-plugins`) can list the plugins that are worth installing. Until then, a plugin is shared as its own git repository (a folder with a `module.toml`) that `fili-bar install` clones.

## Testing

After any change to the fili-shell, `tests/fili-shell/run.sh` must pass. It starts the shell in an isolated instance and clicks every module (`expectClick("name", Qt.LeftButton, "command")` in `tests/fili-shell/TestShell.qml`). The test workflow is described in [development.md](development.md).
