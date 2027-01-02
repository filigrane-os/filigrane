// The merged theme values for the scripts: the same reader as the applications (fili_ui::theme), so that the generated
// files of GTK, foot and niri (fili-theme) see exactly what the windows see. Read once per call, nothing resident.
//
//   fili-theme-resolve sh [--mode dark|light] [--accent NAME]   shell assignments (eval), both modes: dark_text=..., light_text=...
//   fili-theme-resolve json [--app ID]                          the JSON the applications read
//   fili-theme-resolve list [--json]                            the themes, `*` before the one in use
//   fili-theme-resolve ids                                      the ids, one per line, in order
//   fili-theme-resolve current                                  id of the theme in use (`filigrane` when not found)
//   fili-theme-resolve path ID                                  file of a theme (fails for an unknown one)
//   fili-theme-resolve source ID                                text of a theme (`filigrane`: the embedded reference too)
//   fili-theme-resolve accents                                  names of the accents of the theme in use
//   fili-theme-resolve check FILE|ID...                         validate themes (exit 1 on an error)
use fili_ui::theme::{self, Layers};
use std::env;
use std::fmt::Write as _;
use std::path::{Path, PathBuf};
use std::process::ExitCode;

fn state(name: &str) -> String {
    let home = env::var("HOME").unwrap_or_default();
    let dir = env::var("XDG_STATE_HOME").ok().filter(|s| !s.is_empty()).unwrap_or_else(|| format!("{home}/.local/state"));
    std::fs::read_to_string(PathBuf::from(dir).join("filigrane").join(name)).unwrap_or_default().trim().to_string()
}

fn flag(args: &[String], name: &str) -> Option<String> {
    args.iter().position(|a| a == name).and_then(|i| args.get(i + 1)).cloned()
}

/// A colour as #rrggbb for the generated files (they append their own alpha): #rgb expanded, the alpha of #aarrggbb dropped
fn rrggbb(v: &str) -> String {
    if !theme::valid_color(v) {
        return v.to_string();
    }
    match v.len() {
        4 => v[1..].chars().fold(String::from("#"), |mut s, c| {
            s.push(c);
            s.push(c);
            s
        }),
        9 => format!("#{}", &v[3..]),
        _ => v.to_string(),
    }
    .to_ascii_lowercase()
}

/// 'value' for sh, quotes escaped
fn q(s: &str) -> String {
    format!("'{}'", s.replace('\'', "'\\''"))
}

/// Names of the accents offered by the theme in use: `default`, then those of its own [theme.accents] (a theme without any
/// takes the reference ones; the reference accents are not offered under a theme that has its own) and the user's
fn accent_names(l: &Layers) -> Vec<String> {
    let text = |id: &str| theme::find(id).and_then(|p| std::fs::read_to_string(p).ok());
    let accents = |text: &str| -> Vec<String> {
        theme::parse_sections(text).get("theme.accents").into_iter().flatten().map(|(n, _)| n.clone()).collect()
    };
    let mut own = text(&l.base_id).map(|t| accents(&t)).unwrap_or_default();
    if own.is_empty() {
        own = accents(theme::DEFAULT_THEME);
    }
    let user = std::fs::read_to_string(theme::global_path()).map(|t| accents(&t)).unwrap_or_default();
    let valid = l.accents();
    let mut names = vec!["default".to_string()];
    for n in own.into_iter().chain(user) {
        if valid.contains_key(&n) && !names.contains(&n) {
            names.push(n);
        }
    }
    names
}

fn sh(args: &[String]) -> String {
    let l = Layers::load(None);
    let mode = flag(args, "--mode").unwrap_or_else(|| if state("theme") == "light" { "light".into() } else { "dark".into() });
    let accents = accent_names(&l);
    let chosen = flag(args, "--accent").unwrap_or_else(|| state("accent"));
    let accent = if accents.contains(&chosen) { chosen } else { "default".into() };
    let mut out = String::new();
    let mut put = |k: &str, v: &str| {
        let _ = writeln!(out, "{k}={}", q(v));
    };
    put("mode", &mode);
    put("accent", &accent);
    put("accents", &accents.join(" "));
    put("theme_id", &l.base_id);
    put("theme_name", &l.base_name());
    put("theme_found", if l.base_found { "1" } else { "0" });
    for m in ["dark", "light"] {
        for (k, v) in l.resolve(m, &accent) {
            put(&format!("{m}_{k}"), &rrggbb(&v));
        }
        for (k, v) in l.terminal(m) {
            let v = match v {
                theme::Val::Str(s) => rrggbb(&s),
                theme::Val::List(list) => list.iter().map(|c| rrggbb(c)).collect::<Vec<_>>().join(" "),
            };
            put(&format!("{m}_term_{k}"), &v);
        }
        put(&format!("{m}_wallpaper"), &l.wallpaper(m).map(|p| p.display().to_string()).unwrap_or_default());
    }
    // The windows of the kit draw their own frame: niri then draws none around them
    put("window_frame", if l.decor(&mode).contains_key("window_frame") { "1" } else { "0" });
    for (k, v) in l.niri() {
        put(&format!("niri_{k}"), &v.to_string());
    }
    out
}

