// Throughput per application, for the card of the network tooltip (`info traffic`): bytes of every TCP socket
// (netlink sock_diag, tcp_info bytes_received / bytes_acked, no privilege needed) between two samples, summed per
// process (socket inode -> pid through /proc/PID/fd). Sockets of processes we cannot read (services of other users,
// root) are summed per user. Connections inside the machine (loopback: a mail client and its local bridge) are left out. What TCP does not show (UDP and QUIC, connections closed between two samples) is the
// "Other traffic" row: interface counters minus the sockets.
use crate::i18n::{num, tr, trf, unit};
use crate::info::card;
use crate::{counter, default_iface};
use std::{collections::HashMap, fs, mem, time::Instant};

const SOCK_DIAG_BY_FAMILY: u16 = 20;
const INET_DIAG_INFO: u16 = 2;
const DIAG_MSG_LEN: usize = 72; // struct inet_diag_msg
const TCP_LISTEN: u32 = 10;

// One TCP socket: owner, bytes received and sent (acknowledged)
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Sock {
    pub inode: u32,
    pub uid: u32,
    pub rx: u64,
    pub tx: u64,
}

pub struct Sample {
    at: Instant,
    socks: HashMap<u32, Sock>,
    iface: Option<String>,
    rx: u64,
    tx: u64,
}

fn u32_at(b: &[u8], o: usize) -> u32 {
    b.get(o..o + 4).map_or(0, |s| u32::from_ne_bytes(s.try_into().unwrap()))
}
fn u64_at(b: &[u8], o: usize) -> u64 {
    b.get(o..o + 8).map_or(0, |s| u64::from_ne_bytes(s.try_into().unwrap()))
}

// Remote address of a socket (inet_diag_sockid.idiag_dst) inside the machine: 127.0.0.0/8, ::1, ::ffff:127.x
pub fn loopback(family: u8, dst: &[u8]) -> bool {
    if family == libc::AF_INET as u8 {
        return dst[0] == 127;
    }
    let v4mapped = dst[..10].iter().all(|b| *b == 0) && dst[10] == 0xff && dst[11] == 0xff;
    (dst[..15].iter().all(|b| *b == 0) && dst[15] == 1) || (v4mapped && dst[12] == 127)
}

// Sockets of one netlink reply buffer; None at the end of the dump (NLMSG_DONE or NLMSG_ERROR)
pub fn parse(buf: &[u8], out: &mut Vec<Sock>) -> Option<()> {
    let mut o = 0;
    while o + 16 <= buf.len() {
        let len = u32_at(buf, o) as usize;
        let kind = u16::from_ne_bytes([buf[o + 4], buf[o + 5]]);
        if len < 16 || o + len > buf.len() {
            return None;
        }
        if kind == libc::NLMSG_DONE as u16 || kind == libc::NLMSG_ERROR as u16 {
            return None;
        }
        let msg = &buf[o + 16..o + len];
        if kind == SOCK_DIAG_BY_FAMILY && msg.len() >= DIAG_MSG_LEN {
            let (uid, inode) = (u32_at(msg, 64), u32_at(msg, 68));
            if loopback(msg[0], &msg[24..40]) {
                o += (len + 3) & !3;
                continue;
            }
            let mut a = DIAG_MSG_LEN;
            while a + 4 <= msg.len() {
                let alen = u16::from_ne_bytes([msg[a], msg[a + 1]]) as usize;
                let atype = u16::from_ne_bytes([msg[a + 2], msg[a + 3]]);
                if alen < 4 || a + alen > msg.len() {
                    break;
                }
                // struct tcp_info: tcpi_bytes_acked at 120, tcpi_bytes_received at 128
                if atype == INET_DIAG_INFO && alen >= 4 + 136 {
                    let info = &msg[a + 4..a + alen];
                    out.push(Sock { inode, uid, rx: u64_at(info, 128), tx: u64_at(info, 120) });
                }
                a += (alen + 3) & !3;
            }
        }
        o += (len + 3) & !3;
    }
    Some(())
}

