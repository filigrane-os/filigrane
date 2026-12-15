# The scenes of website.py: name -> (setup, steps). Read by it, with its helpers (opened, ctl, typed).
SCENES["casier"] = (opened("file", f'"{N}"') + "; " + ctl("file", "view-icons"), [
    (0, "still casier-icons"),
    (1, f"fili-file ctl reveal \"{N}/Golden hour.jpg\""), (1.8, ctl("file", "quick-look")), (4, "wtype -k space"),
    (4.8, ctl("file", "split-right")), (5.4, f"fili-file ctl goto \"{D}\""), (5.8, ctl("file", "view-list")),
    (8, ctl("file", "close-pane")), (8.4, ctl("file", "view-columns")), (10.4, ctl("file", "view-icons")), (12, "true")])
# A folder worth measuring: files without content, gone after the picture
YEARS = "; ".join(f"mkdir -p ~/Exhibitions/{d!r}; fallocate -l {s // 10}M ~/Exhibitions/{d!r}/{f!r}" for d, f, s in [
    ("Northlight", "Opening night.mov", 2900), ("Northlight", "Sea room, take 3.wav", 1300), ("Northlight", "Prints.zip", 900), ("Northlight", "Wall panorama.tif", 1100),
    ("Harbour 2025", "Documentary.mp4", 2100), ("Harbour 2025", "Photographs.zip", 1500), ("Harbour 2025", "Catalogue.pdf", 420), ("Harbour 2025", "Interviews.flac", 760),
    ("Tides 2024", "Film.mkv", 1700), ("Tides 2024", "Scans.tif", 640), ("Tides 2024", "Catalogue.pdf", 310), ("Website", "site.tar.zst", 380)])
SCENES["casier-more"] = (opened("file", f'"{N}"') + "; " + ctl("file", "view-columns"), [
    (0, f'still casier-columns fili-file ctl reveal "{N}/Golden hour.jpg"; sleep 1.5'),
    (0, "still casier-quicklook " + ctl("file", "view-icons", "quick-look") + "; sleep 1.5"),
    (0, "still casier-panes wtype -k space; sleep .6; " + ctl("file", "split-right") + f'; sleep .6; fili-file ctl goto "{D}"; sleep .5; ' + ctl("file", "view-list") + "; sleep 1"),
    (0, 'still casier-disk ' + ctl("file", "close-pane") + '; sleep .5; ' + YEARS + '; fili-file ctl goto "$HOME/Exhibitions"; sleep .5; ' + ctl("file", "disk-usage") + "; sleep 3")])
SCENES["archiveur"] = (opened("file", f'"{N}"') + "; " + ctl("file", "view-icons", "select-all", "compress") + "; sleep 1.5", [(0, "still archiveur-compress")])
SCENES["facteur"] = (opened("mail", wait=5), [
    (0, "still facteur-inbox " + ctl("mail", "next-message") + "; sleep 1.5"),
    (1, ctl("mail", "next-message")), (3, ctl("mail", "next-message")), (5, ctl("mail", "reply")),
    (6.6, typed("Perfect, see you on Friday.", 60)), (10, "true")])
SCENES["facteur-filters"] = (opened("mail", wait=5) + "; " + ctl("mail", "filters") + "; sleep 1.5", [(0, "still facteur-filters")])
SCENES["facteur-write"] = (opened("mail", wait=5) + "; " + ctl("mail", "next-message", "reply") + "; sleep 1.5", [
    (0, "still facteur-reply " + typed("Perfect, see you on Friday.", 20) + "; sleep 1")])
SHELLS = """printf '%s\\n' 'git log --graph --oneline --all --color | head -24' 'make check' 'htop' > ~/.local/share/demo/shells; """
SCENES["aeroport"] = (SHELLS + opened("term"), [
    (.8, ctl("term", "split-right")), (2.8, ctl("term", "split-down")), (6, ctl("term", "zoom-pane")), (8, ctl("term", "zoom-pane")), (10, "true")])