fn check(targets: &[String]) -> ExitCode {
    let mut failed = false;
    for t in targets {
        let path = if Path::new(t).is_file() { Some(PathBuf::from(t)) } else { theme::find(t) };
        let (text, dir) = match &path {
            Some(p) => match std::fs::read_to_string(p) {
                Ok(text) => (text, p.parent().map(Path::to_path_buf)),
                Err(e) => {
                    eprintln!("{t}: {e}");
                    failed = true;
                    continue;
                }
            },
            None if t == theme::DEFAULT_ID => (theme::DEFAULT_THEME.to_string(), None),
            None => {
                eprintln!("{t}: no such file or theme");
                failed = true;
                continue;
            }
        };
        let issues = theme::check(&text, dir.as_deref());
        let errors = issues.iter().filter(|i| i.error).count();
        for i in &issues {
            println!("{t}: {}: {}", if i.error { "error" } else { "warning" }, i.message);
        }
        if errors == 0 {
            println!("{t}: ok");
        }
        failed |= errors > 0;
    }
    if failed { ExitCode::FAILURE } else { ExitCode::SUCCESS }
}

fn main() -> ExitCode {
    let args: Vec<String> = env::args().skip(1).collect();
    let rest = &args[args.len().min(1)..];
    match args.first().map(String::as_str) {
        Some("sh") => print!("{}", sh(rest)),
        Some("json") => println!("{}", theme::theme_json(flag(rest, "--app").as_deref())),
        Some("current") => {
            let l = Layers::load(None);
            println!("{}", if l.base_found { l.base_id } else { theme::DEFAULT_ID.into() });
        }
        Some("ids") => theme::list().iter().for_each(|t| println!("{}", t.id)),
        Some("list") => {
            let current = Layers::load(None).base_id;
            let list = theme::list();
            if rest.iter().any(|a| a == "--json") {
                let items: Vec<String> = list
                    .iter()
                    .map(|t| {
                        let l = match &t.path {
                            Some(p) => Layers::from_texts("", "", &std::fs::read_to_string(p).unwrap_or_default()),
                            None => Layers::from_texts("", "", ""),
                        };
                        // Swatches of the cards and of the panel: background, surface, text, accent of each mode
                        let sw = |m: &str| {
                            let v = l.resolve(m, "default");
                            let c = |k: &str| theme::json_str(v.get(k).map(String::as_str).unwrap_or_default());
                            format!(
                                "{{\"background\":{},\"surface\":{},\"text\":{},\"accent\":{},\"border\":{}}}",
                                c("background"),
                                c("surface"),
                                c("text"),
                                c("accent"),
                                c("border")
                            )
                        };
                        format!(
                            "{{\"id\":{},\"name\":{},\"description\":{},\"modes\":[{}],\"user\":{},\"current\":{},\"dark\":{},\"light\":{}}}",
                            theme::json_str(&t.id),
                            theme::json_str(&t.name),
                            theme::json_str(&t.description),
                            t.modes.iter().map(|m| theme::json_str(m)).collect::<Vec<_>>().join(","),
                            t.user,
                            t.id == current,
                            sw("dark"),
                            sw("light")
                        )
                    })
                    .collect();
                println!("[{}]", items.join(","));
            } else {
                for t in list {
                    let mark = if t.id == current { "*" } else { " " };
                    let mine = if t.user { "  (yours)" } else { "" };
                    println!(
                        "{mark} {:<14} {}{}{mine}",
                        t.id,
                        t.name,
                        if t.description.is_empty() { String::new() } else { format!(": {}", t.description) }
                    );
                }
            }
        }
        Some("path") => match rest.first().and_then(|id| theme::find(id)) {
            Some(p) => println!("{}", p.display()),
            None => return ExitCode::FAILURE,
        },
        Some("source") => match rest.first().map(String::as_str) {
            Some(id) => match theme::find(id) {
                Some(p) => match std::fs::read_to_string(p) {
                    Ok(text) => print!("{text}"),
                    Err(_) => return ExitCode::FAILURE,
                },
                None if id == theme::DEFAULT_ID => print!("{}", theme::DEFAULT_THEME),
                None => return ExitCode::FAILURE,
            },
            None => return ExitCode::from(2),
        },
        Some("accents") => accent_names(&Layers::load(None)).iter().for_each(|a| println!("{a}")),
        Some("check") if !rest.is_empty() => return check(rest),
        _ => {
            eprintln!(
                "usage: fili-theme-resolve sh|json [--app ID]|list [--json]|ids|current|path ID|source ID|accents|check FILE|ID..."
            );
            return ExitCode::from(2);
        }
    }
    ExitCode::SUCCESS
}
