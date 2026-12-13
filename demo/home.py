#!/usr/bin/env python3
"""Builds the home of the demo session: links to the distribution, settings, then the invented data of every application.

Usage: home.py DEMO_DIR REPOSITORY [PART...]   (session.sh home). PART: only these data modules (mail, notes...).
"""
import importlib.util, os, re, shutil, subprocess, sys
from pathlib import Path

demo, root = Path(sys.argv[1]), Path(sys.argv[2])
home = demo / "home"
IN = "/home/camille"            # where the sandbox mounts it
REPO = IN + "/.filigrane"       # where the sandbox mounts the repository


def link(src, dst):
    dst = home / dst
    dst.parent.mkdir(parents=True, exist_ok=True)
    if dst.is_symlink() or dst.exists():
        dst.unlink()
    dst.symlink_to(src)


def write(path, text, mode=None):
    p = home / path
    p.parent.mkdir(parents=True, exist_ok=True)
    if p.is_symlink():
        p.unlink()
    p.write_text(text)
    if mode:
        p.chmod(mode)


def base():
    dot = root / "dotfiles"
    for part, dest in (("home", ""), ("config", ".config")):
        for f in sorted((dot / part).rglob("*")):
            if f.is_file() and "__pycache__" not in f.parts and "/.claude/" not in str(f) and "/.codex/" not in str(f):
                rel = f.relative_to(dot / part)
                link(f"{REPO}/dotfiles/{part}/{rel}", Path(dest) / rel)
    # Files the tools of the session write: copies, not links to the (read-only) repository
    for f in (dot / "config/filigrane").glob("*.toml"):
        write(f".config/filigrane/{f.name}", f.read_text())
    # Only what git knows: on a real machine ~/.local/share/filigrane is brand/, with the calendar and the contacts of the user
    tracked = subprocess.run(["git", "-C", str(root), "ls-files", "brand"], capture_output=True, text=True, check=True).stdout
    for f in {line.split("/")[1] for line in tracked.splitlines()} - {"themes"}:
        link(f"{REPO}/brand/{f}", f".local/share/filigrane/{f}")
    link(f"{REPO}/themes", ".local/share/filigrane/themes")
    # The fili-bar modules, menus and briefs of the applications, as `fili-bar link-system` does
    for m in Path("/usr/share/filigrane/shell/fili-bar").iterdir():
        for f in m.rglob("*"):
            if f.is_file():
                link(str(f), f".config/quickshell/bar/modules/{m.name}/{f.relative_to(m)}")
    # niri: the distribution's config without what belongs to the real machine (daemons, lid, sound)
    kdl = (dot / "config/niri/config.kdl").read_text()
    kdl = re.sub(r"^spawn-(sh-)?at-startup .*$", "", kdl, flags=re.M)
    kdl = re.sub(r"^switch-events \{.*?^\}", "", kdl, flags=re.M | re.S)
    kdl = re.sub(r"^\s*dbus-interfaces-in-non-session-instances.*$", "", kdl, flags=re.M)
    write(".config/niri/config.kdl", kdl)
    write(".config/niri/local.kdl", (root / "demo/niri.kdl").read_text())
    # Stand-ins for the hardware the sandbox has not (Wi-Fi...): in front of the real tools
    for f in (root / "demo/bin").iterdir():
        dst = home / ".local/bin" / f.name
        if dst.is_symlink() or dst.exists():
            dst.unlink()
        shutil.copy2(f, dst)
        dst.chmod(0o755)
    tool = demo / "target/release/fili-demo-pointer"
    if tool.exists():
        shutil.copy2(tool, home / ".local/bin/fili-demo-pointer")
    write(".hushlogin", "")


def main():
    only = sys.argv[3:]
    if not only:
        shutil.rmtree(home, ignore_errors=True)
        home.mkdir(parents=True)
        base()
    sys.dont_write_bytecode = True
    sys.path.insert(0, str(root / "demo"))
    for f in sorted((root / "demo/data").glob("*.py")):
        if only and f.stem not in only:
            continue
        spec = importlib.util.spec_from_file_location("demo_" + f.stem, f)
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        mod.build(home, root, IN)
        print("data:", f.stem)


main()
