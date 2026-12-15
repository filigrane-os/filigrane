# Demo: the presentation film of Filigrane

A complete Filigrane desktop with an invented user (Camille Moreau), invented data in every application and no network, and
a scenario that drives it for 3:00 while Cassette records the screen and the sound. Each application is opened from the
launcher, shows its About card, then what it does.

```
demo/record.sh [OUT.mp4]        # everything: fresh data, session, recording, cut (default ~/Videos/filigrane-demo.mp4)
```

It takes about six minutes. Leave the mouse and the keyboard alone while the film plays, plug the computer in, and stop
whatever makes a sound: the whole output is recorded. The untouched recording stays in `~/Videos/Recordings`.

`demo/record.sh --hidden` films off screen, in software (`cage`, `wf-recorder`): nothing appears on your display.

## Parts

| File | Role |
|---|---|
| `scenario.py` | the film: launcher, About card and section of each application, bar, Settings, themes, overview; the sections follow each other, the themes share the time left |
| `bar.json` | where the items of the fili-bar are, in logical pixels from the right edge |
| `session.sh` | the sandboxed session (nested niri in bwrap): `home`, `start`, `run`, `shot`, `stop`, `status` |
| `home.py`, `data/`, `art.py` | the home and the fake data: one file per domain, pictures and covers drawn by the script |
| `services/`, `bin/` | stand-ins for what needs a network, an account or root (mail server, chat connectors, `claude`, `xbps-install`...) |
| `pointer/` | virtual mouse (Rust) that glides and clicks inside the session |

The session lives in `~/.cache/filigrane-demo` and sees nothing of the real home, accounts or buses. Its battery is simulated too. It only shares the
sound and the compositor.

`website.py` and `website-scenes.py` make the short silent clips and the pictures of the website in the same session, the pictures
in dark and in light, the window alone and the whole screen:

```
demo/session.sh home && demo/session.sh start --hidden      # wait 20 s: the daemons read their accounts
demo/website.py --stills OUT [SCENE...]; demo/website.py --clips OUT [SCENE...]; demo/session.sh stop
```

`FILI_DEMO_SINK` sends the sound of the session to the named output.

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

- **Music**: [arbitrary](https://opengameart.org/content/arbitrary) by sdacfn, CC0 (free for any use, no credit needed),
  downloaded the first time into `~/.cache/filigrane-demo/music.mp3`. `FILI_DEMO_MUSIC=FILE` plays another one, named by its
  tags; mind its licence, and the answer of Lia about the song in `bin/claude`.
- **Themes not followed by some windows**: the user is at the limit of inotify instances (128 by default; the scenario closes
  some applications as it goes, `leave=`, to stay under it): `sudo sysctl fs.inotify.max_user_instances=512`.
