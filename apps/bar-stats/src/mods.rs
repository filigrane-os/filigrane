// Whether Mod (Super) or Alt is held right now, for the window switcher (`info mods`, reply {"held":true|false|null}).
// The switcher goes to the chosen window when the key held to open it is released; on a quick tap the key is up before
// the switcher has the keyboard, so it cannot see the release and asks here instead. One-shot read of the key state of
// every keyboard (EVIOCGKEY on /dev/input/event*, the `input` group): no event is read, nothing is kept open.
// null when no keyboard can be read (no access): the switcher then falls back on its timer.
use std::{fs, os::fd::AsRawFd, os::unix::fs::OpenOptionsExt};

const KEY_LEFTALT: usize = 56;
const KEY_RIGHTALT: usize = 100;
const KEY_LEFTMETA: usize = 125;
const KEY_RIGHTMETA: usize = 126;
const HELD: [usize; 4] = [KEY_LEFTALT, KEY_RIGHTALT, KEY_LEFTMETA, KEY_RIGHTMETA];
// KEY_MAX (0x2ff) + 1 bits
const LEN: usize = 96;

// _IOC(_IOC_READ, 'E', 0x18, len)
fn eviocgkey(len: usize) -> libc::c_ulong {
    ((2 as libc::c_ulong) << 30) | ((len as libc::c_ulong) << 16) | ((b'E' as libc::c_ulong) << 8) | 0x18
}

// Is any of the keys set in this key-state bitmap?
pub fn any_held(bits: &[u8]) -> bool {
    HELD.iter().any(|&k| bits.get(k / 8).is_some_and(|b| b & (1 << (k % 8)) != 0))
}

pub fn held() -> Option<bool> {
    let mut read_any = false;
    for entry in fs::read_dir("/dev/input").ok()?.flatten() {
        if !entry.file_name().to_string_lossy().starts_with("event") {
            continue;
        }
        let Ok(f) = fs::OpenOptions::new().read(true).custom_flags(libc::O_NONBLOCK | libc::O_CLOEXEC).open(entry.path()) else {
            continue;
        };
        let mut bits = [0u8; LEN];
        // SAFETY: the buffer is LEN bytes, the size encoded in the request
        if unsafe { libc::ioctl(f.as_raw_fd(), eviocgkey(LEN) as _, bits.as_mut_ptr()) } < 0 {
            continue;
        }
        read_any = true;
        if any_held(&bits) {
            return Some(true);
        }
    }
    read_any.then_some(false)
}

pub fn json() -> String {
    match held() {
        Some(h) => format!(r#"{{"held":{h}}}"#),
        None => r#"{"held":null}"#.to_string(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_modifier_bits() {
        let mut bits = [0u8; LEN];
        assert!(!any_held(&bits));
        bits[KEY_LEFTMETA / 8] |= 1 << (KEY_LEFTMETA % 8);
        assert!(any_held(&bits));
        let mut other = [0u8; LEN];
        other[30 / 8] |= 1 << (30 % 8); // KEY_A
        assert!(!any_held(&other));
    }

    #[test]
    fn ioctl_number() {
        assert_eq!(eviocgkey(96), 0x8060_4518);
    }
}
