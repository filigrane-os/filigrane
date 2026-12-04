//! fili-app-icons: the icons of the installed applications in the colours of the theme in use.
//!
//!   fili-app-icons generate [--mode dark|light] [--accent NAME]
//!   fili-app-icons clear
//!
//! The original icons are never touched. The themed ones go to $XDG_STATE_HOME/filigrane/app-icons.d/<stamp>/ and the
//! index $XDG_STATE_HOME/filigrane/app-icons ("icon name<TAB>file") tells the fili-shell to use them; an empty index
//! means the original icons. A drawing of the user in ~/.config/filigrane/icons/<icon name>.svg replaces the one of the
//! application.
//!
//! Two ways to colour an icon: one drawn with the colours of the reference theme only gets, for each of them, the colour
//! of the theme that has the same role; any other one is rendered, then each pixel takes the theme's shade of its
//! family (red stays red, green stays green), as light or dark as it was.

use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::{SystemTime, UNIX_EPOCH};

type Rgb = [u8; 3];
type Palette = BTreeMap<String, String>;

/// Colour of the reference icons -> role in the theme
const ROLES: &[(&str, &str)] = &[
    ("#1c222b", "background"),
    ("#181d25", "background_deep"),
    ("#232b36", "surface"),
    ("#2b3644", "surface_hover"),
    ("#2d3744", "surface_hover"),
    ("#3c4858", "surface_active"),
    ("#5f7894", "muted"),
    ("#7f9ab6", "muted"),
    ("#9dbbd6", "accent"),
    ("#b9d0e4", "accent_bright"),
    ("#d2bf92", "warning"),
    ("#a9b8c8", "text_secondary"),
    ("#dbe7f4", "text"),
    ("#f3f1ec", "paper"),
    ("#f8f7f3", "paper"),
    ("#e9e6df", "paper_shade"),
    ("#cdc8bd", "paper_shade"),
];

/// Size (px) of the rendered icons
const SIZE: &str = "128";

fn dir_from(var: &str, fallback: &str) -> PathBuf {
    match std::env::var_os(var).map(PathBuf::from).filter(|p| p.is_absolute()) {
        Some(p) => p,
        None => PathBuf::from(std::env::var_os("HOME").unwrap_or_default()).join(fallback),
    }
}

fn data_dirs() -> Vec<PathBuf> {
    let mut out = vec![dir_from("XDG_DATA_HOME", ".local/share")];
    let system = std::env::var("XDG_DATA_DIRS").ok().filter(|v| !v.is_empty());
    out.extend(system.unwrap_or_else(|| "/usr/local/share:/usr/share".into()).split(':').map(PathBuf::from));
    out
}

/// `Icon=` of the launchers the user can see
fn icon_names() -> BTreeSet<String> {
    let mut out = BTreeSet::new();
    for dir in data_dirs() {
        let Ok(entries) = fs::read_dir(dir.join("applications")) else { continue };
        for entry in entries.flatten() {
            let path = entry.path();
            if path.extension().is_none_or(|e| e != "desktop") {
                continue;
            }
            let Ok(text) = fs::read_to_string(&path) else { continue };
            if let Some(name) = icon_of(&text) {
                out.insert(name);
            }
        }
    }
    out
}

fn icon_of(desktop: &str) -> Option<String> {
    let mut main = false;
    let mut icon = None;
    for line in desktop.lines().map(str::trim) {
        if line.starts_with('[') {
            main = line == "[Desktop Entry]";
        } else if main && line == "NoDisplay=true" {
            return None;
        } else if main && let Some(v) = line.strip_prefix("Icon=") {
            icon = Some(v.trim().to_string());
        }
    }
    icon.filter(|v| !v.is_empty() && !v.contains('\t'))
}

/// The file an icon name stands for: the user's drawing, a path, hicolor (SVG, else the largest PNG), pixmaps
fn source_of(name: &str) -> Option<PathBuf> {
    if name.starts_with('/') {
        let p = PathBuf::from(name);
        return p.is_file().then_some(p);
    }
    if name.contains('/') {
        return None;
    }
    let own = dir_from("XDG_CONFIG_HOME", ".config").join(format!("filigrane/icons/{name}.svg"));
    if own.is_file() {
        return Some(own);
    }
    let dirs = data_dirs();
    for dir in &dirs {
        let p = dir.join(format!("icons/hicolor/scalable/apps/{name}.svg"));
        if p.is_file() {
            return Some(p);
        }
    }
    for size in [256, 128, 512, 192, 96, 72, 64, 48, 32] {
        for dir in &dirs {
            let p = dir.join(format!("icons/hicolor/{size}x{size}/apps/{name}.png"));
            if p.is_file() {
                return Some(p);
            }
        }
    }
    dirs.iter().flat_map(|d| ["svg", "png"].map(|e| d.join(format!("pixmaps/{name}.{e}")))).find(|p| p.is_file())
}

