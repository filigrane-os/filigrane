# Plan: `fili-sync`, the data of the applications on every machine

Status: proposal, 2026-12-20. Nothing written yet. The Settings side is the pane "Storage & Sync" of Réglages
(`docs/plan-fili-settings.md`, step P6), which this plan feeds; that plan is not changed here.

## What it is

An optional, end-to-end encrypted sync of the data of the Filigrane applications, for the people who use more than one
machine or want their notes off the laptop: the open alternative to iCloud. In Réglages, the user adds **one storage
service** (their NAS, Nextcloud, Google Drive, Dropbox, OneDrive, iCloud Drive...). Filigrane creates a folder
`Filigrane/` there, one folder per application inside it, and in each one only encrypted files. Each application declares
what it has to sync in a small manifest; the user turns each one on or off.

```text
<service>:Filigrane/
├── .filigrane-sync.toml        # plain: format version, creation date, cipher (no secret)
├── .check                      # encrypted canary: proves a key is the right one
├── fili-notes/                 # plain name of the application
│   └── vault/                  # plain id of the set, then only encrypted names and contents
│       ├── 0bj1npccauu5tp7cfai7ovht04
│       └── ...
├── fili-cal/local/...
├── fili-contact/book/...
└── .versions/<app>/<set>/<date>/...   # deleted or replaced files, kept 30 days
```

## Decisions

- **Engine: rclone** (Void package `rclone`, one Go binary, no daemon). It speaks to every service listed below, and its
  `crypt` overlay gives end-to-end encryption. Nothing of rclone stays in memory between runs.
- **Two-way sync by default**, with `rclone bisync`, so that two machines (or more) converge. A **one-way backup** mode
  (`rclone sync` to the service, versions kept) is a per-set option, for people with one machine.
- **Conflicts never lose a byte**: the newer version keeps the name, the other becomes `Name (conflict).md`, exactly
  like Carnet's own conflict copies (`fili-ui`, `FiliMarkdown::conflict_path`: `Name (label).ext`, then
  `Name (label 2).ext`; label translated).
- **The runner, `fili-sync`, is a Rust command line in `apps/fili-sync/`** (no window, like `budget`): manifests,
  keyring, locks, rename of conflicts, state file, events, incidents. Shell would do the rclone calls, but the manifest
  parsing, the conflict renaming and the tests are much safer in Rust, and `apps/` already ships Rust CLIs in the
  `fili-apps` package. The settings UI is Réglages; there is no `fili-sync` window.
- **Never resident**: runs are started by `cron-watch` (periodic, and when the network comes back), by the applications
  after a save (`fili-sync poke`), and by the user. A watcher (`fili-sync watch`, inotify) exists only for a folder that
  other programs also write (a Carnet vault opened in Obsidian), only when the user turns it on.
- **Self-hosted first**: the service proposed first in Réglages is "Your NAS or server" (WebDAV or SFTP). It is the
  "alternative to iCloud" with no third party at all; the cloud services come after it in the list.
- **GitHub is dropped.** rclone has no GitHub backend, and git is a poor fit for encrypted data: every encrypted change
  is a new opaque blob kept forever (no deltas, no useful diffs), the repository only grows, files over 100 MB are
  refused and repositories over a few GB are asked to shrink, and the API has rate limits made for code, not for a sync
  loop. Someone who wants a Markdown vault in git with history uses git on that vault directly; that is outside this
  plan (an idea for Carnet, not for `fili-sync`).
- **rclone is not in the base system**: it is installed (with the user's consent, through the same root helper as
  Arrivage) when the first service is added. Without it, Filigrane and every application work exactly as today.

## Goals

- Carnet notes, local calendars of Agenda, the address book of Rolodex and the settings of the applications the same on
  two machines, without an account at Filigrane and without trusting the storage provider with the contents.
