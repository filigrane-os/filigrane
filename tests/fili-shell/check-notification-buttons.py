"""Notification action buttons must stay inside the bubble and stay readable: one row at their natural width when they
fit, else two columns of equal buttons, else one column (Douane's four answers in French do not fit on one row of a
360 px bubble); a label is elided only past the width of the bubble."""
import re, sys

root = sys.argv[1] if len(sys.argv) > 1 else "."
src = open(f"{root}/dotfiles/config/quickshell/FiliNotification.qml").read()
bad = []
if not re.search(r"Grid \{\s*id: btnRow", src):
    bad.append("the action buttons are not in a grid that can wrap")
if not re.search(r"readonly property real full: card\.width", src):
    bad.append("the action grid is not bounded by the card width")
if not re.search(r"columns: oneRow \? .*: 2 \* widest \+ spacing <= full \? 2 : 1", src):
    bad.append("the action grid does not fall back to two columns, then one")
if not re.search(r"width: btnRow\.oneRow \? naturalWidth : btnRow\.cell", src):
    bad.append("wrapped action buttons do not share the width")
if not re.search(r"btns\.length > 0 \? btnRow\.height", src):
    bad.append("the bubble height does not follow the rows of buttons")
if not re.search(r"id: label.*?elide: Text\.ElideRight", src, re.S):
    bad.append("the action button label is not elided")
if bad:
    print("not ok - notification buttons can overflow or be cut:")
    print("\n".join(bad))
    sys.exit(1)
print("ok - notification buttons fit the bubble, wrapping before they shrink")