SCENES["aeroport-more"] = (SHELLS + opened("term") + "; " + ctl("term", "split-right") + "; sleep 1.5; " + ctl("term", "split-down") + "; sleep 3", [(0, "still aeroport-panes")])
SCENES["aeroport-herdr"] = ("bash ~/.local/share/demo/herdr.sh; " + opened("term") + "; fili-term mode herdr; sleep 5; "
    # The shell the window opened with is the tab before herdr's ones
    + ctl("term", "previous-tab", "close-tab", gap=.5) + "; sleep 1.5; fili-shell notification dismiss-all; sleep 1", [(0, "still aeroport-herdr")])
SCENES["conversations"] = (opened("im", wait=5), [
    (0, "still conversations-chat " + ctl("im", "next-conversation") + "; sleep 1"),
    (1, ctl("im", "next-conversation")), (3, ctl("im", "previous-conversation")),
    (4.6, """echo '{"chat":"studio","sender":"noah","text":"The lights are up in the second room. Come and see!"}' > ~/.local/share/demo/incoming-whatsapp"""),
    (8.5, "fili-shell notification dismiss-all"), (9.5, "true")])
SCENES["agenda"] = (opened("cal"), [
    (0, "still agenda-week"), (1.6, ctl("cal", "view-month")), (3.8, ctl("cal", "view-year")), (6, ctl("cal", "view-day")), (8, ctl("cal", "view-week")), (9.6, "true")])
SCENES["agenda-add"] = (opened("cal") + "; " + ctl("cal", "quick-add"), [
    (.8, typed("friday 10:00 Last walk through the rooms", 70)), (6, "true")])
SCENES["agenda-month"] = (opened("cal"), [(0, "still agenda-month " + ctl("cal", "view-month") + "; sleep 1"),
    (0, "still agenda-entry " + ctl("cal", "view-week", "quick-add") + "; " + typed("friday 10:00 Last walk through the rooms", 20) + "; sleep 1")])
SCENES["rolodex"] = (opened("contact"), [
    (0, "still rolodex-card " + ctl("contact", "next-person", "next-person") + "; sleep 1")] +
    [(1 + 1.5 * i, ctl("contact", "next-person")) for i in range(5)] + [(9, "true")])
SCENES["rolodex-more"] = (opened("contact"), [
    (0, "still rolodex-edit " + ctl("contact", "show-everyone", "next-person", "next-person", "edit-person") + "; sleep 1")])
SCENES["carnet"] = (opened("notes") + '; fili-notes ctl open "$HOME/Notes/Ideas/Sounds of the coast.md"; sleep 1', [
    (.8, ctl("notes", "new-note")), (1.8, typed("Opening night", 70)), (3.4, "wtype -k Return"), (3.7, typed("# Who does what", 60)), (5, "wtype -k Return"),
    (5.3, typed("[] Noah: lights at 17:00", 55)), (7, "wtype -k Return"), (7.3, typed("Priya: **guest list**", 55)), (9, "wtype -k Return"), (10.5, "true")])
SCENES["carnet-more"] = (opened("notes") + '; fili-notes ctl open "$HOME/Notes/Northlight/Northlight.md"; sleep 1.5', [
    (0, "still carnet-note"), (0, f'still carnet-view (echo "move 82 551 10"; echo click; sleep .3) | fili-demo-pointer 1280 800; {ASIDE}; sleep 1.5'),
    (0, 'still carnet-source fili-notes ctl open "$HOME/Notes/Northlight/Northlight.md"; sleep 1; ' + ctl("notes", "toggle-source") + "; sleep 1")])
BROCHURE = f'fili-preview ctl open "{D}/Northlight brochure.pdf"'
SCENES["epreuve"] = (opened("preview", f'"{D}/Northlight brochure.pdf"', 5), [
    (0, "still epreuve-pdf"), (1.2, ctl("preview", "next-page")), (2.8, ctl("preview", "next-page")), (4.4, f'fili-preview ctl open "{N}/Golden hour.jpg"'),
    (5.4, ctl("preview", "inspector")), (7.4, ctl("preview", "inspector")), (8, BROCHURE + "; " + ctl("preview", "first-page")), (12.5, "true")])