- One key for everything, kept in the keyring, with a recovery key shown once.
- Zero code in an application that only declares folders; one optional command (`fili-sync poke`) for quicker syncs.
- Fits the resource rules (`agents/skills/filigrane/references/resources.md`): no resident process, nothing on the bar
  that polls, short runs.

## Non-goals (v1)

- A general "Dropbox folder" for the user's documents (Casier can show a mounted remote; the iCloud bar plugin mounts
  iCloud Drive). This plan syncs the data the applications declare, nothing else.
- Whole-home backup: that is restic (`watch-backup`, to the NAS, daily). Both can coexist; the plan says so in Réglages.
- Mail and messages: they live on their servers (IMAP, JMAP, chat networks) and are never synced here. Accounts that
  already sync (CalDAV calendars, CardDAV books, ICS subscriptions) are not synced again.
- Syncing secrets (keyring items, passwords, OAuth tokens) or the keys of a machine. Each machine logs in itself.
- Sharing data with other people. Phones (no Filigrane client; rclone crypt data is readable on a phone only with an
  rclone-compatible app, never designed for here).
- Real-time collaboration, three-way merge of file contents.

## Measured facts (2026-12-20, on the T2 Mac)

| | |
|---|---|
| Package | `rclone-1.76.1_1`: 33 MB download, 107 MB installed, no run dependency |
| Short run | `rclone version`: 0.12 s, 71 MB peak RSS (mostly the mapped Go binary) |
| bisync, 2000 small notes, local folder to a local crypt remote | first run (`--resync`) 1.3 s wall, 1.3 s CPU; one changed file 0.7 s / 0.6 s CPU; nothing changed 0.6 s / 0.5 s CPU; ~110 MB peak RSS, gone at exit |
| Conflict, both sides changed | `--conflict-resolve newer --conflict-suffix " (conflict)" --suffix-keep-extension` gives `n9.md` (winner) and `n9. (conflict)1.md`: not Carnet's name, hence the renaming by `fili-sync` |
| Crypt and bisync | no common hash between a local folder and crypt: rclone falls back to size and modification time (a NOTICE on each run) |

A network run costs what the service takes to list the folder (one listing per set and per run): seconds, not minutes,
for a vault of a few thousand notes. The resident cost is zero. `fili-sync` itself should stay under 2 MB RSS.

### rclone facts this plan relies on

- `bisync` (since 1.58, rebuilt in 1.66) is no longer labelled beta but "an advanced command, use with care". For
  unattended runs its documentation suggests `--resilient --recover --max-lock 2m --conflict-resolve newer`. It keeps
  its listings and lock files under `~/.cache/rclone/bisync` (here: `--workdir ~/.local/state/filigrane/sync/bisync`).
  It needs `--resync` on the first run of a pair and when its filters change; `--max-delete` (default 50 %) aborts a run
  that would delete more than half of one side; `--check-access` aborts unless a marker file is found on both sides
  (protects against an unmounted or empty folder looking like "everything was deleted").
- `crypt`: contents with NaCl SecretBox (XSalsa20-Poly1305, 64 KiB chunks), names with EME (AES-256), deterministic.
  Not hidden: sizes (to 16 bytes), modification times, the shape of the tree. `password2` is the scrypt salt. Names
  are limited to about 143 characters in `standard` mode (base32); `filename_encoding = base32768` makes longer names
  fit on services that count characters. `rclone cryptcheck` verifies contents against the local files.
- `iclouddrive` (since 1.69): **"Tier 4, experimental"**. Needs the Apple ID password and 2FA (no app-specific
  password), "Access iCloud Data on the Web" turned on, works with Advanced Data Protection (approval on a trusted
  device); the trust token lasts 30 days, then `rclone reconnect`. iCloud Photos is read-only. The bar plugin
  `fili-bar-icloud` already lives with exactly this (mount, 30-day reminder, `icloud-reconnect`).

## Architecture

