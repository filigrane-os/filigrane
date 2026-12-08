<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="brand/filigrane-empile-sombre.svg">
    <img src="brand/filigrane-empile-clair.svg" alt="Filigrane" width="420">
  </picture>
</p>

<p align="center"><em>The OS, discreetly.</em></p>

<p align="center">
  <img src="docs/img/desktop.png" alt="The Filigrane desktop: niri, the fili-bar and the AI drawer over a misty forest" width="860">
</p>

**Filigrane** is a light, modern Linux desktop built on Void Linux and the niri compositor, with a Quickshell shell (the *fili-shell*) and a handful of small native apps. The whole machine is described by this git repository, so any x86_64 machine can replay it: a virtual machine, a PC or an Intel Mac.

## The idea

A *filigrane* is a watermark: visible when you look for it, invisible when you read the page. That is the design brief for an operating system.

- **It gets out of the way.** The system is a thin veil. Idle, it takes about 0.8 GB of RAM and almost no CPU, so memory, cycles and battery go to what you actually run: the browser, your tools, containers, AI agents.
- **Light by construction.** Native Void packages, runit instead of systemd, no resident Electron, JVM or Node. Home-made tools are small Rust binaries. A `budget` tool measures the cost of everything installed.
- **Modern where it counts.** A scrollable-tiling Wayland compositor (niri), a thin bar you can put on any screen edge, fine-stroke icons, Jost typography, dark and light modes with a configurable accent, and an interface that follows one written guideline (inspired by classic Mac OS X) rather than whatever each toolkit does.
- **Agentic.** An AI agent is a first-class citizen, not an add-on. `Mod+Y` opens a chat drawer, it knows the machine's rules (xbps, runit, layers, resource budget), sees what you were looking at ("rename these files" works), and every change it makes to your files is one `fili-tx undo` away.
- **Declarative and yours.** Packages, services, settings and dotfiles live in the repo. `bootstrap.sh` applies them, idempotently. Your personal accounts and tastes sit in their own layer and never fork the distribution.
- **Universal.** Developed on an Intel MacBook, built for any PC: one x86_64, glibc, UEFI image of the system, with hardware layers (`hardware/<machine>`) for what differs, such as the T2 drivers of recent Macs.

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

## Sidecar: a tablet as a second screen

`fili-sidecar` turns an iPad, an Android device or another Linux laptop into a **real extended display** of the desktop, or a mirror of it, with nothing to install on the device: a browser is enough.

- Switched on from the Display panel of the bar or from Settings; scan the QR code and the screen appears. *Disconnect* also changes the pairing code.
- Touch: tap to click, long press for the right click, two fingers to scroll, drag.
- H.264 encoded by the GPU (VA-API, x264 as a fallback) over WebRTC; about 40 to 70 ms of latency on an iPad over Wi-Fi, about 3 % of a core when mirroring a 2560x1600 screen.
- Size, scale, side, refresh rate and quality are options; one device at a time, paired by a random code; nothing stays resident when it is off.
- From a terminal: `fili-sidecar on [--mirror] | off | status | adb | receive URL`.

Tried on an iPad and an Android phone. The native Linux receiver has only been tried on the host itself; an iPad over USB and pen pressure are not done. The extended display needs the `fili-niri` compositor package.

## The desktop itself

- **Bar**: modules for workspaces, the global menu, clock and events, audio, media, network, Bluetooth, display, keyboard, power, notifications, resources, tray and alerts; put it on any edge, extend it with plugins.
- **Menu** (`Mod+Space`): applications, system actions, clipboard history, emoji, calculator, windows, files, web, keys, toggles, packages, capture, your own entries. Nothing in memory when closed.
- **Windows**: scrolling tiling, overview, window switcher, minimize to the taskbar.
- **Notifications** with do-not-disturb, and verification codes copied with one key.
- **Themes**: named themes, light, dark and accent, followed live by the shell and the applications.
- **Screens and capture**: saved display profiles, screenshots with markup.
- **Care**: `fili-tx undo` for file changes, `budget` for the cost of what runs, incidents when something crashes or runs out of memory, web sites turned into applications.

## What is inside

