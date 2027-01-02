<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="brand/filigrane-empile-sombre.svg">
    <img src="brand/filigrane-empile-clair.svg" alt="Filigrane" width="420">
  </picture>
</p>

<p align="center"><em>The OS, discreetly.</em></p>

<p align="center">
  <img src="docs/img/film.webp" alt="Film of the Filigrane desktop, without sound: the bar and its panels, each application opened from the launcher, the settings and the themes" width="860">
</p>

> [!IMPORTANT]
> **Filigrane is an alpha.** It is used every day for real work, but it is not ready for everyone yet.
>
> - **What you can count on**: the desktop and its applications are used daily and corrected every week.
> - **What you cannot, yet**: it has been tried on very few computers, things change without notice, and the installation image is a prototype. Keep a copy of your files.
> - **When it will be a beta**: when someone who did not write it can install it alone, on an ordinary computer, and update it without fear.
>
> More: [Known limits](#known-limits).

**Filigrane** is a light, modern Linux desktop built on Void Linux and the niri compositor, with a Quickshell shell (the *fili-shell*) and a handful of small native apps. The whole machine is described by this git repository, so any x86_64 machine can replay it: a virtual machine, a PC or an Intel Mac.

## The idea

A *filigrane* is a watermark: visible when you look for it, invisible when you read the page. That is the design brief for an operating system.

- **It gets out of the way.** The system is a thin veil. Idle, it took about 0.8 GB of RAM in October 2026 ([how it was measured](#where-it-comes-from)) and almost no CPU, so memory, cycles and battery go to what you actually run: the browser, your tools, containers, AI agents.
- **Light by construction.** Native Void packages, runit instead of systemd, no resident Electron, JVM or Node. Home-made tools are small Rust binaries. A `budget` tool measures the cost of everything installed.
- **Modern where it counts.** A scrollable-tiling Wayland compositor (niri), a thin bar you can put on any screen edge, fine-stroke icons, Jost typography, dark and light modes with a configurable accent, and an interface that follows one written guideline (inspired by classic Mac OS X) rather than whatever each toolkit does.
- **The desktop first, AI if you want it.** No AI agent is installed unless you ask for one, and nothing in the desktop needs one. If you add one, **Lia** works through the same commands as your own scripts: it knows the machine's rules (xbps, runit, layers, resource budget), sees what you were looking at ("rename these files" works), and the changes it makes to your files are one `fili-tx undo` away.
- **Declarative and yours.** Packages, services, settings and dotfiles live in the repo. `bootstrap.sh` applies them, idempotently. Your personal accounts and tastes sit in their own layer and never fork the distribution.
- **Universal.** Developed on an Intel MacBook, built for any PC: one x86_64, glibc, UEFI image of the system, with hardware layers (`hardware/<machine>`) for what differs, such as the T2 drivers of recent Macs.
- **Open.** Everything is public and in English, and the apps work without the distribution.

## Where it comes from

Filigrane started on an Intel MacBook, with one question: what would an everyday desktop look like if it cost almost nothing?

Measured in October 2026 on the same MacBook (T2), idle, shortly after boot, before the background services of Facteur, Conversations and Aéroport, which add to it. On the Mac, Spotlight indexing was turned off (otherwise `mds_stores` pushes the load to 40).

| | Void + niri | macOS (indexing off) |
|---|---|---|
| RAM, system only (no applications) | ~0.8 GB | ~6.5 GB (2.7 GB of it "wired" kernel memory) |
| CPU idle | 92-94% idle | ~94% idle |
| Total power (whole machine, screen included, on battery) | 19.4 W, Chromium open | ~24 W, no browser |
| Swap | 0 | 0 |

- **RAM**: macOS uses about 8 times more than Void without applications. Its kernel alone is more than 3 times the whole Linux system.
- **CPU**: the same at idle once indexing is done, yet `WindowServer` stays at ~16% for a static screen, with no equivalent under niri.
- **Power**: the Mac draws ~4.6 W more (+24%) with fewer applications open.

What macOS does not allow on this Mac and works natively here, with no adapter or third-party software:

- **DisplayPort MST**: several separate screens daisy-chained or through a hub on a single port, where macOS only mirrors.
- **Bluetooth LDAC**: headphones (Sony WH-1000XM4) in LDAC, where macOS stops at AAC and SBC.

The memory and the battery the system saves are for what you actually run. Nothing here is hostile to macOS: its good ideas (a global menu, a written interface guideline, details that are all consistent) are the ones borrowed.

## One desktop, not a pile of apps

The applications are separate programs, each in its own repository, and they work as one:

- **Share…** in Casier, Épreuve, Agenda, Rolodex, Carnet, Baladeur, Cassette or Cinema hands files to Facteur or Conversations (as well as to Bluetooth and LocalSend devices). An application never sends by itself: it opens with the files and you finish there.
- **Print** from Casier, Facteur, Agenda or Carnet goes through one print panel, Épreuve's.
- **One address book**: Facteur and Conversations feed Rolodex; the names come back in mail suggestions, conversations, event guests and note properties; *Write* or *Message* from a card; birthdays show up in Agenda.
- **Mail, calendar, notes**: *Add to Agenda* from a message, invitations answered from Facteur, *Add to Note* with a link back to the message; Carnet shows events, people and conversations as cards, and `fili-notes capture --selection` files what you selected anywhere.
- **Files travel**: drop them from Casier on Facteur to attach them, on Aéroport to type their paths; Casier is the file chooser of the browser; Quick Look opens into Épreuve; videos in a note open in Cinema.
- **The bar is part of every app**: its global menu, replies to messages (voice included), unread mail, the next event with *Join*, the player, the agents at work.
- **One look and one set of habits**: shared kit, named themes applied live, same window anatomy, same shortcuts, same *About* card, debug panel and *Ask Lia* button.

None of this needs an AI, nor a bus or a daemon of its own: it rests on a few file and command contracts, documented in [docs/api.md](docs/api.md) (context, control, share, contacts, print, events, incidents). A third-party program joins them by dropping a small file, and each application also works alone.

## Every app speaks `ctl`

Each application answers `<program> ctl …`: what it shows (`state`), what it can do (`actions`) and the command that does it (`action NAME`). A catalog per application (`fili-api list`, `fili-api show <app>`) is checked against its code by its CI.

That is what makes **Lia** quick. Asked from an application (`Mod+Ctrl+Y`), it gets that application's brief and commands, reads a few lines of JSON for the folder, selection or document in front of you, and runs the matching command. No screenshot to interpret, no pointer to move, no keystroke to simulate, no source code to rediscover: a request takes fewer steps and far fewer tokens, and fails less. The same commands serve your scripts and key bindings.

## The shell

Written in Quickshell (QML) on top of niri, in one coherent look. Underneath: Void Linux, xbps packages, runit services, no systemd, rolling release.

- **Passerelle**, the bar: modules for workspaces, the global menu of the active application, clock and events, audio, media, network, Bluetooth, display, keyboard, power, notifications, resources, tray and alerts. Choose and reorder them, move the bar to any edge or screen, extend it with plugins ([docs/bar.md](docs/bar.md)). Each panel has a gear that opens its settings page.
- **Quai**, a dock on any of the four edges.
- **Menu** (`Mod+Space`): applications, system actions, clipboard history, emoji, calculator, windows, files, web, keys, toggles, packages, capture, your own entries. Nothing in memory when closed.
- **Windows**: scrolling tiling, overview, window switcher, minimize to the taskbar.
- **Notifications** with do-not-disturb, and verification codes copied with one key.
- **Themes**: named themes, light, dark and accent, followed live by the shell and the applications.
- **Screens and capture**: saved display profiles, screenshots with markup.
- **Care**: `fili-tx undo` for file changes, `budget` for the cost of what runs, incidents when something crashes or runs out of memory, web sites turned into applications.
- **Réglages**, the settings window (display, language, power, bar, files).

## The applications

Small native programs (Rust and Qt Quick), built on one shared kit, [`fili-ui`](https://github.com/filigrane-os/fili-ui), each in its own repository, pinned here by version, with its own icon, *About* card, menu in the bar and config file (`~/.config/filigrane/<app>.toml`). The name in the first column is the one you see in the system; the program name stays in the code and the commands. Each repository lists every feature of its application.

| App | Repository | What it is |
|---|---|---|
| **Casier** | [`fili-file`](https://github.com/filigrane-os/fili-file) | Keyboard-first file manager: list, icon and column views, tabs and panes, Quick Look, search, disk usage, network and nearby sharing, file chooser of the browser. |
| **Archiveur** | `fili-archive` | Compress and extract without a window, in Casier's binary. |
| **Facteur** | [`fili-mail`](https://github.com/filigrane-os/fili-mail) | Mail: Gmail, IMAP (Proton Bridge included), JMAP, Microsoft 365, with filters that sort the Inbox and that Lia can write from a sentence. Engine from [Omamail](https://github.com/huacnlee/omamail). |
| **Aéroport** | [`fili-term`](https://github.com/filigrane-os/fili-term) | Terminal: sessions kept by a daemon, tabs and panes, command blocks, agents followed. |
| **Conversations** | [`fili-im`](https://github.com/filigrane-os/fili-im) | WhatsApp and Google Messages in one window, replies from the bar. |
| **Agenda** | [`fili-cal`](https://github.com/filigrane-os/fili-cal) | Calendar and reminders, CalDAV and subscriptions. |
| **Rolodex** | [`fili-contact`](https://github.com/filigrane-os/fili-contact) | One address book gathered from the applications that know people. |
| **Carnet** | [`fili-notes`](https://github.com/filigrane-os/fili-notes) | Plain Markdown notes edited as blocks, compatible with an Obsidian vault; `Mod+Shift+N` captures a thought. |
| **Épreuve** | [`fili-preview`](https://github.com/filigrane-os/fili-preview) | PDF, EPUB, comics, pictures and text; markup, page operations, the print panel of the desktop. |
| **Baladeur** | [`fili-music`](https://github.com/filigrane-os/fili-music) | Music player. |
| **Cinema** | [`fili-video`](https://github.com/filigrane-os/fili-video) | Video player (libmpv) that resumes where you stopped. |
| **Cassette** | [`fili-recorder`](https://github.com/filigrane-os/fili-recorder) | Sound and screen recorder and player. |
| **Aiguillage** | [`fili-branch`](https://github.com/filigrane-os/fili-branch) | The git branches of the machine: conflicts, tests, merge with undo. |
| **Douane** | [`fili-firewall`](https://github.com/filigrane-os/fili-firewall) | Outgoing firewall per program, enforced in the kernel (eBPF): all, chosen sites, local network only or nothing, and a refusal that says why. |
| **Sismographe** | [`fili-stats`](https://github.com/filigrane-os/fili-stats) | What each application and service uses over time: processor, memory, network, disk, and what looks wrong. |
| **Réglages** | [`fili-settings`](https://github.com/filigrane-os/fili-settings) | The settings of the computer in one window, like the System Preferences of Mac OS X; each pane changes a setting through the command that owns it. |
| **Arrivage** | [`fili-update`](https://github.com/filigrane-os/fili-update) | The updates of the computer by source (packages, Filigrane), installed in one click. |
| **PhotoCraft** | [`fili-photocraft`](https://github.com/filigrane-os/fili-photocraft) | Image editor on the PhotoCraft engine (young, not part of the distribution yet). |
| **Lia** | [`fili-ai`](https://github.com/filigrane-os/fili-ai) | The optional AI assistant, [below](#the-ai). |

<p align="center">
  <img src="docs/img/aeroport.png" alt="Aéroport, the Filigrane terminal" width="560">
</p>

## Weight

Measured on the version given (not necessarily the one pinned today); nothing stays resident once a window is closed, except where said. PSS is the proportional share of memory (shared Qt libraries divided between their users).

| App | Measured at | Window RSS | PSS | Private | CPU idle | Conditions |
|---|---|---|---|---|---|---|
| Casier | 1.35.0 | ~97 MB | 59 MB | 50 MB | none measurable | offscreen, empty home folder; optional resident mode |
| Agenda | 0.7.1 | ~100 MB | 71 MB | 64 MB | < 0.1 % | offscreen, empty profile; the bar runs `fili-cal tick` once a minute |
| Carnet | 0.16.1 | ~109 MB | 70 MB | 59 MB | none measurable | offscreen, one text note, one pane; a real window on the desktop adds the GPU and Wayland buffers (0.12.0: ~187 MB, PSS 86 MB); media playback not measured |
| Épreuve | 1.9.2 | ~92 MB | 43 MB | 35 MB | none | offscreen, no document |
| Facteur | 1.25.0 | ~108 MB | 69 MB | 59 MB | 0.1 % | offscreen, no account; in use on the desktop it takes more (1.22.1: ~247 MB, 0.3 %), plus its daemon (1.22.1: ~77 MB) |
| Aéroport | 3.18.1 | ~73 MB | 33 MB | 29 MB | < 0.1 % | offscreen, one tab; session daemon not included |
| Conversations | 0.13.0 | ~211 MB | ~108 MB | 83 MB | close to none (under 1 s of CPU to open) | daemon and two connectors (~62 MB) stay resident for notifications |
| Cassette | 0.10.0 | ~153 MB | 59 MB | 41 MB | ~0.2 % | on screen (OpenGL), not recording; 110 MB PSS and ~3 % while watching a 720p video |
| Cinema | 0.6.0 | ~106 MB | 59 MB | 47 MB | none measurable | offscreen, no video |
| Baladeur | 0.9.2 | ~91 MB | 47 MB | 43 MB | none measurable | offscreen, not playing |
| Rolodex | 0.2.2 | ~82 MB | 35 MB | 28 MB | < 0.1 % | offscreen, empty profile |
| Lia | 0.6.0 | ~161 MB | ~68 MB | 50 MB | < 1 % | drawer open; its daemon ~1 MB |
| Aiguillage | | | | | | not measured yet |
| Sismographe | 0.2.1 | ~101 MB | 57 MB | 52 MB | none measurable | offscreen; its collector stays resident: ~4.5 MB (2 MB of its own), 0.06 % of a core |
| Douane | 0.7.0 | ~108 MB | 56 MB | 47 MB | none measurable | real window on niri, 14 rules; its fili-bar module adds no process and no polling (inotify); its watcher stays resident in the session: ~2.5 MB (under 1 MB of its own), no CPU between refusals; the filter itself runs in the kernel, no daemon |

## The AI

Optional, and off until you choose an agent: `fili-ai claude`, or `codex`, `opencode`, `ollama` for local models, side by side if you like; `fili-ai use <agent>` picks the default one. Lia is one client of the applications among others, and the desktop is complete without it. With an agent:

- **`Mod+Y`** opens **Lia**, a chat drawer whose sessions are kept while it is hidden; `Mod+Ctrl+Y` asks about the application you are in; `Mod+Shift+Y` starts the agent in a terminal. Answers are shown as markdown, and Lia can ask structured questions.
- **It knows the machine.** The rules of this repository (xbps, runit, layers, resource budget) are its working instructions, and it asks before anything weighty (updates, services, system files).
- **It sees what you were looking at**: the active application and its selection, so "rename these files" works.
- **It is reversible.** File changes go through `fili-tx`, one transaction per request, undone with `fili-tx undo`.
- **It is your choice.** Claude Code, Codex, opencode, local models through Ollama, or none, which is the default. `fili-ai use none` goes back to it. Details: [docs/ai-agent.md](docs/ai-agent.md).

## Sidecar: a tablet as a second screen

`fili-sidecar` turns an iPad, an Android device or another Linux laptop into a **real extended display** of the desktop, or a mirror of it, with nothing to install on the device: a browser is enough.

- Switched on from the Display panel of the bar or from Settings; scan the QR code and the screen appears. *Disconnect* also changes the pairing code.
- Touch: tap to click, long press for the right click, two fingers to scroll, drag.
- H.264 encoded by the GPU (VA-API, x264 as a fallback) over WebRTC; about 40 to 70 ms of latency on an iPad over Wi-Fi, about 3 % of a core when mirroring a 2560x1600 screen.
- Size, scale, side, refresh rate and quality are options; one device at a time, paired by a random code; nothing stays resident when it is off.
- From a terminal: `fili-sidecar on [--mirror] | off | status | adb | receive URL`.

Tried on an iPad and an Android phone. The native Linux receiver has only been tried on the host itself; an iPad over USB and pen pressure are not done. The extended display needs the `fili-niri` compositor package.

## Why Rust

Most of what Filigrane writes itself is Rust (the apps, the daemons, the tools behind the bar); the look of the shell is QML.

- **No runtime to carry**: no garbage collector, interpreter, JVM or Node, so idle really is idle.
- **Fast to start and to paint**: native code, with Qt Quick driven from Rust.
- **Safe where it matters**: parsing mail and archives, owning ptys, moving your files.
- **One binary, one toolchain**: easy to package for xbps, easy to replay from git, built and tested the same way everywhere.

## Principles

1. **Discretion first**: a feature that costs resident memory or attention has to earn it.
2. **One guideline**: the interface rules are written down (inspired by classic Mac OS X) and checked by tests.
3. **Everything is a file in git**: if it is not in the repository, it is not part of the machine. The personal layer (`users/<login>/`) lives in a private repository of your own.
4. **Apps that bring something**: more than the standard tool they replace, and light.
5. **Yours**: personal layer, plugins and settings files, never a fork.

## Quick start

On a Void Linux system that is already installed:

```
git clone https://github.com/filigrane-os/filigrane ~/filigrane && cd ~/filigrane
./bootstrap.sh
```

To install from scratch (erases a whole disk), see [docs/install.md](docs/install.md).

## Documentation

| Guide | Contents |
|---|---|
| [Install](docs/install.md) | Live ISO, `install-void.sh`, an existing Void system, Intel Macs with a T2 chip |
| [Using the desktop](docs/usage.md) | Session, keys, menu, screenshots, packages, services, updates |
| [Configuration and layers](docs/configuration.md) | `config.env`, distribution / hardware / personal layers, `bootstrap.sh` options, hardware detection |
| [The bar](docs/bar.md) | The fili-bar (Barre): default modules, choosing and ordering them, writing a module or an alert |
| [AI agent](docs/ai-agent.md) | `fili-ai`, choosing an agent and a model, signing in, safety rules |
| [Development](docs/development.md) | Repo layout, test workflow, CI, Rust tools, translations, contributing |
| [Distribution](distro/README.md) | xbps repository and live ISO |
| [Intel Mac with T2 chip](hardware/mac-t2/README.md) | Drivers, audio, Touch Bar, dual boot, kernels |

## Repositories

Besides the applications above, in the [filigrane-os](https://github.com/filigrane-os) organisation:

| Repository | Contents |
|---|---|
| **filigrane** (this one) | The distribution: packages, services, dotfiles, shell, tools, docs, ISO |
| [fili-ui](https://github.com/filigrane-os/fili-ui) | The shared Qt Quick kit (`Fili.UI`) |
| [niri](https://github.com/filigrane-os/niri) | niri with a few patches (the `fili-niri` package) |
| [localsend-daemon](https://github.com/filigrane-os/localsend-daemon) | LocalSend v2 daemon and CLI in Rust, used for nearby sharing |
| [fili-index](https://github.com/filigrane-os/fili-index) | Index of installable apps, bar plugins and web apps |
| Bar plugins | [iCloud](https://github.com/filigrane-os/fili-bar-icloud) · [VPN](https://github.com/filigrane-os/fili-bar-vpn) · [Proton Mail](https://github.com/filigrane-os/fili-bar-proton-mail) · [Proton Calendar](https://github.com/filigrane-os/fili-bar-proton-calendar) · [WhatsApp](https://github.com/filigrane-os/fili-bar-whatsapp) |

## Known limits

- UEFI only, no legacy BIOS or 32-bit EFI. `install-void.sh` uses the whole disk, with no LUKS or LVM.
- Not tested end to end: `install-void.sh`, the `baremetal` profile, the `mac-t2` machine.
- Broadcom Wi-Fi on older Macs (without T2): proprietary driver not included.
- The ISO and its xbps repository are a prototype: see [distro/README.md](distro/README.md).
