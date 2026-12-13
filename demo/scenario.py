#!/usr/bin/env python3
"""The film of Filigrane, second by second. Runs INSIDE the demo session (record.sh, or: session.sh run 'scenario.py').

Usage: scenario.py [--shots DIR] [--from SECONDS] [--to SECONDS]
  --shots DIR   rehearsal: a screenshot at each `look` mark
  --from/--to   play only a part (the steps before --from are skipped: open what they need by hand)

at(T, ...) plans a step at T seconds after the first frame. A step is a shell command, or a pointer line (P.move...).
Every application is opened from the launcher (app), shows its About card, then plays its section; `t` is the running time.
"""
import argparse, heapq, itertools, json, os, subprocess, sys, threading, time

ap = argparse.ArgumentParser()
ap.add_argument("--shots"); ap.add_argument("--from", dest="start", type=float, default=0); ap.add_argument("--to", type=float, default=999)
opt = ap.parse_args()
LENGTH = 180                      # 3:00, also in record.sh
_o = next(iter(json.loads(subprocess.check_output(["niri", "msg", "-j", "outputs"])).values()))["logical"]
W, H = _o["width"], _o["height"]  # logical size of the screen
HOME = os.path.expanduser("~")
N = f"{HOME}/Pictures/Northlight"; D = f"{HOME}/Documents/Northlight"
steps, order = [], itertools.count()


def sh(cmd):
    return subprocess.Popen(["sh", "-c", cmd], stdout=subprocess.DEVNULL, stderr=subprocess.STDOUT)


def at(t, *what):
    for w in what:
        heapq.heappush(steps, (t, next(order), w))


def look(t, name):
    if opt.shots:
        at(t, f"niri msg action screenshot-screen --show-pointer true --path '{opt.shots}/{name}.png'")


# The virtual mouse ----------------------------------------------------------------------------------------------------
mouse = subprocess.Popen(["fili-demo-pointer", str(W), str(H)], stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, text=True)


def point(line):
    def run():
        mouse.stdin.write(line + "\n"); mouse.stdin.flush()
    return run


# The fili-bar items: logical pixels from the right edge (y = 12), measured on the screenshots of a rehearsal
BAR = json.load(open(f"{HOME}/.filigrane/demo/bar.json"))


def glide(t, x, y, ms=450):
    at(t, point(f"move {x} {y} {ms}"))


def press_bar(t, item, ms=450):
    """Glides to an item of the bar and clicks it: the panel opens at t."""
    glide(t - ms / 1000 - .05, W - BAR[item], 12, ms); at(t, point("click"))


def panels_off(t):
    at(t, "fili-shell panel close"); glide(t, W / 2, H / 2, 350)


def ctl(t, name, *action):
    at(t, f"fili-{name} ctl " + " ".join(action))


def key(t, *args):
    """Keys for the focused window of the demo session (its own compositor, never the one of the host)."""
    at(t, "wtype " + " ".join(args))


def launch(t, query):
    """Opens an application as a person does: the launcher, its name, Enter. Its window is there LAUNCH later."""
    at(t, "exec menu apps"); glide(t, W / 2, H * .72, 500)
    key(t + .6, f"-d 45 '{query}'"); look(t + 1.25, f"{int(t):03d}-launch-{query}"); key(t + 1.35, "-k Return")


LAUNCH = 2.1


def app(t, name, query, about=True, leave=None, click_away=False):
    """The launcher, the window, its About card. Returns the time when the section of the application can start.
    `leave`: the application shown before, closed behind the launcher. `click_away`: its card has no focus, Escape does nothing."""
    launch(t, query)
    if leave: ctl(t + .55, leave, "action close")
    t += LAUNCH
    if about:
        ctl(t + .35, name, "action about"); look(t + 1.6, f"{int(t):03d}-about-{name}"); 
        if click_away: glide(t + 1.6, W / 2 + 157, H / 2 - 215, 400); at(t + 2.1, point("click"))
        else: key(t + 2.1, "-k Escape")
        t += 2.4
    return t


def album(title):
    return f"""$(sqlite3 ~/.config/tornade/library.db "select id from albums where title='{title}'")"""


# Baladeur starts the music -----------------------------------------------------------------------------------------
t = app(.5, "music", "Baladeur", about=False)
ctl(t + .3, "music", "action view-albums"); ctl(t + .5, "music", "action play-track 1"); look(t + 1.6, "002-baladeur")
ctl(t + 1.9, "music", "action about"); look(t + 3.2, "004-about-music"); key(t + 3.8, "-k Escape")
at(t + 4.3, "fili-music ctl action open-album " + album("Harbour Lights")); look(t + 5.4, "007-baladeur-album")
ctl(t + 6, "music", "action view-tracks"); look(t + 7, "008-baladeur-tracks")
ctl(t + 7.5, "music", "action view-albums"); press_bar(t + 8, "music", 600); look(t + 9, "010-baladeur-bar"); t += 9.7

