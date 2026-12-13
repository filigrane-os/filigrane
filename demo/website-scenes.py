# The scenes of website.py: name -> (setup, steps). Read by it, with its helpers (opened, ctl, typed).
SCENES["casier"] = (opened("file", f'"{N}"') + "; " + ctl("file", "view-icons"), [
    (0, "still casier-icons"),
    (1, f"fili-file ctl reveal \"{N}/Golden hour.jpg\""), (1.8, ctl("file", "quick-look")), (4, "wtype -k space"),
    (4.8, ctl("file", "split-right")), (5.4, f"fili-file ctl goto \"{D}\""), (5.8, ctl("file", "view-list")),
    (8, ctl("file", "close-pane")), (8.4, ctl("file", "view-columns")), (10.4, ctl("file", "view-icons")), (12, "true")])
SCENES["facteur"] = (opened("mail", wait=5), [
    (0, "still facteur-inbox " + ctl("mail", "next-message") + "; sleep 1.5"),
    (1, ctl("mail", "next-message")), (3, ctl("mail", "next-message")), (5, ctl("mail", "reply")),
    (6.6, typed("Perfect, see you on Friday.", 60)), (10, "true")])
SCENES["facteur-filters"] = (opened("mail", wait=5) + "; " + ctl("mail", "filters") + "; sleep 1.5", [(0, "still facteur-filters")])
SCENES["aeroport"] = ("""printf '%s\\n' 'git log --graph --oneline --all --color | head -24' 'make check' 'htop' > ~/.local/share/demo/shells; """ + opened("term"), [
    (.8, ctl("term", "split-right")), (2.8, ctl("term", "split-down")), (6, ctl("term", "zoom-pane")), (8, ctl("term", "zoom-pane")), (10, "true")])
SCENES["aeroport-search"] = ("true", [(0, "still aeroport-panes"), (0, "still aeroport-commands " + ctl("term", "commands") + "; sleep 1.5")])
SCENES["conversations"] = (opened("im", wait=5), [
    (0, "still conversations-chat " + ctl("im", "next-conversation") + "; sleep 1"),
    (1, ctl("im", "next-conversation")), (3, ctl("im", "previous-conversation")),
    (4.6, """echo '{"chat":"studio","sender":"noah","text":"The lights are up in the second room. Come and see!"}' > ~/.local/share/demo/incoming-whatsapp"""),
    (8.5, "fili-shell notification dismiss-all"), (9.5, "true")])
SCENES["agenda"] = (opened("cal"), [
    (0, "still agenda-week"), (1.6, ctl("cal", "view-month")), (3.8, ctl("cal", "view-year")), (6, ctl("cal", "view-day")), (8, ctl("cal", "view-week")), (9.6, "true")])
SCENES["agenda-add"] = (opened("cal") + "; " + ctl("cal", "quick-add"), [
    (.8, typed("friday 10:00 Last walk through the rooms", 70)), (6, "true")])
SCENES["agenda-month"] = (opened("cal"), [(0, "still agenda-month " + ctl("cal", "view-month") + "; sleep 1")])
SCENES["rolodex"] = (opened("contact"), [
    (0, "still rolodex-card " + ctl("contact", "next-person", "next-person") + "; sleep 1")] +
    [(1 + 1.5 * i, ctl("contact", "next-person")) for i in range(5)] + [(9, "true")])
SCENES["rolodex-more"] = (opened("contact"), [
    (0, "still rolodex-duplicates " + ctl("contact", "show-duplicates") + "; sleep 1"),
    (0, "still rolodex-edit " + ctl("contact", "show-everyone", "next-person", "edit-person") + "; sleep 1")])
SCENES["carnet"] = (opened("notes") + '; fili-notes ctl open "$HOME/Notes/Ideas/Sounds of the coast.md"; sleep 1', [
    (.8, ctl("notes", "new-note")), (1.8, typed("Opening night", 70)), (3.4, "wtype -k Return"), (3.7, typed("# Who does what", 60)), (5, "wtype -k Return"),
    (5.3, typed("[] Noah: lights at 17:00", 55)), (7, "wtype -k Return"), (7.3, typed("Priya: **guest list**", 55)), (9, "wtype -k Return"), (10.5, "true")])