SCENES["epreuve-markup"] = (opened("preview", f'"{D}/Northlight brochure.pdf"', 5), [(0, "still epreuve-markup " + ctl("preview", "next-page", "markup") + "; sleep 2")])
SCENES["epreuve-more"] = (opened("preview", f'"{N}/Golden hour.jpg"', 4) + "; " + ctl("preview", "inspector") + "; sleep 1.5", [
    (0, "still epreuve-picture"),
    (0, f'still epreuve-table fili-preview ctl open "{D}/Guest list.csv"; sleep 2')])
ALBUM = """$(sqlite3 ~/.config/tornade/library.db "select id from albums where title='Harbour Lights'")"""
SCENES["baladeur"] = (opened("music", wait=4) + "; " + ctl("music", "view-albums", "play-track 2"), [
    (0, "still baladeur-albums sleep 1.5"), (2, f"fili-music ctl action open-album {ALBUM}"), (5, ctl("music", "view-tracks")), (7.5, ctl("music", "view-artists")), (9.4, ctl("music", "view-albums")), (11, "true")])
SCENES["baladeur-more"] = ("true", [(0, f"still baladeur-album fili-music ctl action open-album {ALBUM}; sleep 1.5"), (0, "still baladeur-tracks " + ctl("music", "view-tracks") + "; sleep 1"),
    (0, "screen baladeur-bar " + ctl("music", "view-albums") + "; fili-shell panel baladeur; sleep 1.5")])
SCENES["cinema"] = (opened("video", '"$HOME/Videos/Northlight - short film.mp4"', 4) + "; " + ctl("video", "mute"), [
    (0, "still cinema-player"), (.1, ctl("video", "restart")), (9, "true")])
SCENES["cassette"] = (opened("recorder") + "; " + ctl("recorder", "mode-library"), [
    (0, "still cassette-library " + ctl("recorder", "next") + "; sleep 1"), (0, "still cassette-playing " + ctl("recorder", "play-selected") + "; sleep 7"), (2.5, ctl("recorder", "seek-forward")), (5, ctl("recorder", "mode-record")), (8, ctl("recorder", "mode-library")), (10, "true")])
SCENES["cassette-more"] = (opened("recorder"), [(0, "still cassette-record " + ctl("recorder", "mode-record") + "; sleep 1")])
SCENES["aiguillage"] = (opened("branch", wait=4), [
    (0, "still aiguillage-branches " + ctl("branch", "next-branch") + "; sleep 1"), (1, ctl("branch", "next-branch")), (2.6, ctl("branch", "next-branch")), (4, ctl("branch", "run-tests")), (8.5, "true")])
SCENES["sismographe"] = (opened("stats") + "; " + ctl("stats", "day"), [
    (0, "still sismographe-overview sleep 1"), (1.6, ctl("stats", "applications")), (3.6, ctl("stats", "services")), (5.4, ctl("stats", "network")), (7.2, ctl("stats", "overview")), (8.2, ctl("stats", "week")), (9.8, ctl("stats", "day")), (11, "true")])
SCENES["sismographe-more"] = ("true", [(0, "still sismographe-apps " + ctl("stats", "applications") + "; sleep 1"), (0, "still sismographe-reports " + ctl("stats", "reports") + "; sleep 1")])

# The home page ---------------------------------------------------------------------------------------------------------
PAIR = f"""{CALM}; {CLOSE}; niri msg output winit scale 1.4; {ASIDE}; fili-theme use filigrane; fili-theme dark; (fili-cal &); sleep 3; niri msg action set-column-width 50%;
(fili-notes &); sleep 3; niri msg action set-column-width 50%; fili-notes ctl open "$HOME/Notes/Northlight/Northlight.md"; sleep 1; niri msg action focus-column-first"""
ASK = "fili-ai ask 'What is planned for Northlight this week?'"
SCENES["desktop"] = (PAIR, [(1, ASK), (9.5, "fili-ai hide"), (11, "true")])
SCENES["desktop-still"] = (PAIR, [(0, f"screen desktop-lia {ASK}; sleep 6")])
SCENES["lia"] = (opened("cal"), [(.8, ASK), (8, "true")])
SCENES["lia-field"] = (opened("music", wait=4), [(0, "screen lia-field fili-ai here; sleep 1.5")])
SCENES["menu"] = (f"{CALM}; {CLOSE}; niri msg output winit scale 2; {ASIDE}", [
    (.8, "exec menu apps"), (2, typed("ca", 250)), (4, "wtype -k BackSpace -k BackSpace"), (4.8, typed("agenda", 130)), (6.6, "wtype -k Return"), (10.5, "true")])
