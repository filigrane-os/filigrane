#!/usr/bin/env python3
"""fili-arrange (Disposition) against a fake niri: parsing, names, and the moves that build a layout.

The fake follows what niri 26.04 does (checked in a nested niri): consume-or-expel-window-left puts a lone window at the
bottom of the column on its left, expel-window-from-column leaves the window in a new column at the same index, a window
moved to a workspace becomes a column after the active one. Only the final layout is checked, not the exact steps.
"""
import importlib.machinery
import importlib.util
import os
import sys
import tempfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
os.environ["XDG_STATE_HOME"] = tempfile.mkdtemp()
loader = importlib.machinery.SourceFileLoader("fili_arrange", os.path.join(ROOT, "dotfiles/home/.local/bin/fili-arrange"))
spec = importlib.util.spec_from_loader("fili_arrange", loader)
fa = importlib.util.module_from_spec(spec)
loader.exec_module(fa)

APPS = [
    {"id": "google-chrome", "name": "Google Chrome", "exec": "/usr/bin/google-chrome-stable %U", "terminal": False, "icon": "google-chrome", "wmclass": "", "hidden": False},
    {"id": "fili-mail", "name": "Facteur", "exec": "fili-mail", "terminal": False, "icon": "fili-mail", "wmclass": "", "hidden": False},
    {"id": "fili-branch", "name": "Aiguillage", "exec": "fili-branch", "terminal": False, "icon": "fili-branch", "wmclass": "", "hidden": False},
    {"id": "fili-music", "name": "Baladeur", "exec": "fili-music", "terminal": False, "icon": "fili-music", "wmclass": "", "hidden": False},
    {"id": "htop", "name": "Htop", "exec": "htop", "terminal": True, "icon": "htop", "wmclass": "", "hidden": False},
]
fa.load_apps = lambda: [dict(a) for a in APPS]

fail = 0


def ok(cond, name, detail=""):
    global fail
    if cond:
        print("ok - fili-arrange: " + name)
    else:
        fail = 1
        print("not ok - fili-arrange: %s %s" % (name, detail))


class Fake:
    """Workspaces of columns (lists of window ids), floating windows, focus."""

    def __init__(self, cols, other=None, floating=(), minimized=None, apps=None):
        self.ws = {1: [list(c) for c in cols], 2: [list(c) for c in (other or [])], 9: [list(c) for c in (minimized or [])]}
        self.floating = set(floating)
        self.float_ws = {w: 1 for w in floating}
        self.apps = apps or {}
        self.focused = None
        self.clock = 0
        self.stamp = {}
        self.log = []
        self.widths = {}
        self.displays = {}
        self.view = None
        self.tiles = {}

    def view_width(self, ws):
        return self.view

    def where(self, w):
        for ws, cols in self.ws.items():
            for ci, c in enumerate(cols):
                if w in c:
                    return ws, ci, c
        return None, None, None

    def state(self):
        windows = []
        for ws, cols in self.ws.items():
            for ci, c in enumerate(cols):
                for ri, w in enumerate(c):
                    windows.append(self.win(w, ws, [ci + 1, ri + 1], False))
        for w in self.floating:
            windows.append(self.win(w, self.float_ws[w], None, True))
        workspaces = [{"id": 1, "idx": 1, "name": "1", "is_focused": True, "is_active": True},
                      {"id": 2, "idx": 2, "name": None, "is_focused": False, "is_active": False},
                      {"id": 9, "idx": 3, "name": "minimized", "is_focused": False, "is_active": False}]
        return windows, workspaces

    def win(self, w, ws, pos, floating):
        app = self.apps.get(w, "fili-mail")
        return {"id": w, "app_id": app, "pid": 1000 + w, "title": "%s %d" % (app, w), "workspace_id": ws, "is_floating": floating,
                "is_focused": w == self.focused,
                "layout": {"pos_in_scrolling_layout": pos, "tile_size": [self.tiles.get(w, 1000.0), 900.0]}, "focus_timestamp": {"secs": self.stamp.get(w, 0), "nanos": 0}}

    def act(self, a):
        self.log.append(a)
        (name, arg), = a.items()
        if name == "FocusWindow":
            self.focused = arg["id"]
            self.clock += 1
            self.stamp[arg["id"]] = self.clock
        elif name == "ExpelWindowFromColumn":
            ws, ci, c = self.where(self.focused)
            if len(c) > 1:
                c.remove(self.focused)
                self.ws[ws].insert(ci, [self.focused])
        elif name == "MoveColumnToIndex":
            ws, ci, c = self.where(self.focused)
            cols = self.ws[ws]
            cols.pop(ci)
            cols.insert(min(arg["index"] - 1, len(cols)), c)
        elif name == "ConsumeOrExpelWindowLeft":
            ws, ci, c = self.where(self.focused)
            if len(c) == 1 and ci > 0:
                self.ws[ws].pop(ci)
                self.ws[ws][ci - 1].append(self.focused)
            elif len(c) > 1:
                c.remove(self.focused)
                self.ws[ws].insert(ci, [self.focused])
        elif name == "MoveWindowToWorkspace":
            w = arg["window_id"]
            ws, ci, c = self.where(w)
            if ws is not None:
                c.remove(w)
                if not c:
                    self.ws[ws].pop(ci)
            dest = self.ws[arg["reference"]["Id"]]
            if w in self.floating:
                self.float_ws[w] = arg["reference"]["Id"]
            else:
                dest.insert(1 if dest else 0, [w])
        elif name == "MoveWindowToTiling":
            w = arg["id"]
            if w in self.floating:
                self.floating.discard(w)
                self.ws[self.float_ws.pop(w)].append([w])
        elif name == "SetColumnWidth":
            ws, ci, c = self.where(self.focused)
            self.widths[c[0]] = arg["change"]["SetProportion"]
        elif name == "SetColumnDisplay":
            ws, ci, c = self.where(self.focused)
            self.displays[c[0]] = arg["display"]


