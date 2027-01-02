// The libc calls without a safe Rust API, each behind a safe function
use std::net::Ipv4Addr;

/// Sends `sig` to `pid` (0 only checks that it exists); true when the kernel accepted it.
/// A pid above `i32::MAX` names no process: nothing is sent.
pub fn signal(pid: u32, sig: i32) -> bool {
    let Ok(pid) = i32::try_from(pid) else { return false };
    // SAFETY: kill(2) only sends a signal (or checks the pid), it touches no memory of ours
    unsafe { libc::kill(pid, sig) == 0 }
}

/// Whether standard output is a terminal.
pub fn stdout_is_tty() -> bool {
    // SAFETY: isatty only inspects descriptor 1
    unsafe { libc::isatty(1) == 1 }
}

/// A set of signals blocked in every thread, waited for by one of them.
pub struct Signals(libc::sigset_t);

/// Blocks `signals` in this thread and in every thread started after it; a dedicated thread waits for them.
pub fn block_signals(signals: &[i32]) -> Signals {
    // SAFETY: sigset_t is plain data, all zero is valid and sigemptyset initialises it anyway
    let mut set: libc::sigset_t = unsafe { std::mem::zeroed() };
    // SAFETY: the set is ours; the signal numbers are libc constants; a null old-mask pointer is allowed
    unsafe {
        libc::sigemptyset(&raw mut set);
        for &sig in signals {
            libc::sigaddset(&raw mut set, sig);
        }
        libc::pthread_sigmask(libc::SIG_BLOCK, &raw const set, std::ptr::null_mut());
    }
    Signals(set)
}

impl Signals {
    /// Waits for one of the blocked signals and returns its number.
    pub fn wait(&self) -> i32 {
        let mut sig = 0;
        // SAFETY: reads the set we own, writes into a local integer
        unsafe { libc::sigwait(&raw const self.0, &raw mut sig) };
        sig
    }
}

/// poll(2) on the given descriptors, at most `timeout_ms`.
pub fn poll(fds: &mut [libc::pollfd], timeout_ms: i32) -> i32 {
    let n = libc::nfds_t::try_from(fds.len()).unwrap_or(libc::nfds_t::MAX);
    // SAFETY: n entries of a slice we borrow mutably
    unsafe { libc::poll(fds.as_mut_ptr(), n, timeout_ms) }
}

/// The IPv4 addresses of the interfaces that are up (loopback included), without repeats, in kernel order.
// The AF_INET addresses getifaddrs returns are sockaddr_in structures allocated by libc, aligned for them
#[allow(clippy::cast_ptr_alignment)]
pub fn local_ipv4() -> Vec<Ipv4Addr> {
    let mut out = Vec::new();
    let mut ifap: *mut libc::ifaddrs = std::ptr::null_mut();
    // SAFETY: the list is allocated by getifaddrs, walked read-only, then freed once by freeifaddrs
    unsafe {
        if libc::getifaddrs(&raw mut ifap) != 0 {
            return out;
        }
        let mut cur = ifap;
        while !cur.is_null() {
            let ifa = &*cur;
            if !ifa.ifa_addr.is_null()
                && i32::from((*ifa.ifa_addr).sa_family) == libc::AF_INET
                && ifa.ifa_flags & libc::IFF_UP.cast_unsigned() != 0
            {
                let sin = &*ifa.ifa_addr.cast::<libc::sockaddr_in>();
                let ip = Ipv4Addr::from(u32::from_be(sin.sin_addr.s_addr));
                if !out.contains(&ip) {
                    out.push(ip);
                }
            }
            cur = ifa.ifa_next;
        }
        libc::freeifaddrs(ifap);
    }
    out
}
