# Plan: the Filigrane website

Status: look approved and step 2 done on 2026-12-14. <https://filigrane-os.github.io/> is online in English and French:
hero, what FILIGRANE is, why it does not start from an AI agent, alpha notice, install. Search engines are asked not to list
it until it is announced (`params.announced` in `hugo.toml`). Step 3 done the same day: 108 pictures in the site's `assets/img/apps/`. Step 4 done the same day: the whole home page and `/desktop/`, checked at 390, 768, 1440 and 2560 px. Step 5 done the same day: 15 pages in `/apps/`, `/lia/` and the catalogue, in both languages. Versions are read from the pins on `develop` (what the packages are built from), icons stay in the site, PhotoCraft is shown as in development, the site is rebuilt every morning. Open: measure the idle RAM again after a fresh boot (the 0.8 GB dates from October 2026, before the services of the applications). The mock-up stays in
`~/Projects/filigrane-website/mockup/`, out of git: the source of the styles and of the pages to come. Step 6 done the same day: the six pages in both languages (292 features in `data/features/`, with a search), and the dock in close-up on `/desktop/` (scene `quai` of `demo/website.py`). Added to the home page after the reasons, the same day: every user is a contributor (scene `repair`), the applications that make each other more useful, and back in control with Synoptique (scene `synoptique`) and Sismographe. Next: step 7.

From the review: the name is written FILIGRANE, in capitals, everywhere on the site; the system is presented as an
**alpha** (it becomes a beta when someone else can install it alone); the first picture shows two windows side by side
with Lia on the right.

A static site (Hugo) that presents Filigrane the way Apple presents its desktop system: one idea per screen, the real product
in large pictures, one page per application, and one page that lists every feature.

## Decisions

| Subject | Choice | Why |
|---|---|---|
| Repositories | `filigrane-os/filigrane-website`, private: the sources. `filigrane-os/filigrane-os.github.io`, public: only the built site, one commit without history | Same split as Tornade; served at the root of the domain |
| Deployment | GitHub Actions of the private repository, on every push to `main`: build, check, then `scripts/publish.sh` replaces the public repository (secret `DEPLOY_TOKEN`) | Same as Tornade, see below |
| Address | `https://filigraneos.com/` (`static/CNAME` and `baseURL`, once the DNS records lead to GitHub; records in the README of the site); `filigrane-os.github.io` then redirects to it | Domain chosen on 2026-12-13 |
| Languages | English at `/`, French at `/fr/` | Same Hugo setup as Tornade; Spanish can follow |
| Styles | Plain CSS through Hugo Pipes, a little vanilla JavaScript, no Node | Tornade uses Tailwind and daisyUI; here ready-made components would fight the design, and the build is shorter |
| Fonts | Jost and JetBrains Mono, served by the site | No request to a third party |
| Tracking | None, so no cookie banner | In line with the system |

## What is taken from Apple, and what is not

The current macOS page, read on 2026-12-13, goes: hero, jump list, highlights, sections of alternating text and picture, a grid
"and so much more", compatibility, footnotes. Headlines are short sentences, texts 25 to 60 words, and every claim that needs
a condition has a numbered note.

The older Mac OS X site could not be fetched (web.archive.org is refused). What is kept from it comes from memory, to be
checked against pictures before the design is settled: a page per application led by its large icon, a strip of application
icons as navigation, and a single page listing all the features.

Kept: rhythm, scale, white space, the product as the only decoration, the secondary navigation bar, numbered notes.
Not copied: Apple's pictures, icons, texts, code, the San Francisco font, its product names as ours. The colours, type and
logo are Filigrane's (`brand.md`).

## Design

- **Colours**: white and `papier` #f3f1ec alternate, `nuit` #1c222b for two or three strong moments, `ardoise` #5f7894 for links
  (on white only, or at 18 px and above), `voile` and `brume` on dark.
- **Type**: Jost 300 for headlines (about 40 to 88 px), 400 for text.
- **The one bold element**: the veils of the logo. On the home page they lie over the desktop and part as you scroll, until the
  screen is bare. Nowhere else.