# ---------------------------------------------------------------- parsing
cols = fa.parse('Google Chrome → aig ↓ fa:new')
ok([[i["name"] for i in c] for c in cols] == [["Google Chrome"], ["aig", "fa"]] and cols[1][1]["view"] == "new",
   "arrows are separators, :view read", repr(cols))
cols = fa.parse('Chrome:"Berceuse | bébé / 2" | Facteur#12')
ok(cols[0][0]["title"] == "Berceuse | bébé / 2" and cols[1][0]["id"] == 12 and cols[1][0]["name"] == "Facteur",
   "separators inside quotes are text, #ID read", repr(cols))
ok(fa.format_layout(fa.parse(' a|b /c ')) == "a | b / c", "canonical text: spaced separators")
ok(fa.format_layout(fa.parse('Chrome:"x"#3 | b'), with_id=True) == 'Chrome:"x"#3 | b', "ids kept on request")
for bad in ("", " | / ", ":x"):
    try:
        fa.parse(bad)
        ok(False, "rejects %r" % bad)
    except ValueError:
        ok(True, "rejects %r" % bad)

# ---------------------------------------------------------------- names
ok(fa.score("ch", "Google Chrome") == 2, "word prefix: ch -> Google Chrome")
ok(fa.score("fct", "Facteur") == 1 and fa.score("zz", "Facteur") == 0, "letters in order, else no match")
ok(fa.score("facteur", "Facteur") == 3 and fa.score("élé", "Elément") == 2, "exact match, accents ignored")

f = Fake([[1], [2], [3]], apps={1: "google-chrome", 2: "fili-mail", 3: "fili-mail"})
f.stamp = {2: 5, 3: 9}
windows = f.state()[0]
cols = fa.parse("ch | fa | fa | bal")
errs = fa.resolve(cols, windows, fa.load_apps())
ok(not errs and [c[0].get("wid") for c in cols] == [1, 3, 2, None] and cols[3][0]["app"]["id"] == "fili-music",
   "most recent window first, each window once, missing app to start", repr([c[0].get("wid") for c in cols]))
