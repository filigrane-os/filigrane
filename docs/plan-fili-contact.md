# Plan: fili-contact (Rolodex)

The address book of Filigrane in its own repository, `filigrane-os/fili-contact`, displayed name **Rolodex** (`rolodex` in a
terminal). It gathers the people known by every application (Facteur, Conversations, Agenda, Thunderbird, a `.vcf`, a
CardDAV server) into one card per person, without replacing their own books: every application keeps working without it.

## Why an address book

Today each application keeps its own half of a person:

| Application | What it knows | Where |
|---|---|---|
| Facteur (fili-mail) | name + e-mail: Thunderbird/Betterbird books, addresses seen in mail, `contacts.json`/`contacts.vcf`, Google Contacts of a Gmail account | `src/contacts/`, `~/.cache/fili-mail/addresses.json`, backend methods `contacts.suggest`, `contacts.google` |
| Conversations (fili-im) | name + phone per account (WhatsApp, Google Messages), a `people` table meant to link them, never filled | `contacts` and `people` tables of the SQLite store |
| Agenda (fili-cal) | CalDAV accounts (code `src/dav.rs` reusable for CardDAV), no attendees yet | |

What Rolodex brings that a plain vCard editor does not:

- **One person across applications**: the e-mail of Facteur, the WhatsApp and SMS numbers of Conversations and the
  Google contact are one card, merged by normalized e-mail and phone (E.164), suggested merges confirmed by the user.
- **The card shows the relationship**: last mails, last conversation, next event with this person, each a click away
  (`fili-mail ctl`, `fili-im ctl action open-chat:<id>`, `fili-cal ctl`), and buttons *Write*, *Message*, *Invite*.
- **A lookup for everyone**: `fili-contact lookup` gives Facteur's completion, Conversations' names and Agenda's
  attendees the same answer; Lia answers "what is X's number" through `ctl`, without AI in the contract.
- Standard files (one `.vcf` per person), so nothing is locked in.

## Stack

- Rust + cxx-qt + Qt Quick + kit `Fili.UI` pinned by tag. No C++. Window anatomy of `app-window.md` (header 44,
  sidebar 200 with the sources and groups, footer 28), menu in the bar (fallback `shell/appmenu/fili-contact.json`),
  brief `shell/lia/fili-contact.md`, debug panel, incidents, About card (alias Rolodex).
- **No daemon**: the window and the CLI read the store; a refresh runs the source exporters (below) on opening and on
  demand. Nothing resident when the window is closed.
- Store: `~/.local/share/filigrane/contacts/<uid>.vcf` (vCard 4.0, one file per person, `X-FILI-SOURCE` lines keep where
  each value came from), an index `~/.local/state/filigrane/fili-contact/index.sqlite` rebuilt from the files (full-text
  search, e-mail and phone keys). Settings `~/.config/filigrane/fili-contact.toml` only when one exists.
- Phone numbers: crate `phonenumber` (E.164, default region from the locale).
- Licence GPL-3.0-or-later (same as the other applications).

## The contract: contacts (docs/api.md)

A new section of the API, files and commands only, like incidents:

- **Providers**: an application declares `shell/contacts/<app>.toml` (`cmd = "fili-mail contacts --json"`, `name`,
  `icon`), installed with its package in `/usr/share/filigrane/contacts/` (personal ones in
  `~/.config/filigrane/contacts/`). The command prints a JSON array, `{"v":1,"id","name","emails":[],"phones":[],
  "source","account","open":"<command to show this person in the app>"}`, read-only, bounded (10,000 rows), within 10 s.
- **Lookup** (Rolodex answers; absent = each application falls back to its own book):
  `fili-contact lookup <email|phone> --json`, `fili-contact suggest <prefix> --json [--kind email|phone]`.
- **Event** `contacts.changed` (`fili-event`) after an edit or a refresh, so open windows reload names.
- `fili-api-lint` checks the provider files like the incident handlers.

## Phases

### P0: the providers (in the existing applications)

1. `docs/api.md`: the *Contacts* section above, `fili-api-lint` support for `shell/contacts/*.toml`.
2. Facteur: `fili-mail contacts --json` (the existing `contacts::suggest` + the Google Contacts of each Gmail account
   when granted), `shell/contacts/fili-mail.toml`.
3. Conversations: `fili-im contacts --json` (from the store through the daemon, platform in `source`, `open` =
   `fili-im open <chat>`), `shell/contacts/fili-im.toml`.
4. A patch version of each application, published by their CI as usual.

### P1: Rolodex reads (v0.1)

