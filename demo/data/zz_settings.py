"""State of the tools: wallpaper, recordings, Lia's sessions."""
import json, math, shutil, struct, subprocess, time
import art

def build(home, root, IN):
    rec = home / "Recordings"; (home / ".config/filigrane").mkdir(parents=True, exist_ok=True)
    (home / ".config/filigrane/fili-recorder.toml").write_text(f'dir = "{IN}/Recordings"\n')
    for i, (n, sec) in enumerate([("Interview Henrik Dahl", 184), ("Foghorn at Skerry Point", 42), ("Meeting Northlight crew", 1260), ("Wind in the lantern room (input)", 96)]):
        # Noise shaped as speech: the waveform is what shows, the film never plays it
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-t", str(sec), "-i", f"anoisesrc=c=brown:r=24000:a=0.5:seed={i + 1}", "-af",
                        f"volume='0.15+0.8*abs(sin(t*{.9 + i * .3})*sin(t*{.23 + i * .1}))':eval=frame", "-c:a", "libopus", "-b:a", "32k", str(rec / f"{n}.opus")], check=True)
    st = home / ".local/state/filigrane"; (st / "chat").mkdir(parents=True, exist_ok=True); now = int(time.time())
    (st / "fili-recorder.toml").write_text('input = "none"\noutput = "default"\nscreen = "none"\n')
    conf = home / ".config/filigrane"
    # Lia works in the copy of the repository mounted in the session; no "Screenshot captured" during the rehearsals
    (conf / "ai.env").write_text(f"FILIGRANE_DIR={IN}/.filigrane\n")
    (conf / "notifications.toml").write_text('[sound]\ndefault = "filigrane"\n\n[apps."niri"]\nenabled = false\n')
    # The bar keeps the same width under every menu: the icons the film clicks on do not move (bar.json)
    bar = conf / "fili-bar.toml"
    if bar.is_symlink(): bar.unlink()
    bar.write_text('[modules.resources]\nenabled = false\n[modules.keyboard]\nenabled = false\n[modules.display]\nenabled = false\n'
                   '[modules.clock]\nworld = ["America/New_York=New York", "Europe/Lisbon=Lisbon", "Asia/Tokyo=Tokyo"]\n')