ok(cols[0][0]["name"] == "Google Chrome" and cols[3][0]["name"] == "Baladeur", "items take the canonical name")
cols = fa.parse('fa:"mail 2" | fa#3')
fa.resolve(cols, windows, fa.load_apps())
ok(cols[0][0]["wid"] == 2 and cols[1][0]["wid"] == 3, "title picks the window, #ID wins over the name")
f2 = Fake([[1]], apps={1: "fili-mail"})
cols = fa.parse("ai")
fa.resolve(cols, f2.state()[0], fa.load_apps())
ok(cols[0][0].get("wid") is None and cols[0][0]["app"]["id"] == "fili-branch", "a better matched application wins over a window")
cols = fa.parse('fa:"nope" | qqq')
errs = fa.resolve(cols, windows, fa.load_apps())
ok(len(errs) == 2, "unknown title and unknown name are errors", repr(errs))
ok(fa.exec_line(APPS[0]) == ["/usr/bin/google-chrome-stable"] and fa.exec_line(APPS[4])[:2] == ["fili-terminal", "-e"],
   "field codes dropped, terminal apps in fili-terminal")

cur = fa.current_layout(windows, 1, fa.load_apps())
ok(fa.format_layout(cur) == 'Google Chrome | Facteur:"fili-mail 2" | Facteur:"fili-mail 3"',
   "current layout: titles only where a name is shared", fa.format_layout(cur))


# ---------------------------------------------------------------- moves
def run(fake, plan, label):
    fa.arrange(fake, plan, 1)
    got = fake.ws[1][:len(plan)]
    ok(got == plan, label, "got %r" % fake.ws[1])
    return fake


run(Fake([[1], [2], [3], [4]]), [[3], [1, 4]], "columns reordered and stacked")
f = run(Fake([[1, 2, 3], [4]]), [[4], [3, 1]], "stack split apart and rebuilt in another order")
ok(f.ws[1][2:] == [[2]], "window not named pushed to the right", repr(f.ws[1]))
ok(f.widths == {4: 50.0, 3: 50.0}, "columns share the screen", repr(f.widths))
f = run(Fake([[1], [2]], other=[[5]], floating=[6]), [[5, 6], [1]], "windows from another workspace and floating ones come")
f = Fake([[1], [2, 3]])
fa.arrange(f, [[1], [2, 3]], 1)
ok(not [a for a in f.log if list(a)[0] in ("ExpelWindowFromColumn", "MoveColumnToIndex", "ConsumeOrExpelWindowLeft")],
   "a layout already in place is not rebuilt", repr(f.log))
f = run(Fake([[1]], minimized=[[7]]), [[7], [1]], "a minimized window comes back into the layout")
f = run(Fake([[1, 2], [3]]), [[1], [2], [3]], "one window per column")
ok(f.widths[1] == 100.0 / 3, "three columns: a third each")

# What is on screen: the focused column, then the neighbour used last, while they fit; the layout takes its place
f = Fake([[1], [2], [3], [4], [5]])
f.tiles = {1: 1280.0, 2: 1280.0, 3: 2560.0, 4: 1280.0, 5: 1280.0}
f.focused, f.stamp = 4, {5: 3, 3: 5}
ok(fa.visible_columns(f.state()[0], 1, 2560.0) == [3, 4], "on screen: focused column and the neighbour that fits")
ok(fa.visible_columns(f.state()[0], 1, None) == [3], "on screen, output unknown: the focused column")
ok(fa.visible_columns(f.state()[0], 1, 2560.0, placed=[3]) == [3, 4] and fa.visible_columns(f.state()[0], 1, 1280.0 * 2, placed=[5]) == [3, 4],
   "on screen: a wide neighbour never fits, even placed")
g = Fake([[1], [2], [3]])
g.focused, g.stamp = 2, {1: 9}
ok(fa.visible_columns(g.state()[0], 1, 2000.0) == [0, 1] and fa.visible_columns(g.state()[0], 1, 2000.0, placed=[2, 3]) == [1, 2],
   "on screen: the windows the last layout placed win over focus times (niri debounces them)")