SCENES["bar"] = (opened("cal"), [(.8 + 1.5 * i, f"fili-shell panel {p}") for i, p in enumerate(["messages", "audio", "network", "bluetooth", "power"])] + [(8.7, "fili-shell panel close"), (9.8, "true")])
FOUR = f"{CALM}; {CLOSE}; niri msg output winit scale 1.75; {ASIDE}; fili-theme use filigrane; fili-theme dark; " + "".join(
    f"(fili-{a} &); sleep {w}; niri msg action set-column-width {c}; " for a, w, c in [("cal", 3, "66.667%"), ("mail", 5, "66.667%"), ("notes", 3, "66.667%"), ("music", 4, "66.667%")])
SCENES["overview"] = (FOUR, [(.8, "niri msg action open-overview"), (2.4, "niri msg action focus-column-left"), (3.4, "niri msg action focus-column-left"), (4.4, "niri msg action focus-column-left"),
    (5.6, "niri msg action close-overview"), (7, "niri msg action focus-column-last"), (8.4, "true")])
SCENES["themes-stills"] = (PAIR, [(0, "themes theme")])
LOOKS = ["light", "use luxe", "dark", "use graphite", "light", "use contraste", "use filigrane; fili-theme dark"]
SCENES["themes"] = (PAIR, [(1.4 + 1.6 * i, f"fili-theme {l}") for i, l in enumerate(LOOKS)] + [(14, "true")])

# The desktop page ------------------------------------------------------------------------------------------------------
CODE = "notify-send -a Facteur 'Northlight Bank' 'Your verification code is 482913'"
SCENES["notification"] = (opened("cal"), [(0, f"screen notification-code {CODE}; sleep 1.5")])
ROW = f"{CALM}; {CLOSE}; niri msg output winit scale 1.75; {ASIDE}; fili-theme use filigrane; fili-theme dark; " + "".join(
    f"(fili-{a} &); sleep 4; niri msg action set-column-width 66.667%; " for a in ["cal", "notes", "mail", "music"])
SCENES["desktop-four"] = (f"{ROW}niri msg action focus-column-first; sleep 1", [(0, "screen desktop-four fili-bar taskbar edge bottom; sleep 1.5")])
# The dock close up: three workspaces, then windows reached by their number. The clip is the bottom left of the screen.
# An empty workspace is left at once: the windows open together, then move (the first workspace of niri holds the minimized ones)
CROPS["quai"] = "1760:880:0:720"
TO = "; ".join(f"""niri msg action move-window-to-workspace --focus false --window-id $(niri msg -j windows | jq '.[] | select(.app_id == "fili-{a}") | .id') {w}; sleep .5"""
    for a, w in [("mail", 3), ("im", 3), ("music", 4)])
SCENES["quai"] = (f"{CALM}; {CLOSE}; niri msg output winit scale 2; {ASIDE}; fili-theme use filigrane; fili-theme dark; fili-bar taskbar edge bottom; fili-bar taskbar scale 130; "
    + "".join(f"(fili-{a} &); sleep 5; niri msg action set-column-width 66.667%; " for a in ["cal", "contact", "mail", "im", "music"])
    + f"{ctl('im', 'next-conversation')}; {ctl('music', 'view-albums', 'play-track 2')}; {TO}; niri msg action focus-workspace 2; niri msg action focus-column-first; sleep 1.5", [
    (1.4, "niri msg action focus-column-right"), (3, "fili-shell taskbar 4"), (6.2, "fili-shell taskbar 5"), (9.4, "fili-shell taskbar 1"), (12.4, "true")])
