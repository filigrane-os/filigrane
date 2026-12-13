// Network bytes per process: every TCP socket through netlink sock_diag (tcp_info bytes_received / bytes_acked, no
// privilege needed), between two samples, then socket inode -> process through /proc/PID/fd. Sockets of other users
// (root services) are summed per user. Loopback connections are left out. What TCP does not show (UDP and QUIC,
// connections closed between two samples) is the "other traffic": counters of the default interface minus the sockets.
// The netlink part is the one of apps/bar-stats/src/traffic.rs.
use std::{collections::HashMap, fs, mem};

const TCPDIAG_GETSOCK: u16 = 18;
const SOCK_DIAG_BY_FAMILY: u16 = 20;
const INET_DIAG_INFO: u16 = 2;
const DIAG_MSG_LEN: usize = 72; // struct inet_diag_msg
const TCP_LISTEN: u32 = 10;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Sock {
    pub inode: u32,
    pub uid: u32,
    pub rx: u64,
    pub tx: u64,
}

fn u32_at(b: &[u8], o: usize) -> u32 {
    b.get(o..o + 4).map_or(0, |s| u32::from_ne_bytes(s.try_into().unwrap()))
}
fn u64_at(b: &[u8], o: usize) -> u64 {
    b.get(o..o + 8).map_or(0, |s| u64::from_ne_bytes(s.try_into().unwrap()))
}

// Remote address of a socket (inet_diag_sockid.idiag_dst) inside the machine: 127.0.0.0/8, ::1, ::ffff:127.x
fn loopback(family: u8, dst: &[u8]) -> bool {
    if family == libc::AF_INET as u8 {
        return dst[0] == 127;
    }
    let v4mapped = dst[..10].iter().all(|b| *b == 0) && dst[10] == 0xff && dst[11] == 0xff;
    (dst[..15].iter().all(|b| *b == 0) && dst[15] == 1) || (v4mapped && dst[12] == 127)
}

