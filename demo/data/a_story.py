"""The invented world every application shares: people, the Northlight exhibition, dates relative to today; pictures and files."""
import datetime as dt, json, random, sys
from pathlib import Path
sys.dont_write_bytecode = True
import art

TODAY = dt.date.today()
OPENING = TODAY + dt.timedelta(days=3 + (4 - TODAY.weekday() - 3) % 7)      # a Friday, three days away or more
# id, name, mail, phone, organisation, birthday, portrait
PEOPLE = [
    ("noah", "Noah Bennett", "noah@northlight.example", "+44 20 7946 0101", "Northlight", "1988-02-11", ("#cbd6cf", "#f0c9a8", "#8a5a34", "#4a5d4e", False)),
    ("elin", "Elin Sorensen", "elin@fjordprint.example", "+47 21 55 01 12", "Fjord Print", "1984-06-30", ("#d8c3c0", "#f3d3bb", "#d9b26a", "#7a3f45", True)),
    ("priya", "Priya Raman", "priya@northlight.example", "+44 20 7946 0117", "Northlight", "1991-11-02", ("#e2cda0", "#b87f56", "#211a1c", "#2f5d62", True)),
    ("tom", "Tom Okafor", "tom@harbourfilms.example", "+44 20 7946 0144", "Harbour Films", "1986-09-18", ("#b9c9d8", "#7d5236", "#1b1614", "#c8793f", False)),
    ("ines", "Ines Duarte", "ines@saltmuseum.example", "+351 21 555 0188", "Salt Museum", "1979-04-07", ("#cfc7dc", "#dba987", "#4a2c25", "#52477a", True)),
    ("marc", "Marc Lefort", "marc@lefort.example", "+33 1 99 00 12 34", "Lefort Carpentry", "1975-01-25", ("#d5d3c4", "#e9bd98", "#6d675f", "#3d4f66", False)),
    ("sana", "Sana Haddad", "sana@coastreview.example", "+44 20 7946 0162", "The Coast Review", "1993-08-14", ("#e6c5b0", "#d09c74", "#2c1d1b", "#8b3a3a", True)),
    ("leo", "Leo Moreau", "leo@moreau.example", "+33 1 99 00 56 78", "", "1995-12-" + f"{min(28, TODAY.day + 3):02d}", ("#c4d8d6", "#efc8a6", "#3f2a1e", "#b4473c", False)),
]
BY = {p[0]: p for p in PEOPLE}


