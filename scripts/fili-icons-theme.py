#!/usr/bin/env python3
"""Draw the application icons in the colours of a theme.

The icons (SVG) are drawn with the colours of the reference theme: each of them is replaced by the colour that has the
same role in the theme. SVG pictures embedded as data URIs are recoloured too. One folder per mode.

Usage: fili-icons-theme.py THEME.toml OUTPUT_DIR [ICON.svg...]
Without icons: the fili-*.svg of the installed applications.
"""
import base64, glob, pathlib, re, sys, tomllib

# Colour of the reference icons -> token of the theme. "second" is the accent that is not the theme's default one.
ROLES = {
    "#1c222b": "background", "#181d25": "background_deep", "#232b36": "surface", "#2b3644": "surface_hover",
    "#2d3744": "surface_hover", "#3c4858": "surface_active", "#5f7894": "muted", "#7f9ab6": "muted",
    "#9dbbd6": "accent", "#b9d0e4": "accent_bright", "#d2bf92": "second", "#dbe7f4": "text", "#f3f1ec": "paper",
    "#f8f7f3": "paper", "#e9e6df": "paper_shade", "#cdc8bd": "paper_shade", "#a9b8c8": "text_secondary",
    # the blue greys of the folder of Casier
    "#d8dee9": "text_secondary", "#4c566a": "muted", "#566c80": "muted",
}
# In light mode a dark drawing becomes a light one: the dark surfaces take the light ones, and paper stays paper.
LIGHT = {"paper": "background", "paper_shade": "surface", "surface": "surface", "background": "background"}


def palette(theme, mode):
    p = {**theme.get("theme", {}), **theme.get(f"theme.{mode}", {}), **theme.get("theme", {}).get(mode, {})}
    accents = theme.get("theme", {}).get("accents", {})
    name = theme.get("meta", {}).get("accent")
    names = [name] + [n for n in accents if n != name] if name in accents else list(accents)
    if not names:
        sys.exit("the theme has no [theme.accents]")
    i = 0 if mode == "dark" else 2
    p["accent"], p["accent_bright"] = accents[names[0]][i], accents[names[0]][i + 1]
    p["second"] = accents[names[min(1, len(names) - 1)]][i]
    if mode == "dark":
        p["paper"], p["paper_shade"] = p["text"], p["text_secondary"]
    else:
        p["paper"], p["paper_shade"] = p[LIGHT["paper"]], p[LIGHT["paper_shade"]]
    return p


def light_colours(svg, p, colours):
    """Two kinds of drawings do not simply invert in light mode"""
    low = svg.lower()
    if "#f3f1ec" in low and "#232b36" not in low:
        # a sheet of paper as the tile (calendar): a shade that stands out from the page, drawn in ink
        return {**colours, "#f3f1ec": p["surface"], "#1c222b": p["text"]}
    if "data:image/svg+xml" in low:
        # a folder: a light body, not a dark one
        return {**colours, "#dbe7f4": p["surface_active"], "#d8dee9": p["surface"]}
    return colours


def recolour(svg, colours, unknown):
    def one(m):
        c = m.group(0).lower()
        if c not in colours:
            unknown.add(c)
        return colours.get(c, m.group(0))

    def embedded(m):
        inner = base64.b64decode(m.group(2)).decode()
        return m.group(1) + base64.b64encode(recolour(inner, colours, unknown).encode()).decode()

    svg = re.sub(r"(data:image/svg\+xml;base64,)([A-Za-z0-9+/=\s]+)", embedded, svg)
    # "url(#abc123)" is a reference to an element, not a colour
    return re.sub(r"(?<!url\()(?<!href=\")#(?:[0-9a-fA-F]{6})\b", one, svg)


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    theme = tomllib.loads(pathlib.Path(sys.argv[1]).read_text())
    out = pathlib.Path(sys.argv[2])
    icons = sys.argv[3:] or sorted(glob.glob("/usr/share/icons/hicolor/scalable/apps/fili-*.svg"))
    unknown = set()
    for mode in ("dark", "light"):
        p = palette(theme, mode)
        colours = {ref: p[role] for ref, role in ROLES.items()}
        (out / mode).mkdir(parents=True, exist_ok=True)
        for icon in icons:
            src = pathlib.Path(icon)
            svg = src.read_text()
            chosen = light_colours(svg, p, colours) if mode == "light" else colours
            (out / mode / src.name).write_text(recolour(svg, chosen, unknown))
    print(f"{len(icons)} icons x 2 modes in {out}")
    if unknown:
        print("colours kept as they are:", " ".join(sorted(unknown)))


if __name__ == "__main__":
    main()