// Sockets of one netlink reply buffer; None at the end of the dump (NLMSG_DONE or NLMSG_ERROR)
fn parse(buf: &[u8], out: &mut Vec<Sock>) -> Option<()> {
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
        if matches!(kind, SOCK_DIAG_BY_FAMILY | TCPDIAG_GETSOCK) && msg.len() >= DIAG_MSG_LEN && !loopback(msg[0], &msg[24..40]) {
            let (uid, inode) = (u32_at(msg, 64), u32_at(msg, 68));
            let mut a = DIAG_MSG_LEN;
            while a + 4 <= msg.len() {
                let alen = u16::from_ne_bytes([msg[a], msg[a + 1]]) as usize;
                let atype = u16::from_ne_bytes([msg[a + 2], msg[a + 3]]);
                if alen < 4 || a + alen > msg.len() {
                    break;
                }
                // struct tcp_info: tcpi_bytes_acked at 120, tcpi_bytes_received at 128
                // inode 0: closed already (TIME_WAIT, LAST-ACK), no owner and not unique; left to the other traffic
                if atype == INET_DIAG_INFO && alen >= 4 + 136 && inode != 0 {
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

// All TCP sockets (IPv4 and IPv6) but the listening ones. One dump walks the whole hash table of the kernel (several
// milliseconds, even with ten sockets), so this uses the older request TCPDIAG_GETSOCK, which answers for both families
// at once; SOCK_DIAG_BY_FAMILY would walk it twice.
pub fn sockets() -> Vec<Sock> {
    let mut out = Vec::new();
    // SAFETY: socket(2), the descriptor is closed below
    let fd = unsafe { libc::socket(libc::AF_NETLINK, libc::SOCK_DGRAM | libc::SOCK_CLOEXEC, libc::NETLINK_SOCK_DIAG) };
    if fd < 0 {
        return out;
    }
    // nlmsghdr (16) + inet_diag_req (60): family, src_len, dst_len, ext, inet_diag_sockid (48), states, dbs
    let mut req = [0u8; 76];
    req[0..4].copy_from_slice(&76u32.to_ne_bytes());
    req[4..6].copy_from_slice(&TCPDIAG_GETSOCK.to_ne_bytes());
    req[6..8].copy_from_slice(&((libc::NLM_F_REQUEST | libc::NLM_F_DUMP) as u16).to_ne_bytes());
    req[19] = 1 << (INET_DIAG_INFO - 1);
    req[68..72].copy_from_slice(&(!(1u32 << TCP_LISTEN)).to_ne_bytes());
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
    out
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

// Socket inode -> pid for the processes whose descriptors we can read, looking only for `wanted`
pub fn owners(pids: impl Iterator<Item = u32>, wanted: &[u32], out: &mut HashMap<u32, u32>) {
    let mut left = wanted.len();
    for pid in pids {
        if left == 0 {
            break;
        }
        let Ok(fds) = fs::read_dir(format!("/proc/{pid}/fd")) else { continue };
        for fd in fds.flatten() {
            let Ok(link) = fs::read_link(fd.path()) else { continue };
            let Some(ino) = link.to_str().and_then(|l| l.strip_prefix("socket:[")?.strip_suffix(']')?.parse::<u32>().ok()) else {
                continue;
            };
            if wanted.contains(&ino) && out.insert(ino, pid).is_none() {
                left = left.saturating_sub(1);
            }
        }
    }
}

pub fn user_name(uid: u32) -> String {
    fs::read_to_string("/etc/passwd")
        .unwrap_or_default()
        .lines()
        .find_map(|l| {
            let f: Vec<&str> = l.split(':').collect();
            (f.len() > 2 && f[2].parse() == Ok(uid)).then(|| f[0].to_string())
        })
        .unwrap_or_else(|| uid.to_string())
}

pub fn default_iface() -> Option<String> {
    fs::read_to_string("/proc/net/route").ok()?.lines().skip(1).find_map(|l| {
        let f: Vec<&str> = l.split_whitespace().collect();
        (f.len() > 1 && f[1] == "00000000").then(|| f[0].to_string())
    })
}

pub fn iface_bytes(iface: &str) -> (u64, u64) {
    let c = |name: &str| {
        fs::read_to_string(format!("/sys/class/net/{iface}/statistics/{name}"))
            .ok()
            .and_then(|s| s.trim().parse().ok())
            .unwrap_or(0)
    };
    (c("rx_bytes"), c("tx_bytes"))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn msg(inode: u32, uid: u32, rx: u64, tx: u64) -> Vec<u8> {
        let mut m = vec![0u8; 16 + DIAG_MSG_LEN + 4 + 136];
        let len = m.len() as u32;
        m[0..4].copy_from_slice(&len.to_ne_bytes());
        m[4..6].copy_from_slice(&SOCK_DIAG_BY_FAMILY.to_ne_bytes());
        let d = 16;
        m[d] = libc::AF_INET as u8;
        m[d + 24] = 93; // remote 93.x.x.x
        m[d + 64..d + 68].copy_from_slice(&uid.to_ne_bytes());
        m[d + 68..d + 72].copy_from_slice(&inode.to_ne_bytes());
        let a = d + DIAG_MSG_LEN;
        m[a..a + 2].copy_from_slice(&(4u16 + 136).to_ne_bytes());
        m[a + 2..a + 4].copy_from_slice(&INET_DIAG_INFO.to_ne_bytes());
        m[a + 4 + 120..a + 4 + 128].copy_from_slice(&tx.to_ne_bytes());
        m[a + 4 + 128..a + 4 + 136].copy_from_slice(&rx.to_ne_bytes());
        m
    }

    #[test]
    fn parses_tcp_info_bytes() {
        let mut buf = msg(7, 1000, 500, 20);
        buf.extend(msg(8, 0, 1, 2));
        let mut out = Vec::new();
        assert!(parse(&buf, &mut out).is_some());
        assert_eq!(out, vec![Sock { inode: 7, uid: 1000, rx: 500, tx: 20 }, Sock { inode: 8, uid: 0, rx: 1, tx: 2 }]);
    }

    #[test]
    fn deltas_count_new_sockets_whole() {
        let prev: HashMap<u32, Sock> = [(1, Sock { inode: 1, uid: 0, rx: 100, tx: 10 })].into_iter().collect();
        let cur: HashMap<u32, Sock> =
            [(1, Sock { inode: 1, uid: 0, rx: 150, tx: 10 }), (2, Sock { inode: 2, uid: 0, rx: 5, tx: 0 })].into_iter().collect();
        let mut d = deltas(&prev, &cur);
        d.sort_by_key(|s| s.inode);
        assert_eq!(d, vec![Sock { inode: 1, uid: 0, rx: 50, tx: 0 }, Sock { inode: 2, uid: 0, rx: 5, tx: 0 }]);
    }
}