fn parse_hex(s: &str) -> Option<Rgb> {
    let h = s.strip_prefix('#')?;
    if !h.is_ascii() || !(h.len() == 6 || h.len() == 8) {
        return None;
    }
    // #aarrggbb: the last six digits
    let h = &h[h.len() - 6..];
    let byte = |i| u8::from_str_radix(&h[i..i + 2], 16).ok();
    Some([byte(0)?, byte(2)?, byte(4)?])
}

/// Positions of the `#rrggbb` colours of an SVG (not the references `url(#id)` or `href="#id"`)
fn colours_in(svg: &str) -> Vec<(usize, String)> {
    let b = svg.as_bytes();
    let mut out = Vec::new();
    for (i, &c) in b.iter().enumerate() {
        if c != b'#' || b.len() < i + 7 || !b[i + 1..i + 7].iter().all(u8::is_ascii_hexdigit) {
            continue;
        }
        if b.get(i + 7).is_some_and(u8::is_ascii_alphanumeric) {
            continue;
        }
        if svg[..i].ends_with("url(") || svg[..i].ends_with("href=\"") {
            continue;
        }
        out.push((i, svg[i..i + 7].to_ascii_lowercase()));
    }
    out
}

/// The SVG recoloured role by role; None when it is not drawn with the reference colours only
fn by_role(svg: &str, p: &Palette, light: bool) -> Option<String> {
    let found = colours_in(svg);
    if found.is_empty() || svg.contains("base64,") || found.iter().any(|(_, c)| ROLES.iter().all(|(r, _)| r != c)) {
        return None;
    }
    let has = |c: &str| found.iter().any(|(_, f)| f == c);
    // A sheet of paper as the tile (a calendar) does not invert in light mode: a shade that stands out, drawn in ink
    let sheet = light && has("#f3f1ec") && !has("#232b36");
    let mut out = svg.to_string();
    for (at, colour) in found.iter().rev() {
        let mut role = ROLES.iter().find(|(r, _)| r == colour)?.1;
        if sheet && colour == "#f3f1ec" {
            role = "surface";
        } else if sheet && colour == "#1c222b" {
            role = "text";
        }
        let role = match (role, light) {
            ("paper", false) => "text",
            ("paper", true) => "background",
            ("paper_shade", false) => "text_secondary",
            ("paper_shade", true) => "surface",
            (r, _) => r,
        };
        let to = parse_hex(p.get(role)?)?;
        out.replace_range(*at..*at + 7, &format!("#{:02x}{:02x}{:02x}", to[0], to[1], to[2]));
    }
    Some(out)
}

/// The theme's hues (red, orange, yellow, green, cyan, blue, magenta) and its darkest and lightest colours
#[derive(Clone)]
struct Hues {
    hues: [Rgb; 7],
    dark: Rgb,
    light: Rgb,
}

fn hues(p: &Palette, light: bool) -> Option<Hues> {
    let colour = |name: &str| parse_hex(p.get(name)?);
    let (dark, bright) = if light { ("text", "background") } else { ("background", "text") };
    Some(Hues {
        hues: [
            colour("red")?,
            colour("orange")?,
            colour("yellow")?,
            colour("green")?,
            colour("cyan")?,
            colour("blue")?,
            colour("magenta")?,
        ],
        dark: colour(dark)?,
        light: colour(bright)?,
    })
}

fn lum([r, g, b]: Rgb) -> f32 {
    (0.2126 * r as f32 + 0.7152 * g as f32 + 0.0722 * b as f32) / 255.0
}

fn mix(a: Rgb, b: Rgb, t: f32) -> Rgb {
    let t = t.clamp(0.0, 1.0);
    std::array::from_fn(|i| (a[i] as f32 + (b[i] as f32 - a[i] as f32) * t).round() as u8)
}