f.stamp = {5: 3, 3: 5}
f.tiles[3] = 1280.0
ok(fa.visible_columns(f.state()[0], 1, 2560.0) == [2, 3], "on screen: the neighbour used last wins")
f = Fake([[1], [2], [3], [4]])
fa.arrange(f, [[3], [1]], 1, anchor=2)
ok(f.ws[1] == [[2], [3], [1], [4]], "the layout takes the place of the view, columns on its left stay", repr(f.ws[1]))
f = Fake([[1], [2], [3], [4]], apps={1: "fili-mail", 2: "google-chrome", 3: "fili-branch", 4: "fili-music"})
f.view, f.focused = 2000.0, 3
f.stamp = {3: 9}
rc = fa.apply(f, "aig / ch", record=False)
ok(rc == 0 and f.ws[1] == [[1], [3, 2], [4]], "apply starts from the column in view", repr(f.ws[1]))
ok(fa.placed_windows(1) == [3, 2] and fa.placed_windows(2) == [], "apply remembers the windows it placed, per workspace")


# ---------------------------------------------------------------- apply
class Rec(Fake):
    pass


f = Rec([[1], [2]])
before = [list(c) for c in f.ws[1]]
rc = fa.apply(f, "fa | qqq")
ok(rc == 1 and f.ws[1] == before and not f.log, "an unknown name moves nothing", repr(f.log))
f = Rec([[1], [2]], apps={1: "fili-mail", 2: "google-chrome"})
rc = fa.apply(f, "ch | fac")
ok(rc == 0 and f.ws[1] == [[2], [1]], "apply resolves and places", repr(f.ws[1]))
st = fa.load_state()
ok(st["history"][0]["layout"] == "Google Chrome | Facteur" and "#" in st["undo"]["layout"],
   "history keeps the canonical line, undo the previous one with ids", repr(st))
fa.apply(f, "fac | ch")
fa.apply(f, "ch | fac")
st = fa.load_state()
ok([h["layout"] for h in st["history"]] == ["Google Chrome | Facteur", "Facteur | Google Chrome"] and st["history"][0]["count"] == 2,
   "history: one entry per line, most recent first, counted", repr(st["history"]))
rc = fa.apply(f, st["undo"]["layout"], record=False)
ok(rc == 0 and f.ws[1] == [[1], [2]], "the undo line puts the previous layout back", repr(f.ws[1]))



# ---------------------------------------------------------------- A5: tabbed columns and widths
cols = fa.parse("Baladeur + ch 60% | fa")
ok(cols[0].tabbed and not cols[1].tabbed and cols[0].width == 60 and cols[1].width is None and [i["name"] for i in cols[0]] == ["Baladeur", "ch"],
   "+ makes a tabbed column, NN% the width of its column", repr([(list(c), c.tabbed, c.width) for c in cols]))
ok(fa.format_layout(cols) == "Baladeur 60% + ch | fa", "canonical text: the width after the first item, + kept", fa.format_layout(cols))
ok(fa.format_layout(fa.parse('Chrome:"x"#3 40% / fa:new#5'), with_id=True) == 'Chrome:"x"#3 40% / fa:new#5', "width after a title and an id")
for bad in ("fa 0%", "fa 300%"):
    try:
        fa.parse(bad)
        ok(False, "refuses the width of %r" % bad)
    except ValueError:
        ok(True, "refuses the width of %r" % bad)
ok(fa.shares(fa.parse("a 60% | b | c")) == [60.0, 20.0, 20.0] and fa.shares(fa.parse("a | b")) == [50.0, 50.0],
   "the given widths kept, the others share what is left", repr(fa.shares(fa.parse("a 60% | b | c"))))
ok(fa.shares(fa.parse("a 95% | b | c"))[1] == 100.0 / 3, "too little left: the others take an equal share of the screen")
f = Fake([[1], [2], [3]])
fa.arrange(f, [[1, 2], [3]], 1, widths=[70.0, 30.0], tabbed=[True, False])
ok(f.ws[1] == [[1, 2], [3]] and f.widths == {1: 70.0, 3: 30.0} and f.displays == {1: "Tabbed", 3: "Normal"},
   "a tabbed column and given widths are applied", repr((f.ws[1], f.widths, f.displays)))