SCENES["menu-still"] = (opened("cal"), [(0, "screen menu-open (exec menu &); sleep 2"), (0, "screen desktop-cal fili-shell launcher close; sleep 1")])
SCENES["settings"] = (opened("cal"), [(0, "screen settings-window fili-shell settings appearance; sleep 2")])
# The pages are chosen with the pointer: the command opens the window, and closes it when it is open
ROWS = {"wallpaper": 3, "notifications": 4, "language": 5, "power": 9, "appearance": 2}
SCENES["settings-tour"] = (f"{opened('cal')}; fili-shell settings appearance; sleep 1.5", [(1.2 + 1.4 * i, f"printf 'move {1280 // 2 - 274} {800 // 2 - 254 + 28 * r} 250\\nclick\\n' | fili-demo-pointer 1280 800")
    for i, r in enumerate(ROWS.values())] + [(8.6, "fili-shell settings")])

# Everyone repairs: the report of an application, Lia corrects it, and the fix is shared after a yes (the bug is invented)
BUG = """mkdir -p ~/.local/state/filigrane/incidents; rm -f ~/.local/state/filigrane/incidents/*; jq -n --argjson t $(date +%s) '{id:"fili-cal-1-5b1e0c9d",app:"fili-cal",repo:"filigrane-os/fili-cal",
version:"v0.3.0",kind:"qml",signature:"5b1e0c9d7a2f4c31",message:"TypeError: Cannot read property time of null",when:$t,state:"new",system:"Void Linux",log:["WeekView.qml: TypeError: Cannot read property time of null"]}' \
> ~/.local/state/filigrane/incidents/fili-cal-1-5b1e0c9d.json"""
NOTIFY = "fili-incident notify fili-cal-1-5b1e0c9d"
def press(x, y, ms=500): return f"(echo 'move {x} {y} {ms}'; sleep .2; echo click) | fili-demo-pointer 1280 800"
# Its clip on the site starts 1.5 s later, on the notification
SCENES["repair"] = (opened("cal") + "; " + BUG, [(.8, NOTIFY), (2.6, press(1005, 124)), (9.5, press(934, 474, 700)), (15.5, "true")])
# Synoptique on an invented computer (data/doctor.py): the pointer shows the repair, and the repaired state takes the place of the broken one.
# Nothing is pressed: the sound of the session is that of the real computer
REPORT = "~/.local/share/demo/sound.json"
def sound(state): return f"cp ~/.local/share/demo/sound-{state}.json {REPORT}"
SCENES["synoptique"] = (sound("broken") + f"; export FILI_DOCTOR_REPORT=$(echo {REPORT}); echo side_folded=1 > ~/.local/state/filigrane/fili-doctor-ui; " + opened("doctor"), [
    (0, "still synoptique-broken sleep 1"), (2.4, "echo 'move 250 190 900' | fili-demo-pointer 1280 800"), (5, sound("repaired") + "; " + ctl("doctor", "refresh") + "; echo 'move 800 600 700' | fili-demo-pointer 1280 800"), (9.5, sound("broken") + "; " + ctl("doctor", "refresh")), (10.5, "true")])
DOCTOR = f"export FILI_DOCTOR_REPORT=$(echo {REPORT}) FILI_DOCTOR_WIFI=$(echo ~/.local/share/demo/wifi-broken.json) FILI_DOCTOR_BLUETOOTH=$(echo ~/.local/share/demo/bluetooth.json); echo side_folded=1 > ~/.local/state/filigrane/fili-doctor-ui; "
SCENES["synoptique-more"] = (sound("broken") + "; " + DOCTOR + opened("doctor"), [
    (0, "still synoptique-sound sleep 1"), (0, "still synoptique-wifi " + ctl("doctor", "wifi") + "; sleep 1.5"), (0, "still synoptique-bluetooth " + ctl("doctor", "bluetooth") + "; sleep 1.5")])