/// The theme colour of the same family as `px`, as light or dark as `px`
fn shade(h: &Hues, px: Rgb) -> Rgb {
    let [r, g, b] = px.map(|v| v as f32 / 255.0);
    let (max, min) = (r.max(g).max(b), r.min(g).min(b));
    let (chroma, l) = (max - min, lum(px));
    let neutral = mix(h.dark, h.light, l);
    if chroma < 0.08 {
        return neutral;
    }
    let hue = 60.0
        * if max == r {
            ((g - b) / chroma).rem_euclid(6.0)
        } else if max == g {
            (b - r) / chroma + 2.0
        } else {
            (r - g) / chroma + 4.0
        };
    let family = match hue {
        x if !(15.0..345.0).contains(&x) => 0,
        x if x < 40.0 => 1,
        x if x < 68.0 => 2,
        x if x < 165.0 => 3,
        x if x < 195.0 => 4,
        x if x < 262.0 => 5,
        _ => 6,
    };
    let c = h.hues[family];
    let (lc, lo, hi) = (lum(c), lum(h.dark), lum(h.light));
    let toned = if l < lc { mix(h.dark, c, (l - lo) / (lc - lo)) } else { mix(c, h.light, (l - lc) / (hi - lc)) };
    mix(neutral, toned, (chroma - 0.08) / 0.2)
}

/// The PNG `src` with every pixel on the ramp, its transparency kept
fn tint(src: &Path, dst: &Path, ramp: &Hues) -> Result<(), String> {
    let err = |e: &dyn std::fmt::Display| e.to_string();
    let mut decoder = png::Decoder::new(fs::File::open(src).map_err(|e| err(&e))?);
    decoder.set_transformations(png::Transformations::EXPAND | png::Transformations::STRIP_16);
    let mut reader = decoder.read_info().map_err(|e| err(&e))?;
    if reader.info().width > 1024 || reader.info().height > 1024 {
        return Err("larger than 1024 px".into());
    }
    let mut buf = vec![0; reader.output_buffer_size()];
    let info = reader.next_frame(&mut buf).map_err(|e| err(&e))?;
    let channels = info.color_type.samples();
    let mut out = Vec::with_capacity((info.width * info.height * 4) as usize);
    for px in buf[..info.buffer_size()].chunks_exact(channels) {
        let (rgb, a) = match *px {
            [v] => ([v, v, v], 255),
            [v, a] => ([v, v, v], a),
            [r, g, b] => ([r, g, b], 255),
            [r, g, b, a] => ([r, g, b], a),
            _ => return Err("unknown pixel format".into()),
        };
        out.extend_from_slice(&shade(ramp, rgb));
        out.push(a);
    }
    let file = fs::File::create(dst).map_err(|e| err(&e))?;
    let mut encoder = png::Encoder::new(std::io::BufWriter::new(file), info.width, info.height);
    encoder.set_color(png::ColorType::Rgba);
    encoder.set_depth(png::BitDepth::Eight);
    encoder.write_header().and_then(|mut w| w.write_image_data(&out)).map_err(|e| err(&e))
}

/// The themed version of `source` in `dir`, as `<n>.svg` or `<n>.png`
fn draw(source: &Path, dir: &Path, n: usize, p: &Palette, light: bool, ramp: &Hues) -> Result<PathBuf, String> {
    let png = dir.join(format!("{n}.png"));
    if source.extension().is_some_and(|e| e == "png") {
        tint(source, &png, ramp)?;
        return Ok(png);
    }
    if let Ok(text) = fs::read_to_string(source)
        && let Some(svg) = by_role(&text, p, light)
    {
        let out = dir.join(format!("{n}.svg"));
        fs::write(&out, svg).map_err(|e| e.to_string())?;
        return Ok(out);
    }
    let raw = dir.join(format!("{n}.raw.png"));
    let status = Command::new("rsvg-convert").args(["-a", "-w", SIZE, "-h", SIZE, "-o"]).arg(&raw).arg(source).status();
    if !status.map_err(|e| format!("rsvg-convert: {e}"))?.success() {
        return Err("rsvg-convert failed".into());
    }
    let done = tint(&raw, &png, ramp);
    let _ = fs::remove_file(&raw);
    done.map(|()| png)
}

fn state_dir() -> PathBuf {
    dir_from("XDG_STATE_HOME", ".local/state").join("filigrane")
}

/// Written in place (no rename): the fili-shell follows the file through inotify
fn write_index(text: &str) -> std::io::Result<()> {
    fs::create_dir_all(state_dir())?;
    fs::write(state_dir().join("app-icons"), text)
}