f = Rec([[1], [2], [3]], apps={1: "fili-mail", 2: "google-chrome", 3: "fili-branch"})
rc = fa.apply(f, "fac + ch 65% | aig", record=False)
ok(rc == 0 and f.ws[1][:2] == [[1, 2], [3]] and f.displays[1] == "Tabbed" and f.widths == {1: 65.0, 3: 35.0},
   "apply: tabs and widths from the line", repr((f.ws[1], f.displays, f.widths)))
f = Fake([[1], [2]], apps={1: "fili-mail", 2: "google-chrome"})
f.tiles = {1: 1536.0, 2: 1024.0}
ok(fa.format_layout(fa.current_layout(f.state()[0], 1, fa.load_apps(), with_id=True, view=2560.0), with_id=True) == "Facteur#1 60% | Google Chrome#2 40%",
   "the undo line keeps the widths of the columns")

# ---------------------------------------------------------------- A4: views
CATS = {"fili-mail": {"app_id": "fili-mail", "program": "fili-mail", "views": [
            {"name": "new", "label": "New Message", "ctl": ["action new-message"]}, {"name": "inbox", "label": "Inbox", "ctl": ["action inbox"]}]},
        "fili-music": {"app_id": "fili-music", "program": "fili-music", "views": [{"name": "albums", "label": "Albums", "ctl": ["action view-albums"]}]},
        "fili-file": {"app_id": "fili-file", "program": "fili-file", "views": [{"name": "downloads", "label": "Downloads", "ctl": ["goto xdg:DOWNLOAD"]}]}}
fa.load_catalogs = lambda: CATS
f = Fake([[1], [2]], apps={1: "fili-mail", 2: "google-chrome"})
cols = fa.parse("fa:n | ch")
errs = fa.resolve(cols, f.state()[0], fa.load_apps())
ok(not errs and cols[0][0]["view"] == "new" and cols[0][0]["view_ctl"] == ["action new-message"] and cols[0][0]["program"] == "fili-mail",
   "a view by the start of its name, from the catalog of the window", repr((errs, cols[0][0])))
cols = fa.parse("bal:alb")
ok(not fa.resolve(cols, f.state()[0], fa.load_apps()) and cols[0][0].get("app")["id"] == "fili-music" and cols[0][0]["view"] == "albums",
   "a view of an application to start, from the catalog of its desktop entry")
cols = fa.parse("fa:zzz | ch:new")
errs = fa.resolve(cols, f.state()[0], fa.load_apps())
ok(len(errs) == 2 and "views: new, inbox" in errs[0] and 'Google Chrome has no view "new"' == errs[1], "an unknown view, a view of an app without catalog: errors", repr(errs))
ran = []
fa.run_ctl = lambda args: ran.append(args) or True
f = Rec([[1], [2]], apps={1: "fili-mail", 2: "google-chrome"})
rc = fa.apply(f, "ch | fa:inbox", record=False)
ok(rc == 0 and ran == [["fili-mail", "ctl", "--pid", "1001", "action", "inbox"]] and f.ws[1] == [[2], [1]],
   "apply places, then runs the view's commands on the window's process", repr(ran))
cfg = tempfile.mkdtemp()
os.environ["XDG_CONFIG_HOME"] = cfg
with open(os.path.join(cfg, "user-dirs.dirs"), "w") as fh:
    fh.write('XDG_DOWNLOAD_DIR="$HOME/Téléchargements"\n')
home = os.path.expanduser("~")
ok(fa.expand("xdg:DOWNLOAD") == home + "/Téléchargements" and fa.expand("~/x") == home + "/x" and fa.expand("xdg:NOPE") == "xdg:NOPE" and fa.expand("inbox") == "inbox",
   "view arguments: ~ and xdg:NAME expanded (user-dirs.dirs)")
