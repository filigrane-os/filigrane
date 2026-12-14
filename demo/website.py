#!/usr/bin/env python3
"""Pictures and silent clips of the website, taken in the demo session while it runs off screen.

Usage: session.sh home; session.sh start --hidden; website.py [--stills|--clips] OUT [SCENE...]        (no SCENE: all of them)
OUT/<scene>.mp4 is a clip that loops (its end fades into its start), OUT/<scene>.png its first picture.
Every still is taken in dark and in light: OUT/<still>.png and <still>-light.png are the window alone, <still>-screen.png and
<still>-screen-light.png the whole screen (2560x1600).

A scene is a setup, then a list of (second, command). Commands run inside the session; an application is driven by its
`ctl`, as in scenario.py. The length of the clip is that of the last step.
"""
import os, pathlib, runpy, shutil, signal, subprocess, sys, time

HERE = pathlib.Path(__file__).resolve().parent
DEMO = pathlib.Path(os.environ.get("FILI_DEMO_DIR", pathlib.Path.home() / ".cache/filigrane-demo"))
N, D = "$HOME/Pictures/Northlight", "$HOME/Documents/Northlight"
FADE = .6
THEMES = ["filigrane", "luxe", "graphite", "contraste"]
SCREEN = "2560:1600:0:0"         # the nested compositor in the hidden screen, without the frame cage gives it
CROPS = {}                       # scene: the part of the screen that its clip shows, when it is not the whole of it
CALM = "fili-shell notification dismiss-all; fili-shell panel close; fili-ai hide"
ASIDE = "echo 'move 1279 799 10' | fili-demo-pointer 1280 800"
# Not for the website: the music of the film (a real artist), and the processes of the sandbox in Sismographe: its
# collector is paused (Sismographe would say that it does not run), and its invented week is written again without them
TIDY = """pkill -STOP -f 'fili-stats [r]un'; find ~/Music -ipath '*arbitrary*' -delete; sqlite3 ~/.config/tornade/library.db "pragma foreign_keys=on;
delete from tracks where title='arbitrary'; delete from albums where title='arbitrary'; delete from artists where name='sdacfn'\""""
CLOSE = "rm -rf ~/Exhibitions; fili-music ctl action quit; niri msg -j windows | jq -r '.[].id' | while read i; do niri msg action close-window --id $i; done; sleep 1.2"


