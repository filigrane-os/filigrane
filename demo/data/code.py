"""Aiguillage and Aéroport: git repositories with branches and authors."""
import datetime as dt, os, shutil, subprocess

def build(home, root, IN):
    base = home / "Projects"; names = ["Camille Moreau", "Priya Raman", "Noah Bennett"]
    def repo(name, steps):
        d = base / name; d.mkdir(parents=True); t = dt.datetime.now() - dt.timedelta(days=24)
        def git(*a, who=0, ok=True):
            n = names[who]; mail = n.split()[0].lower() + "@northlight.example"
            env = dict(os.environ, GIT_AUTHOR_NAME=n, GIT_AUTHOR_EMAIL=mail, GIT_COMMITTER_NAME=n, GIT_COMMITTER_EMAIL=mail, GIT_AUTHOR_DATE=t.isoformat(), GIT_COMMITTER_DATE=t.isoformat(), GIT_CONFIG_GLOBAL="/dev/null", HOME=str(home))
            subprocess.run(["git", "-c", "init.defaultBranch=main", *a], cwd=d, env=env, check=ok, capture_output=True)
        git("init")
        for s in steps:
            t += dt.timedelta(hours=17)
            if s[0] == "branch": git("checkout", "-b", s[1])
            elif s[0] == "on": git("checkout", s[1])
            elif s[0] == "merge": git("merge", "--no-ff", "-m", f"Merge {s[1]}", s[1])
            else:
                who, msg, files = s
                for f, text in files.items(): p = d / f; p.parent.mkdir(parents=True, exist_ok=True); p.write_text(text)
                git("add", "-A", who=who); git("commit", "-m", msg, who=who)
    html = lambda n: f"<!doctype html>\n<title>Northlight</title>\n<link rel=stylesheet href=style.css>\n<h1>Northlight</h1>\n<p>Ten lighthouses, one winter of light.</p>\n" + "".join(f"<figure><img src=prints/{i}.jpg><figcaption>Print {i}</figcaption></figure>\n" for i in range(1, n + 1))
    css = lambda c, g: f"body {{ background: {c}; color: #f7f3ea; font: 18px Jost; }}\nfigure {{ margin: {g}px; }}\n"
    test = {"Makefile": "check:\n\t@sh tests/run.sh\n", "tests/run.sh": "echo 'pages ... ok'; sleep 0.3; echo 'links ... ok'; sleep 0.3; echo 'pictures ... ok'; echo '12 tests passed'\n"}
    repo("northlight-site", [(0, "First page", {"index.html": html(1), "README.md": "# Northlight\n\nThe site of the exhibition.\n"}), (1, "Stylesheet", {"style.css": css("#1f2a44", 24)}), (0, "Test the pages", test),
        ("branch", "gallery"), (0, "Gallery with ten prints", {"index.html": html(10)}), (1, "Wider margins", {"style.css": css("#1f2a44", 40)}), ("on", "main"), (2, "Opening hours", {"hours.txt": "Tue-Sun 11:00-19:00\n"}), ("merge", "gallery"),
        ("branch", "lisbon"), (1, "Page for Lisbon", {"lisbon.html": html(4)}), (1, "Portuguese captions", {"captions.pt": "Primeira luz\n"}), ("on", "main"), ("branch", "dark-sky"), (0, "Night palette", {"style.css": css("#0c1424", 40)}), (0, "Stars in the header", {"stars.js": "export const stars = 130;\n"}),
        ("on", "main"), (2, "Press kit", {"press.md": "# Press\n"}), ("branch", "tickets"), (2, "Ticket form", {"tickets.html": "<form></form>\n"}), ("on", "main"), (0, "Fix the date of the opening", {"hours.txt": "Tue-Sun 11:00-20:00\n"}), ("on", "dark-sky")])
    repo("tide-tables", [(0, "Read the tide tables", {"tide.py": "def height(t):\n    return 2.1\n", **test}), ("branch", "forecast"), (0, "Forecast for three days", {"forecast.py": "DAYS = 3\n"}), ("on", "main"), (1, "Chart", {"chart.py": "WIDTH = 60\n"})])
    (home / ".gitconfig").write_text("[user]\n\tname = Camille Moreau\n\temail = camille@northlight.example\n[init]\n\tdefaultBranch = main\n")
    # Aéroport: each new shell plays the next line of ~/.local/share/demo/shells (scenario.py), then stays at its prompt
    rc = (root / "dotfiles/home/.bashrc").read_text(); p = home / ".bashrc"
    if p.is_symlink(): p.unlink()
    p.write_text(rc + '''
q=~/.local/share/demo/shells
if [ -s "$q" ] && [ -n "$FILI_TERM_SESSION" ]; then
    line=$(head -1 "$q"); sed -i 1d "$q"; cd ~/Projects/northlight-site
    printf '%s%s\\n' '[camille@filigrane northlight-site]$ ' "$line"; eval "$line"
fi
''')

    # Aéroport with herdr, when the host has it: the program, and two invented projects with the state of their agents
    if herdr := shutil.which("herdr"):
        d = home / ".local/bin"; d.mkdir(parents=True, exist_ok=True); shutil.copy2(herdr, d / "herdr")
        p = home / ".local/share/demo/herdr.sh"; p.parent.mkdir(parents=True, exist_ok=True); p.write_text(HERDR)


HERDR = r'''herdr status server 2>/dev/null | grep -q 'status: running' || { (herdr server > /tmp/herdr.log 2>&1 &); sleep 2; }
H=$HOME/Projects
pane() { jq -r '.result | (.root_pane // .pane).pane_id'; }
a=$(herdr workspace create --label Northlight --cwd $H/northlight-site --focus | pane)
ws=${a%%:*}
b=$(herdr tab create --workspace $ws --cwd $H/northlight-site --label tests --no-focus | pane)
c=$(herdr tab create --workspace $ws --cwd $H/northlight-site --label gallery --no-focus | pane)
d=$(herdr workspace create --label "Tide tables" --cwd $H/tide-tables --no-focus | pane)
herdr tab rename $ws:t1 history > /dev/null
sleep 1
herdr pane run $a 'clear; git log --graph --oneline --all --color | head -24'
herdr pane run $b 'clear; make check'
herdr pane run $c 'clear; ls'
herdr pane run $d 'clear; git log --oneline'
herdr pane report-agent $a --source demo --agent claude --state working
herdr pane report-agent $b --source demo --agent codex --state blocked
herdr pane report-agent $d --source demo --agent claude --state idle
'''
