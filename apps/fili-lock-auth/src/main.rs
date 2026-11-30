//! fili-lock-auth: the other ways to unlock the lock screen (fili-lock) than the password, and when they are allowed.
//!
//! - A sign drawn on a grid of 3 x 3 dots (trackpad or mouse): 4 to 9 distinct dots, numbered 1 to 9 from the top left.
//!   Only an Argon2id hash of it is kept (`$XDG_STATE_HOME/filigrane/lock/sign`, mode 0600).
//! - A fingerprint: checked by PAM (pam_fprintd, `~/.config/fili-lock/pam/fili-lock-fingerprint`) inside fili-lock;
//!   this tool only says whether it is on and counts its failures.
//!
//! The password always works, and is the only way after a restart, after MAX_FAILURES failed signs or fingerprints, and
//! MAX_AGE after it was last typed (like macOS and iOS). Which ways are on: `[unlock]` of `~/.config/filigrane/lock.toml`.
//! State (boot, last password, failures): `$XDG_STATE_HOME/filigrane/lock/state`.
//!
//! The threat is someone in front of the locked screen: the files belong to the user, whose session is what the lock
//! protects. The sign is weaker than a password; it is not offered to sudo nor to the login screen.

use argon2::Argon2;
use argon2::password_hash::{PasswordHash, PasswordHasher, PasswordVerifier, SaltString, rand_core::OsRng};
use std::fs;
use std::io::{Read, Write};
use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
use std::path::PathBuf;
use std::process::ExitCode;
use std::time::{SystemTime, UNIX_EPOCH};

const MAX_FAILURES: u32 = 5;
const MAX_AGE: u64 = 48 * 3600;
const PAM_FPRINTD: [&str; 2] = ["/usr/lib/security/pam_fprintd.so", "/usr/lib64/security/pam_fprintd.so"];

// Exit codes of `sign check`
const OK: u8 = 0;
const WRONG: u8 = 1;
const USAGE: u8 = 2;
const PASSWORD: u8 = 3;

const HELP: &str = "fili-lock-auth: unlock the lock screen with a sign or a fingerprint

  status                     what is on and whether the password is required (JSON)
  enable|disable sign|fingerprint
  sign set                   store the sign (FILI_LOCK_SIGN or stdin: dots 1-9, e.g. 1478) and turn it on
  sign clear                 forget the sign and turn it off
  sign check                 compare the sign (FILI_LOCK_SIGN or stdin); exit 0 = right, 1 = wrong, 3 = password required
  password-ok                the password was typed (fili-lock): resets the failures and the 48 h delay
  fingerprint-ok             a fingerprint unlocked: resets the failures
  failed                     a fingerprint did not match: counts one failure

The password is required after a restart, after 5 failures and 48 hours after it was last typed.
";

fn env_dir(var: &str, fallback: &str) -> PathBuf {
    match std::env::var_os(var) {
        Some(v) if !v.is_empty() => PathBuf::from(v),
        _ => PathBuf::from(std::env::var_os("HOME").unwrap_or_default()).join(fallback),
    }
}
fn config_file() -> PathBuf {
    env_dir("XDG_CONFIG_HOME", ".config").join("filigrane/lock.toml")
}
fn state_dir() -> PathBuf {
    env_dir("XDG_STATE_HOME", ".local/state").join("filigrane/lock")
}
// FILI_LOCK_NOW and FILI_LOCK_BOOT_ID: for the tests
fn now() -> u64 {
    if let Some(n) = std::env::var("FILI_LOCK_NOW").ok().and_then(|v| v.parse().ok()) {
        return n;
    }
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0)
}
fn boot_id() -> String {
    std::env::var("FILI_LOCK_BOOT_ID")
        .ok()
        .or_else(|| fs::read_to_string("/proc/sys/kernel/random/boot_id").ok())
        .unwrap_or_default()
        .trim()
        .to_string()
}

/// Written atomically, readable by the user only
fn write_private(path: &PathBuf, text: &str) -> std::io::Result<()> {
    let dir = path.parent().unwrap();
    fs::create_dir_all(dir)?;
    fs::set_permissions(dir, fs::Permissions::from_mode(0o700))?;
    let tmp = dir.join(format!(".{}.tmp", path.file_name().unwrap().to_string_lossy()));
    let mut f = fs::OpenOptions::new().write(true).create(true).truncate(true).mode(0o600).open(&tmp)?;
    f.write_all(text.as_bytes())?;
    f.sync_all()?;
    fs::rename(&tmp, path)
}

