#!/usr/bin/env python3
"""The film of Filigrane, second by second. Runs INSIDE the demo session (record.sh, or: session.sh run 'scenario.py').

Usage: scenario.py [--shots DIR] [--from SECONDS] [--to SECONDS]
  --shots DIR   rehearsal: a screenshot at each `look` mark
  --from/--to   play only a part (the steps before --from are skipped: open what they need by hand)

at(T, ...) plans a step at T seconds after the first frame. A step is a shell command, or a pointer line (P.move...).
An application is started a little before its section (open_app), so that its window slides in on time.
"""
import argparse, heapq, itertools, json, os, subprocess, sys, threading, time

ap = argparse.ArgumentParser()
ap.add_argument("--shots"); ap.add_argument("--from", dest="start", type=float, default=0); ap.add_argument("--to", type=float, default=999)
opt = ap.parse_args()
LENGTH = 92                       # 1:32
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


def open_app(t, name, args="", lead=.7):
    at(t - lead, f"exec fili-{name} {args}")


def ctl(t, name, *action):
    at(t, f"fili-{name} ctl " + " ".join(action))


# 0:00 Baladeur starts the music -----------------------------------------------------------------------------------------
open_app(.7, "music"); ctl(1.2, "music", "action view-albums"); ctl(1.35, "music", "action play-track 1")
look(2.6, "01-baladeur"); press_bar(3.4, "music", 700); look(4.6, "02-baladeur-bar")

# 0:05 the fili-bar and its panels ---------------------------------------------------------------------------------------
t = 5.4
for item in ("sound", "bluetooth", "wifi", "bell", "battery", "clock"):
    if item == "clock": at(t - .3, "fili-shell panel close")     # the calendar is not a panel: it would close with the previous one
    press_bar(t, item, 350); look(t + .85, f"03-{item}"); t += 1.35
press_bar(13.3, "clock", 50)     # the calendar is pinned by a click: a second one closes it
panels_off(13.6)
at(13.8, "exec menu apps"); look(14.9, "04-launcher"); at(15.6, "fili-shell launcher close")

# 0:16 Casier ------------------------------------------------------------------------------------------------------------
open_app(16.2, "file", f"'{N}'"); glide(16.2, 800, 420, 500)
ctl(16.9, "file", "action view-icons"); look(17.8, "05-casier"); ctl(18, "file", "action split-right")
ctl(18.5, "file", f"goto '{D}'"); ctl(18.8, "file", "action view-list"); look(19.5, "06-casier-panes")
ctl(19.7, "file", f"goto '{HOME}/Pictures'"); ctl(20, "file", "action view-columns"); ctl(20.2, "file", "action toggle-preview"); look(21, "07-casier-columns")

# 0:21 Épreuve -----------------------------------------------------------------------------------------------------------
open_app(19, "preview", f"'{D}/Northlight brochure.pdf'", 0); at(21.5, "niri msg action focus-column-right")   # opens unfocused (niri.kdl)
ctl(20.4, "preview", "action layout-two"); ctl(21.1, "preview", "action zoom-fit-page"); ctl(22, "preview", "action zoom-fit-page"); look(23, "08-epreuve")
ctl(23.6, "preview", "action markup"); look(24.6, "09-epreuve-markup")
ctl(24.7, "preview", f"open '{N}/Golden hour.jpg'"); ctl(25.1, "preview", "action inspector"); look(25.8, "10-epreuve-image")

# 0:26 Cinema ------------------------------------------------------------------------------------------------------------
open_app(26.2, "video", f"'{HOME}/Videos/Northlight - short film.mp4'"); ctl(27, "video", "action mute"); ctl(27.2, "video", "action seek-forward"); look(28.6, "11-cinema")

# 0:30 Facteur -----------------------------------------------------------------------------------------------------------
press_bar(30, "mail", 500); look(30.9, "12-mail-bar"); glide(31, W / 2, H / 2, 400)
ctl(32, "mail", "action next-message"); look(33, "13-facteur"); ctl(33.4, "mail", "action next-message"); ctl(34.2, "mail", "action reply"); look(35, "14-facteur-reply")

# 0:35 Conversations -----------------------------------------------------------------------------------------------------
open_app(35.6, "im"); ctl(36.3, "im", "action next-conversation"); look(37.2, "15-conversations")
at(37.3, """echo '{"chat":"studio","sender":"noah","text":"The doors open at 18:30. See you all there!"}' > ~/.local/share/demo/incoming-whatsapp""")
look(38.4, "16-conversations-live"); at(38.6, "fili-shell notification dismiss-all"); press_bar(39, "messages", 500); look(39.8, "17-messages-bar"); panels_off(40.2)