SCENES["carnet-more"] = (opened("notes") + '; fili-notes ctl open "$HOME/Notes/Northlight/Northlight.md"; sleep 1.5', [
    (0, "still carnet-note"), (0, f'still carnet-view (echo "move 82 551 10"; echo click; sleep .3) | fili-demo-pointer 1276 784; {ASIDE}; sleep 1.5'),
    (0, 'still carnet-source fili-notes ctl open "$HOME/Notes/Northlight/Northlight.md"; sleep 1; ' + ctl("notes", "toggle-source") + "; sleep 1")])
BROCHURE = f'fili-preview ctl open "{D}/Northlight brochure.pdf"'
SCENES["epreuve"] = (opened("preview", f'"{D}/Northlight brochure.pdf"', 5), [
    (0, "still epreuve-pdf"), (1.2, ctl("preview", "next-page")), (2.8, ctl("preview", "next-page")), (4.4, f'fili-preview ctl open "{N}/Golden hour.jpg"'),
    (5.4, ctl("preview", "inspector")), (7.4, ctl("preview", "inspector")), (8, BROCHURE + "; " + ctl("preview", "first-page")), (12.5, "true")])
SCENES["epreuve-markup"] = (opened("preview", f'"{D}/Northlight brochure.pdf"', 5), [(0, "still epreuve-markup " + ctl("preview", "next-page", "markup") + "; sleep 2")])
SCENES["epreuve-more"] = (opened("preview", f'"{N}/Golden hour.jpg"', 4) + "; " + ctl("preview", "inspector") + "; sleep 1.5", [
    (0, "still epreuve-picture"),
    (0, f'still epreuve-table fili-preview ctl open "{D}/Guest list.csv"; sleep 2'),
    (0, f'still epreuve-print fili-preview ctl open "{D}/Northlight brochure.pdf"; sleep 2; ' + ctl("preview", "print") + "; sleep 2.5")])
ALBUM = """$(sqlite3 ~/.config/tornade/library.db "select id from albums where title='Harbour Lights'")"""
SCENES["baladeur"] = (opened("music", wait=4) + "; " + ctl("music", "view-albums", "play-track 2"), [
    (0, "still baladeur-albums sleep 1.5"), (2, f"fili-music ctl action open-album {ALBUM}"), (5, ctl("music", "view-tracks")), (7.5, ctl("music", "view-artists")), (9.4, ctl("music", "view-albums")), (11, "true")])
SCENES["baladeur-more"] = ("true", [(0, f"still baladeur-album fili-music ctl action open-album {ALBUM}; sleep 1.5"), (0, "still baladeur-tracks " + ctl("music", "view-tracks") + "; sleep 1"),
    (0, "screen baladeur-bar " + ctl("music", "view-albums") + "; fili-shell panel music; sleep 1.5")])
SCENES["cinema"] = (opened("video", '"$HOME/Videos/Northlight - short film.mp4"', 4) + "; " + ctl("video", "mute"), [
    (0, "still cinema-player"), (.1, ctl("video", "restart")), (9, "true")])
SCENES["cinema-more"] = (opened("video", wait=3), [(0, "still cinema-recent")])
SCENES["cassette"] = (opened("recorder") + "; " + ctl("recorder", "mode-library"), [
    (0, "still cassette-library " + ctl("recorder", "next") + "; sleep 1"), (0, "still cassette-playing " + ctl("recorder", "play-selected") + "; sleep 7"), (2.5, ctl("recorder", "seek-forward")), (5, ctl("recorder", "mode-record")), (8, ctl("recorder", "mode-library")), (10, "true")])
