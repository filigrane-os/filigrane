# Demo: the presentation film of Filigrane

A complete Filigrane desktop with an invented user (Camille Moreau), invented data in every application and no network, and
a scenario that drives it for 1:32 while Cassette records the screen and the sound.

```
demo/record.sh [OUT.mp4]        # everything: fresh data, session, recording, cut (default ~/Videos/filigrane-demo.mp4)
```

It takes about four minutes. Leave the mouse and the keyboard alone while the film plays, plug the computer in, and stop
whatever makes a sound: the whole output is recorded. The untouched recording stays in `~/Videos/Recordings`.

## Parts

| File | Role |
|---|---|
| `scenario.py` | the film, second by second: bar and panels, applications, Settings, themes, overview |
| `bar.json` | where the items of the fili-bar are, in logical pixels from the right edge |
| `session.sh` | the sandboxed session (nested niri in bwrap): `home`, `start`, `run`, `shot`, `stop`, `status` |
| `home.py`, `data/`, `art.py` | the home and the fake data: one file per domain, pictures and covers drawn by the script |
| `services/`, `bin/` | stand-ins for what needs a network, an account or root (mail server, chat connectors, `claude`, `xbps-install`...) |
| `pointer/` | virtual mouse (Rust) that glides and clicks inside the session |

The session lives in `~/.cache/filigrane-demo` and sees nothing of the real home, accounts or buses. It only shares the
sound and the compositor.

## Changing the film

Rehearse off screen, with a picture at each `look` mark (needs the packages `cage` and `wlr-randr`):

```
demo/session.sh home && demo/session.sh start --hidden
demo/session.sh run 'mkdir -p ~/shots; python3 ~/.filigrane/demo/scenario.py --shots ~/shots'
ls ~/.cache/filigrane-demo/home/shots; demo/session.sh stop
```

`home` again before filming: the pictures would show in Casier. If a module joins the bar, measure `bar.json` again on a
picture. To film an application built from a working copy, link its binary in `~/.cache/filigrane-demo/apps/`.

## Notes

- **Music**: "Play to Win" by Bensound, read from `~/Downloads/bensound-playtowin.mp3` (or `FILI_DEMO_MUSIC`). It is not in
  the repository; its licence asks for a credit where the film is published.
- **Themes not followed by some windows**: the user is at the limit of inotify instances (128 by default, the session needs
  about 70): `sudo sysctl fs.inotify.max_user_instances=512`.