#[derive(Default)]
struct Config {
    sign: bool,
    fingerprint: bool,
}
impl Config {
    fn load() -> Config {
        let mut c = Config::default();
        let text = fs::read_to_string(config_file()).unwrap_or_default();
        let mut section = String::new();
        for line in text.lines() {
            let line = line.split('#').next().unwrap_or("").trim();
            if line.starts_with('[') {
                section = line.trim_matches(|ch| ch == '[' || ch == ']').trim().to_string();
            } else if section == "unlock" {
                if let Some((k, v)) = line.split_once('=') {
                    let on = v.trim() == "true";
                    match k.trim() {
                        "sign" => c.sign = on,
                        "fingerprint" => c.fingerprint = on,
                        _ => {}
                    }
                }
            }
        }
        c
    }
    fn save(&self) -> std::io::Result<()> {
        let text = format!(
            "# Lock screen (fili-lock): other ways to unlock than the password. Written by fili-lock-auth\n\
             # (Settings > Lock Screen). The password always works, and is required after a restart, after 5 failures\n\
             # and 48 hours after it was last typed.\n\
             [unlock]\nsign = {}\nfingerprint = {}\n",
            self.sign, self.fingerprint
        );
        let path = config_file();
        fs::create_dir_all(path.parent().unwrap())?;
        fs::write(path, text)
    }
}

#[derive(Default)]
struct State {
    boot: String,
    password_at: u64,
    failures: u32,
}
impl State {
    fn load() -> State {
        let mut s = State::default();
        for line in fs::read_to_string(state_dir().join("state")).unwrap_or_default().lines() {
            match line.split_once('=') {
                Some(("boot", v)) => s.boot = v.trim().to_string(),
                Some(("password_at", v)) => s.password_at = v.trim().parse().unwrap_or(0),
                Some(("failures", v)) => s.failures = v.trim().parse().unwrap_or(0),
                _ => {}
            }
        }
        s
    }
    fn save(&self) -> std::io::Result<()> {
        write_private(
            &state_dir().join("state"),
            &format!("boot={}\npassword_at={}\nfailures={}\n", self.boot, self.password_at, self.failures),
        )
    }
    /// Why the password is the only way now ("" = it is not)
    fn password_required(&self) -> &'static str {
        if self.boot.is_empty() || self.boot != boot_id() {
            "restart"
        } else if self.failures >= MAX_FAILURES {
            "failures"
        } else if now().saturating_sub(self.password_at) > MAX_AGE {
            "time"
        } else {
            ""
        }
    }
}

/// Dots of a sign read from text: digits 1-9, anything else is a separator. Some only if 4 to 9 distinct dots.
fn parse_sign(text: &str) -> Option<String> {
    let dots: String = text.chars().filter(|c| ('1'..='9').contains(c)).collect();
    let mut seen = [false; 10];
    for c in dots.chars() {
        let i = c as usize - '0' as usize;
        if seen[i] {
            return None;
        }
        seen[i] = true;
    }
    (4..=9).contains(&dots.len()).then_some(dots)
}
fn sign_file() -> PathBuf {
    state_dir().join("sign")
}
fn sign_set() -> bool {
    fs::read_to_string(sign_file()).map(|t| PasswordHash::new(t.trim()).is_ok()).unwrap_or(false)
}
/// The sign given to `sign set` / `sign check`: FILI_LOCK_SIGN (fili-lock and Settings: the environment of a process
/// is private to its user, its arguments are not), else stdin
fn read_sign() -> String {
    if let Ok(v) = std::env::var("FILI_LOCK_SIGN") {
        return v;
    }
    let mut s = String::new();
    let _ = std::io::stdin().take(256).read_to_string(&mut s);
    s
}