os.environ["XDG_CONFIG_HOME"] = tempfile.mkdtemp()
ok(fa.expand("xdg:MUSIC") == home + "/Music", "xdg:NAME without user-dirs.dirs: the English folder")
tries = []
fa.run_ctl = lambda args: tries.append(args) or len(tries) >= 3
fa.time.sleep = lambda s: None
f = Rec([[1]], apps={1: "fili-mail"})
cols = fa.parse("fa:new")
fa.resolve(cols, f.state()[0], fa.load_apps())
cols[0][0]["started"] = True
ok(fa.show_views(f, cols, False) == [] and len(tries) == 3, "a window just started is asked again until it answers")
fa.run_ctl = lambda args: False
cols[0][0]["started"] = False
ok(fa.show_views(f, cols, False) == ["Facteur did not show the view new (action new-message)"], "a view that fails is said")
fa.run_ctl = lambda args: True

# ---------------------------------------------------------------- A5: ranking by context
import time as _t
now = _t.mktime((2026, 12, 21, 9, 30, 0, 0, 0, -1))
hist = [{"layout": "Google Chrome | Facteur", "count": 8, "last": int(now) - 3600, "hours": {"21": 8}},
        {"layout": "Aiguillage / Facteur", "count": 2, "last": int(now) - 86400 * 3, "hours": {"9": 2}},
        {"layout": "Baladeur | Htop", "count": 1, "last": int(now) - 86400 * 3, "hours": {"21": 1}}]
ok([h["layout"] for h in fa.rank_history(hist, [], now)][0] == "Aiguillage / Facteur", "the layout used at this time of day comes first")
hist[1]["hours"] = {"21": 2}
ok([h["layout"] for h in fa.rank_history(hist, ["Baladeur", "Htop"], now)][0] == "Baladeur | Htop", "then the one whose applications are open")
ok([h["layout"] for h in fa.rank_history(hist, [], now)][0] == "Google Chrome | Facteur", "else the one used most and lately")
fa.apply(Rec([[1], [2]], apps={1: "fili-mail", 2: "google-chrome"}), "fa | ch")
e = fa.load_state()["history"][0]
ok(e["hours"] == {str(_t.localtime().tm_hour): e["count"]}, "history counts the hours of use", repr(e))

# ---------------------------------------------------------------- A5: saved layouts
import contextlib
import io
with contextlib.redirect_stdout(io.StringIO()):
    ok(fa.save_layout("Travail", "fa#3 / ch 60% | aig") == 0, "a layout saved under a name")
ok(fa.load_state()["saved"] == {"Travail": "fa 60% / ch | aig"}, "saved without window ids, width kept", repr(fa.load_state().get("saved")))
ok(fa.save_layout("a|b", "fa") == 2 and fa.save_layout("x", "") == 2, "a name with a separator or an empty layout refused")
f = Rec([[1], [2], [3]], apps={1: "google-chrome", 2: "fili-branch", 3: "fili-mail"})
rc = fa.apply(f, "@trav", record=False)
ok(rc == 0 and f.ws[1][:2] == [[3, 1], [2]], "@NAME (its start) applies the saved layout", repr(f.ws[1]))
ok(fa.apply(f, "@nope") == 1, "an unknown saved name is an error")
f = Rec([[1]], apps={1: "fili-mail"})
out = io.StringIO()
with contextlib.redirect_stdout(out):
    fa.cmd_state(f)
st = __import__("json").loads(out.getvalue())
ok(st["saved"] == [{"name": "Travail", "layout": "fa 60% / ch | aig"}] and st["windows"][0]["views"][0] == {"name": "new", "label": "New Message"}
   and next(a for a in st["apps"] if a["name"] == "Baladeur")["views"] == [{"name": "albums", "label": "Albums"}],
   "--state gives the saved layouts and the views of windows and applications", out.getvalue()[:300])
ok(fa.forget_layout("travail") == 0 and fa.load_state()["saved"] == {}, "a saved layout forgotten")
env = os.environ.pop("FILI_SHELL_DIRS", None)
os.environ["XDG_DATA_HOME"] = "/x/data"
ok(fa.shell_dirs() == ["/x/data/filigrane/shell", "/usr/share/filigrane/shell"], "a catalog of a build from source wins over the package", repr(fa.shell_dirs()))
if env is not None:
    os.environ["FILI_SHELL_DIRS"] = env

sys.exit(fail)