SCENES["cassette-more"] = (opened("recorder"), [(0, "still cassette-record " + ctl("recorder", "mode-record") + "; sleep 1")])
SCENES["aiguillage"] = (opened("branch", wait=4), [
    (0, "still aiguillage-branches " + ctl("branch", "next-branch") + "; sleep 1"), (1, ctl("branch", "next-branch")), (2.6, ctl("branch", "next-branch")), (4, ctl("branch", "run-tests")), (8.5, "true")])
SCENES["aiguillage-more"] = ("true", [(0, "still aiguillage-graph " + ctl("branch", "toggle-graph") + "; sleep 1.5")])
SCENES["sismographe"] = (opened("stats") + "; " + ctl("stats", "day"), [
    (0, "still sismographe-overview sleep 1"), (1.6, ctl("stats", "applications")), (3.6, ctl("stats", "services")), (5.4, ctl("stats", "network")), (7.2, ctl("stats", "overview")), (8.2, ctl("stats", "week")), (9.8, ctl("stats", "day")), (11, "true")])
SCENES["sismographe-more"] = ("true", [(0, "still sismographe-apps " + ctl("stats", "applications") + "; sleep 1"), (0, "still sismographe-findings " + ctl("stats", "findings") + "; sleep 1"),
    (0, "still sismographe-reports " + ctl("stats", "reports") + "; sleep 1")])

# The home page ---------------------------------------------------------------------------------------------------------
PAIR = f"""{CALM}; {CLOSE}; niri msg output winit scale 1.4; {ASIDE}; fili-theme use filigrane; fili-theme dark; (fili-cal &); sleep 3; niri msg action set-column-width 50%;
(fili-notes &); sleep 3; niri msg action set-column-width 50%; fili-notes ctl open "$HOME/Notes/Northlight/Northlight.md"; sleep 1; niri msg action focus-column-first"""
ASK = "fili-ai ask 'What is planned for Northlight this week?'"
SCENES["desktop"] = (PAIR, [(1, ASK), (9.5, "fili-ai hide"), (11, "true")])
SCENES["desktop-still"] = (PAIR, [(0, f"screen desktop-lia {ASK}; sleep 6")])
SCENES["lia"] = (opened("cal"), [(.8, ASK), (8, "true")])
SCENES["lia-field"] = (opened("music", wait=4), [(0, "screen lia-field fili-ai here; sleep 1.5"), (0, "screen lia-song fili-shell panel close; wtype -k Escape; sleep .5; fili-ai ask 'What is playing?'; sleep 5")])
SCENES["menu"] = (f"{CALM}; {CLOSE}; niri msg output winit scale 2; {ASIDE}", [
    (.8, "exec menu apps"), (2, typed("ca", 250)), (4, "wtype -k BackSpace -k BackSpace"), (4.8, typed("agenda", 130)), (6.6, "wtype -k Return"), (10.5, "true")])
SCENES["bar"] = (opened("cal"), [(.8 + 1.5 * i, f"fili-shell panel {p}") for i, p in enumerate(["messages", "audio", "network", "bluetooth", "power"])] + [(8.7, "fili-shell panel close"), (9.8, "true")])
FOUR = f"{CALM}; {CLOSE}; niri msg output winit scale 1.75; {ASIDE}; fili-theme use filigrane; fili-theme dark; " + "".join(
    f"(fili-{a} &); sleep {w}; niri msg action set-column-width {c}; " for a, w, c in [("cal", 3, "66.667%"), ("mail", 5, "66.667%"), ("notes", 3, "66.667%"), ("music", 4, "66.667%")])
SCENES["overview"] = (FOUR, [(.8, "niri msg action open-overview"), (2.4, "niri msg action focus-column-left"), (3.4, "niri msg action focus-column-left"), (4.4, "niri msg action focus-column-left"),
    (5.6, "niri msg action close-overview"), (7, "niri msg action focus-column-last"), (8.4, "true")])
LOOKS = ["light", "use luxe", "dark", "use graphite", "light", "use contraste", "use filigrane; fili-theme dark"]
SCENES["themes"] = (PAIR, [(1.4 + 1.6 * i, f"fili-theme {l}") for i, l in enumerate(LOOKS)] + [(14, "true")])