1. Repository from the template of the last application (Cinema/Épreuve): CI, `make check`, package, About, menu, brief.
2. Refresh: run the providers, merge by key (e-mail lower-cased, phone E.164), write the `.vcf` files and the index.
3. Window: list with search (name, e-mail, phone, organization), card on the right, sidebar *All*, per source, *Recent*.
4. Card actions: *Write* (Facteur), *Message* (Conversations, chosen account), *Copy*, *Show in <app>*.
5. CLI `fili-contact list|show|lookup|suggest|refresh --json`, `ctl` catalogue, live test by Thomas, then tag v0.1.0.

### P2: Rolodex writes (v0.2)

1. Create, edit (name, e-mails, phones, organization, address, birthday, note, photo), delete with undo in the window.
2. Merge and split: suggested duplicates (same key, close names), the user decides; never merged silently.
3. Import and export `.vcf` (Casier: "Open with Rolodex"), birthdays to Agenda as a read-only calendar.

### P3: synchronization (v0.3)

1. CardDAV accounts (discovery and keyring taken from `fili-cal/src/dav.rs`), two-way, ETag conflicts shown, not hidden.
2. Google Contacts two-way through Facteur's existing grant, only if the scope is already accepted.

### P4: the applications use Rolodex

1. Facteur: completion and sender names through `fili-contact suggest|lookup` when installed.
2. Conversations: names of unknown numbers, the `people` table filled from Rolodex.
3. Agenda: attendees completed from Rolodex.
4. Bar: no module (an address book is opened, not watched); a launcher entry and Mod+Ctrl+… shortcut only if Thomas wants one.

## Status (2026-12-01)

P0 and P1 are written, not yet released: waiting for Thomas's live test, then one version per application. P2 is written too (2026-12-02): suggestions of doubles and merge by hand, create, edit, delete, import and export of `.vcf`, undo; the photo field and the birthdays calendar for Agenda (`birthdays.ics`, followed by Agenda through a `file://` subscription, branch `local-file-subscriptions` of fili-cal) are done too.

Where the code differs from the text above:

- The provider format is checked by `fili-contacts-lint` (distribution only, run by `fili-api contacts check [--run]`), not by
  `fili-api-lint`: that one is copied byte for byte into ten applications, so changing it would force ten releases.
- Providers live in `shell/contacts/<name>.toml` (installed with the application's `shell/`), key `command` like the incident handlers.
- `fili-im contacts` reads the database read-only (no daemon needed), `fili-mail contacts [--offline]` adds the Google Contacts
  with their numbers (the People API request now asks for `phoneNumbers`): that is what links an address to a number.
- No SQLite index in v0.1: the 1,000-card book is searched in memory; to revisit past a few thousand cards.
- Phone keys come from a small normalizer (`src/phone.rs`, region from the locale), not the `phonenumber` crate.
- Merges, splits, refusals and deletions are decisions kept in `decisions.json` (rows of the applications, never the cards, which a refresh rebuilds); what the user writes is in `own/*.vcf`, read as one more provider (`rolodex`); `undo/` holds the state before the last change.
- Automated addresses (no-reply, bounces, one-message reply addresses) are not people and are left out.

### P3 status (2026-12-02)

CardDAV is in (branch `carddav` of fili-contact): discovery from the server, the principal or the book; pull by ETag and
`addressbook-multiget`; push of the people the user made or imported (`own-` ids) as vCard 3.0, with `If-None-Match` / `If-Match`
and DELETE; a conflict (412) takes the server's version and keeps the local one in `conflicts/`. Tested against an in-memory
server and, with the real `curl` and keyring, against a small local server. Not done: Google Contacts two-way through Facteur's
grant (the plan's "only if the scope is already accepted": the grant requests no contacts scope at all: Facteur only reads Google Contacts when a grant happens to carry one), and writing back the edits made on
top of a person that lives on a server (they stay local).

### P4 status (2026-12-02)

- Facteur (branch `rolodex-names`): the recipient suggestions (`contacts.suggest`, so the compose window and Lia) add the people of
  `fili-contact list --json` and their names win; a sender without a name shows the name of the book in the list. What
  `fili-mail contacts` gives Rolodex stays Facteur's own book (no loop).
- Conversations (branch `rolodex-names`): a contact that is only a number gets the name Rolodex has for that number (at start,
  then every ten minutes); a name a platform or the user gave is never replaced. Nothing is gained until Rolodex holds a real
  name for the number (a person named by hand, or Google Contacts with phones).
- Agenda (branch `guests` of fili-cal): a *Guests* field in the event editor (the `ATTENDEE` lines; a guest keeps their answer),
  completed from `fili-contact suggest`; `fili-cal add|edit --guest "Name <address>"`. Invitations are not sent by Agenda: a CalDAV
  server does it for an event of its account.
- No index: `list` of 715 cards answers in 30-40 ms; to revisit past a few thousand cards.

## Measure

README table (version, CPU, RAM) from v0.1.0 like the other applications. Target: window under 120 MB just after opening
with 2,000 contacts, refresh under 2 s, 0 % CPU idle, nothing resident when closed.