# the fili-bar and its panels ---------------------------------------------------------------------------------------
for item in ("sound", "bluetooth", "wifi", "bell", "battery", "clock"):
    if item == "clock": at(t - .3, "fili-shell panel close")     # the calendar is not a panel: it would close with the previous one
    press_bar(t, item, 350); look(t + .85, f"012-{item}"); t += 1.3
press_bar(t - .1, "clock", 50)   # the calendar is pinned by a click: a second one closes it
panels_off(t + .1); t += .5

# Casier: icons, two panes, columns ---------------------------------------------------------------------------------
t = app(t, "file", "Casier")
ctl(t, "file", f"goto '{N}'"); ctl(t + .3, "file", "action view-icons"); look(t + 1.4, "024-casier")
ctl(t + 1.8, "file", "action quick-look"); look(t + 3, "025-casier-quick-look"); key(t + 3.5, "-k space")
ctl(t + 4, "file", "action split-right"); ctl(t + 4.5, "file", f"goto '{D}'"); ctl(t + 4.8, "file", "action view-list"); look(t + 6, "026-casier-panes")
ctl(t + 6.6, "file", "action close-pane"); ctl(t + 6.9, "file", "action view-columns"); ctl(t + 7.1, "file", "action toggle-preview")
ctl(t + 7.5, "file", f"reveal '{N}/Golden hour.jpg'"); look(t + 8.8, "029-casier-columns"); t += 9.3

# Épreuve: a PDF, its annotations, a picture ------------------------------------------------------------------------
t = app(t, "preview", "Epreuve", click_away=True)
ctl(t, "preview", f"open '{D}/Northlight brochure.pdf'"); ctl(t + .5, "preview", "action layout-two")
ctl(t + .9, "preview", "action zoom-fit-page")     # once: each zoom draws the pages again, about 2 s
look(t + 3.3, "038-epreuve"); ctl(t + 4, "preview", "action next-page"); ctl(t + 4.5, "preview", "action markup"); look(t + 5.4, "040-epreuve-markup")
ctl(t + 5.8, "preview", f"open '{N}/Golden hour.jpg'"); ctl(t + 6.3, "preview", "action inspector"); look(t + 7.4, "042-epreuve-image"); t += 8

# Cinema ------------------------------------------------------------------------------------------------------------
t = app(t, "video", "Cinema", leave="preview")
at(t, f"""fili-video ctl open '["{HOME}/Videos/Northlight - short film.mp4"]'"""); ctl(t + .4, "video", "action mute"); glide(t + .3, W / 2 + 60, H * .6, 500)
ctl(t + 1.8, "video", "action seek-forward"); look(t + 2.4, "049-cinema"); ctl(t + 3.2, "video", "action seek-forward"); look(t + 3.9, "050-cinema"); t += 4.3

# Facteur -----------------------------------------------------------------------------------------------------------
t = app(t, "mail", "Facteur", leave="video")
ctl(t, "mail", "action next-message"); look(t + 1, "058-facteur"); ctl(t + 1.5, "mail", "action next-message"); look(t + 2.4, "059-facteur-next"); ctl(t + 2.9, "mail", "action reply"); look(t + 4, "061-facteur-reply"); key(t + 4, "-d 35 'Perfect, see you on Friday.'"); look(t + 5.4, "062-facteur-typed"); t += 6

# Conversations -----------------------------------------------------------------------------------------------------
t = app(t, "im", "Conversations")
ctl(t, "im", "action next-conversation"); look(t + .9, "068-conversations")
at(t + 1.1, """echo '{"chat":"studio","sender":"noah","text":"The doors open at 18:30. See you all there!"}' > ~/.local/share/demo/incoming-whatsapp""")
look(t + 2.3, "070-conversations-live"); at(t + 2.8, "fili-shell notification dismiss-all"); press_bar(t + 3.2, "messages", 450); look(t + 4.1, "072-messages-bar"); at(t + 4.5, "fili-shell panel close"); t += 4.6

# Agenda ------------------------------------------------------------------------------------------------------------
t = app(t, "cal", "Agenda", leave="im")
look(t + .5, "078-agenda"); ctl(t + 1.1, "cal", "action view-month"); look(t + 2.1, "079-agenda-month"); ctl(t + 2.5, "cal", "action view-year"); look(t + 3.3, "080-agenda-year"); ctl(t + 3.7, "cal", "action view-week"); t += 4.3

# Rolodex -----------------------------------------------------------------------------------------------------------
t = app(t, "contact", "Rolodex")
ctl(t, "contact", "action next-person"); ctl(t + .6, "contact", "action next-person"); look(t + 1.1, "087-rolodex"); ctl(t + 1.4, "contact", "action next-person"); ctl(t + 2.2, "contact", "action next-person"); ctl(t + 2.8, "contact", "action next-person"); look(t + 3.4, "088-rolodex-next"); t += 4