class Inside:
    def send(self, cmd):                # does not wait for it
        subprocess.Popen([HERE / "session.sh", "run", f"( {cmd} ) > /dev/null 2>&1 &"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def wait(self, cmd):
        subprocess.run([HERE / "session.sh", "run", f"( {cmd} ) > /dev/null 2>&1"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def ctl(app, *actions, gap=.4):
    return f"; sleep {gap}; ".join(f"fili-{app} ctl action {a}" for a in actions)


def opened(app, arg="", wait=3):
    """The setup of a scene that shows one application, alone and as wide as the screen."""
    return f"{CALM}; {CLOSE}; niri msg output winit scale 2; {ASIDE}; (fili-{app} {arg} &); sleep {wait}; niri msg action maximize-column; sleep .6"


def typed(text, delay=45): return f"wtype -d {delay} '{text}'"


# name: (setup, steps). A step "still NAME" takes pictures of the focused window and of the screen, "screen NAME" of the screen only.
SCENES = {}
exec((HERE / "website-scenes.py").read_text())


def record(sh, name, steps, out):
    display = (DEMO / "display").read_text().strip(); raw = out / f"{name}.mkv"
    rec = subprocess.Popen(["wf-recorder", "-y", "-D", "-c", "libx264", "-p", "preset=ultrafast", "-p", "crf=12", "-r", "30", "-f", str(raw)],
                           env={**os.environ, "WAYLAND_DISPLAY": display}, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(1.5); begin = time.monotonic(); length = steps[-1][0]
    for t, cmd in steps:
        time.sleep(max(0, begin + t - time.monotonic())); sh.send(cmd)
    time.sleep(.3); rec.send_signal(signal.SIGINT); rec.wait()
    total = float(subprocess.check_output(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", raw]))
    start = max(0, total - length - .3)
    # libx264 gets the full range from wf-recorder (VA-API does not, see record.sh). The last FADE seconds fade into the first ones, so that the loop has no cut
    v = (f"[0:v]crop={CROPS.get(name, SCREEN)},setparams=range=pc:colorspace=smpte170m,scale=1600:-2:flags=lanczos:in_color_matrix=bt601:in_range=pc:out_color_matrix=bt709:out_range=tv,"
         f"format=yuv420p,setparams=range=tv:colorspace=bt709:color_primaries=bt709:color_trc=bt709,fps=30,split[a][b];"
         f"[a]trim=0:{FADE},setpts=PTS-STARTPTS[head];[b]trim={FADE},setpts=PTS-STARTPTS[body];[body][head]xfade=fade:duration={FADE}:offset={length - 2 * FADE}")
    subprocess.run(["ffmpeg", "-v", "error", "-nostdin", "-y", "-ss", f"{start:.3f}", "-t", f"{length}", "-i", raw, "-filter_complex", v, "-an",
                    "-c:v", "libx264", "-preset", "slow", "-crf", "25", "-movflags", "+faststart", out / f"{name}.mp4"], check=True)
    subprocess.run(["ffmpeg", "-v", "error", "-nostdin", "-y", "-i", out / f"{name}.mp4", "-frames:v", "1", out / f"{name}.png"], check=True)
    raw.unlink()


def pictures(sh, kind, name, out):
    for look, end in (("dark", ""), ("light", "-light")):
        if look == "light": sh.wait("fili-theme light; sleep 1.8")       # everything follows live, some windows after a moment
        if kind == "still": picture(sh, "window", name + end, out)
        picture(sh, "screen", name + ("-screen" if kind == "still" else "") + end, out)
    sh.wait("fili-theme dark; sleep 1.2")


def picture(sh, kind, name, out):
    sh.wait(f"rm -f /tmp/site.png; niri msg action screenshot-{kind} --path /tmp/site.png; for i in 1 2 3 4 5 6 7 8 9 10; do sleep .3; [ -s /tmp/site.png ] && break; done; sleep .5; cp /tmp/site.png $HOME/.site.png")
    shutil.move(DEMO / "home/.site.png", out / f"{name}.png")


def main():
    args = sys.argv[1:]; only = args.pop(0) if args[0] in ("--stills", "--clips") else ""
    out = pathlib.Path(args[0]).resolve(); out.mkdir(parents=True, exist_ok=True)
    Inside().wait(TIDY)
    runpy.run_path(str(HERE / "data/stats.py"))["build"](DEMO / "home", HERE.parent, None)
    runpy.run_path(str(HERE / "data/doctor.py"))["build"](DEMO / "home", HERE.parent, None)
    for name in args[1:] or SCENES:
        if only == "--stills" and not any(s[1].startswith(("still ", "screen ", "themes ")) for s in SCENES[name][1]): continue
        setup, steps = SCENES[name]; sh = Inside(); sh.wait(setup)
        stills = [s for s in steps if s[1].startswith(("still ", "screen ", "themes "))]
        for t, cmd in stills:           # stills come first or alone: (0, "still NAME COMMAND") plays COMMAND before
            kind, still, *after = cmd.split(" ", 2)
            if after: sh.wait(after[0])
            if kind == "themes":
                for t in THEMES:
                    sh.wait(f"fili-theme use {t}; sleep 1.5"); pictures(sh, "screen", f"{still}-{t}", out)
                sh.wait("fili-theme use filigrane; sleep 1")
            elif only != "--clips": pictures(sh, kind, still, out)
            print(still, flush=True)
        clip = [s for s in steps if s not in stills]
        if clip and only != "--stills": record(sh, name, clip, out); print(name, flush=True)


main()
