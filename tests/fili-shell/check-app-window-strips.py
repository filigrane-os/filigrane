#!/usr/bin/env python3
"""bare_views of check-app-window.py: a vertical view needs KineticScroll, a horizontal strip does not."""
import importlib.util
import pathlib
import sys

here = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("check_app_window", here / "check-app-window.py")
mod = importlib.util.module_from_spec(spec)
sys.argv = [sys.argv[0]]
spec.loader.exec_module(mod)

cases = {
    "Flickable {\n    contentHeight: col.height\n}\n": [(1, "Flickable")],
    "Flickable {\n    contentWidth: row.width\n}\n": [],
    "Flickable {\n    flickableDirection: Flickable.HorizontalFlick\n    contentHeight: 10\n}\n": [],
    "Flickable {\n    contentWidth: w\n    contentHeight: h\n}\n": [(1, "Flickable")],
    "ListView {\n    orientation: ListView.Horizontal\n}\n": [],
    "ListView {\n    model: 3\n}\n": [(1, "ListView")],
}
failed = 0
for text, want in cases.items():
    got = mod.bare_views(text)
    if got != want:
        failed += 1
        print(f"not ok - bare_views: {text!r}: got {got}, want {want}")
print("ok - app window: horizontal strips need no scroll bar" if not failed else "")
sys.exit(1 if failed else 0)
