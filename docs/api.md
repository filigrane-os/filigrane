# The Filigrane API

How the pieces of the desktop talk to each other, without any AI: applications, the shell, scripts and, if it is installed,
the assistant (`fili-ai`). Everything here is **files, sockets and commands**: no resident daemon, nothing that needs
network, nothing that needs an assistant. A tool that reads these contracts works the same with or without `fili-ai`.

Versioning: a JSON document that is a contract carries `"v": 1` when it is written by a tool of ours; a reader ignores keys
it does not know and refuses a larger `v` than it understands.

| Contract | Where | Written by | Read by |
|---|---|---|---|
| [Context](#context-what-an-application-shows) | `$XDG_RUNTIME_DIR/fili/context/<pid>.json` | each application | `fili-context`, `fili-api apps`, the assistant |
| [Control](#control-what-an-application-can-be-asked-to-do) | `shell/ctl/<app_id>.json` (catalog) and the application's socket | the package of the application | `fili-api`, the menu fallbacks, the assistant |
| [Incidents](#incidents-what-went-wrong) | `~/.local/state/filigrane/incidents/<id>.json` | each application | `fili-incident`, handlers |
| [Handlers](#incident-handlers) | `shell/incident/<name>.toml` | an installed package (`fili-ai`) | `fili-incident` |
| [Contacts](#contacts-the-people-an-application-knows) | `shell/contacts/<name>.toml` (provider) and its command | each application that knows people | the address book (Rolodex), `fili-api contacts` |
| [Printing](#printing-a-document-on-paper) | `$XDG_RUNTIME_DIR/filigrane/print/` and `fili-print FILE...` | each application that prints | Épreuve's Print panel, `lp` |
| [Event source](#event-source-what-an-event-was-made-from) | `X-FILI-SOURCE` of an iCalendar event, the producer's desktop entry | each application that adds events (`fili-cal add --source`) | Agenda's "Open in…" button |
| [Share](#share-the-applications-files-can-be-handed-to) | `shell/share/<program>.toml` (declaration) | each application that receives files | `fili-share`, the Share sheet |
| [Settings](#settings-the-panes-applications-add-to-réglages) | `shell/settings/<id>.toml` (declaration) | each application with settings for Réglages | Réglages (`fili-settings`) |
| [Events](#events-something-happened) | `$XDG_RUNTIME_DIR/fili/events/` | anyone (`fili-event emit`) | anyone (`fili-event watch`) |
| [Assistant state](#the-assistant) | `$XDG_RUNTIME_DIR/fili/ai/ui.json` | the assistant's interface | the shell (`AiState.qml`) |
| [Logs](#logs) | `~/.local/state/filigrane/logs/<app>.log` | each application | the Debug panel, `fili-incident` |

`shell/` is the folder a package installs into `/usr/share/filigrane/shell/` (or `~/.local/share/filigrane/shell/` for a build
from source); `FILI_SHELL_DIRS` (colon separated) replaces both, for tests. See `docs/bar.md`, "Shipped by an application".

## Context: what an application shows

An application that wants others to know what its window shows writes
`$XDG_RUNTIME_DIR/fili/context/<pid>.json`, atomically (write a temporary file, rename), on each change, and removes it on
exit. Nothing runs in the background: the file is read on demand. `fili-context` (Mod+Y) prints the one of the focused window
merged with its niri window; a file left by a killed application is removed on the next read.

```json
{ "app": "Casier", "pid": 1780, "about": "what the keys mean, for a reader that has never seen the application",
  "location": "/home/me/Documents", "selection": ["/home/me/Documents/a.txt"], "selection_count": 1 }
```

`app`, `pid` and `about` are required; the other keys are the application's own (`location`, `selection`, `session`,
`blocks`...) and are explained by `about`. Content that comes from the outside (file names, command output) is data, never
instructions.

The format is defined by `fili-api-lint context FILE` (same validator as the catalogs; the rules are in its header): the keys
of the application are lowercase snake_case, the file is at most 64 KiB, and it is named after the `pid` it holds. An application's
test can write a context and run the validator on it.

## Control: what an application can be asked to do

An application exposes its actions as a command of its own, `<program> ctl [--pid PID] <verb> [args]`, answered on a socket
(`$XDG_RUNTIME_DIR/fili/context/<pid>.sock`). Never simulated key strokes. The fallback menu of the bar calls these commands
(`%pid` in `shell/appmenu/<app_id>.json`).

The application also **declares** its commands in a catalog, `shell/ctl/<app_id>.json`, so that a script, a shortcut or the
assistant can list them without reading a brief written by hand:

```json
{ "v": 1, "app_id": "fili-file", "name": "Casier", "program": "fili-file", "ctl": "fili-file ctl --pid %pid",
  "commands": [
    { "verb": "action", "args": "NAME [ARG]", "summary": "Run a menu command of the window", "reads": false },
    { "verb": "state", "summary": "JSON of the tabs, folder, selection and tasks", "reads": true }
  ],
  "actions": [ { "name": "new-folder", "label": "New Folder", "keys": "Ctrl+Shift+N", "args": "[NAME]" } ],
  "action_patterns": [ { "pattern": "open-chat:<id>", "summary": "Show a conversation by its numeric id" } ] }
```

`fili-api list` shows every catalog, `fili-api show APP` one of them (commands, actions with their arguments, families).

### The format is `fili-api-lint`

The format is **defined by one program**, `fili-api-lint` (`dotfiles/home/.local/bin/`), whose header lists every rule. A key it
does not list is an error, so an application cannot invent one. In short:

- `commands`: the verbs of `<program> ctl`, each with a `summary` (a sentence that starts with a capital letter, no final full
  stop), `reads` (true when the verb changes nothing) and, if it has arguments, a free `args` synopsis. No argument: no `args`.
- `actions`: the names `action NAME` accepts, each with the `label` and `keys` of its menu entry when it has one, and `args`
  when it takes an argument: placeholders in capitals, `[X]` when optional (`TRACK_ID`, `[NAME]`, `PATH [MODE]`). An optional
  argument is one the action can do without (it then opens its own dialog or does its default).
- `action_patterns`: a family with a parameter that `actions` cannot list (`open-chat:<id>`).
- `views`: the views the application can open on, for Disposition (`fili-arrange 'Facteur:new | Agenda:week'`): a `name`
  (what is typed after `:`), a `label`, and `ctl`, one to four commands of the catalog run in order on the window
  (`["action view-week", "action today"]`; `~` and `xdg:DOWNLOAD` are expanded in their arguments). An application that
  is not open is started first and gets them once its window is there. No `launch` command: every view goes through `ctl`.
- The usage line of the program lists **every** verb (`usage: <program> ctl [--pid PID] verb ... | verb ...`): it is what the
  catalog is compared with.

**Keeping the applications in line.** Each application keeps a byte-identical copy of the validator as `scripts/fili-api-lint`
and runs `python3 -I scripts/fili-api-lint --app .` in its `make test` / `make check`. `--app` also compares the catalog with the
source (the verbs with the usage line, the actions with the table of the window: `ACTIONS` of `src/ctl.rs`, else the table of
`qml/Main.qml`), and `--app . --write` rewrites the list of actions from the source and keeps the `args` already written. The
distribution's `tests/fili-shell/check-api.sh` checks, for each pinned application that ships a catalog, that it follows the
format and its source **and that its copy is this file** (or a previous one listed by its sha256 in
`tests/fili-shell/fili-api-lint.previous`, which a pin may carry until its next release). To change the format: change
`fili-api-lint` here (a new `v` when a reader of the old one would be wrong), list the sha256 of the old copy in that file,
and recopy it into the applications as they need it (an application that uses a new key needs the new copy).

## Incidents: what went wrong

An application that meets a bug (a panic, a QML error, "Report a problem" of its Debug panel) writes
`~/.local/state/filigrane/incidents/<id>.json`, with its last log lines, then runs `fili-incident notify <id>`.

```json
{ "id": "fili-file-1795015265-75e15070", "app": "fili-file", "repo": "filigrane-os/fili-file", "version": "v1.12.0",
  "kind": "panic|qml|manual", "signature": "75e15070531e7d97", "message": "first line, then details",
  "when": 1795015265, "state": "new|notified|ignored|reported", "system": "Void Linux, kernel 6.18.63_1", "log": ["..."] }
```

The format is defined by `fili-api-lint incident FILE`: every key above is required (`issue` and `pr` appear once reported),
an unknown key is refused, `when` is a number and `signature` 16 hexadecimal digits.

`fili-incident` collects, notifies and prepares the GitHub issue (or a +1 on the one that exists), with the private details
removed; nothing leaves the machine without the user's say. This works **without an assistant**: the notification offers
*Copy* (the error, to the clipboard), *Report…* and *Ignore*.

An application closed for lack of memory is an incident too (`kind` `oom`): `bar-stats` reads the kill of `earlyoom` or
of the kernel in the system log and runs `fili-incident oom APP MIB`. It is not a bug of the application, so it is never
offered as a GitHub report.

An application that uses too much is one as well (`kind` `usage`): `fili-stats check`, started every hour by the collector of
Sismographe, runs `fili-incident usage APP MESSAGE` for its warnings (a core kept busy in the background, a leak), once a week at
most for the same cause. Never offered as a GitHub report either.

A problem of the computer itself, not of a program (the sound stack, the Wi-Fi), is one too (`kind` `system`, `app` the
area: `sound`, `wifi`, `bluetooth`): `fili-doctor check sound --incident` (started by `fili-audio-guard` after a restart)
runs `fili-incident system AREA MESSAGE` with its most serious finding, once an hour at most for the same message. Never
offered as a GitHub report.

### Incident handlers

A package that can *treat* an incident (the assistant) registers a handler, `shell/incident/<name>.toml` (or
`~/.config/filigrane/incident/<name>.toml` for your own):

```toml
label = "Ask Lia"                       # the button of the notification and the menu entry
command = "fili-ai ask"               # run with the prompt as its last argument
treats = "system/sound, oom"            # optional: only these incidents ("kind" or "kind/app"); default: every one
input = "prompt"                        # optional: the last argument, "prompt" (default), "id" (the incident) or "none"
```

With a handler, the notification also offers its `label` (two handlers at most: the ones made for the incident, such as
Synoptique's "Repair" for `system/sound`, before the general ones, such as the assistant), and `fili-incident ask <id>
[NAME]` runs the first one (or the one named) with a prompt that points to `fili-incident show <id>`. Without one, `ask`
says that no assistant is installed.

## Contacts: the people an application knows

Each application keeps its own half of a person (Facteur the e-mail, Conversations the phone numbers). An application that knows
people **declares a provider**, `shell/contacts/<name>.toml` (or `~/.config/filigrane/contacts/<name>.toml` for your own,
which wins over a shipped one of the same name):

```toml
name = "Facteur"                        # the alias of the application
command = "fili-mail contacts --json"   # run without a shell, split on spaces
icon = "mail"                           # optional, a symbolic icon
```

The command prints a JSON array of rows, read-only, at most 10,000 of them, within 10 s:

```json
[ { "v": 1, "id": "whatsapp-1:3361…@s.whatsapp.net", "name": "Sam", "emails": [], "phones": ["+33612345678"],
    "source": "whatsapp", "account": "WhatsApp", "open": "fili-im open 42", "seen": 1795000000 } ]
```

`v`, `id` (stable across runs, unique in the array), `name` (`""` when unknown), `emails`, `phones` (E.164 when the application
knows it) and `source` (a lowercase word: `fili-mail`, `google`, `whatsapp`) are required; `account`, `open` (a command that
shows this person in the application), `seen` (the last exchange, whole seconds) and `org`, `address` (one line), `birthday` (`YYYY-MM-DD` or `--MM-DD`), `note`, `photo` (the absolute path of a picture file that exists, read and never fetched) and `photo_cmd` (a command that fetches the picture and prints the path of its file: the address book runs it in the background for the rows that have no `photo`) are optional. A row has a name, an
e-mail or a phone. The format is defined by `fili-contacts-lint` (`dotfiles/home/.local/bin/`, rules in its header), which lives
in the distribution only: unlike the catalogs, the applications do not copy it, they test their rows in their own tests.
`fili-api contacts` lists the providers, `fili-api contacts check --run` runs them and checks their rows.

The address book of Filigrane (Rolodex, `fili-contact`) runs every provider and merges the rows into one card per person
(e-mail lower-cased, phone in E.164). It answers the others with commands, and **is optional**: without it, each application
uses its own book.

- `fili-contact lookup <email|phone> --json`: the card of that person, or `null`.
- `fili-contact suggest <prefix> --json [--kind email|phone]`: the people whose name, e-mail or phone starts with the prefix.

The book also keeps the birthdays of its people as a calendar, `~/.local/share/filigrane/contacts/birthdays.ics` (a standard iCalendar file, one yearly all-day event each); Agenda follows it with a subscription to its `file:///` link (`fili-contact birthdays --subscribe`).

After an edit or a refresh it emits the event `contacts.changed`, so that open windows reload the names they show.

## Printing: a document on paper

An application does not draw a print dialog nor talk to CUPS: it writes what it prints as a file and runs
`fili-print [--title TITLE] [--app APP_ID] [--keep] FILE...` without waiting for it. Several files are one job (one panel, one
choice of printer, the files one after the other on the paper; the title defaults to the first name and « +N »).

- FILE: an HTML page with a print stylesheet (laid out on the chosen paper by MuPDF: CSS 2, no flexbox nor grid; `@page`
  and `@media print` honoured; local pictures only), a PDF, a picture or a text file. Written in
  `$XDG_RUNTIME_DIR/filigrane/print/`, it is removed once printed or cancelled unless `--keep`; a file elsewhere (a
  document of the user) is never removed (and one such file keeps the whole job).
- With Épreuve: `fili-preview print --title TITLE --app APP_ID [--remove] FILE...` opens its Print panel (printer, copies,
  pages, paper, orientation, two-sided, colour, preview, Save as PDF), in the open window (`ctl print JSON`) or a window
  started for the job. The user prints from it; the last choices are kept per `APP_ID`.
- Without Épreuve: a PDF, picture or text goes to the default printer with `lp`; HTML is refused. Without CUPS: a
  notification says so. Filigrane works without both.
- Exit status: 0 once the panel (or `lp`) has the job, 1 when nothing can print it, 2 on a usage error. The outcome is told
  by the panel and its notifications. No daemon.

## Events: something happened

`fili-event emit NAME [JSON]` writes `$XDG_RUNTIME_DIR/fili/events/<time>-<name>.json` (`{"v":1,"name","when","data"}`),
`fili-event list [NAME]` shows the latest ones, `fili-event watch [NAME]` prints each new one as a line of JSON (inotify when
`inotifywait` is installed, a one-second poll otherwise). The folder is a tmpfs, keeps the last 100 events, and nobody has to
listen: no daemon. Names in use: `incident.new` (`data`: the incident id), `contacts.changed` (the address book: after a refresh or an edit), `theme.changed` (`fili-theme`: `{"theme","mode","accent"}`, docs/themes.md).

## The assistant

The assistant (Lia, `fili-ai`) is an optional client of the contracts above, and the shell knows it through two things only, so
that it can be a window of the shell today and an application of its own tomorrow, or be absent:

- **Present** when the program `fili-ai-daemon` is installed (an application's "Ask Lia" button shows only then).
- **Commands**: `fili-ai toggle` (notes the focused application, then shows or hides the interface), `fili-ai show` and
  `fili-ai hide` (without noting it: the bar, the notifications), `fili-ai here [TEXT]` (a session scoped to the focused
  application: Mod+Ctrl+Y, "Ask Lia…"), `fili-ai ask TEXT`, `fili-ai sessions`, `fili-ai send ID TEXT`.
- **State**: the assistant's interface writes `$XDG_RUNTIME_DIR/fili/ai/ui.json` on each change, atomically, and the shell reads it
  (`AiState.qml`: the bar, the application menu and the agent panel use nothing else):

```json
{ "v": 1, "open": true, "focused": false, "attention": "waiting", "busy": true }
```

`open`: the interface is shown; `focused`: it has the keyboard focus (the bar then shows its menu); `attention`: `waiting` (a
permission is asked), `done` (an answer was finished and not read) or empty; `busy`: a session is working. All five keys are
required; `fili-api-lint ai-ui FILE` defines the format. The terminal sessions of the agents are another source, written by
`fili-ai-session` (`$XDG_RUNTIME_DIR/fili-ai/state.json`).

## Logs

`~/.local/state/filigrane/logs/<app>.log`, one line per record, time first (`HH:MM:SS.mmm LEVEL target: message`). The Debug
panel of each application shows it, and the incident file keeps the last lines.

## Share: the applications files can be handed to

"Share…" offers devices (Bluetooth, LocalSend, AirDrop) and the applications that **declare they receive files**,
`shell/share/<program>.toml` (or `~/.config/filigrane/share/<program>.toml` for your own, which wins):

```toml
name = "Conversations"                        # the alias of the application
send = "fili-im open %peer --file %f"         # run without a shell, split on spaces
peers = "fili-im chats --json --limit 40"     # optional: a JSON array of {id, name or title} to choose from
hint = "Choose a conversation."               # optional, one sentence; hint_fr translates it
accepts = ["png", "jpg"]                      # optional: the extensions it takes, any file when omitted
```

`%F` becomes the files, `%f` repeats for each of them with the option before it (`--attach %f`), `%peer` is the chosen id.
An application never sends by itself: it opens with the files and the user finishes there. A third-party program that takes
files on its command line needs this file only, no code. `fili-share-targets` (`dotfiles/home/.local/bin/`, rules in its
header) defines and checks the format; neither `fili-share` nor the Share sheet names any application.

## Event source: what an event was made from

An application that adds an event to Agenda (a date of a note of Carnet, an invitation read in Facteur...) says which of its
items the event comes from, so that Agenda can open it again with an "Open in Carnet" button. It is one iCalendar property of
the event, kept by Agenda, by CalDAV servers and by other calendar programs:

```text
X-FILI-SOURCE;X-FILI-APP=fili-notes:/home/me/Notes/Plan.md
```

`fili-cal add|edit ... --source APP:ITEM` writes it (`--source ""` removes it), and `fili-cal list --json` shows it as
`"source": {"app": ..., "item": ...}`. `APP` is the application id, the name of its desktop entry (`fili-notes.desktop`):
letters, digits, `.`, `_`, `-`. `ITEM` is one line, an absolute path or a URI (`message:<id@host>` for a message), never
something that starts with `-`.

Nothing new to declare: Agenda opens the item **the way the system gives an application a file or a link**, with the `Exec`
line of the desktop entry, `ITEM` in place of `%f`/`%F` (a local path; a `file://` URI is turned into one) or `%u`/`%U`, run
without a shell. An application whose entry takes no file and no link gets no button; the name on the button is the entry's
`Name` (in the language of the desktop). The application checks the item it is given like any file or link of its command line:
an event can come from an imported file, and the button only ever does what opening that file or link would do.

An application that adds events with an older Agenda, one that answers `unknown option: --source`, adds them again without it.

## Firewall: what an application may send to the network

Douane (fili-firewall) decides what each program may send to the network. An application **declares** what its program
needs, `shell/firewall/<program>.toml`, installed to `/usr/share/filigrane/shell/firewall/`:

```toml
allow = "all"                                  # all (internet), lan (local network only) or none
why = "Fetches and sends your mail."           # one sentence, shown with the rule; why_fr translates it
why_fr = "Relève et envoie votre courrier."
program = "/usr/bin/fili-mail"                 # optional: /usr/bin/<file name> when omitted
```

A declaration counts only for a program under `/usr` when the program and the file belong to root, so a file named like
an application in `~/.local/bin` gets nothing. It sits below the user's own rules: a rule the user writes or answers for
the same program always replaces it, and removing that rule brings the declaration back. Douane names no application;
`fili-firewall-engine declared check FILE` checks the format.

A declared `none` or `lan` is the program's own: what it starts (the browser `xdg-open` opens, another application,
`fili-share`) is not refused with it, so an application has nothing to detach. Only the user's rules are inherited.
"all" is inherited, as a parent's allowance: a program that runs `git` or `curl` declares itself, not them.
A terminal (Aéroport) declares nothing: the programs run in it count, not the terminal.

Every pinned application declares, or is listed as declaring nothing (`FIREWALL` and `NO_FIREWALL` in
`tests/fili-shell/check-app-window.py`).

## Settings: the panes applications add to Réglages

An application with settings worth a place in Réglages (`fili-settings`) ships `shell/settings/<id>.toml`, installed in
`/usr/share/filigrane/shell/settings/` (the shell's own, Passerelle and the Quai, in `~/.local/share/filigrane/shell/settings/`).
Réglages reads them at start, after `~/.config/filigrane/settings/` (the user's, which win), then `$XDG_DATA_HOME` and
`$XDG_DATA_DIRS`; the first file of an id wins, and a file named like a built-in pane (`updates`) replaces it. A pane is
offered only while its `program` is on `PATH`, and a file that breaks a rule is left out (logged).

The file holds rows, not code: each row reads with a command (`get`) and changes with another (`set`), so the application keeps
its own config and Réglages only draws switches, menus and lists. Commands run without a shell, split on spaces, `~/` is the
home folder; `%v` is the new value, `%id` the item of a list.

```toml
v = 1
name = "Aéroport"                       # name_fr for French; 1-40 characters
icon = "terminal"                       # a FiliIcon name or an absolute SVG path
category = "applications"               # personal | hardware | network | system | applications
keywords = ["terminal", "keys"]         # keywords_fr too
program = "fili-term"
open = "xdg-open ~/.config/filigrane/fili-term.toml"   # optional: a button for what the pane does not show

[[row]]
id = "keymap"                           # the change is set:<file id>.<row id> (set:fili-term.keymap VALUE)
kind = "select"                         # switch | select | radio | button | list | note
section = "Keys"                        # consecutive rows of a section are drawn together
label = "Shortcuts"                     # label_fr, note, note_fr
get = "fili-term keymap"                # prints the value (or JSON: `key` picks a dotted field)
set = "fili-term keymap %v"
values = [{ value = "default", label = "Filigrane", note = "Copy with Ctrl+Shift+C." }]
```

- **switch**: `get` prints on/off or true/false; `set` gets `on`/`off`, or the row's `on`/`off` strings (`"true"`, `"enable"`).
- **select**, **radio**: `values` (1-20, each with its own `note` shown under the row); radio draws cards.
- **button**: `set` runs as is.
- **list**: `items` prints a JSON array `[{id, label, note, on, group}]`; a switch per item when it has `on` (`set` with `%id`
  and `%v`), and `actions = [{id, label, run}]`, buttons per item (`run` with `%id`).
- **note**: a text, or what `get` prints; with `warn = true` a warning shown only when the command prints something.
- `when = "<switch row id>"` dims and indents a row while that switch is off.

The validator is `fili-settings-lint` (kept in the fili-settings repository, copied into the applications and
`tests/fili-shell/`, like `fili-api-lint`): `fili-settings-lint --app .` in each `make check`. Réglages applies the same rules
(`fili-settings lint FILE.toml`). `tests/fili-shell/check-settings-manifests.sh` lints the shell's manifests and those of
every pinned application, refuses an id declared twice and runs every read of the shell's own.

## Checking

`fili-api doctor` checks the files the applications **really write** (the context of each running application, the incidents)
against these formats and prints one line per problem: the quickest way to see that an application drifted.

`tests/fili-shell/check-api.sh` runs `fili-api`, `fili-api-lint`, `fili-event` and the incident handlers on fixtures (isolated
state and runtime folders): the three formats, handler discovery, events, and the copy of the validator of every pinned application.
