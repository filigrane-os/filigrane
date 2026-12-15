"""Synoptique: the sound of an invented computer, broken (the headphones are gone, the music still plays to them) then repaired."""
import json


def action(label, verb="", fixes=""):
    return {"verb": verb, "args": [], "label": label, "label_template": label, "label_args": [], "interrupts": "", "root": False, "command": "",
            "fixes": fixes, "blocked": "", "blocked_template": "", "blocked_args": []}


def node(id, column, title, subtitle, icon, state="ok", word="", actions=()):
    return {"id": id, "column": column, "title": title, "subtitle": subtitle, "state": state, "word": word, "icon": icon, "details": [], "actions": list(actions)}


def edge(a, b, state="ok", word=""):
    return {"from": a, "to": b, "state": state, "word": word}


def report(broken):
    fault = "link-nothing:60"
    send = action("Send Baladeur to Laptop Speakers", "move-stream", fault)
    nodes = [
        node("node:61", "apps", "Cinema", "paused", "grid", "idle"),
        node("node:60", "apps", "Baladeur", "" if broken else "playing", "grid", "error" if broken else "ok", "no output" if broken else "", [send] if broken else []),
        node("routing:default", "routing", "Default output", "Laptop Speakers", "branch"),
        node("node:70", "effects", "Laptop Speakers", "sound effects", "sliders-horizontal"),
        node("hidden:s", "outputs", "Speakers", "behind its effects", "speaker"),
        node("node:81", "outputs", "Screen", "", "monitor", "idle"),
        node("card:1", "cards", "Laptop Audio", "built in", "cpu"), node("card:2", "cards", "Screen Audio", "HDMI", "cpu"),
        node("route:1", "devices", "Speakers", "", "speaker"), node("route:2", "devices", "Screen", "", "monitor")]
    edges = [edge("node:61", "node:70", "idle"), edge("routing:default", "node:70"), edge("node:70", "hidden:s"), edge("hidden:s", "card:1"),
             edge("card:1", "route:1"), edge("node:81", "card:2", "idle"), edge("card:2", "route:2", "idle")]
    if broken:
        nodes.append(node("ghost:h", "outputs", "Headphones", "", "headphones", "error", "gone")); edges.append(edge("node:60", "ghost:h", "error"))
    else:
        edges.append(edge("node:60", "node:70"))
    template = "%1 plays to an output that no longer exists (%2)."
    columns = lambda *c: [{"id": i, "title": t} for i, t in c]
    return {
        "diagram": {"domain": "sound", "columns": columns(("apps", "Applications"), ("routing", "Routing"), ("effects", "Effects"), ("outputs", "Outputs"), ("cards", "Cards"), ("devices", "Devices")),
                    "nodes": nodes, "edges": edges,
                    "services": [{"name": n, "state": "ok", "word": "running", "pid": 400 + i, "actions": []} for i, n in enumerate(["pipewire", "wireplumber", "pipewire-pulse"])]},
        "inputs": {"domain": "sound", "columns": columns(("apps", "Applications"), ("inputs", "Inputs"), ("cards", "Cards")),
                   "nodes": [node("node:90", "inputs", "Internal Microphone", "default input", "mic"), node("card:1", "cards", "Laptop Audio", "", "cpu")],
                   "edges": [edge("node:90", "card:1")], "services": []},
        "findings": [{"id": fault, "kind": "link-nothing", "state": "error", "node": "node:60", "template": template, "args": ["Baladeur", "Headphones"],
                      "text": "Baladeur plays to an output that no longer exists (Headphones).", "action": send}] if broken else []}


def build(home, root, inside):
    out = home / ".local/share/demo"; out.mkdir(parents=True, exist_ok=True)
    for name, broken in (("sound-broken", True), ("sound-repaired", False)):
        (out / f"{name}.json").write_text(json.dumps(report(broken)))
    # The Wi-Fi (names not found) and the Bluetooth (headphones and keyboard), made by the diagnosis of fili-doctor-core from invented readings
    for name in ("wifi-broken", "bluetooth"):
        (out / f"{name}.json").write_text((root / "demo/data/doctor" / f"{name}.json").read_text())