fn status() -> String {
    let c = Config::load();
    let s = State::load();
    let pam = PAM_FPRINTD.iter().any(|p| fs::metadata(p).is_ok());
    format!(
        "{{\"sign\":{{\"enabled\":{},\"set\":{}}},\"fingerprint\":{{\"enabled\":{},\"pam\":{}}},\"password\":\"{}\",\"failures\":{},\"max_failures\":{}}}",
        c.sign,
        sign_set(),
        c.fingerprint,
        pam,
        s.password_required(),
        s.failures,
        MAX_FAILURES
    )
}

fn fail(msg: &str) -> ExitCode {
    eprintln!("fili-lock-auth: {msg}");
    ExitCode::from(USAGE)
}

fn run(args: &[&str]) -> Result<ExitCode, String> {
    let io = |e: std::io::Error| e.to_string();
    match args {
        ["status"] => println!("{}", status()),
        [verb @ ("enable" | "disable"), what @ ("sign" | "fingerprint")] => {
            let mut c = Config::load();
            let on = *verb == "enable";
            if *what == "sign" {
                if on && !sign_set() {
                    return Ok(fail("no sign yet: fili-lock-auth sign set"));
                }
                c.sign = on;
            } else {
                c.fingerprint = on;
            }
            c.save().map_err(io)?;
        }
        ["sign", "set"] => {
            let Some(dots) = parse_sign(&read_sign()) else {
                return Ok(fail("a sign joins 4 to 9 different dots (1-9)"));
            };
            let salt = SaltString::generate(&mut OsRng);
            let hash = Argon2::default().hash_password(dots.as_bytes(), &salt).map_err(|e| e.to_string())?;
            write_private(&sign_file(), &format!("{hash}\n")).map_err(io)?;
            let mut c = Config::load();
            c.sign = true;
            c.save().map_err(io)?;
        }
        ["sign", "clear"] => {
            match fs::remove_file(sign_file()) {
                Err(e) if e.kind() != std::io::ErrorKind::NotFound => return Err(e.to_string()),
                _ => {}
            }
            let mut c = Config::load();
            c.sign = false;
            c.save().map_err(io)?;
        }
        ["sign", "check"] => {
            let input = read_sign();
            let mut s = State::load();
            let reason = s.password_required();
            if !reason.is_empty() || !Config::load().sign {
                println!("{}", if reason.is_empty() { "off" } else { reason });
                return Ok(ExitCode::from(PASSWORD));
            }
            let stored = fs::read_to_string(sign_file()).unwrap_or_default();
            let Ok(hash) = PasswordHash::new(stored.trim()) else {
                println!("off");
                return Ok(ExitCode::from(PASSWORD));
            };
            let right = parse_sign(&input).is_some_and(|d| Argon2::default().verify_password(d.as_bytes(), &hash).is_ok());
            if right {
                s.failures = 0;
                s.save().map_err(io)?;
                return Ok(ExitCode::from(OK));
            }
            s.failures += 1;
            s.save().map_err(io)?;
            // Failures left before the password is required
            println!("{}", MAX_FAILURES.saturating_sub(s.failures));
            return Ok(ExitCode::from(if s.failures >= MAX_FAILURES { PASSWORD } else { WRONG }));
        }
        ["password-ok"] => {
            State { boot: boot_id(), password_at: now(), failures: 0 }.save().map_err(io)?;
        }
        ["fingerprint-ok"] => {
            let mut s = State::load();
            s.failures = 0;
            s.save().map_err(io)?;
        }
        ["failed"] => {
            let mut s = State::load();
            s.failures += 1;
            s.save().map_err(io)?;
        }
        ["help" | "--help" | "-h"] => print!("{HELP}"),
        _ => {
            eprint!("{HELP}");
            return Ok(ExitCode::from(USAGE));
        }
    }
    Ok(ExitCode::from(OK))
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let args: Vec<&str> = args.iter().map(String::as_str).collect();
    run(&args).unwrap_or_else(|e| fail(&e))
}

#[cfg(test)]
mod tests {
    use super::parse_sign;

    #[test]
    fn signs() {
        assert_eq!(parse_sign("1-4-7-8\n").as_deref(), Some("1478"));
        assert_eq!(parse_sign("123"), None);
        assert_eq!(parse_sign("1231"), None);
        assert_eq!(parse_sign("0000"), None);
        assert_eq!(parse_sign("123456789").as_deref(), Some("123456789"));
    }
}