```text
Réglages (Storage & Sync pane) ──► fili-sync (CLI, short runs) ──► rclone bisync / sync ──► service:Filigrane/<app>/<set>
cron-watch (30 min, network back) ─┘   │  ▲
fili-notes, fili-cal... (poke) ────────┘  │ manifests: shell/sync/<app>.toml
                                         ├─► keyring (secret-tool): config key, crypt key
                                         ├─► ~/.local/state/filigrane/sync/state.json
                                         ├─► fili-event sync.changed / sync.state
                                         └─► fili-incident on lasting failures
```

- **One storage remote** per machine, named `filigrane` in `~/.config/filigrane/sync/rclone.conf` (a config of its
  own, so the user's other rclone remotes, like the iCloud mount, are untouched). This file holds the provider's
  credentials (WebDAV password, OAuth token): it is **encrypted by rclone** with a key read from the keyring
  (`--password-command "secret-tool lookup service filigrane-sync key config"`); rclone's own "obscured" values are not
  encryption.
- **One crypt overlay per set**, built on the fly, never written to a file:
  `:crypt,remote=filigrane:Filigrane/<app>/<set>,filename_encryption=standard:` with `RCLONE_CRYPT_PASSWORD` and
  `RCLONE_CRYPT_PASSWORD2` in the environment of the child only (not on its command line). This gives the layout of
  Thomas's request: application and set folders in clear, everything inside encrypted, names included.
- **One pair per set**: the local path the manifest names and its crypt overlay. Sets are independent: a failing set
  does not block the others; one lock per set (`flock` on the state folder) and bisync's own lock.
- **Runs**: `fili-sync run [--auto] [APP[/SET]]` runs the due sets one after the other (never in parallel: one rclone at a
  time keeps the peak at ~110 MB), then renames the conflicts, writes the state, emits the events.
- **Triggers**, none resident:
  - `cron-watch`, `00-core`: `sync:30:fili-sync:run --auto` (every round) and `sync-online:online:fili-sync:run --auto`
    (network back). Silent when no service is set, like `watch-backup`.
  - `fili-sync poke APP`: run by an application after it saved (and only if `fili-sync` is on `PATH`). It touches a
    stamp and, if no runner is waiting, starts one detached that waits 20 s of quiet (each poke pushes the deadline,
    at most 2 min), then runs that application's sets. Thirty saves in a minute make one run.
  - `fili-sync watch` (opt-in per set, `watch = true` in the user's settings): one small inotify process per session
    that only pokes. Off by default; Réglages says what it costs (about 1 MB, resident).
  - Réglages "Sync Now", and `fili-sync run` by hand.
- **After a pull**: `fili-sync` emits `sync.changed` (`{"app","set","files":[relative paths]}`) and runs the manifest's
  `after` command if there is one, so an open window reloads. An application that watches its files already (Carnet
  does) needs nothing.

## Manifest: `shell/sync/<app>.toml`

Installed by the application's package in `shell/sync/` (or `~/.config/filigrane/sync/<app>.toml` for one's own, which
wins), like the share and firewall declarations. `fili-sync` names no application. `fili-sync check FILE` defines and
checks the format (a copy goes into the applications' tests, like `fili-api-lint`).

```toml
v = 1
name = "Carnet"                         # alias of the application; name_fr translates it
program = "fili-notes"                  # the manifest counts only when this program is on PATH
after = "fili-notes ctl reload"         # optional (illustrative command): run without a shell after a pull

[[set]]
id = "vault"                            # folder name on the service: letters, digits, -, _
label = "Notes"                         # label_fr
path = "fili-notes vault --path"        # a command printing one absolute path (illustrative), or a literal "~/..." path
mode = "two-way"                        # two-way (default) | backup
default = true                          # on when the user enables sync for this application
exclude = [".trash/**", "*.tmp", ".*.swp"]
skip_dirs_with = ["subscription.json"]  # optional: a folder that holds one of these files is not synced
note = "Your notes and their attachments."   # one sentence for Réglages; note_fr

[[set]]
id = "settings"
label = "Settings"
path = "~/.config/filigrane/fili-notes.toml"  # a single file is allowed
default = false                         # settings are opt-in: some values are per machine
```

Rules, checked by `fili-sync check`:

- `path` is under `$HOME`, never `$HOME` itself, never a folder of another manifest, never a secret store
  (`~/.ssh`, `~/.gnupg`, keyrings, agent credentials, `~/.config/filigrane/sync/`).
- Temporary and lock files are always excluded (`*.tmp`, `*.part`, `.#*`, `~$*`, `.~lock.*`); an application adds its own.
- A set is one folder or one file; no globs over `$HOME`. The id of a set never changes (it is its folder on the
  service); renaming the label is free.
- An application should write its files atomically (write, then rename), which all `fili-*` applications already do.

## Réglages: the "Storage & Sync" pane

The pane (category System) of `docs/plan-fili-settings.md`, filled at its step P6 through these commands only:

| Shown | Read with | Changed with |
|---|---|---|
| The service, its free space, last sync, state per set | `fili-sync status --json` | |
| "Add a Service…" (sheet) | `fili-sync services --json` (kinds, which fields, which are experimental) | `fili-sync add KIND` (fields on stdin as JSON), OAuth through the browser (`rclone authorize`) |
| Recovery key (once, at creation) | output of `fili-sync add` / `fili-sync join` | "I wrote it down" checkbox before closing |
| Join an existing `Filigrane/` (second machine) | `fili-sync probe` (finds `.filigrane-sync.toml`) | `fili-sync join` (recovery key on stdin) |
| One row per application, switch, then its sets with mode | `fili-sync list --json` (from the manifests) | `fili-sync enable APP[/SET]`, `disable`, `mode APP/SET two-way|backup` |
| Sync Now, Pause (until tomorrow / until resumed) | | `fili-sync run`, `pause [--until]`, `resume` |
| Conflicts kept, with "Show in Casier" | `fili-sync conflicts --json` | (the user deletes the copy they do not want) |
| Remove from this Mac | | `fili-sync forget` (local config and keys; service data kept) |
| Delete the data on the service | | `fili-sync wipe --confirm NAME` (asks to type the service name) |

Order of the service list: **Your NAS or server** (WebDAV, SFTP), Nextcloud, then Google Drive, Dropbox, OneDrive,
S3-compatible (Backblaze B2, Scaleway...), and **iCloud Drive, marked "Experimental"** with its two conditions written
out (Apple ID with 2FA, "Access iCloud Data on the Web"; to reconnect every 30 days). Each set says its mode in words:
"On all your Macs" (two-way) or "Copied to the service" (backup). The bar shows nothing while all is well; a lasting
failure becomes a notification and an incident.

## Security model

- **What the service sees**: `Filigrane/`, the application and set folder names, the number, sizes and dates of the
  files, and when they change. It never sees a name or a byte of content.
- **One sync key** per `Filigrane/` folder, generated at creation: 32 random bytes, of which rclone gets a password and
  a salt (`password`, `password2`). Kept in the keyring (`secret-tool`, Secret Service: `libsecret` + `gnome-keyring`,
  already in `packages/desktop.txt` and used by Agenda and Rolodex for CalDAV/CardDAV, by Facteur for its accounts).
  Attributes `service=filigrane-sync key=crypt` and `key=config` (the key of the encrypted rclone config).
- **Recovery key**: the same 32 bytes as 8 groups of base32 (Apple's style), shown once at creation and printable. It is
  what a second machine types to join, and the only way back if every machine is lost. Filigrane keeps no copy. The
  `.check` canary lets `join` say "wrong key" before touching anything.
- The key never goes on a command line nor in a file in clear; it reaches rclone through its environment only.
- **Keyring locked** (autologin without a keyring password, keyring not yet unlocked): runs wait, silently, with
  "Waiting for the keyring" in the pane; nothing asks a password from a background run.
- **Changing the key** = re-encrypting everything (new `Filigrane/` beside the old one, then swap): a command for later
  (`fili-sync rekey`), not v1.
- Firewall: `fili-sync` declares `allow = "all"` in `shell/firewall/fili-sync.toml` ("Copies the data of your
  applications to the service you chose."); rclone is its child, as the firewall rules expect.
- Logs (`~/.local/state/filigrane/logs/fili-sync.log`) never contain the key, the provider's credentials or file
  contents; file names appear (local, the user's own).

## Failure handling

| Case | What happens |
|---|---|
| Offline, service unreachable | The run stops at once; the set keeps its last state; `cron-watch` runs it again when the network comes back. No notification for a short outage; one after 24 h without a successful run. |
| Conflict (both sides changed) | Newer wins, the other becomes `Name (conflict).ext` (label translated, numbered); one notification per run, "2 conflicts in Carnet", with "Show". Deleted on one side and changed on the other: the changed file is kept. |
| Many deletions | bisync's `--max-delete 50` aborts; the set is "Needs attention" with the count and two buttons, "Restore them" and "Delete them on all machines" (`--force` once). |
| A folder became empty or unmounted | `--check-access` with a `.fili-sync` marker in each local folder: the run aborts instead of deleting the service copy. |
| Interrupted run (sleep, crash) | `--recover --resilient --max-lock 2m`; a run needing `--resync` is never done silently: "Needs attention", and the `resync` button first copies the differing local files to conflict copies (below). |
| First run on a second machine with local data | `join` lists files present on both sides with different contents (`rclone check`), keeps the local one as a conflict copy, then `--resync`. Nothing is overwritten. |
| Overwritten or deleted by a sync | Kept 30 days: service side in `Filigrane/.versions/<app>/<set>/<date>/` (`--backup-dir2`), local side in `~/.local/state/filigrane/sync/versions/` (`--backup-dir1`); pruned by `fili-sync run`. |
| Quota full (507, "quota exceeded") | Set stopped, notification once with the free space (`rclone about`), incident `sync.quota`; the others go on. |
| Credentials expired (OAuth revoked, iCloud's 30 days) | Notification "Reconnect" (runs `rclone config reconnect` in a terminal, or the OAuth browser flow); a reminder 3 days before iCloud's 30 days, like the bar plugin. |
| Name too long for crypt, invalid characters | That file is skipped and listed; the rest syncs. |
| Battery | Automatic runs skip below 20 % on battery and in the power-saver profile; pokes and "Sync Now" always run (they are small). |
| Metered network (phone hotspot) | iwd does not say a network is metered: a per-network "Don't sync on this network" list in the pane (open question below). |
| Service corrupted or wrong key | Canary fails: everything stops, incident, nothing written. |

Every lasting failure is a `fili-incident` with the set, the rclone exit code and the last lines of its log (no secrets),
so the Debug panel and Lia can explain it.

## The applications

| Application | Sets | Default | Notes |
|---|---|---|---|
| Carnet (`fili-notes`) | `vault` (the vault folder, attachments included), `settings` | vault on, settings off | First user. Its own conflict copies and reload on outside change already fit. `watch` useful when Obsidian edits the vault too. Pokes after save. |
| Agenda (`fili-cal`) | `local`: the calendar folders not bound to an account | on | `skip_dirs_with` the marker files of CalDAV accounts and ICS subscriptions (`subscription.json`...); the `carnet` and birthdays calendars are rebuilt from their source, not synced. `after = "fili-cal tick"`. |
| Rolodex (`fili-contact`) | `book`: the local cards and the decisions of the merge | on | Cards cached from a CardDAV account excluded (to check in the code: where they live). `after` emits `contacts.changed`. |
| Casier (`fili-file`) | `places`: favorites, tags | off | Only what is not a path of this machine; to sort first. |
| Baladeur (`fili-music`) | `library`: tags, notes, playlists (not the music) | off | The music itself is a user folder, outside this plan. |
| Cassette (`fili-recorder`) | `recordings` | off, backup mode | Large files: one-way backup makes more sense. |
| Theme, bar, Quai | `settings` (`theme.toml`, `fili-bar.toml`) | off | Shipped by the fili-shell; only portable files. |
| Facteur, Conversations, Lia | none | | Server-side data or secrets; filters and signatures of Facteur maybe later as `settings`. |

## Steps

| Step | Content | Done when |
|---|---|---|
| S1 | `apps/fili-sync`: manifests (`check`, `list --json`), state file, `run` against a **local** crypt remote, conflict renaming to Carnet's names, locks, events | tests with two local folders and a local "service": converge, conflict, delete, interrupted run, `--max-delete` |
| S2 | Keys: `add` / `join` / `probe` / `forget`, keyring items, encrypted rclone config, recovery key, canary, versions and pruning | join from a second `HOME` on the same machine, wrong key refused, no secret in argv (`/proc/*/cmdline` checked in a test) |
| S3 | Triggers: `cron-watch` lines, `poke` with debounce, battery rule, opt-in `watch`; incidents and notifications | 30 pokes = 1 run; offline then online runs once |
| S4 | Services: NAS over WebDAV and SFTP first (Thomas's NAS), then Nextcloud, Google Drive, Dropbox, OneDrive, S3 (OAuth via `rclone authorize` in the browser); iCloud Drive last, marked experimental | real runs on the NAS and one cloud service between the T2 Mac and a VM |
| S5 | Manifests in the applications: Carnet first, then Agenda, Rolodex; `fili-sync poke` after save; `api.md` section "Sync" and the copy of the validator in their tests | two machines see the same notes and local calendars |
| S6 | Réglages pane (with `docs/plan-fili-settings.md` P6), install of rclone on first use, firewall declaration, Lia brief (`fili-sync status --json`) | live test by Thomas, screenshots |
| S7 | `fili-apps` package, README (weight: rclone on disk, peak per run, `budget diff`), docs | published; then the optional apps (Casier, Baladeur, Cassette, settings) |

## Open questions

1. **Key per folder or per application?** One key for the whole `Filigrane/` is simpler (one recovery key); a key per
   application would allow sharing one application's folder later. Proposed: one key in v1.
2. **Google Drive OAuth client**: rclone's shared client id is rate-limited for everyone; a Filigrane client id needs a
   Google verification. Proposed: rclone's default in v1, documented "bring your own client id" for heavy users.
3. **iCloud Drive in v1?** It works (Thomas mounts it today), but it is tier 4 experimental and asks for the real Apple
   password and a reconnect every 30 days. Proposed: offered, marked experimental, after the others; to test whether
   bisync's modification times hold on iCloud.
4. **Metered networks**: a per-network "Don't sync here" list, or a single "Only on Wi-Fi I mark as home"? Neither is
   known to iwd.
5. **Settings sync**: some values are per machine (paths, outputs, keyboard). Should manifests split their settings
   files into "portable" and "this machine", or is an opt-in whole file enough for v1?
6. **Autologin without keyring password**: is the login keyring unlocked in Thomas's session at boot? If not, sync waits
   for the first unlock (fili-lock?) and the plan needs that hook.
7. **Rolodex and Agenda caches**: where exactly do account-backed cards and calendars live, and does a marker file exist
   for each so that they are never synced twice?
8. **Phones**: is "readable from a phone" a goal for later (an rclone-crypt-compatible phone app exists, e.g. for
   Android), or explicitly never?
9. **Where the runner lives**: `apps/fili-sync` in this repository (proposed: a CLI without a window, like `budget`), or a
   repository `filigrane-os/fili-sync` like the applications?
