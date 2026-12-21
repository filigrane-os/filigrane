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
//! of the theme that has the same role; any other one is rendered, then each pixel is replaced by the closest colour of
//! the theme (its neutrals, its hues, each hue also deeper and brighter): the icon uses the colours of the theme only.

use std::collections::{BTreeMap, BTreeSet};
use std::fmt::Write as _;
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
    ("#9dbbd6", "blue"),
    ("#b9d0e4", "accent_bright"),
    ("#d2bf92", "yellow"),
    ("#c98f93", "red"),
    ("#d4a27f", "orange"),
    ("#a3bfa8", "green"),
    ("#95c0c6", "cyan"),
    ("#b3a8c9", "magenta"),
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

/// The colours of the theme an icon may use, with their `OKLab` coordinates
struct Swatches {
    colours: Vec<(Rgb, [f32; 3])>,
}

/// Theme colours that give the neutral and the accent colours of an icon
const NEUTRALS: &[&str] =
    &["background", "background_deep", "surface", "surface_hover", "surface_active", "border", "muted", "text_secondary", "text"];
/// Theme colours that give the coloured part of an icon; each also comes darker and lighter
const HUES: &[&str] = &[
    "accent",
    "accent_bright",
    "warning",
    "danger",
    "success",
    "secondary",
    "info",
    "red",
    "orange",
    "yellow",
    "green",
    "cyan",
    "blue",
    "magenta",
];

// the names of the OKLab formula
#[allow(clippy::many_single_char_names)]
fn oklab([r, g, b]: Rgb) -> [f32; 3] {
    let lin = |v: u8| {
        let c = f32::from(v) / 255.0;
        if c <= 0.04045 { c / 12.92 } else { ((c + 0.055) / 1.055).powf(2.4) }
    };
    let (r, g, b) = (lin(r), lin(g), lin(b));
    let l = (0.412_221_47 * r + 0.536_332_55 * g + 0.051_445_995 * b).cbrt();
    let m = (0.211_903_5 * r + 0.680_699_5 * g + 0.107_396_96 * b).cbrt();
    let s = (0.088_302_46 * r + 0.281_718_85 * g + 0.629_978_7 * b).cbrt();
    [
        0.210_454_26 * l + 0.793_617_8 * m - 0.004_072_047 * s,
        1.977_998_5 * l - 2.428_592_2 * m + 0.450_593_7 * s,
        0.025_904_037 * l + 0.782_771_77 * m - 0.808_675_77 * s,
    ]
}

// the value is between two u8 (t is clamped to 0..=1), so the cast neither truncates nor loses a sign
#[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)]
fn mix(a: Rgb, b: Rgb, t: f32) -> Rgb {
    let t = t.clamp(0.0, 1.0);
    std::array::from_fn(|i| (f32::from(a[i]) + (f32::from(b[i]) - f32::from(a[i])) * t).round() as u8)
}

fn swatches(p: &Palette) -> Option<Swatches> {
    let colour = |name: &str| parse_hex(p.get(name)?);
    let (dark, light) = (colour("background")?, colour("text")?);
    // The seven hues are required: an icon needs a colour of each family
    for hue in ["red", "orange", "yellow", "green", "cyan", "blue", "magenta"] {
        colour(hue)?;
    }
    let mut colours: Vec<Rgb> = NEUTRALS.iter().filter_map(|n| colour(n)).collect();
    for c in HUES.iter().filter_map(|n| colour(n)) {
        // A shaded drawing keeps its relief: the same colour of the theme, deeper and brighter
        colours.extend([mix(c, dark, 0.45), c, mix(c, light, 0.35)]);
    }
    colours.sort_unstable();
    colours.dedup();
    Some(Swatches { colours: colours.into_iter().map(|c| (c, oklab(c))).collect() })
}

/// The colour of the theme closest to `px`: the same family (hue) first, then the same lightness
fn nearest(s: &Swatches, px: Rgb) -> Rgb {
    let [l, a, b] = oklab(px);
    let dist = |(_, [l2, a2, b2]): &&(Rgb, [f32; 3])| (l - l2).powi(2) + 1.6 * ((a - a2).powi(2) + (b - b2).powi(2));
    s.colours.iter().min_by(|x, y| dist(x).total_cmp(&dist(y))).map_or(px, |(c, _)| *c)
}

/// The PNG `src` with every pixel on the ramp, its transparency kept
fn tint(src: &Path, dst: &Path, ramp: &Swatches) -> Result<(), String> {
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
        out.extend_from_slice(&nearest(ramp, rgb));
        out.push(a);
    }
    let file = fs::File::create(dst).map_err(|e| err(&e))?;
    let mut encoder = png::Encoder::new(std::io::BufWriter::new(file), info.width, info.height);
    encoder.set_color(png::ColorType::Rgba);
    encoder.set_depth(png::BitDepth::Eight);
    encoder.write_header().and_then(|mut w| w.write_image_data(&out)).map_err(|e| err(&e))
}

/// The themed version of `source` in `dir`, as `<n>.svg` or `<n>.png`
fn draw(source: &Path, dir: &Path, n: usize, p: &Palette, light: bool, ramp: &Swatches) -> Result<PathBuf, String> {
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
    let ramp = swatches(&p).ok_or("the theme lacks a colour")?;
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
                let _ = writeln!(index, "{name}\t{}", out.display());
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
        assert_eq!(out, format!("<rect fill=\"{}\" clip-path=\"url(#abcdef)\"/>", p["blue"]));
        assert!(by_role("<rect fill=\"#9dbbd6\" stroke=\"#ff0000\"/>", &p, false).is_none());
        assert!(by_role("<rect/>", &p, false).is_none());
    }

    #[test]
    fn a_pixel_takes_the_closest_colour_of_the_theme() {
        let p: Palette = [
            ("background", "#101010"),
            ("text", "#f0f0f0"),
            ("red", "#c85050"),
            ("orange", "#c88c50"),
            ("yellow", "#c8b450"),
            ("green", "#50b450"),
            ("cyan", "#50b4b4"),
            ("blue", "#5050c8"),
            ("magenta", "#b450b4"),
        ]
        .map(|(k, v)| (k.to_string(), v.to_string()))
        .into();
        let s = swatches(&p).unwrap();
        let is = |px: Rgb, hex: &str| nearest(&s, px) == parse_hex(hex).unwrap();
        assert!(is([255, 0, 0], "#c85050") && is([0, 200, 0], "#50b450") && is([20, 20, 255], "#5050c8"));
        // Greys stay neutral, from the dark end to the light one
        assert!(is([0, 0, 0], "#101010") && is([255, 255, 255], "#f0f0f0"));
        // Every result is a colour of the theme
        let known: Vec<Rgb> = s.colours.iter().map(|(c, _)| *c).collect();
        assert!(known.contains(&nearest(&s, [120, 60, 200])));
    }

    #[test]
    fn hidden_launchers_and_actions_are_ignored() {
        assert_eq!(icon_of("[Desktop Entry]\nIcon=a\n[Desktop Action x]\nIcon=b\n").as_deref(), Some("a"));
        assert_eq!(icon_of("[Desktop Entry]\nNoDisplay=true\nIcon=a\n"), None);
    }
}
