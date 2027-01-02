# Plan: Réglages (`fili-settings`), the Settings application

Status: agreed on 2026-12-20 ("Mettre réglages dans une application avec ctl"). P1 skeleton built locally in
`~/Projects/fili-settings` (no GitHub repository yet: publication is Thomas's call).
Name: **Réglages** for the user (French and English: like Casier or Arrivage it is a name, not a translation),
`fili-settings` for the program.

## What it is

One window that gathers the settings of the computer, in the spirit of the System Preferences of Mac OS X: a grid of
icons, one per pane, a search field, and the chosen pane in place of the grid.

Réglages **keeps no setting of its own**. Every pane reads and writes the files that already exist, through the command
that already owns them (`fili-theme`, `fili-lang`, `fili-power-profile`, `fili-update`, `fili-net`...). Closing the
window, or removing the application, changes nothing: the same settings stay reachable from the command line, from the
panels of the fili-bar and from Lia. The rule that follows: **no command, no pane**. A setting that only a QML
singleton of the shell knows (the notifications, today) first gets a command, then a pane.

Every control of every pane is also a `ctl` action of the window (`fili-settings ctl action set-theme filigrane`), so
that Lia, the shell and scripts drive the window the way the user does, and see what the user sees.

## What exists today (survey of 2026-12-20)

### The Settings window of the shell

A window already exists, drawn by the fili-shell itself: `dotfiles/config/quickshell/FiliSettings.qml` (a layer-shell
overlay named `fili-settings`, 640 × 560, a list of pages on the left), opened by `fili-shell settings [PAGE]`, the gear
of each fili-panel and menu > System > Settings. Its 18 pages and what they run:

| Page (`FiliSettings.qml` id) | File | Reads / writes through |
|---|---|---|
| Display (`display`) | `SettingsDisplay.qml` (912 lines) | `niri msg outputs`, `display-save` (kanshi profiles), `fili-sidecar` |
| Workspaces (`workspaces`) | `SettingsWorkspaces.qml` | `fili-app-output` (`~/.config/niri/app-outputs.kdl`) |
| Appearance (`appearance`) | `SettingsAppearance.qml` | `fili-theme use/list --json/accent/font/fonts/icons/header/footer/attention/reset` |
| Wallpaper (`wallpaper`) | `SettingsWallpaper.qml` | `wallpaper [IMAGE]`, `~/.local/share/wallpapers` |
| Notifications (`notifications`) | `SettingsNotifications.qml` | **no command**: the `FiliNotification` / `FiliSound` singletons of the shell |
| Language (`language`) | `SettingsLanguage.qml` | `fili-lang list` / `set CODE` |
| Region (`region`) | `SettingsRegion.qml` | `fili-region list/set/zone/zones/zone-set/time/auto` |
| Default applications (`defaults`) | `SettingsDefaults.qml` | `fili-defaults list/set/ask/editor-*` (`~/.config/mimeapps.list`, `edit-with.list`) |
| Assistant (`assistant`) | `SettingsAssistant.qml` | `fili-assistant` (`~/.config/filigrane/ai.env`) |
| Power (`power`) | `SettingsPower.qml` | `bar-toggle idle get/set ac|battery L S Z` (`~/.config/filigrane/power.toml`) |
| Lock Screen (`lock`) | `SettingsLock.qml` | `fili-lock-auth status/enable/disable/sign clear` (`lock.toml`) |
| Login (`login`) | `SettingsLogin.qml` | `fili-login list/add/edit/remove/enable/disable` (`login.toml`) |
| Firewall (`firewall`) | `SettingsFirewall.qml` | `fili-firewall` (`firewall.toml`, root helper `fili-firewall-apply`) |
| Passerelle (`bar`) | `SettingsBar.qml` | `fili-bar` (`fili-bar.toml`) |
| Quai (`quai`) | `SettingsQuai.qml` | `fili-bar taskbar ...` (`fili-bar.toml`) |
| Casier (`files`) | `SettingsFiles.qml` | `fili-file spare on|off|status` |
| Aéroport (`term`) | `SettingsTerminal.qml` | `fili-term keymap [NAME]`, `fili-term.toml` |
| About (`about`) | `SettingsAbout.qml` | `fili-about` |

### Settings of the panels of the fili-bar

The frequent, instant settings stay in the panels (they are not moved, a pane only repeats them with more room):

| Panel | Command |
|---|---|
| Power (battery) | `fili-power-profile status` / `set power-saver|balanced|performance` (polkit, no password for the active session) |
| Display | `fili-theme dark|light`, `fili-theme accent`, `bar-toggle night` |
| Sound | PipeWire through the shell, `sound-tune --get/--set` (T2 speakers), `wiremix` |
| Network | `fili-net list/scan/connect/forget/power/disconnect` (iwd through `iwctl`) |
| Bluetooth | `fili-bt-pair`, `bluetui` |
| Keyboard | `fili-keymap` (read only: the layout comes from `XKB_LAYOUT` of `config.env`, written by `bootstrap.sh`) |

### Settings of the applications

Each `fili-*` application keeps its options in an optional `~/.config/filigrane/<app>.toml` (above the shared
`theme.toml` and the defaults of its repository) and its state of use in `~/.local/state/filigrane/`; the bar menu has
"Settings…" when the file exists. Some have their own Settings dialog (the kit's `FiliSettings`, Arrivage: Ctrl+,).
Arrivage's channel and automatic updates are commands: `fili-update channel [get --json | set stable|test|dev]`,
`fili-update auto [status --json | on | off | set KEY VALUE]`.

### Settings of the distribution

`config.env` (and `users/<login>/config.env`): `KEYMAP`, `XKB_*`, `TIMEZONE`, `LOCALE`, `AUTOLOGIN`, `FILI_AI*`. Applied by
`./bootstrap.sh`. Réglages does not edit `config.env` itself: a command that owns a setting writes the personal layer
when it has to survive a bootstrap (`fili-region zone-set` already does it for `TIMEZONE`).

## Window and HIG

The anatomy of every window (`app-window.md`), with the layout of System Preferences (`hig.md`, Mac OS X 10.5):

```
┌───────────────────────────────────────────────────────────────────────┐
│ (‹ ›) [▦ Show All]  Appearance                 [Search      ]  ◌  ▣ ✕ │ header 44
├───────────────────────────────────────────────────────────────────────┤
│ PERSONAL                                                              │
│   [◐]        [A]        [▤]        [✉]                                │ home: icon grid
│ Appearance  Language   Region   Notifications                        │ by category
│ HARDWARE                                                              │
│   [⚡]        [▭]        [♪]        [⌨]                                │
│  Energy    Displays    Sound    Keyboard                              │
│ SYSTEM                                                                │
│   [↓]        [☁]                                                      │
│  Updates   Storage & Sync                                             │
├───────────────────────────────────────────────────────────────────────┤
│ footer 28: what was just changed, or why it was not                   │
└───────────────────────────────────────────────────────────────────────┘
```

- **Home**: section headers in small capitals (Personal, Hardware, Network, System, Applications), panes as 96 wide
  cells: a line icon (`FiliIcon`, 32) over its name (two lines at most, elided). Keyboard: arrows move in the grid,
  Return opens, typing goes to the search field.
- **A pane** replaces the grid, its title in the header. Back / forward (`FiliNavCapsule`, Ctrl+[ / Ctrl+]), "Show All"
  (Ctrl+L) returns to the grid. The window does not resize to the pane (unlike the Mac): panes scroll
  (`KineticScroll` + `FiliScrollBar`) in a column at most 560 wide, centred.
- **Search** (Ctrl+F): the panes whose name or keywords match stay lit, the others fade to 0.25 (the spotlight of Mac
  OS X); Return opens the first match. Each pane declares its keywords (French and English through the catalog).
- **A pane** is a column of groups: a small-capitals heading, rows "label left, control right" (`FiliSwitch`,
  `FiliSelect`, `FiliRadioButton`, chips), one note in `textSecondary` under the control it explains. A change applies at
  once (no OK button), like every preference pane. What needs the administrator says so in the note, before the click;
  the password window is the system's (polkit), never ours.
- **Footer**: the last change ("Theme: Filigrane") or the reason it failed (in `danger`), the command it ran in the debug
  log.
- The usual parts: About card, debug panel (Ctrl+Shift+L), Lia button, window buttons, headless header/footer, fallback
  bar menu (`shell/appmenu/fili-settings.json`), context file for Mod+Y (pane shown, the values it shows).
- One window per session: a second `fili-settings --pane energy` shows that pane in the open window.

## Panes, what each one reads and writes

| Pane | Category | Reads | Writes | Step |
|---|---|---|---|---|
| Appearance | Personal | `fili-theme list --json`, `fili-theme get`, `fili-theme accent`, `fili-theme font`, `theme.toml [window]` | `fili-theme use ID`, `dark|light`, `accent NAME`, `header|footer|attention on|off` | P1 |
| Language | Personal | `fili-lang list` | `fili-lang set CODE` | P1 |
| Energy | Hardware | `fili-power-profile status`, `bar-toggle idle get ac|battery` | `fili-power-profile set MODE`, `bar-toggle idle set SOURCE L S Z` | P1 |
| Updates | System | `fili-update channel get --json`, `fili-update auto status --json` | `fili-update channel set C`, `auto on|off`, `auto set KEY VALUE` (polkit) | P1 |
| Region | Personal | `fili-region list/zone/zones/time` | `fili-region set/zone-set/auto` | P3 |
| Wallpaper | Personal | `~/.local/share/wallpapers`, `wallpaper` | `wallpaper IMAGE` | P3 |
| Notifications | Personal | `fili-shell notification settings` (added by #92) | `fili-shell notification set KEY VALUE`, `app` / `app-sound` (#92) | P3 |
| Default applications | Personal | `fili-defaults list` | `fili-defaults set/editor-*` | P3 |
| Assistant | Personal | `fili-assistant` | `fili-assistant` | P3 |
| Lock Screen | System | `fili-lock-auth status` | `fili-lock-auth enable/disable/sign clear` | P3 |
| Login items | System | `fili-login list --json` (added by #92) | `fili-login add/edit/remove/enable/disable` | P3 |
| Workspaces | System | `fili-app-output` | `fili-app-output` | P3 |
| Sound | Hardware | new `fili-sound status --json` (wpctl: outputs, inputs, volumes) | `fili-sound default ID`, `volume`, `sound-tune --set` | P4 |
| Network | Network | `fili-net list` | `fili-net connect/forget/power` | P4 |
| Bluetooth | Network | new `fili-bt list --json` | `fili-bt-pair`, `fili-bt connect/forget` | P4 |
| Keyboard | Hardware | `~/.config/niri/keyboard.kdl`, `fili-keymap` | new `fili-keyboard set LAYOUT [VARIANT]` (writes `keyboard.kdl` and `XKB_*` of the personal `config.env`) | P4 |
| Displays | Hardware | `niri msg -j outputs`, `display-save` | `display-save`, `niri msg output` | P4 (largest page, last) |
| Firewall | Network | `fili-firewall` | `fili-firewall` | P4 |
| Printers | Hardware | `lpstat` | `fili-print` / CUPS web page | later |
| Storage & Sync | System | `docs/plan-fili-sync.md` (being written): placeholder pane in P1 | | P6 |
| Accounts | Network | accounts declared by the applications (`shell/settings/*.toml`, `accounts` command) | the application's own dialog | P6 |
| Bar (Passerelle), Quai | System | `fili-bar`, `fili-bar taskbar` | the same | P5 (manifest of the fili-shell) |
| Casier, Aéroport, Arrivage... | Applications | each application's manifest | each application's commands | P5 |
| About this computer | System | `fili-about` | | P3 |

## ctl

`fili-settings ctl [--pid PID] action NAME [ARG] | state | actions`, catalog `shell/ctl/fili-settings.json`, checked by
`python3 -I scripts/fili-api-lint --app . --write` (the actions are the `actions` table of `qml/Main.qml`; labels and
keys come from the appmenu). An action is the same code as the click: it runs the same command and the footer says the
same. A refused value answers `{"ok": false, "error": "set-power-mode: invalid value \"turbo\""}` and runs nothing.

Without a window, the same settings are reachable from the command line, for scripts and tests:
`fili-settings get PANE` prints the JSON a pane shows, `fili-settings set SETTING VALUE...` runs the same validated
command as the action of the same name (exit 2 on a refused value). `fili-settings --pane PANE` opens the window on a
pane, or shows it in the window already open.

| Action | Argument | Runs |
|---|---|---|
| `home` | | the grid (Ctrl+L) |
| `show-pane` | `PANE` | the pane `appearance`, `language`, `energy`, `updates`, `sync`... |
| `search` | `[TEXT]` | focuses the search field, with TEXT when given |
| `back`, `forward` | | history of panes |
| `set-theme` | `ID` | `fili-theme use ID` |
| `set-mode` | `MODE` | `fili-theme dark|light` |
| `set-accent` | `NAME` | `fili-theme accent NAME` |
| `set-window-part` | `PART STATE` | `fili-theme header|footer|attention on|off|default` |
| `set-language` | `CODE` | `fili-lang set CODE` |
| `set-power-mode` | `MODE` | `fili-power-profile set MODE` |
| `set-idle` | `SOURCE LOCK SCREEN_OFF SLEEP` | `bar-toggle idle set ...` |
| `set-update-channel` | `CHANNEL` | `fili-update channel set CHANNEL` (password) |
| `set-auto-update` | `STATE` | `fili-update auto on|off` (password to turn on) |
| `set-auto-update-option` | `KEY VALUE` | `fili-update auto set KEY VALUE` |
| `refresh` | | reads the pane again (Ctrl+R) |
| the usual ones | | `about`, `debug`, `toggle-header`, `toggle-footer`, `toggle-window-buttons`, `window-actions`, `attention`, `attention-clear`, `close` |

`state` answers the pane shown, the search text, the panes offered and the values the current pane shows
(`{"pane": "energy", "values": {"profile": "balanced", ...}}`), so that Lia can check a change landed. Lia's brief,
`shell/lia/fili-settings.md`: what a pane changes, and that a setting needing the administrator is never changed without
the user's explicit agreement.

New actions of later steps follow the same naming: `set-<setting>` with the argument of the underlying command.

## Panes declared by applications (P5)

Like the share sheet (`shell/share/<program>.toml`) and the bar modules, an application adds its own pane by installing
`shell/settings/<id>.toml` (or `~/.config/filigrane/settings/<id>.toml` for one's own, which wins). Réglages names no
application. Format (defined and checked by a validator, `fili-settings-lint`, kept in this repository and copied into
the applications like `fili-api-lint`):

```toml
v = 1
name = "Casier"                    # the name on the grid; name_fr translates it
icon = "folder"                    # a FiliIcon name, or an SVG path shipped with the package
category = "applications"          # personal | hardware | network | system | applications
keywords = ["files", "resident"]   # for the search; keywords_fr
program = "fili-file"              # the pane is offered only when this program is on PATH
open = "fili-file --settings"      # optional: a button "Open Casier Settings…" for what the pane does not show

[[row]]
kind = "switch"                    # switch | select | radio | button | note
label = "Keep a copy ready"        # label_fr
note = "Opens new windows at once, for about 40 MB of memory."
get = "fili-file spare status"     # prints on, off, or a JSON value; run without a shell, split on spaces
set = "fili-file spare %v"         # %v = on | off, or the chosen value
values = [ { value = "on" }, { value = "off" } ]   # select / radio: value, label, label_fr
```

- Rows only: no QML of the application runs in Réglages (a crash or a slow pane stays the application's). A pane that
  needs more opens the application's own dialog (`open`).
- Each `set` becomes the action `set:<id>.<row>` (an `action_pattern` of the catalog), so Lia drives them too.
- An `accounts = "fili-mail accounts --json"` key adds the application's accounts to the Accounts pane
  (`[{id, name, address, kind}]`, a button runs `open`).
- The pages Passerelle, Quai, Casier and Aéroport of today's window become such manifests, shipped by the fili-shell
  and by the applications.

## Storage & Sync (placeholder)

The pane is on the grid from P1, with a sentence saying that cloud sync is being designed and a link to nothing. It
will host the sync of `docs/plan-fili-sync.md` (separate plan, being written): accounts of storage, which folders,
state of the last sync. Its commands and actions come from that plan.

## Moving from the shell window

1. P2: `fili-shell settings [PAGE]` and the gears of the panels run `fili-settings --pane PAGE` when the program is
   installed (the page ids are kept as pane ids: `power` is an alias of `energy`), else open the shell window as today.
2. Each step removes from the shell window the pages its panes replace; the shell window stays for the others.
3. P7: the shell window is gone (`FiliSettings.qml`, `Settings*.qml`); `fili-shell settings` stays as a shim.
   Réglages is then a dependency of the fili-shell package, so a Filigrane without it does not lose its settings.

Footprint: nothing resident. The window is a Qt Quick process like the other applications (about 60 MB while open,
nothing when closed), against pages loaded inside the resident shell today; measured with `budget` before P2.

## Parity with the shell Settings window

Every option of the shell Settings window (`Settings*.qml`) and of the settings of the bar panels, and where it is in
Réglages (2026-12-21). 73 options: 41 done before, 5 added then, 8 added with the remaining gaps (fili-settings#2),
19 not in Réglages (why below). "not here" is either not a setting (an action, a state of the session, a live view)
or a P5 manifest.

| Current location | Option | Réglages pane | Status |
|---|---|---|---|
| Settings › Appearance | Theme | Appearance | done |
| Settings › Appearance | Accent colour | Appearance | done |
| Settings › Appearance | System font | Appearance | added now: `fili-theme fonts` / `font NAME|default` |
| Settings › Appearance | Application icons (theme colours or original) | Appearance | added now: `fili-theme icons theme|original` |
| Settings › Appearance | Show application headers | Appearance | done |
| Settings › Appearance | Show application status bars | Appearance | done |
| Settings › Appearance | Highlight apps that need me | Appearance | done |
| Settings › Appearance | Open the folder of your themes | Appearance | added: Open Folder (created when missing) |
| Settings › Appearance | Edit my changes… (theme.toml) | Appearance | added: Edit… opens theme.toml |
| Settings › Appearance | Reset my changes (`fili-theme reset`) | Appearance | added: Remove… asks first |
| bar › Display panel | Light or dark | Appearance | done |
| bar › Display panel | Brightness | Displays | added now: `brightnessctl -c backlight` |
| bar › Display panel | Night light (off, by the sun, always) | Displays | added now: `bar-toggle night get|off|auto|on` (#97) |
| bar › Display panel | Tablet or laptop as a display (fili-sidecar), Android on USB | missing | not here: a connection of the session, not a setting: stays in the panel |
| Settings › Display | Scale | Displays | done |
| Settings › Display | Keep the layout for these displays | Displays | done |
| Settings › Display | Resolution, refresh rate, VRR, rotation, position, on/off | Displays | was lost with `SettingsDisplay.qml` (the bar panel never had them); back in the pane: drawing of the screens, one set of rows for the chosen one, a risky change taken back after 15 s unless confirmed |
| Settings › Display | Profiles: remove, reset | Displays | added: Saved Layouts (remove asks first), Side by Side (`display-save reset`, #99) |
| Settings › Display | Identify | Displays | added: `fili-shell identify` (#99) |
| Settings › Display | Workspaces and applications per display | Workspaces | done |
| Settings › Power | Lock after (plugged in, on battery) | Energy | done |
| Settings › Power | Turn the screen off after | Energy | done |
| Settings › Power | Sleep after | Energy | done |
| bar › Power panel | Power mode | Energy | done |
| bar › Power panel | Caffeine (no auto lock) | missing | not here: a temporary state of the session, not a setting: stays in the panel |
| bar › Power panel | Lock, log out, sleep, reboot, power off, firmware | — | not here: actions, not settings: system menu |
| Settings › Notifications | Do not disturb | Notifications | done |
| Settings › Notifications | Silent in full screen | Notifications | done |
| Settings › Notifications | Alert, default and charger sounds | Notifications | done |
| Settings › Notifications | Notifications of each application | Notifications | done |
| Settings › Notifications | Add your own sounds (opens their folder) | Notifications | added: Open Folder |
| Settings › Lock Screen | Unlock with a sign (on/off) | Lock Screen | done |
| Settings › Lock Screen | Set or change the sign | missing | not here: the sign is drawn on the grid of the shell and checked twice; Réglages points there |
| Settings › Lock Screen | Remove the sign | Lock Screen | done |
| Settings › Lock Screen | Unlock with a fingerprint (on/off) | Lock Screen | done |
| Settings › Lock Screen | Add a finger | missing | not here: fprintd enrolment is interactive (touch the reader 5 times): stays in the shell |
| Settings › Lock Screen | Remove the fingerprints | Lock Screen | done |
| Settings › Assistant | Default agent | Assistant | done |
| Settings › Assistant | Model, quick requests model | Assistant | done |
| Settings › Assistant | Options of each agent | Assistant | done |
| Settings › Assistant | Install…, Sign in…, Update… | missing | not here: run in a terminal, signing in is interactive |
| Settings › Default applications | Open with (per type) | Default Apps | done |
| Settings › Default applications | Edit with (editors) | Default Apps | done |
| Settings › Default applications | An editor given as a free command | Default Apps | added: A Program of Your Own (a kind or Edit With) |
| Settings › Firewall | Douane on/off, mode | Firewall | done |
| Settings › Firewall | Programs, refuse the network to an app, open ports, pings, LocalSend, refuse incoming | Firewall (Open Douane…) | not here: by design: the rules stay in Douane (fili-firewall) |
| Settings › Language | Language | Language | done |
| Settings › Login | Started at login: add, edit, remove, on/off | Login Items | done |
| Settings › Region | Formats | Region | done |
| Settings › Region | Time zone, automatic time zone | Region | done |
| Settings › Region | Date and time, network time | Region | done |
| Settings › Wallpaper | Images | Wallpaper | done |
| Settings › Wallpaper | Open the folder of your wallpapers | Wallpaper | added: Open Folder |
| Settings › Workspaces | Numbering across displays | Workspaces | done |
| Settings › Workspaces | Applications: display, workspace, how they open | Workspaces | done |
| Settings › Workspaces | Open windows, Identify | missing | not here: a live view of niri, not a setting |
| Settings › Passerelle (bar) | Modules left/right, transparency | missing | not here: P5: a manifest shipped by the fili-shell |
| Settings › Quai | Show the Quai, size | missing | not here: P5: manifest |
| Settings › Casier | Open instantly (spare window) | missing | not here: P5: manifest of fili-file |
| Settings › Aéroport | Keyboard shortcuts (keymap) | missing | not here: P5: manifest of fili-term |
| bar › Sound panel | Output and input: device, volume, mute | Sound | done |
| bar › Sound panel | Volume of each application, recording streams | missing | not here: a mixer of the session, not a setting: stays in the panel |
| bar › Sound panel | Equalizer (`sound-tune`) | missing | not here: Mac T2 speakers only: belongs to a hardware manifest (P5) |
| bar › Sound panel | Full mixer, Troubleshoot, Restart sound | — | not here: actions, not settings |
| bar › Bluetooth panel | Bluetooth on/off | Bluetooth | done |
| bar › Bluetooth panel | Devices: search, pair, connect, forget | Bluetooth | done |
| bar › Bluetooth panel | Receive files: visible to nearby devices | missing | not here: a state of the session (fili-share receive), not a setting |
| bar › Bluetooth panel | Restart Bluetooth | — | not here: action |
| bar › Keyboard panel | Layouts | Keyboard | done |
| bar › Keyboard panel | Keyboard backlight | Keyboard | added now: `brightnessctl -d *kbd_backlight` |
| bar › Keyboard panel | Keyboard viewer, emoji | — | not here: tools, not settings |
| bar › Network panel | Wi-Fi: on/off, networks, connect | Wi-Fi | done |
| Arrivage (fili-update) | Channel, automatic updates and their options | Updates | done |

Also from the feedback of 2026-12-21: a pane whose command is not installed names it and says to run `./bootstrap.sh`
(never "PipeWire is not running" or "no Bluetooth controller" for a missing `fili-sound`/`fili-bt`); the header icon is
the icon of the open pane; About This Computer shows the stacked FILIGRANE logo.


## Steps

| Step | What | Where | Done when |
|---|---|---|---|
| P1 | Skeleton: home grid, search, Appearance, Language, Energy, Updates, Storage & Sync placeholder; ctl catalog, French, About, debug panel, `make check` | `~/Projects/fili-settings` (local) | screenshots, ctl tested with fake commands (done 2026-12-20: `make demo` runs the window on fake commands in `tests/bin`, `tests/commands.sh` checks `get`/`set`); compact layout done 2026-12-21 (theme grid, accent dots, mode cards, idle table, 720×640 window) |
| P2 | Publication (GitHub repository, CI, xbps package, pin in `apps/`), `fili-shell settings` and the gears open it, launcher entry, appmenu linked | here + app repo | done 2026-12-21: filigrane-os/fili-settings v0.1.0, pinned in #99; live test by Thomas |
| P3 | The personal and system pages of the shell window: Region, Wallpaper, Notifications (command first), Default applications, Assistant, Lock Screen, Login items, Workspaces, About this computer | app repo, shell | each page removed from the shell window (panes done 2026-12-21 in the local repo, ctl actions and fake-command tests, French; the commands Notifications and Login needed came in #92; shell pages not removed yet, waiting for Thomas's live test) |
| P4 | Hardware and network: Sound and Bluetooth (commands first), Network, Keyboard (`fili-keyboard`), Firewall, Displays last | app repo, here | the same |
| P5 | Manifests `shell/settings/*.toml`, `fili-settings-lint`, `docs/api.md` section; Passerelle, Quai, Casier, Aéroport, Arrivage as manifests | here + apps | a third-party program can add a pane with a file (done 2026-12-22: fili-settings #3, filigrane #100, fili-term #52, fili-file #62, fili-update #11; the Assistant install/sign-in, the live view of Workspaces and the firewall rule details stay out, see "not here") |
| P6 | Accounts pane; Storage & Sync filled from `plan-fili-sync.md` | app repo | |
| P7 | Shell window removed, `fili-shell settings` shim, Réglages a dependency of the shell | here | `tests/fili-shell/run.sh` green (done 2026-12-22: the shell keeps only the lock screen setup, `fili-shell lock-setup`, which the Lock Screen pane opens to draw a sign or add a finger; `fili-shell settings` runs Réglages; P3/P4 shell pages removed with it) |

## Open questions

- Name: "Réglages" in every language (like the other app names), or "Settings" in English sessions as the shell window
  does today (`plan-demo-findings.md` fixed "Réglages" showing in English)?
- Is the Keyboard pane allowed to write `XKB_*` of the personal `config.env` (as `fili-region zone-set` does for the
  time zone), or should a layout chosen there live only in `~/.config/niri/keyboard.kdl`?
- Panes of the applications: rows only (proposed), or also QML loaded in the window for richer panes?
- ~~Publication: a public `filigrane-os/fili-settings` repository like the other applications?~~ Yes, since 0.1.0.
- ~~Notifications pane: the shell writes its "do not disturb" state itself; P3 needs a small command.~~ Settled by #92:
  `fili-shell notification settings` / `set`, so Réglages does not write the shell's files.
