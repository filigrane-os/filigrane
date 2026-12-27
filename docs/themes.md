# Themes

A theme is a named set of values (colours, accents, fonts, type sizes, radii, terminal palette, window borders,
wallpaper) that the user picks as a whole. It is a file read when it changes: no style engine, no daemon, no effect.
The design and its phases are in `plan-themes.md`.

## Using a theme

```sh
fili-theme list               # the themes, * before the one in use, "(yours)" for your own
fili-theme use graphite       # switch (fili-theme use filigrane: back to the reference)
fili-theme next | prev        # step through them
fili-theme current
fili-theme new mine --from graphite   # copy a theme into ~/.config/filigrane/themes/mine.toml to edit it
fili-theme check mine         # validate (format, WCAG AA contrast)
fili-theme reset              # remove your own colour and type tweaks from theme.toml; the theme stays
fili-theme resolve --json     # the merged values, as the applications see them
```

The theme in use is one key of `~/.config/filigrane/theme.toml`:

```toml
[theme]
base = "graphite"
```

Mode (dark or light) is independent of the theme: `fili-theme toggle` works with every theme. Accents belong to a
theme: `fili-theme accent NAME` takes the names of its `[theme.accents]` (a theme without any offers those of
Filigrane) and those the user adds in `theme.toml`.
While no accent is picked (`fili-theme accent default`), the theme's own accent is used; choosing a theme
(`fili-theme use|next|prev`) goes back to it.

There is no shortcut by default. To get one, add to `~/.config/niri/local.kdl` (or `users/<login>/dotfiles/config/niri/local.kdl`):

```kdl
binds {
    Mod+Shift+T { spawn "fili-theme" "next"; }
}
```

## Hues and roles

A theme gives its own shade of seven **hues** (`red`, `orange`, `yellow`, `green`, `cyan`, `blue`, `magenta`) and the
**roles** that say what a colour is for (`accent`, `secondary`, `info`, `success`, `warning`, `danger`). The interface
uses roles; the terminal and the application icons use hues. A role may name a hue (`warning = "orange"`); the
distribution's themes write values, because applications built with an older fili-ui do not read names. A theme that
gives only a terminal palette has its hues taken from it.

## Application icons

```sh
fili-theme icons theme       # the icons of the applications in the colours of the theme
fili-theme icons original    # back to their own icons (the default)
```

Also in Settings > Appearance. `fili-app-icons` draws them (`$XDG_STATE_HOME/filigrane/app-icons.d/`) and the
fili-shell shows them in the bar, the launcher, the window switcher and notifications; the applications' own files are
not touched, and other programs (a file manager, GTK) keep the original ones. They are drawn again at each change of
theme, mode or accent. An icon drawn with the colours of the reference theme only is recoloured role by role; any
other one is rendered and each pixel is replaced by the closest colour of the theme (its neutrals and its hues, each hue also deeper and brighter), so an icon only uses colours of the theme. A drawing of yours in
`~/.config/filigrane/icons/<Icon= of the launcher>.svg` replaces the application's.

## Resolution order

From the strongest layer to the weakest; each layer tries its `[theme.<mode>]` section, then its `[theme]`:

```
~/.config/filigrane/<app>.toml  >  ~/.config/filigrane/theme.toml  >  the theme in use  >  themes/filigrane.toml (fili-ui, embedded)
```

So your own keys in `theme.toml` survive a change of theme. A theme that cannot be found falls back to the reference
(the applications report `meta.found = false`).

## Where themes live