// All TCP sockets (IPv4 and IPv6) but the listening ones
pub fn sockets() -> Vec<Sock> {
    let mut out = Vec::new();
    for family in [libc::AF_INET as u8, libc::AF_INET6 as u8] {
        // SAFETY: socket(2), the descriptor is closed below
        let fd = unsafe { libc::socket(libc::AF_NETLINK, libc::SOCK_DGRAM | libc::SOCK_CLOEXEC, libc::NETLINK_SOCK_DIAG) };
        if fd < 0 {
            return out;
        }
        // nlmsghdr (16) + inet_diag_req_v2 (56): family, protocol, ext, pad, states, then a zero inet_diag_sockid
        let mut req = [0u8; 72];
        req[0..4].copy_from_slice(&72u32.to_ne_bytes());
        req[4..6].copy_from_slice(&SOCK_DIAG_BY_FAMILY.to_ne_bytes());
        req[6..8].copy_from_slice(&((libc::NLM_F_REQUEST | libc::NLM_F_DUMP) as u16).to_ne_bytes());
        req[16] = family;
        req[17] = libc::IPPROTO_TCP as u8;
        req[18] = 1 << (INET_DIAG_INFO - 1);
        req[20..24].copy_from_slice(&(!(1u32 << TCP_LISTEN)).to_ne_bytes());
        // SAFETY: a zeroed sockaddr_nl (kernel as destination), buffers owned by this function
        unsafe {
            let mut sa: libc::sockaddr_nl = mem::zeroed();
            sa.nl_family = libc::AF_NETLINK as u16;
            let sent = libc::sendto(
                fd,
                req.as_ptr().cast(),
                req.len(),
                0,
                (&sa as *const libc::sockaddr_nl).cast(),
                mem::size_of::<libc::sockaddr_nl>() as u32,
            );
            let mut buf = vec![0u8; 32768];
            if sent > 0 {
                loop {
                    let n = libc::recv(fd, buf.as_mut_ptr().cast(), buf.len(), 0);
                    if n <= 0 || parse(&buf[..n as usize], &mut out).is_none() {
                        break;
                    }
                }
            }
            libc::close(fd);
        }
    }
    out
}

impl Sample {
    pub fn since(&self, earlier: &Sample) -> std::time::Duration {
        self.at.duration_since(earlier.at)
    }
}

pub fn sample() -> Sample {
    let iface = default_iface();
    let (rx, tx) = iface.as_deref().map_or((0, 0), |i| (counter(i, "rx_bytes"), counter(i, "tx_bytes")));
    Sample { at: Instant::now(), socks: sockets().into_iter().map(|s| (s.inode, s)).collect(), iface, rx, tx }
}

// Bytes per socket between two samples: a socket absent from the first one was opened in between (all its bytes)
pub fn deltas(prev: &HashMap<u32, Sock>, cur: &HashMap<u32, Sock>) -> Vec<Sock> {
    cur.values()
        .map(|s| match prev.get(&s.inode) {
            Some(p) => Sock { rx: s.rx.saturating_sub(p.rx), tx: s.tx.saturating_sub(p.tx), ..*s },
            None => *s,
        })
        .filter(|s| s.rx + s.tx > 0)
        .collect()
}

// Socket inode -> process name, for the processes whose descriptors we can read
fn owners(inodes: &[u32]) -> HashMap<u32, String> {
    let mut map = HashMap::new();
    for e in fs::read_dir("/proc").into_iter().flatten().flatten() {
        let pid = e.file_name();
        let Some(pid) = pid.to_str().filter(|p| p.bytes().all(|c| c.is_ascii_digit())) else { continue };
        let Ok(fds) = fs::read_dir(format!("/proc/{pid}/fd")) else { continue };
        let mut name = None;
        for fd in fds.flatten() {
            let Ok(link) = fs::read_link(fd.path()) else { continue };
            let Some(ino) = link.to_str().and_then(|l| l.strip_prefix("socket:[")?.strip_suffix(']')?.parse::<u32>().ok()) else {
                continue;
            };
            if inodes.contains(&ino) {
                let n = name.get_or_insert_with(|| {
                    fs::read_to_string(format!("/proc/{pid}/comm")).map(|s| s.trim().to_string()).unwrap_or_default()
                });
                map.insert(ino, n.clone());
            }
        }
    }
    map
}

fn user_name(uid: u32) -> String {
    fs::read_to_string("/etc/passwd")
        .unwrap_or_default()
        .lines()
        .find_map(|l| {
            let f: Vec<&str> = l.split(':').collect();
            (f.len() > 2 && f[2].parse() == Ok(uid)).then(|| f[0].to_string())
        })
        .unwrap_or_else(|| uid.to_string())
}