- **Void Linux**: xbps packages, runit services, no systemd, rolling release.
- **niri + Quickshell**: bar, global application menu, notifications, launcher, panels and a settings window (*Réglages*: display, language, power, bar, files), all in one coherent shell (the *fili-shell*) with foot as terminal. The bar is built from modules you can choose, reorder, move to another edge or screen, and extend with plugins: see [docs/bar.md](docs/bar.md). Each panel has a gear at its top right that opens the matching settings page.
- **Fili apps**: small native tools that share one standard: an *About* card, their own icon, a global menu exposed to the bar, and an editable config file (`~/.config/filigrane/<app>.toml`) for settings and theme. The first is **Casier** (`fili-file`, v1.31.0), the file manager, with list, icon and column views, developed in its own repository and pinned here by version; **Archiveur** (`fili-archive`, `archiveur`) is its compress and extract engine without a window, shipped in the same binary. A Casier window in column view takes about 115 to 135 MB of RAM (proportional share, which depends on what else uses the Qt libraries: its RSS is about 185 MB, of which about 70 MB are private written memory; measured at v1.30.0) and under 1 % of a CPU when idle; nothing stays resident once it is closed, unless its optional resident mode is on.
- **Agenda** (`fili-cal`, v0.7.1), the calendar and reminders: its window takes about 100 MB of RSS while open (71 MB proportional share, 64 MB private) and under 0.1 % of a core when idle (measured offscreen with an empty profile at 0.7.1); nothing stays resident when it is closed, the bar runs `fili-cal tick` once a minute.
- **Carnet** (`fili-notes`, v0.9.0), the notes: plain Markdown files edited as blocks, compatible with an Obsidian vault, with pictures, video, sound and PDF in the note, floating beside the text when you want, and cards for contacts, events and conversations; `Mod+Shift+N` captures a thought into today's note. Its window takes about 97 MB of RSS (53 MB proportional share, 47 MB private) and no measurable CPU when idle (measured offscreen with an empty profile and one text note at 0.9.0; playing media in a note was not measured); nothing stays resident once it is closed.
- **Épreuve** (`fili-preview`, v1.9.1), the PDF and image viewer, which also holds the Print panel of the other applications (several files make one job): about 90 MB of RSS (61 MB proportional share, 54 MB private) and no CPU when idle (measured offscreen with an empty profile at 1.9.0, no document open); nothing stays resident once it is closed.
- **Facteur** (`fili-mail`, v1.21.0), the mail client: Gmail, IMAP (Proton Bridge included), JMAP and Microsoft 365, with filters that sort the Inbox by themselves (a sender goes to a folder a week after you read it) and that Lia can write from a plain sentence. It prints a message, or a whole conversation on Gmail and JMAP accounts. Files can be dropped on a message, and on Gmail and IMAP accounts a message with attachments is saved in the server's drafts. Its window takes about 231 MB of RSS (101 MB private) and 0.4% of a CPU core with a message and two attachments open (1.20.0; an earlier version took 223 MB with one account open).
- **Aéroport** (`fili-term`, v3.17.0), the terminal: windows, tabs and panes over sessions that keep running in a daemon; the agent panel of the bar opens the right tab. A restored pane resumes its Claude Code conversation. A window takes about 71 MB of RSS (33 MB proportional share) and about 0.1 % of a CPU when idle (measured offscreen at 3.17.0, one tab, daemon not included).
- **Conversations** (`fili-im`, v0.13.0), the instant messaging: WhatsApp and Google Messages in one window, with the pages of received PDFs shown in the bubble and in Quick Look, and replies (voice messages included) written from the fili-bar. Its window takes about 108 MB of RAM (proportional share: 211 MB of RSS, 83 MB private), its daemon and the two connectors about 62 MB together and stay resident for notifications; opening takes under 1 s of CPU time, then close to nothing when idle (measured at v0.13.0, a few minutes after the daemon started).
- **Cassette** (`fili-recorder`, v0.9.0), the sound recorder and player: its window takes about 72 MB of RSS (43 MB proportional share, 37 MB private) and under 0.1 % of a core when idle (measured offscreen with an empty profile at 0.9.0, nothing recording).
- **Cinema** (`fili-video`, v0.6.0), the video player: its window takes about 106 MB of RSS (59 MB proportional share, 47 MB private) and no measurable CPU when idle (measured offscreen with an empty profile at 0.6.0, no video open).
- **Baladeur** (`fili-music`, v0.8.0), the music player: its window takes about 88 MB of RSS (59 MB proportional share, 52 MB private) and no measurable CPU when idle (measured offscreen with an empty profile at 0.8.0, nothing playing).
- **Rolodex** (`fili-contact`, v0.2.0), the address book: its window takes about 80 MB of RSS (50 MB proportional share, 44 MB private) and under 0.1 % of a core when idle (measured offscreen with an empty profile at 0.2.0).
- **Lia** (`fili-ai`), the AI assistant, installed by default, is a package of its own (repository `filigrane-os/fili-ai`, v0.5.1): the system works without it. It shows its answers as markdown and can ask you structured questions (choices, checkboxes, short text) through a form in the drawer. The drawer takes about 67 MB of RAM while open (proportional share: its 161 MB of RSS include the Qt libraries shared with other programs, and 52 MB are private; measured at v0.5.0) and under 1 % of a CPU when idle, its daemon about 1 MB, and nothing is resident once the drawer is closed and no agent works.
- **Aiguillage** (`fili-branch`, v0.3.0), the git branches of the machine in one window: what is not merged yet, whether it would conflict, its tests and pull request, a commit graph, and a `--no-ff` merge or a branch deletion that you can undo (memory and CPU not measured yet).
- **Layered configuration**: distribution → hardware → personal. The personal layer (`users/<login>/`) is kept out of this repository, in a private one of your own.
- **Safe file changes**: the agent changes your files through `fili-tx`, so any request is undone with `fili-tx undo`.
- **AI agent built in**: Claude Code, Codex, opencode or local models (Ollama). `Mod+Y` opens a chat drawer (sessions kept while hidden); `Mod+Shift+Y` starts the agent in a terminal.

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

## Why: Void + niri against macOS

Measured on the same MacBook (T2), idle, shortly after boot. On the Mac, Spotlight indexing was turned off (otherwise `mds_stores` pushes the load to 40).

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

## Known limits

- UEFI only, no legacy BIOS or 32-bit EFI. `install-void.sh` uses the whole disk, with no LUKS or LVM.
- Not tested end to end: `install-void.sh`, the `baremetal` profile, the `mac-t2` machine.
- Broadcom Wi-Fi on older Macs (without T2): proprietary driver not included.
- The ISO and its xbps repository are a prototype: see [distro/README.md](distro/README.md).