| Layer | Path |
|---|---|
| Yours | `~/.config/filigrane/themes/` (wins over a distribution theme of the same id) |
| Distribution | `themes/` of this repository, linked to `~/.local/share/filigrane/themes/` by `bootstrap.sh`; a package puts them in `/usr/share/filigrane/themes/` |
| Reference | `themes/filigrane.toml` of the [fili-ui](https://github.com/filigrane-os/fili-ui) kit, embedded in every application |

A theme is `<id>.toml`, or `<id>/theme.toml` when it ships a wallpaper. An id is letters, digits, `-` and `_`.

## Format

Every key is optional: a missing key keeps the reference value. `themes/_template.toml.example` lists them all.

```toml
[meta]
name = "Graphite"
description = "Neutral greys, blue accent"
author = "Filigrane"
modes = ["dark", "light"]   # the modes the theme draws; the other one keeps the reference theme
accent = "bleu"             # accent while the user has not picked one (a name of [theme.accents])

[theme]                     # shared by both modes; any key may also go in a mode section
font = "Jost"
radius_control = 4

[theme.dark]                # background, background_deep, surface, surface_hover, surface_active, border, muted,
background = "#1e1f22"      # text_secondary, text, warning, danger, success, accent, accent_bright
[theme.light]

[theme.accents]             # name = [dark, dark bright, light, light bright]
bleu = ["#8ab4f8", "#a8c7fa", "#2f5fb3", "#244c91"]

[terminal.dark]             # foot and Aéroport: palette (16 colours: regular 0-7, bright 0-7), foreground, background,
palette = ["#2d3744", ...]  # selection_foreground, selection_background
[terminal.light]

[niri]                      # only these: gaps, focus_ring_width, border_width, corner_radius (px); colours come from the tokens
focus_ring_width = 3

[wallpaper]                 # a file of the theme's folder for each mode
dark = "wallpaper-dark.png"
light = "wallpaper-light.png"

[decor]                     # ornaments: images of the theme's folder; [decor.dark] and [decor.light] for one mode only
window_top = "decor/snow.svg"
window_top_inset = 46
```

Rules:

- **Only values.** No expressions, no scripts, no imports of another theme (`[theme] base` inside a theme is an error).
  An unknown key is ignored, and `fili-theme check` reports it.
- **Only the look.** Colours, fonts (`font`, `mono`), type sizes (`size`, `size_list`, `size_small`, `size_label`,
  `size_title`), `weight_accent`, radii (`radius_mark`, `radius_control`, `radius_window`) and `border_width`. The
  layout (row, bar and tab heights, margins, sidebar width), the spacing scale and the icon font are not theme keys:
  a theme that sets them is ignored there. Your own `theme.toml` can still change them.
- Colours are `#rgb`, `#rrggbb` or `#aarrggbb`; sizes are integers. An invalid value is ignored (the next layer's
  value is kept).

## Ornaments

`[decor]` puts images of the theme's folder (SVG or PNG, 1 MB at most, no script, embedded image or entity) in named places.
Every key is optional; `themes/noel/` uses them all. A PNG named `NAME@2x.png` is drawn at half its pixels, sharp on a dense screen.

| Key | Where |
| --- | --- |
| `window_top`, `window_top_inset` (64 at most) | strip repeated along the top of the `fili-*` windows; height it adds above the header |
| `window_figures` | figures standing behind that strip: only complete copies, spread over the width |
| `window_top_slice`, `card_top_slice`, `button_slice` (64) | width of the two ends of the strip, which taper off: the image is end, repeated part, end; the middle of an end covers the cut of the repeated part |
| `window_frame`, `window_frame_inactive`, `window_frame_slice` (64), `window_frame_width` (24) | frame of the `fili-*` windows in nine slices; size of a corner; margin around the content. The middle is repeated whole, the rest of a side continues the edge of the corner: keep that edge plain |
| `sidebar` | bottom of the sidebar, behind the rows |
| `button`, `empty` | top of the filled buttons; empty states |
| `card_top`, `card_corner` | top edge and left corner of dialogs, menus and panels |
| `bar` | strip under the fili-bar when it is on the top edge |
| `taskbar` | landscape on the bottom edge, on the taskbar |

The window around a frame is transparent, so its outline is the one of the drawing, and niri draws no border around it. A
window opened before the theme was chosen keeps a plain margin until it is opened again.

## Validation

`fili-theme check FILE|ID...` (run on the distribution's themes by `tests/fili-shell/run.sh`):

- syntax, known sections and keys, colour and integer formats;
- contrast (WCAG AA) in each mode the theme draws: text, secondary text and text on a selected row at 4.5:1 or more;
  text on the accent (the background colour) at 4.5:1; accent, muted marks and danger on the background at 3:1;
- a mode declared in `[meta] modes` that defines no background is an error;
- the wallpaper files exist and are under 16 MB.

## Who reads what

| Reader | How |
|---|---|
| fili-* applications | `fili_ui::theme::theme_json` (fili-ui ≥ 0.11.0); `watch_paths` gives the files to watch |
| fili-shell | `FiliTheme.qml`: its own parser, one more `FileView` for the theme in use |
| GTK, foot, niri, fontconfig, wallpaper | generated by `fili-theme` from `fili-theme-resolve sh` (`apps/fili-theme-resolve`, built on `fili_ui::theme`) |
| Other clients | the event `theme.changed` (`fili-event watch theme.changed`): `{"theme","mode","accent"}` |

Open foot windows switch mode by signal but keep their colours until reopened after a change of theme. A font change
still needs a restart for GTK and Chrome. GTK3 programs take the colours of the theme from a generated GTK theme
(`~/.local/share/themes/Filigrane-<theme>-<mode>`); GTK4 takes the accent only. Chrome takes the colours when its
appearance is set to "Use GTK" (restart it after switching between light and dark); otherwise it follows the colour
scheme only.