def build(home, root, IN):
    docs, pics, demo = home / "Documents", home / "Pictures", home / ".local/share/demo"
    for p in PEOPLE:
        art.render(art.face(p[0], *p[6]), demo / "faces" / f"{p[0]}.png")
    names = [("Dusk at Skerry Point", "dusk", 3), ("First light", "dawn", 4), ("Keeper's night", "night", 5), ("Before the storm", "storm", 6),
             ("Golden hour", "gold", 7), ("Noon over the bay", "noon", 8), ("Winter dusk", "dusk", 21), ("Quiet water", "dawn", 22),
             ("Northern stars", "night", 23), ("The long swell", "noon", 24)]
    for n, pal, seed in names:
        art.render(art.landscape(pal, seed, tower=(.3, .5, .68, .76)[seed % 4]), pics / "Northlight" / f"{n}.jpg")
    for i, (n, pal, seed) in enumerate(names[:4]):
        art.render(art.landscape(pal, seed + 40, tower=None), pics / "Scouting" / f"Scouting {i + 1}.jpg", 1600)

    pal = ("#1f2a44", "#e9b872", "#f7f3ea")
    W, H = 595, 842
    def scene(p, s, h=430): return f'<svg width="{W}" height="{h}" viewBox="0 0 2400 1500" preserveAspectRatio="xMidYMid slice">{art.landscape(p, s)[2]}</svg>'
    def para(x, y, lines, size=12.5, fill="#333"): return "".join(f'<text x="{x}" y="{y + i * size * 1.55:.1f}" font-size="{size}" fill="{fill}">{l}</text>' for i, l in enumerate(lines))
    cover = (W, H, f'<rect width="{W}" height="{H}" fill="{pal[0]}"/>{scene("dusk", 3, 520)}<text x="48" y="610" font-size="58" font-weight="600" fill="{pal[2]}">Northlight</text>'
             f'<text x="50" y="646" font-size="20" fill="{pal[1]}">Ten lighthouses, one winter of light</text>'
             + para(50, 742, [f"{OPENING:%A} {OPENING.day} {OPENING:%B %Y}, 18:30", "Harbour Hall, Quay 3"], 15, pal[2]))
    text = ["For one winter, we followed the last kept lighthouses of the", "northern coast. Ten prints tell what we found there: the weather,", "the silence, and the people who still climb the stairs at dusk.", "",
            "The prints were made on cotton paper by Fjord Print, in an", "edition of twelve. The frames are local ash, by Marc Lefort."]
    two = (W, H, f'<rect width="{W}" height="{H}" fill="#fbf8f1"/><text x="48" y="90" font-size="32" font-weight="600" fill="{pal[0]}">The exhibition</text>' + para(48, 130, text, 14)
           + f'<g transform="translate(48 320)"><svg width="499" height="312" viewBox="0 0 2400 1500">{art.landscape("dawn", 4)[2]}</svg></g>' + para(48, 660, ["First light, print no. 2, 60 x 40 cm"], 11, "#777"))
    rows = "".join(f'<rect x="48" y="{130 + i * 52}" width="499" height="1" fill="#d8d0bf"/><text x="48" y="{162 + i * 52}" font-size="15" fill="{pal[0]}">{i + 1}. {n[0]}</text><text x="547" y="{162 + i * 52}" font-size="13" text-anchor="end" fill="#777">60 x 40 cm</text>' for i, n in enumerate(names))
    three = (W, H, f'<rect width="{W}" height="{H}" fill="#fbf8f1"/><text x="48" y="90" font-size="32" font-weight="600" fill="{pal[0]}">List of prints</text>{rows}')
    art.pdf([cover, two, three], docs / "Northlight" / "Northlight brochure.pdf")
    plan = f'<rect width="842" height="595" fill="#fff"/><g fill="none" stroke="{pal[0]}" stroke-width="5"><path d="M80 90 H760 V500 H470 M380 500 H80 Z M420 90 V300"/></g>' + "".join(
        f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="{pal[1]}"/>' for x, y, w, h in [(120, 98, 70, 8), (220, 98, 70, 8), (320, 98, 70, 8), (470, 98, 70, 8), (570, 98, 70, 8), (670, 98, 70, 8), (88, 180, 8, 70), (88, 320, 8, 70), (744, 180, 8, 70), (744, 320, 8, 70)]) + f'<text x="80" y="60" font-size="26" font-weight="600" fill="{pal[0]}">Harbour Hall, hanging plan</text>'
    art.pdf([(842, 595, plan)], docs / "Northlight" / "Hanging plan.pdf")
    rnd = random.Random(4)
    (docs / "Northlight" / "Budget.csv").write_text("Item,Supplier,Quantity,Unit price,Total,Status\n" + "".join(
        f"{i},{s},{q},{u:.2f},{q * u:.2f},{st}\n" for i, s, q, u, st in [("Cotton prints 60 x 40", "Fjord Print", 10, 85, "Paid"), ("Ash frames", "Lefort Carpentry", 10, 64, "Paid"),
        ("Spotlights", "Harbour Hall", 14, 12, "Booked"), ("Posters A2", "Fjord Print", 60, 4.2, "To approve"), ("Invitations", "Fjord Print", 120, .9, "Paid"), ("Short film", "Harbour Films", 1, 900, "Paid"), ("Drinks", "Harbour Cafe", 64, 6.5, "Booked"), ("Transport", "Quay Movers", 1, 180, "Booked")]))
    (docs / "Northlight" / "Press release.md").write_text(f"# Northlight\n\nTen lighthouses, one winter of light. Opening on {OPENING:%A} {OPENING.day} {OPENING:%B}, 18:30, Harbour Hall.\n")
    (docs / "Northlight" / "Guest list.csv").write_text("Name,Organisation,Seats\n" + "".join(f"{p[1]},{p[4] or 'Family'},{rnd.randint(1, 3)}\n" for p in PEOPLE))
    for d, fs in {"Contracts": ["Harbour Hall.md", "Fjord Print.md"], "Press": ["Coast Review interview.md"], "Invoices": ["Fjord Print 0412.md", "Lefort 0088.md"]}.items():
        for f in fs:
            p = docs / d / f; p.parent.mkdir(parents=True, exist_ok=True); p.write_text(f"# {f[:-3]}\n\nNorthlight, {TODAY.year}.\n")
    for d in ("Downloads", "Projects", "Music", "Videos", "Desktop", "Recordings"): (home / d).mkdir(exist_ok=True)
    art.film(home / "Videos" / "Northlight - short film.mp4", "dusk", 3)
    (home / "Videos" / "Northlight - short film.srt").write_text("1\n00:00:01,000 --> 00:00:05,500\nFor one winter, we followed the light.\n\n2\n00:00:06,500 --> 00:00:12,500\nEvery evening, someone still climbs the stairs.\n")
    (home / ".config/gtk-3.0").mkdir(parents=True, exist_ok=True)
    (home / ".config/user-dirs.dirs").write_text("".join(f'XDG_{k}_DIR="$HOME/{v}"\n' for k, v in dict(DOCUMENTS="Documents", PICTURES="Pictures", MUSIC="Music", VIDEOS="Videos", DOWNLOAD="Downloads", DESKTOP="Desktop").items()))
