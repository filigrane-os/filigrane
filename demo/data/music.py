"""Baladeur: the film's music (Bensound, read from the user's Downloads, never committed) and a silent library of invented records."""
import os, subprocess
from pathlib import Path
import art

ALBUMS = [("Harbour Lights", "The Low Tides", "Indie", "arcs", "#1f2a44", "#e9b872", "#fff", ["Harbour Lights", "Low Water", "Nine Knots", "Ferry Home"]),
    ("Signal Red", "Ada Voss", "Electronic", "sun", "#f1e4d0", "#c8553d", "#2b2b2b", ["Signal Red", "Relay", "Night Shift", "Afterglow"]),
    ("Keeper's Waltz", "Northern Choir", "Classical", "waves", "#0f3d3e", "#e2dcc8", "#e2dcc8", ["Keeper's Waltz", "Lantern Room", "Fog"]),
    ("Paper Cities", "Mei and the Maps", "Indie", "blocks", "#e8b4a0", "#4a3f6b", "#2a2340", ["Paper Cities", "Fold Here", "Small Streets"]),
    ("Slow Orbit", "Kaito Lane", "Ambient", "grid", "#23202b", "#b9a7e0", "#fff", ["Slow Orbit", "Perigee", "Long Exposure"]),
    ("Copper Wire", "The Radio Hours", "Jazz", "bars", "#b5562f", "#f7e3c0", "#fff6e6", ["Copper Wire", "Blue Valve", "Last Broadcast"]),
    ("Salt and Cedar", "Ines Alma", "Folk", "waves", "#dfe3d6", "#54735f", "#2c3d33", ["Salt and Cedar", "The Orchard Gate", "Stone Boats"]),
    ("Glass Weather", "Polar Days", "Electronic", "arcs", "#dcebf0", "#3b7c98", "#1d3f4e", ["Glass Weather", "Cold Front", "Clear Spell"])]

def build(home, root, IN):
    src = Path(os.environ.get("FILI_DEMO_MUSIC", Path.home() / "Downloads/bensound-playtowin.mp3")); tmp = home / ".local/share/demo/covers"; procs = []
    art.render(art.cover("sun", "#16213a", "#f2b544", "#fff", "Play to Win", "Bensound"), tmp / "0.jpg")
    jobs = [(src, tmp / "0.jpg", home / "Music/Bensound/Play to Win.mp3", dict(title="Play to Win", artist="Bensound", album="Play to Win", genre="Electronic", track="1", date="2024"), None)]
    for i, (album, artist, genre, kind, a, b, ink, tracks) in enumerate(ALBUMS, 1):
        art.render(art.cover(kind, a, b, ink, album, artist), tmp / f"{i}.jpg")
        for n, t in enumerate(tracks, 1):
            jobs.append((None, tmp / f"{i}.jpg", home / "Music" / artist / album / f"{n:02d} {t}.mp3", dict(title=t, artist=artist, album=album, genre=genre, track=str(n), date=str(2016 + i)), 150 + (i * 37 + n * 53) % 140))
    for s, cov, out, tags, length in jobs:
        out.parent.mkdir(parents=True, exist_ok=True)
        inp = ["-i", str(s)] if s else ["-f", "lavfi", "-t", str(length), "-i", "anullsrc=r=44100:cl=stereo"]
        code = ["-c:a", "copy"] if s else ["-c:a", "libmp3lame", "-b:a", "64k"]
        subprocess.run(["ffmpeg", "-v", "error", "-y", *inp, "-i", str(cov), "-map", "0:a", "-map", "1:v", *code, "-c:v", "copy", "-id3v2_version", "3", "-map_metadata", "-1", "-disposition:v", "attached_pic", *sum((["-metadata", f"{k}={v}"] for k, v in tags.items()), []), str(out)], check=True)
    # setup.sh runs this once the library has been read: each record gets its cover
    sql = [("Play to Win", 0)] + [(a[0], i) for i, a in enumerate(ALBUMS, 1)]
    (home / ".local/share/demo/covers.sql").write_text("".join("UPDATE albums SET artwork_path='%s/.local/share/demo/covers/%d.jpg' WHERE title='%s';\n" % (IN, i, t.replace("'", "''")) for t, i in sql))
