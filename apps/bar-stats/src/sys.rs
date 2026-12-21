// The libc calls without a safe Rust API, each behind a safe function: the only unsafe code of bar-stats
use std::{ffi::CStr, mem::size_of, net::Ipv4Addr};

// First IPv4 address of the interface and the length of its prefix (getifaddrs)
// The AF_INET addresses getifaddrs returns are sockaddr_in structures allocated by libc, aligned for them
#[allow(clippy::cast_ptr_alignment)]
pub fn ipv4(iface: &str) -> Option<(Ipv4Addr, u32)> {
    let mut list: *mut libc::ifaddrs = std::ptr::null_mut();
    // SAFETY: list allocated by getifaddrs, walked read-only then freed by freeifaddrs
    unsafe {
        if libc::getifaddrs(&raw mut list) != 0 {
            return None;
        }
        let mut cur = list;
        let mut found = None;
        while !cur.is_null() {
            let a = &*cur;
            if !a.ifa_addr.is_null()
                && i32::from((*a.ifa_addr).sa_family) == libc::AF_INET
                && CStr::from_ptr(a.ifa_name).to_str() == Ok(iface)
            {
                let sin = &*a.ifa_addr.cast::<libc::sockaddr_in>();
                let mask = if a.ifa_netmask.is_null() {
                    0
                } else {
                    (*a.ifa_netmask.cast::<libc::sockaddr_in>()).sin_addr.s_addr.count_ones()
                };
                found = Some((Ipv4Addr::from(u32::from_be(sin.sin_addr.s_addr)), mask));
                break;
            }
            cur = a.ifa_next;
        }
        libc::freeifaddrs(list);
        found
    }
}

// Local date of an instant (strftime)
pub fn local_time(t: i64, fmt: &CStr) -> String {
    // SAFETY: zero-initialised local structures, buffer of the given size, valid C format
    unsafe {
        let mut tm: libc::tm = std::mem::zeroed();
        libc::localtime_r(&raw const t, &raw mut tm);
        let mut buf = [0u8; 64];
        let n = libc::strftime(buf.as_mut_ptr().cast(), buf.len(), fmt.as_ptr(), &raw const tm);
        String::from_utf8_lossy(&buf[..n]).into_owned()
    }
}

// Kernel events (like `udevadm monitor --kernel`): netlink socket, group 1
pub fn uevent_socket() -> Option<i32> {
    // SAFETY: system calls on a zero-initialised structure; the descriptor stays open until the end
    unsafe {
        let fd = libc::socket(
            libc::AF_NETLINK,
            libc::SOCK_DGRAM | libc::SOCK_CLOEXEC | libc::SOCK_NONBLOCK,
            libc::NETLINK_KOBJECT_UEVENT,
        );
        if fd < 0 {
            return None;
        }
        let mut sa: libc::sockaddr_nl = std::mem::zeroed();
        sa.nl_family = libc::sa_family_t::try_from(libc::AF_NETLINK).unwrap_or_default();
        sa.nl_groups = 1;
        let sa_len = libc::socklen_t::try_from(size_of::<libc::sockaddr_nl>()).unwrap_or_default();
        if libc::bind(fd, (&raw const sa).cast(), sa_len) != 0 {
            libc::close(fd);
            return None;
        }
        Some(fd)
    }
}

/// recv(2) into `buf`: the byte count, 0 at the end, negative on error (EAGAIN included).
pub fn recv(fd: i32, buf: &mut [u8]) -> isize {
    // SAFETY: the kernel writes at most buf.len() bytes into a buffer we borrow mutably
    unsafe { libc::recv(fd, buf.as_mut_ptr().cast(), buf.len(), 0) }
}

/// read(2) into `buf`: the byte count, 0 at the end, negative on error (EAGAIN included).
pub fn read(fd: i32, buf: &mut [u8]) -> isize {
    // SAFETY: the kernel writes at most buf.len() bytes into a buffer we borrow mutably
    unsafe { libc::read(fd, buf.as_mut_ptr().cast(), buf.len()) }
}

/// Puts a descriptor of this process in non-blocking mode.
pub fn nonblock(fd: i32) {
    // SAFETY: fcntl on a descriptor number only reads and sets its flags (EBADF otherwise)
    unsafe { libc::fcntl(fd, libc::F_SETFL, libc::fcntl(fd, libc::F_GETFL) | libc::O_NONBLOCK) };
}