- **Motion**: that scene, the theme switcher and short silent clips. No fade-in on every section, no scroll hijacking;
  everything is readable without JavaScript and with reduced motion.
- **Dark mode**: follows the visitor's system, with the matching screenshots.

### Skills to use

1. **`apple-design-web`**, from `s1gmamale1/apple-design-skills`: the only candidate found about apple.com product pages (page
   formula, scroll scenes, media delivery). Small project (52 stars), MIT licence. Read and installed at commit
  `8a3fbea` (2026-12-13), used as guidance: none of its code is copied.
2. **`frontend-design`**, Anthropic's official one: already on this machine in the marketplace, to be enabled. Keeps the result
   from looking like a template.
3. **`unslop`**, already installed: the final pass.

Set aside: `dickwu/apple-design-skill` (8,107 stars, MIT), which is about application interfaces, not product pages.
When a skill and `brand.md` disagree, `brand.md` wins.

## Pages

```
/                     Home
/desktop/             The shell: bar, dock, menu, windows, notifications, themes, capture, settings
/apps/                All the applications
/apps/<name>/         One page per application
/together/            One desktop: share, print, contacts, notes, ctl
/lia/                 The optional assistant, and the system without it
/light/               Memory, processor, battery: figures and how they were measured
/sidecar/             A tablet as a second screen
/features/            Every feature, searchable, filtered by application
/install/             Requirements, steps, known limits
/changelog/           Latest version of each application
```

`/lia/` is also Lia's application page; `/apps/` links to it.

### The argument

Why FILIGRANE is not one more agentic distribution (asked on 2026-12-14). Others start from the agent: agents installed and
wired in advance, a desktop arranged around them. FILIGRANE starts from the desktop, and the claim can be tested: **take the AI
away, everything is still there** (`FILI_AI=none ./bootstrap.sh`).

1. Nothing waits for an AI: sharing, printing, contacts and control are files and commands (`docs/api.md`).
2. The assistant is a client of the applications (`ctl`), like a script: no picture of the screen, no simulated pointer.
3. Its file changes are undone with one command (`fili-tx undo`); files only, and this is said in a note.
4. The agent is chosen: Claude Code, Codex, opencode, or a local model.

No competitor is named, and nothing is claimed that the documentation does not back.

### Home, in order

1. Hero: the logo, "The OS, discreetly.", the desktop under the veils. Two links: *Watch the film*, *Install*.
2. What it is, then the argument above (online); the alpha notice before Install.
3. The film (3:00, with sound, on click).
4. Light: about 0.8 GB at idle, with its note.
5. The desktop: bar, menu, scrolling windows.
6. Themes: the same screen, changed by the visitor.
7. The applications: strip of icons, then four large ones (Casier, Facteur, Aéroport, Carnet).
8. Together: a file going from Casier to Facteur, a message to Agenda.
9. Lia, optional, and `fili-tx undo`.
10. Sidecar.
11. "And so much more": grid to `/features/`.
12. Open: one git repository describes the machine. Link to Install, then the notes.

### An application page

Local bar (icon, name, version, *Source*), large icon and one sentence, large screenshot, three to five sections of one feature
each, a grid of the other features, "With the other applications", shortcuts, weight with its conditions, latest changes,
previous and next application.

| Page | Leading features |
|---|---|
| Casier | Column view and panes, Quick Look, Disk Usage, nearby sharing |
| Archiveur | Compress and extract without a window (short page, part of Casier) |
| Facteur | Every account in one inbox, filters, Undo Send, remote pictures only on request |
| Aéroport | Sessions that survive the window, command blocks, agents followed |
| Conversations | WhatsApp and Google Messages together, reply from the bar |
| Agenda | One-line entry, drag to plan, Join a meeting |
| Rolodex | One card per person, gathered from the applications, standard vCard files |
| Carnet | Markdown edited as blocks, Obsidian vaults, capture from anywhere |
| Épreuve | PDF markup, text of pictures, compare two versions, reduce a file |
| Baladeur | Library and queue, tag editor, player in the bar |
| Cinema | Resumes where you stopped, hardware decoding, chapters |
| Cassette | A whole call recorded, screen recording |
| Aiguillage | Conflicts known before merging, tests, merge with undo |
| Sismographe | What each application uses over time, what looks wrong |
| Lia | Asked from any application, named commands, choice of agent |
| PhotoCraft | Marked "in development": not part of the distribution yet |