/// Removes the folders of the former runs, except `keep`
fn sweep(keep: Option<&Path>) {
    let Ok(entries) = fs::read_dir(state_dir().join("app-icons.d")) else { return };
    for entry in entries.flatten() {
        if Some(entry.path().as_path()) != keep {
            let _ = fs::remove_dir_all(entry.path());
        }
    }
}

fn generate(mode: &str, accent: &str) -> Result<(), String> {
    let light = mode == "light";
    let p: Palette = fili_ui::theme::resolve(None, mode, accent);
    let ramp = hues(&p, light).ok_or("the theme lacks a colour")?;
    // A new folder each time: the shell sees new addresses and does not show a cached picture
    let stamp = SystemTime::now().duration_since(UNIX_EPOCH).map_err(|e| e.to_string())?.as_nanos();
    let dir = state_dir().join(format!("app-icons.d/{stamp}"));
    fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    let mut index = String::new();
    let (mut done, mut skipped) = (0, 0);
    for (n, name) in icon_names().iter().enumerate() {
        let Some(source) = source_of(name) else { continue };
        match draw(&source, &dir, n, &p, light, &ramp) {
            Ok(out) => {
                index.push_str(&format!("{name}\t{}\n", out.display()));
                done += 1;
            }
            Err(e) => {
                eprintln!("fili-app-icons: {name} keeps its icon: {e}");
                skipped += 1;
            }
        }
    }
    write_index(&index).map_err(|e| e.to_string())?;
    sweep(Some(&dir));
    println!("{done} icons drawn, {skipped} kept");
    Ok(())
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let option = |name: &str| args.iter().position(|a| a == name).and_then(|i| args.get(i + 1)).cloned();
    let state = |file: &str| fs::read_to_string(state_dir().join(file)).ok().map(|t| t.trim().to_string());
    let result = match args.first().map(String::as_str) {
        Some("generate") => {
            let mode = option("--mode").or_else(|| state("theme")).unwrap_or_else(|| "dark".into());
            let accent = option("--accent").or_else(|| state("accent")).unwrap_or_else(|| "default".into());
            generate(&mode, &accent)
        }
        Some("clear") => write_index("").map(|()| sweep(None)).map_err(|e| e.to_string()),
        _ => {
            eprintln!("usage: fili-app-icons generate [--mode dark|light] [--accent NAME] | clear");
            std::process::exit(2);
        }
    };
    if let Err(e) = result {
        eprintln!("fili-app-icons: {e}");
        std::process::exit(1);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn palette() -> Palette {
        ROLES
            .iter()
            .map(|(_, role)| *role)
            .chain(["background", "surface"])
            .enumerate()
            .map(|(i, role)| (role.to_string(), format!("#0000{:02x}", i + 1)))
            .collect()
    }

    #[test]
    fn only_a_drawing_in_reference_colours_is_recoloured_by_role() {
        let p = palette();
        let out = by_role("<rect fill=\"#9DBBD6\" clip-path=\"url(#abcdef)\"/>", &p, false).unwrap();
        assert_eq!(out, format!("<rect fill=\"{}\" clip-path=\"url(#abcdef)\"/>", p["accent"]));
        assert!(by_role("<rect fill=\"#9dbbd6\" stroke=\"#ff0000\"/>", &p, false).is_none());
        assert!(by_role("<rect/>", &p, false).is_none());
    }

    #[test]
    fn a_pixel_takes_the_hue_of_its_family_and_keeps_its_lightness() {
        let h = Hues {
            hues: [[200, 80, 80], [200, 140, 80], [200, 180, 80], [80, 180, 80], [80, 180, 180], [80, 80, 200], [180, 80, 180]],
            dark: [10, 10, 10],
            light: [240, 240, 240],
        };
        let red = shade(&h, [255, 0, 0]);
        let green = shade(&h, [0, 200, 0]);
        assert!(red[0] > red[1] && green[1] > green[0]);
        // Greys stay neutral, from the dark end to the light one
        assert_eq!(shade(&h, [0, 0, 0]), [10, 10, 10]);
        assert_eq!(shade(&h, [255, 255, 255]), [240, 240, 240]);
        assert!(lum(shade(&h, [120, 0, 0])) < lum(shade(&h, [255, 120, 120])));
    }

    #[test]
    fn hidden_launchers_and_actions_are_ignored() {
        assert_eq!(icon_of("[Desktop Entry]\nIcon=a\n[Desktop Action x]\nIcon=b\n").as_deref(), Some("a"));
        assert_eq!(icon_of("[Desktop Entry]\nNoDisplay=true\nIcon=a\n"), None);
    }
}