// One unit for the whole card, from the busiest row: KiB/s, else MiB/s or GiB/s (never B/s, the rows compare at a glance)
pub fn scale(max: f64) -> (f64, &'static str) {
    if max >= 1024.0 * 1024.0 * 1024.0 {
        (1024.0 * 1024.0 * 1024.0, "GiB")
    } else if max >= 1024.0 * 1024.0 {
        (1024.0 * 1024.0, "MiB")
    } else {
        (1024.0, "KiB")
    }
}

fn rate(rx: f64, tx: f64, (div, u): (f64, &str)) -> String {
    let u = unit(u);
    format!("↓ {} {u}/s  ↑ {} {u}/s", num(rx / div, 1), num(tx / div, 1))
}

// Rows of the card: the busiest applications first (at most 6), then what TCP does not show, then the total
pub fn rows(per: &[(String, u64, u64)], secs: f64, total: (u64, u64)) -> Vec<(String, String)> {
    let mut groups: HashMap<&str, (u64, u64)> = HashMap::new();
    for (n, rx, tx) in per {
        let g = groups.entry(n.as_str()).or_default();
        g.0 += rx;
        g.1 += tx;
    }
    let mut list: Vec<(&str, (u64, u64))> = groups.into_iter().collect();
    list.sort_by(|a, b| (b.1.0 + b.1.1).cmp(&(a.1.0 + a.1.1)).then(a.0.cmp(b.0)));
    // Under 1 KiB/s: noise (keep-alives), left out
    let floor = (1024.0 * secs) as u64;
    let (srx, stx) = list.iter().fold((0, 0), |a, (_, (rx, tx))| (a.0 + rx, a.1 + tx));
    let (orx, otx) = (total.0.saturating_sub(srx), total.1.saturating_sub(stx));
    let sc = scale(*[total.0, total.1, srx, stx].iter().max().unwrap_or(&0) as f64 / secs);
    let mut out: Vec<(String, String)> = list
        .iter()
        .filter(|(_, (rx, tx))| rx + tx >= floor)
        .take(6)
        .map(|(n, (rx, tx))| (n.to_string(), rate(*rx as f64 / secs, *tx as f64 / secs, sc)))
        .collect();
    if out.is_empty() {
        out.push((tr("Applications").into(), tr("no traffic").into()));
    }
    if orx + otx >= floor {
        out.push((tr("Other traffic").into(), rate(orx as f64 / secs, otx as f64 / secs, sc)));
    }
    out.push((tr("Total").into(), rate(total.0 as f64 / secs, total.1 as f64 / secs, sc)));
    out
}

// Card between two samples (None: no earlier sample of the same interface, measure again later)
pub fn traffic(title: &str, prev: Option<&Sample>, cur: &Sample) -> Option<String> {
    let hint = tr("click: network panel · right click: network menu");
    let Some(iface) = cur.iface.as_deref() else {
        return Some(card(tr("Offline"), hint, &[]));
    };
    let prev = prev.filter(|p| p.iface.as_deref() == Some(iface))?;
    let secs = cur.at.duration_since(prev.at).as_secs_f64();
    if secs < 0.2 {
        return None;
    }
    let d = deltas(&prev.socks, &cur.socks);
    let inodes: Vec<u32> = d.iter().map(|s| s.inode).collect();
    let names = owners(&inodes);
    let mut users = HashMap::new();
    let per: Vec<(String, u64, u64)> = d
        .iter()
        .map(|s| {
            let n = names
                .get(&s.inode)
                .cloned()
                .unwrap_or_else(|| users.entry(s.uid).or_insert_with(|| trf("System (%1)", &[&user_name(s.uid)])).clone());
            (n, s.rx, s.tx)
        })
        .collect();
    let total = (cur.rx.saturating_sub(prev.rx), cur.tx.saturating_sub(prev.tx));
    let rows = rows(&per, secs, total);
    let rows: Vec<(&str, String)> = rows.iter().map(|(k, v)| (k.as_str(), v.clone())).collect();
    Some(card(if title.is_empty() { iface } else { title }, hint, &rows))
}

// First card of a hover, before a second sample exists
pub fn measuring(title: &str) -> String {
    card(title, tr("click: network panel · right click: network menu"), &[(tr("Applications"), tr("measuring…").into())])
}

#[cfg(test)]
mod tests {
    use super::*;