# Carnet ------------------------------------------------------------------------------------------------------------
t = app(t, "notes", "Carnet", leave="contact")
ctl(t, "notes", f"open '{HOME}/Notes/Northlight/Northlight.md'"); look(t + 1.6, "095-carnet"); glide(t + 1.6, 71, 549, 400); at(t + 2.2, point("click")); look(t + 3.3, "097-carnet-table"); t += 4.1

# Aéroport: what each pane runs is read from a list -----------------------------------------------------------------
SHELLS = ["git log --graph --oneline --all --color | head -24", "make check", "htop"]
at(t, "printf '%s\\n' " + " ".join(f"'{c}'" for c in SHELLS) + " > ~/.local/share/demo/shells")
t = app(t, "term", "Aeroport")
ctl(t, "term", "action split-right"); ctl(t + 1, "term", "action split-down"); look(t + 2.6, "104-aeroport"); t += 3.5

# Aiguillage --------------------------------------------------------------------------------------------------------
t = app(t, "branch", "Aiguillage", leave="file")
ctl(t, "branch", "action next-branch"); ctl(t + .7, "branch", "action run-tests"); look(t + 2.2, "111-aiguillage-tests"); t += 3

# Cassette ----------------------------------------------------------------------------------------------------------
t = app(t, "recorder", "Cassette")
ctl(t, "recorder", "action next"); look(t + .7, "118-cassette"); ctl(t + 1, "recorder", "action mode-record"); look(t + 2, "119-cassette-record"); t += 2.5

# Sismographe -------------------------------------------------------------------------------------------------------
t = app(t, "stats", "Sismographe", leave="recorder")
ctl(t - .1, "stats", "action day"); look(t + .8, "125-sismographe"); ctl(t + 1.2, "stats", "action applications"); look(t + 2, "126-sismographe-apps"); ctl(t + 2.5, "stats", "action network"); look(t + 3.2, "127-sismographe-network")
ctl(t + 3.5, "stats", "action week"); ctl(t + 3.6, "stats", "action overview"); look(t + 4.4, "128-sismographe-week"); t += 4.8

# Arrivage ----------------------------------------------------------------------------------------------------------
t = app(t, "update", "Arrivage")
ctl(t, "update", "action next"); look(t + .8, "135-arrivage"); ctl(t + 1, "update", "action next"); t += 2

# Lia ---------------------------------------------------------------------------------------------------------------
launch(t, "Lia"); ctl(t + .55, "update", "action close"); t += LAUNCH + .2
at(t + .3, "fili-ai ctl action about"); look(t + 1.4, "141-about-ai"); key(t + 1.9, "-k Escape"); t += 2.2
at(t, "fili-ai ask 'What is planned for Northlight this week?'"); look(t + 4.2, "145-lia"); at(t + 5.2, "fili-ai hide"); t += 5.3

# Settings ----------------------------------------------------------------------------------------------------------
# The pages are clicked in the list of the window, which the compositor centres
PAGES = ["display", "workspaces", "appearance", "wallpaper", "notifications", "language", "region", "defaults", "assistant", "power", "lock", "login",
         "firewall", "bar", "quai", "files", "term", "about"]
at(t, "fili-shell settings display"); look(t + .7, "147-settings-display"); t += .9
for page in ("wallpaper", "workspaces", "notifications", "language", "assistant", "power", "firewall", "bar", "quai", "about", "appearance"):
    glide(t - .3, W / 2 - 274, H / 2 - 254 + 28 * PAGES.index(page), 250); at(t, point("click")); look(t + .5, f"148-settings-{page}"); t += .8
at(t, "fili-shell settings"); glide(t + .1, W / 2, H - 120, 500)

# the themes, sliding from application to application ---------------------------------------------------------------
at(t + .1, "niri msg action focus-column-first")
SLIDE = max(.7, (LENGTH - 3.6 - t - .8) / 14); t += .8; print(f"themes at {t:.1f}, {SLIDE:.2f} s each", flush=True)
LOOKS = ["use luxe", None, "light", None, "use graphite", None, "dark", None, "use contraste", None, "light", None, "use filigrane; fili-theme dark", None]
for i, l in enumerate(LOOKS):
    if l: at(t, f"fili-theme {l}")
    if i: at(t - .05, "niri msg action focus-column-" + ("right" if i % 12 < 7 else "left"))
    look(t + SLIDE - .1, f"160-theme-{i:02d}"); t += SLIDE
at(t, "niri msg action open-overview"); look(t + 1.3, "175-overview")
at(LENGTH, "true")

# ------------------------------------------------------------------------------------------------------------------------
begin = time.monotonic() - opt.start; open(f"{os.environ['XDG_RUNTIME_DIR']}/film-start", "w").write(str(time.time()))
while steps:
    when, _, what = heapq.heappop(steps)
    if when < opt.start: continue
    if when > opt.to: break
    time.sleep(max(0, begin + when - time.monotonic()))
    what() if callable(what) else sh(what)