/// statvfs(3) of a path.
pub fn statvfs(path: &CStr) -> Option<libc::statvfs> {
    // SAFETY: statvfs is plain data, all zero is a valid value
    let mut s: libc::statvfs = unsafe { std::mem::zeroed() };
    // SAFETY: valid C string, the structure is ours and the right size
    (unsafe { libc::statvfs(path.as_ptr(), &raw mut s) } == 0).then_some(s)
}

/// The size of a memory page in bytes.
pub fn page_size() -> u64 {
    // SAFETY: sysconf only reads a system constant
    u64::try_from(unsafe { libc::sysconf(libc::_SC_PAGESIZE) }).unwrap_or(4096)
}

/// Clock ticks per second of /proc/*/stat.
pub fn clock_ticks() -> f64 {
    // SAFETY: sysconf only reads a system constant
    u32::try_from(unsafe { libc::sysconf(libc::_SC_CLK_TCK) }).map_or(100.0, f64::from)
}

/// Asks the kernel to send SIGTERM to this process when its parent dies.
pub fn term_with_parent() {
    // SAFETY: prctl only touches the attributes of this process
    unsafe { libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM) };
}

/// poll(2) on the given descriptors (negative ones are ignored), at most `timeout_ms`.
pub fn poll(fds: &mut [libc::pollfd], timeout_ms: i32) -> i32 {
    let n = libc::nfds_t::try_from(fds.len()).unwrap_or(libc::nfds_t::MAX);
    // SAFETY: n entries of a slice we borrow mutably
    unsafe { libc::poll(fds.as_mut_ptr(), n, timeout_ms) }
}

/// `_IOC(_IOC_READ, 'E', 0x18, len)`: the EVIOCGKEY request for a buffer of `len` bytes (14 bits at most).
pub fn eviocgkey(len: usize) -> libc::c_ulong {
    let len = libc::c_ulong::try_from(len).unwrap_or(0) & 0x3fff;
    (2 << 30) | (len << 16) | (libc::c_ulong::from(b'E') << 8) | 0x18
}

/// EVIOCGKEY: the key-state bitmap of an evdev device into `bits`; false when the device refuses.
pub fn evdev_keys(fd: i32, bits: &mut [u8]) -> bool {
    // SAFETY: the request encodes bits.len() (masked, never above it), so the kernel writes at most that into bits
    unsafe { libc::ioctl(fd, eviocgkey(bits.len()) as _, bits.as_mut_ptr()) >= 0 }
}

/// The real user id of this process.
pub fn uid() -> u32 {
    // SAFETY: getuid cannot fail and touches no memory
    unsafe { libc::getuid() }
}

/// Whether a process with this pid exists (kill with signal 0 sends nothing).
pub fn alive(pid: i32) -> bool {
    // SAFETY: signal 0 only checks the pid, nothing is delivered
    unsafe { libc::kill(pid, 0) == 0 }
}

/// One `NETLINK_SOCK_DIAG` request (`req`, a complete netlink message): hands every reply datagram to `each`
/// until the dump ends or `each` returns false. False when no socket could be opened.
pub fn sock_diag(req: &[u8], mut each: impl FnMut(&[u8]) -> bool) -> bool {
    // SAFETY: socket(2) only returns a descriptor, closed below
    let fd = unsafe { libc::socket(libc::AF_NETLINK, libc::SOCK_DGRAM | libc::SOCK_CLOEXEC, libc::NETLINK_SOCK_DIAG) };
    if fd < 0 {
        return false;
    }
    // SAFETY: sockaddr_nl is plain data, all zero means the kernel as destination
    let mut sa: libc::sockaddr_nl = unsafe { std::mem::zeroed() };
    sa.nl_family = libc::sa_family_t::try_from(libc::AF_NETLINK).unwrap_or_default();
    let sa_len = libc::socklen_t::try_from(size_of::<libc::sockaddr_nl>()).unwrap_or_default();
    // SAFETY: req is read for its own length, sa is a sockaddr_nl of the size given
    let sent = unsafe { libc::sendto(fd, req.as_ptr().cast(), req.len(), 0, (&raw const sa).cast(), sa_len) };
    let mut buf = vec![0u8; 32768];
    if sent > 0 {
        while let Ok(n) = usize::try_from(recv(fd, &mut buf)) {
            if n == 0 || !each(&buf[..n]) {
                break;
            }
        }
    }
    // SAFETY: closes the descriptor opened above, used nowhere else
    unsafe { libc::close(fd) };
    true
}

#[cfg(test)]
mod tests {
    #[test]
    fn ioctl_number() {
        assert_eq!(super::eviocgkey(96), 0x8060_4518);
    }
}