Arrivage joins once its repository is published.

## Content that stays true

- **Written by hand**: headlines and texts, in `content/` (English and French), and the features in `data/features/<app>.yaml`,
  taken from the "Features" section of each README. Carnet, Conversations, Cinema, Aiguillage and Sismographe have no such
  section, or a partial one: theirs come from the README text, the changelog and the `ctl` catalogue.
- **Read at build time** by Hugo (`resources.GetRemote`): the version pinned in `apps/<app>/upstream`, then the changelog and
  the icon of the application at that tag. If one is missing the build fails and the published site stays as it is.
- **Features behind the version**: each feature file says which version it describes; the build warns when the pinned
  minor version is ahead of it.
- **Weight**: the README table, with the version measured and the conditions. Aiguillage has no figures: say so.
- **No claim beyond the README**: `install-void.sh` is not tested end to end and the ISO is a prototype. `/install/` says it and
  leads with the tested route, `bootstrap.sh` on an installed Void Linux.

## Pictures

Five applications have no screenshot on `main` (Conversations, Carnet, Cinema, Aiguillage, Sismographe), and the others differ
in size and data. All are taken again in the demo session (`demo/`): invented user, invented data, no account.

- `demo/website.py --stills` takes every picture in light and dark: whole screen 2560×1600, and the window alone. The site keeps
  them as WebP: `NAME.webp`, `NAME-light.webp`, and `NAME-screen*.webp` for one view of each application.
- Not taken yet, for the pages of step 5: comparing and reducing a PDF (Épreuve), Nearby with devices, the extended screen, Arrivage.
- Theme switcher: the same screen in the four themes there are (`theme-<id>`), dark and light.
- Short silent clips (5 to 8 s) cut from the film for Casier, Aéroport, Agenda and Themes.
- The film: the existing 7.5 MB cut, not the 43 MB master. Check its colours: Cassette's range tag is wrong and washes them out.
- Hugo makes the WebP sizes. A page loads under 1.5 MB before scrolling, the film only on click.

## Deployment

`.github/workflows/hugo.yml`, in `filigrane-website`, on the model of `tornade-website`: install a pinned Hugo, build with `--minify`,
check, then push `public/` to `filigrane-os.github.io` as a single commit (`scripts/publish.sh`). Differences:

- No Node step; Hugo pinned to 0.172.2 with its checksum, the version packaged by Void. The daily build comes with step 5, when the site
  starts to read the applications' repositories.
- Also runs once a day, so a new application version appears without a commit.
- On a pull request: build, internal links and page weight are checked, nothing is deployed.
- Pages of the public repository serves its `main` branch. `DEPLOY_TOKEN` is a fine-grained token limited to that repository.
- GitHub does not enforce rulesets on a private repository of a free organization: a change still goes through a pull request, by habit.

## Steps

| # | Work | Done when |
|---|---|---|
| 1 | Read and install the skills; mock-up of the home page and of Casier with existing pictures | Thomas approves the look |
| 2 | Repository, Hugo skeleton, styles, navigation, English and French, workflow | An empty site is online |
| 3 | `demo/website.py` and all the pictures | Every application in light and dark |
| 4 | Home and `/desktop/` | Checked at 390, 768, 1440 and 2560 px |
| 5 | Application template, Casier first, then the others | 16 pages in both languages |
| 6 | `/features/`, `/together/`, `/light/`, `/sidecar/`, `/install/`, `/changelog/` | Every README feature is listed |
| 7 | `unslop` pass, accessibility, speed, sharing previews | Lighthouse 95 or more |
| 8 | Links from the READMEs and the organisation page | Thomas approves, site announced |

Step 1 comes first on purpose: the look is the risky part, and changing it costs little before the other pages exist.

## To decide

1. Whether the site is announced before an ISO can be downloaded. Default: yes, with `/install/` saying what is tested.