    fn msg(inode: u32, uid: u32, rx: u64, tx: u64) -> Vec<u8> {
        msg_to(inode, uid, rx, tx, [93, 184, 216, 34])
    }
    fn msg_to(inode: u32, uid: u32, rx: u64, tx: u64, dst: [u8; 4]) -> Vec<u8> {
        let mut info = vec![0u8; 232];
        info[120..128].copy_from_slice(&tx.to_ne_bytes());
        info[128..136].copy_from_slice(&rx.to_ne_bytes());
        let mut m = vec![0u8; DIAG_MSG_LEN];
        m[0] = libc::AF_INET as u8;
        m[24..28].copy_from_slice(&dst);
        m[64..68].copy_from_slice(&uid.to_ne_bytes());
        m[68..72].copy_from_slice(&inode.to_ne_bytes());
        m.extend(((4 + info.len()) as u16).to_ne_bytes());
        m.extend(INET_DIAG_INFO.to_ne_bytes());
        m.extend(info);
        let mut h = vec![0u8; 16];
        h[0..4].copy_from_slice(&((16 + m.len()) as u32).to_ne_bytes());
        h[4..6].copy_from_slice(&SOCK_DIAG_BY_FAMILY.to_ne_bytes());
        h.extend(m);
        h
    }

    #[test]
    fn parses_tcp_info_bytes() {
        let mut buf = msg(7, 1000, 500, 20);
        buf.extend(msg(8, 0, 1, 2));
        // A connection inside the machine (fili-mail and its local bridge) is not network traffic
        buf.extend(msg_to(9, 1000, 9999, 9999, [127, 0, 0, 1]));
        let mut out = Vec::new();
        assert!(parse(&buf, &mut out).is_some());
        assert_eq!(out, vec![Sock { inode: 7, uid: 1000, rx: 500, tx: 20 }, Sock { inode: 8, uid: 0, rx: 1, tx: 2 }]);
        let mut done = vec![0u8; 16];
        done[0] = 16;
        done[4..6].copy_from_slice(&(libc::NLMSG_DONE as u16).to_ne_bytes());
        assert!(parse(&done, &mut out).is_none());
        let mut v6 = [0u8; 16];
        v6[15] = 1;
        assert!(loopback(libc::AF_INET6 as u8, &v6));
        v6[15] = 0;
        v6[10..13].copy_from_slice(&[0xff, 0xff, 127]);
        assert!(loopback(libc::AF_INET6 as u8, &v6));
        v6[12] = 10;
        assert!(!loopback(libc::AF_INET6 as u8, &v6));
    }

    #[test]
    fn real_dump_does_not_fail() {
        // Whatever the machine: the netlink request is accepted and every socket is well formed
        for s in sockets() {
            assert!(s.inode > 0 || s.rx + s.tx == 0);
        }
    }

    #[test]
    fn deltas_count_new_sockets_whole() {
        let s = |inode, rx, tx| Sock { inode, uid: 1000, rx, tx };
        let prev = HashMap::from([(1, s(1, 100, 10)), (2, s(2, 5, 5))]);
        let cur = HashMap::from([(1, s(1, 300, 10)), (2, s(2, 5, 5)), (3, s(3, 40, 0))]);
        let mut d = deltas(&prev, &cur);
        d.sort_by_key(|x| x.inode);
        assert_eq!(d, vec![s(1, 200, 0), s(3, 40, 0)]);
    }

    #[test]
    fn rows_group_sort_and_show_the_rest() {
        let per = vec![
            ("chrome".to_string(), 4096, 1024),
            ("claude".to_string(), 2048, 0),
            ("chrome".to_string(), 4096, 0),
            ("ntpd".to_string(), 10, 0),
        ];
        let r = rows(&per, 1.0, (20480, 1024));
        let names: Vec<&str> = r.iter().map(|(n, _)| n.as_str()).collect();
        assert_eq!(names, ["chrome", "claude", "Other traffic", "Total"]);
        assert_eq!(r[0].1, "↓ 8.0 KiB/s  ↑ 1.0 KiB/s");
        assert_eq!(r[3].1, "↓ 20.0 KiB/s  ↑ 1.0 KiB/s");
        // Same unit on every row, from the busiest one: a small row is not written in B/s or KiB/s next to MiB/s
        let big = rows(&[("curl".to_string(), 9 << 20, 0), ("claude".to_string(), 2048, 0)], 1.0, (9 << 20, 0));
        assert_eq!(big[0].1, "↓ 9.0 MiB/s  ↑ 0.0 MiB/s");
        assert_eq!(big[1].1, "↓ 0.0 MiB/s  ↑ 0.0 MiB/s");
        assert_eq!(scale(10.0).1, "KiB");
        let quiet = rows(&[], 1.0, (0, 0));
        assert_eq!(quiet[0], ("Applications".to_string(), "no traffic".to_string()));
    }
}
