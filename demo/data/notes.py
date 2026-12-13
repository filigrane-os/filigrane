"""Carnet: a small vault."""
import datetime as dt
from data.a_story import TODAY, OPENING

def build(home, root, IN):
    v = home / "Notes"
    def w(p, t): f = v / p; f.parent.mkdir(parents=True, exist_ok=True); f.write_text(t)
    (v / "Northlight/pictures").mkdir(parents=True); src = home / "Pictures/Northlight/First light.jpg"; (v / "Northlight/pictures/First light.jpg").write_bytes(src.read_bytes())
    w("Northlight/Northlight.md", f"""---
status: In progress
due: {OPENING}
owner: Camille
tags: [exhibition, light]
---
# Northlight

Ten lighthouses, one winter of light. Opening on **{OPENING:%A} {OPENING.day} {OPENING:%B}** at Harbour Hall.

![[First light.jpg]]

> [!tip] The idea in one line
> Show the light, not the towers.

## Before the opening

- [x] Choose the ten prints
- [x] Order the ash frames from [[Marc Lefort]]
- [x] Book Harbour Hall
- [ ] Approve the poster with [[Elin Sorensen]]
- [ ] Hang the prints
- [ ] Test the sound with the short film

## Rooms

| Room | Prints | Light |
|---|---|---|
| Entrance | 1 to 3 | Warm, 2700 K |
| Long wall | 4 to 8 | Warm, 2700 K |
| Film corner | 9 and 10 | Dark |

## Next

Lisbon in the spring, see [[Lisbon]]. #exhibition
""")
    for n, s, d, o in [("Poster", "To approve", 0, "Elin"), ("Frames", "Done", -3, "Marc"), ("Short film", "Done", -1, "Tom"), ("Captions", "Done", -2, "Priya"), ("Lighting", "In progress", 3, "Noah"), ("Invitations", "Done", -9, "Camille"), ("Press", "In progress", 2, "Sana"), ("Lisbon", "Idea", 30, "Ines")]:
        w(f"Northlight/Tasks/{n}.md", f"---\nstatus: {s}\ndue: {TODAY + dt.timedelta(days=d)}\nowner: {o}\ntags: [task]\n---\n# {n}\n\nPart of [[Northlight]], with {o}.\n")
    w("Northlight/Tasks.base", "filters:\n  and:\n    - file.inFolder(\"Northlight/Tasks\")\nviews:\n  - type: table\n    name: Tasks\n    order:\n      - file.name\n      - status\n      - due\n      - owner\n")
    w("People/Elin Sorensen.md", "# Elin Sorensen\n\nFjord Print. Cotton paper, deep blues, and a lot of patience. Works on [[Northlight]].\n"); w("People/Marc Lefort.md", "# Marc Lefort\n\nCarpenter. The ash frames of [[Northlight]].\n")
    w("Ideas/Sounds of the coast.md", "# Sounds of the coast\n\nRecord the foghorn, the stairs, the wind in the lantern room. #idea\n"); w("Ideas/Next winter.md", "# Next winter\n\n- Harbours at night\n- The people of the ferries\n\n#idea\n")
    w("Recipes/Cinnamon buns.md", "# Cinnamon buns\n\n- [ ] Flour, 500 g\n- [ ] Milk, 250 ml\n- [ ] Cinnamon, a lot\n\n> Let them rest for an hour.\n"); w("Reading list.md", "# Reading list\n\n1. A history of sea marks\n2. Letters from the lantern room\n3. The colour of fog\n")
    w(f"Daily/{TODAY}.md", f"# {TODAY}\n\n- [x] Coffee with Noah\n- [ ] Poster proofs at 14:00\n- [ ] Sound test at 18:00\n\nThe blue of the poster is right at last. [[Northlight]]\n")
    w("Templates/Daily.md", "# {{date}}\n\n- [ ] \n")