# 0:40 Agenda, Rolodex ---------------------------------------------------------------------------------------------------
open_app(40.6, "cal"); look(41.5, "18-agenda"); ctl(41.9, "cal", "action view-month"); look(42.7, "19-agenda-month"); ctl(43.2, "cal", "action view-list"); look(43.8, "20-agenda-list"); ctl(44, "cal", "action view-week")
open_app(44.5, "contact"); ctl(45.2, "contact", "action next-person"); ctl(45.6, "contact", "action next-person"); look(46.1, "21-rolodex"); ctl(46.4, "contact", "action next-person"); ctl(46.8, "contact", "action next-person"); look(47.3, "22-rolodex-next")

# 0:47 Carnet ------------------------------------------------------------------------------------------------------------
open_app(47.7, "notes", f"'{HOME}/Notes/Northlight/Northlight.md'"); look(49, "23-carnet"); glide(49.2, 71, 549, 500); at(49.8, point("click")); look(50.6, "24-carnet-table")

SHELLS = ["git log --graph --oneline --all --color | head -24", "make check", "htop"]
at(50, "printf '%s\\n' " + " ".join(f"'{c}'" for c in SHELLS) + " > ~/.local/share/demo/shells")
# 0:51 Aéroport, Aiguillage ----------------------------------------------------------------------------------------------
open_app(51.6, "term", "--new", .6); ctl(52.6, "term", "action split-right"); ctl(53.6, "term", "action split-down"); look(55.3, "25-aeroport")
open_app(56, "branch"); look(57, "26-aiguillage"); ctl(57.2, "branch", "action next-branch"); ctl(57.6, "branch", "action run-tests"); look(58.7, "27-aiguillage-tests")

# 0:59 Cassette, Arrivage ------------------------------------------------------------------------------------------------
open_app(59.2, "recorder"); ctl(60, "recorder", "action next"); look(60.6, "28-cassette"); ctl(60.8, "recorder", "action mode-record"); look(61.8, "29-cassette-record")
press_bar(62.2, "updates", 500); look(63, "30-updates-bar"); panels_off(63.3); open_app(63.7, "update"); ctl(64.4, "update", "action next"); look(65, "31-arrivage")

# 0:65 Lia ---------------------------------------------------------------------------------------------------------------
press_bar(65.6, "agent", 450); at(66.1, "fili-shell panel close; fili-ai ask 'What is planned for Northlight this week?'"); look(69.6, "32-lia"); at(70.4, "fili-ai hide")

# 0:71 Settings ----------------------------------------------------------------------------------------------------------
# The pages are clicked in the list of the window, which the compositor centres
PAGES = ["display", "workspaces", "appearance", "wallpaper", "notifications", "language", "region", "defaults", "assistant", "power", "lock", "login",
         "firewall", "bar", "quai", "files", "term", "about"]
at(70.7, "fili-shell settings display"); look(71.3, "33-settings-display"); t = 71.5
for page in ("wallpaper", "workspaces", "notifications", "language", "assistant", "power", "firewall", "bar", "quai", "about", "appearance"):
    glide(t - .3, W / 2 - 274, H / 2 - 254 + 28 * PAGES.index(page), 250); at(t, point("click")); look(t + .42, f"33-settings-{page}"); t += .72
at(79.5, "fili-shell settings"); glide(79.6, W / 2, H - 120, 500)

# 1:20 the themes, sliding from application to application ---------------------------------------------------------------
at(79.6, "niri msg action focus-column-first")
t = 80.2
LOOKS = ["use luxe", None, "light", None, "use graphite", None, "dark", None, "use contraste", None, "light", None, "use filigrane; fili-theme dark"]
for i, l in enumerate(LOOKS):
    if l: at(t, f"fili-theme {l}")
    if i: at(t - .05, "niri msg action focus-column-right")
    look(t + .62, f"34-theme-{i:02d}"); t += .72
at(89.8, "niri msg action open-overview"); look(90.9, "35-overview")
at(LENGTH, "true")

# ------------------------------------------------------------------------------------------------------------------------
begin = time.monotonic() - opt.start; open(f"{os.environ['XDG_RUNTIME_DIR']}/film-start", "w").write(str(time.time()))
while steps:
    when, _, what = heapq.heappop(steps)
    if when < opt.start: continue
    if when > opt.to: break
    time.sleep(max(0, begin + when - time.monotonic()))
    what() if callable(what) else sh(what)
