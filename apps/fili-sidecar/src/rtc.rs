//! The page, the signalling (one HTTP POST with the offer) and the WebRTC session (str0m, sans-IO).
//!
//! One thread serves HTTP; the WebRTC loop polls the UDP sockets (one per local IPv4 address, all on the
//! configured port) and a wake pipe that the encoder and the HTTP thread write to. Nothing polls on a timer.
//!
//! ICE-TCP (RFC 6544, passive candidates) shares the HTTP port: a connection whose first byte is not an
//! upper-case letter is RFC 4571 framing, not a request, and goes to the WebRTC loop. It is the path of a cable
//! that forwards TCP only (`adb reverse`), with one forward and one firewall rule.

use std::io::{ErrorKind, Read, Write};
use std::net::{IpAddr, SocketAddr, TcpListener, TcpStream, UdpSocket};
use std::os::fd::AsRawFd;
use std::os::unix::net::UnixStream;
use std::sync::mpsc::{self, Receiver, Sender};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use str0m::change::{SdpAnswer, SdpOffer};
use str0m::channel::ChannelId;
use str0m::format::Codec;
use str0m::media::{MediaKind, MediaTime, Mid};
use str0m::net::{Protocol, Receive, TcpType};
use str0m::{Candidate, Event, IceConnectionState, Input, Output, Rtc, RtcConfig};

use crate::display::Display;
use crate::input::InputEvent;
use crate::video::VideoEvent;

const PAGE: &str = include_str!("page.html");

/// The connected device, for `fili-sidecar status` and the bar.
#[derive(Clone, Debug, Default, serde::Serialize)]
pub struct Client {
    pub address: String,
    pub name: String,
    pub connected: bool,
}

pub type ClientSlot = Arc<Mutex<Option<Client>>>;

pub enum Ctl {
    Offer {
        offer: SdpOffer,
        peer: SocketAddr,
        /// Whether the pointer is drawn in the picture (the page), or by the device itself (`cursor=local`).
        cursor: bool,
        reply: Sender<Result<SdpAnswer, String>>,
    },
    /// An ICE-TCP connection taken from the HTTP listener.
    Tcp(TcpStream),
}

/// Wakes the WebRTC loop from another thread.
#[derive(Clone)]
pub struct Waker(Arc<UnixStream>);

impl Waker {
    pub fn wake(&self) {
        let _ = (&*self.0).write(&[1]);
    }
}

pub fn wake_pair() -> std::io::Result<(Waker, UnixStream)> {
    let (a, b) = UnixStream::pair()?;
    a.set_nonblocking(true)?;
    b.set_nonblocking(true)?;
    Ok((Waker(Arc::new(a)), b))
}

/// Local IPv4 addresses (loopback included, for a browser on this machine).
pub fn local_addresses() -> Vec<IpAddr> {
    let mut out = Vec::new();
    unsafe {
        let mut ifap: *mut libc::ifaddrs = std::ptr::null_mut();
        if libc::getifaddrs(&mut ifap) != 0 {
            return out;
        }
        let mut cur = ifap;
        while !cur.is_null() {
            let ifa = &*cur;
            if !ifa.ifa_addr.is_null()
                && (*ifa.ifa_addr).sa_family as i32 == libc::AF_INET
                && ifa.ifa_flags & libc::IFF_UP as u32 != 0
            {
                let sin = &*(ifa.ifa_addr as *const libc::sockaddr_in);
                let ip = IpAddr::V4(std::net::Ipv4Addr::from(u32::from_be(sin.sin_addr.s_addr)));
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

/// The address shown to the user: the one of the default route, else the first non-loopback one.
pub fn primary_address() -> Option<IpAddr> {
    let probe = UdpSocket::bind("0.0.0.0:0").ok()?;
    if probe.connect("192.0.2.1:9").is_ok()
        && let Ok(a) = probe.local_addr()
        && !a.ip().is_unspecified()
    {
        return Some(a.ip());
    }
    local_addresses().into_iter().find(|ip| !ip.is_loopback())
}

// ---------------------------------------------------------------------------------------------------------------
// HTTP

/// Pairing code of the session; `fili-sidecar disconnect` replaces it, so the device that was sent away cannot come back.
pub type Token = Arc<Mutex<String>>;

pub fn serve_http(listener: TcpListener, token: Token, ctl: Sender<Ctl>, waker: Waker) {
    // One thread per connection: browsers open speculative sockets that send nothing, which must not hold
    // the next request back.
    for stream in listener.incoming() {
        let Ok(stream) = stream else { continue };
        let _ = stream.set_read_timeout(Some(Duration::from_secs(5)));
        let (token, ctl, waker) = (token.clone(), ctl.clone(), waker.clone());
        std::thread::spawn(move || {
            // ICE-TCP or HTTP: look at the first byte without taking it.
            let mut first = [0u8; 1];
            match stream.peek(&mut first) {
                Ok(1) if !first[0].is_ascii_uppercase() => {
                    if ctl.send(Ctl::Tcp(stream)).is_ok() {
                        waker.wake();
                    }
                    return;
                }
                Ok(1) => {}
                _ => return,
            }
            match handle_http(stream, &token, &ctl, &waker) {
                Err(e) if matches!(e.kind(), std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut) => {}
                Err(e) => eprintln!("fili-sidecar: http: {e}"),
                Ok(()) => {}
            }
        });
    }
}

fn respond(mut s: &TcpStream, status: &str, ctype: &str, body: &[u8]) -> std::io::Result<()> {
    let head = format!(
        "HTTP/1.1 {status}\r\nContent-Type: {ctype}\r\nContent-Length: {}\r\nCache-Control: no-store\r\n\
         Connection: close\r\n\r\n",
        body.len()
    );
    s.write_all(head.as_bytes())?;
    s.write_all(body)
}

fn handle_http(mut s: TcpStream, token: &Token, ctl: &Sender<Ctl>, waker: &Waker) -> std::io::Result<()> {
    let peer = s.peer_addr()?;
    let mut buf = Vec::with_capacity(4096);
    let mut chunk = [0u8; 4096];
    let header_end = loop {
        let n = s.read(&mut chunk)?;
        if n == 0 {
            return Ok(());
        }
        buf.extend_from_slice(&chunk[..n]);
        if let Some(i) = buf.windows(4).position(|w| w == b"\r\n\r\n") {
            break i + 4;
        }
        if buf.len() > 16 * 1024 {
            return respond(&s, "431 Request Header Fields Too Large", "text/plain", b"");
        }
    };
    let head = String::from_utf8_lossy(&buf[..header_end]).into_owned();
    let mut lines = head.split("\r\n");
    let mut first = lines.next().unwrap_or("").split(' ');
    let (method, target) = (first.next().unwrap_or(""), first.next().unwrap_or(""));
    let length = lines
        .filter_map(|l| l.split_once(':'))
        .find(|(k, _)| k.eq_ignore_ascii_case("content-length"))
        .and_then(|(_, v)| v.trim().parse::<usize>().ok())
        .unwrap_or(0);
    if length > 64 * 1024 {
        return respond(&s, "413 Payload Too Large", "text/plain", b"");
    }
    let mut body = buf[header_end..].to_vec();
    while body.len() < length {
        let n = s.read(&mut chunk)?;
        if n == 0 {
            break;
        }
        body.extend_from_slice(&chunk[..n]);
    }
    let (path, query) = target.split_once('?').unwrap_or((target, ""));
    match (method, path) {
        ("GET", "/") | ("GET", "/index.html") => {
            eprintln!("fili-sidecar: page loaded by {}", peer.ip());
            respond(&s, "200 OK", "text/html; charset=utf-8", PAGE.as_bytes())
        }
        ("POST", "/offer") => {
            let given = query.split('&').find_map(|kv| kv.strip_prefix("t=")).unwrap_or("");
            let token = token.lock().unwrap().clone();
            if !same(given.as_bytes(), token.as_bytes()) {
                return respond(&s, "403 Forbidden", "text/plain", b"bad pairing code");
            }
            let offer: SdpOffer = match serde_json::from_slice(&body) {
                Ok(o) => o,
                Err(e) => return respond(&s, "400 Bad Request", "text/plain", e.to_string().as_bytes()),
            };
            let (reply, answer) = mpsc::channel();
            let cursor = !query.split('&').any(|kv| kv == "cursor=local");
            if ctl.send(Ctl::Offer { offer, peer, cursor, reply }).is_err() {
                return respond(&s, "503 Service Unavailable", "text/plain", b"");
            }
            waker.wake();
            match answer.recv_timeout(Duration::from_secs(5)) {
                Ok(Ok(a)) => respond(&s, "200 OK", "application/json", &serde_json::to_vec(&a).unwrap_or_default()),
                Ok(Err(e)) => respond(&s, "409 Conflict", "text/plain", e.as_bytes()),
                Err(_) => respond(&s, "504 Gateway Timeout", "text/plain", b""),
            }
        }
        ("POST", "/log") => {
            let given = query.split('&').find_map(|kv| kv.strip_prefix("t=")).unwrap_or("");
            let token = token.lock().unwrap().clone();
            if !same(given.as_bytes(), token.as_bytes()) {
                return respond(&s, "403 Forbidden", "text/plain", b"");
            }
            let text: String =
                String::from_utf8_lossy(&body[..body.len().min(500)]).chars().filter(|c| !c.is_control()).collect();
            eprintln!("fili-sidecar: page {}: {text}", peer.ip());
            respond(&s, "204 No Content", "text/plain", b"")
        }
        _ => respond(&s, "404 Not Found", "text/plain", b""),
    }
}

/// Comparison in constant time for equal lengths.
fn same(a: &[u8], b: &[u8]) -> bool {
    a.len() == b.len() && a.iter().zip(b).fold(0u8, |acc, (x, y)| acc | (x ^ y)) == 0
}

// ---------------------------------------------------------------------------------------------------------------
// WebRTC

#[derive(Default)]
struct HostLatency {
    since: Option<Instant>,
    frames: u32,
    encode: (u32, Duration, Duration),
    queue: (Duration, Duration),
}

impl HostLatency {
    /// `encode`: encode; `queue`: encoded to handed to WebRTC.
    fn add(&mut self, encode: Option<Duration>, queue: Duration) {
        let since = *self.since.get_or_insert_with(Instant::now);
        self.frames += 1;
        if let Some(e) = encode {
            self.encode.0 += 1;
            self.encode.1 += e;
            self.encode.2 = self.encode.2.max(e);
        }
        self.queue.0 += queue;
        self.queue.1 = self.queue.1.max(queue);
        if since.elapsed() >= Duration::from_secs(10) {
            eprintln!("fili-sidecar: {}", self.line());
            *self = HostLatency::default();
        }
    }

    fn line(&self) -> String {
        let ms = |d: Duration| d.as_secs_f64() * 1000.0;
        let mut l = format!("host: {} frames", self.frames);
        if self.encode.0 > 0 {
            l += &format!(", encode {:.1} ms (max {:.1})", ms(self.encode.1) / self.encode.0 as f64, ms(self.encode.2));
        }
        if self.frames > 0 {
            l += &format!(", queue {:.1} ms (max {:.1})", ms(self.queue.0) / self.frames as f64, ms(self.queue.1));
        }
        l
    }
}

struct Session {
    rtc: Rtc,
    mid: Option<Mid>,
    channel: Option<ChannelId>,
    connected: bool,
    /// The first frame written must be a keyframe: until then, ask for one.
    need_keyframe: bool,
    last_keyframe_request: Option<Instant>,
    /// Transport and address of the last packet taken, logged when ICE connects (Wi-Fi or cable).
    last_path: (Protocol, SocketAddr),
    /// Host side of the latency, logged every 10 s (page.html logs the device side).
    lat: HostLatency,
}

/// Most ICE-TCP connections kept at once (a browser opens one per candidate pair it checks).
const MAX_TCP: usize = 8;
/// Bytes waiting on a TCP connection past which media packets are dropped, as a congested UDP path would.
const MAX_TCP_BACKLOG: usize = 4 << 20;

/// One ICE-TCP connection: RFC 4571 frames (16-bit big-endian length, then a STUN, DTLS or SRTP packet).
struct TcpConn {
    stream: TcpStream,
    peer: SocketAddr,
    local: SocketAddr,
    rbuf: Vec<u8>,
    wbuf: Vec<u8>,
}

impl TcpConn {
    fn new(stream: TcpStream) -> std::io::Result<TcpConn> {
        stream.set_nonblocking(true)?;
        let _ = stream.set_nodelay(true);
        Ok(TcpConn { peer: stream.peer_addr()?, local: stream.local_addr()?, stream, rbuf: Vec::new(), wbuf: Vec::new() })
    }

    /// Queues one frame and writes what the socket takes; false when the connection is dead.
    fn send(&mut self, packet: &[u8]) -> bool {
        if packet.len() > u16::MAX as usize {
            return true;
        }
        if self.wbuf.len() < MAX_TCP_BACKLOG {
            self.wbuf.extend_from_slice(&(packet.len() as u16).to_be_bytes());
            self.wbuf.extend_from_slice(packet);
        }
        self.flush()
    }

    fn flush(&mut self) -> bool {
        while !self.wbuf.is_empty() {
            match (&self.stream).write(&self.wbuf) {
                Ok(0) => return false,
                Ok(n) => {
                    self.wbuf.drain(..n);
                }
                Err(e) if e.kind() == ErrorKind::WouldBlock => return true,
                Err(e) if e.kind() == ErrorKind::Interrupted => {}
                Err(_) => return false,
            }
        }
        true
    }

    /// Reads what is there; returns the complete frames, or None when the connection is closed.
    fn read(&mut self, buf: &mut [u8]) -> Option<Vec<Vec<u8>>> {
        loop {
            match (&self.stream).read(buf) {
                Ok(0) => return None,
                Ok(n) => self.rbuf.extend_from_slice(&buf[..n]),
                Err(e) if e.kind() == ErrorKind::WouldBlock => break,
                Err(e) if e.kind() == ErrorKind::Interrupted => {}
                Err(_) => return None,
            }
        }
        Some(take_frames(&mut self.rbuf))
    }
}

/// Splits the complete RFC 4571 frames off the front of `buf`.
fn take_frames(buf: &mut Vec<u8>) -> Vec<Vec<u8>> {
    let mut out = Vec::new();
    let mut at = 0;
    while buf.len() - at >= 2 {
        let len = u16::from_be_bytes([buf[at], buf[at + 1]]) as usize;
        if buf.len() - at - 2 < len {
            break;
        }
        out.push(buf[at + 2..at + 2 + len].to_vec());
        at += 2 + len;
    }
    buf.drain(..at);
    out
}

/// Which candidates the answer offers: `FILI_SIDECAR_ICE=udp` or `tcp` keeps one kind (diagnostics, tests).
fn ice_kinds() -> (bool, bool) {
    match std::env::var("FILI_SIDECAR_ICE").as_deref() {
        Ok("udp") => (true, false),
        Ok("tcp") => (false, true),
        _ => (true, true),
    }
}

pub struct Loop {
    pub sockets: Vec<UdpSocket>,
    pub wake_rx: UnixStream,
    pub ctl: Receiver<Ctl>,
    pub frames: Receiver<VideoEvent>,
    /// Makes the virtual display of a session (after its offer is answered).
    pub open_display: Box<dyn Fn(bool) -> Result<Display, String>>,
    pub client: ClientSlot,
    pub on_client_change: Box<dyn Fn() + Send>,
    pub stop: Arc<std::sync::atomic::AtomicBool>,
    /// Set by `fili-sidecar disconnect`: drop the device.
    pub kick: Arc<std::sync::atomic::AtomicBool>,
}

impl Loop {
    pub fn run(self) -> Result<(), String> {
        let mut session: Option<Session> = None;
        let mut display: Option<Display> = None;
        let mut tcp: Vec<TcpConn> = Vec::new();
        let mut buf = vec![0u8; 65536];
        let mut timeout = Instant::now() + Duration::from_secs(3600);
        loop {
            if self.stop.load(std::sync::atomic::Ordering::Relaxed) {
                return Ok(());
            }
            // Drive str0m until it only waits.
            if let Some(s) = session.as_mut() {
                timeout = self.drive(s, display.as_ref(), &mut tcp);
                if !s.rtc.is_alive() {
                    eprintln!("fili-sidecar: device disconnected");
                    session = None;
                    display = None;
                    *self.client.lock().unwrap() = None;
                    (self.on_client_change)();
                    timeout = Instant::now() + Duration::from_secs(3600);
                }
            }

            let wait = timeout.saturating_duration_since(Instant::now());
            let mut fds: Vec<libc::pollfd> = std::iter::once(self.wake_rx.as_raw_fd())
                .chain(self.sockets.iter().map(|s| s.as_raw_fd()))
                .map(|fd| libc::pollfd { fd, events: libc::POLLIN, revents: 0 })
                .chain(tcp.iter().map(|c| libc::pollfd {
                    fd: c.stream.as_raw_fd(),
                    events: libc::POLLIN | if c.wbuf.is_empty() { 0 } else { libc::POLLOUT },
                    revents: 0,
                }))
                .collect();
            let ms = wait.as_millis().min(i32::MAX as u128) as i32;
            let n = unsafe { libc::poll(fds.as_mut_ptr(), fds.len() as libc::nfds_t, ms) };
            if n < 0 {
                let e = std::io::Error::last_os_error();
                if e.kind() != ErrorKind::Interrupted {
                    return Err(format!("poll: {e}"));
                }
                continue;
            }

            // Wake pipe: drain it, then look at the queues.
            let mut sink = [0u8; 64];
            while (&self.wake_rx).read(&mut sink).map(|n| n > 0).unwrap_or(false) {}

            if self.kick.swap(false, std::sync::atomic::Ordering::Relaxed) {
                if let Some(mut s) = session.take() {
                    s.rtc.disconnect();
                    eprintln!("fili-sidecar: device sent away");
                }
                display = None;
                tcp.clear();
                *self.client.lock().unwrap() = None;
                (self.on_client_change)();
                timeout = Instant::now() + Duration::from_secs(3600);
            }

            while let Ok(msg) = self.ctl.try_recv() {
                let (offer, peer, cursor, reply) = match msg {
                    Ctl::Offer { offer, peer, cursor, reply } => (offer, peer, cursor, reply),
                    Ctl::Tcp(stream) => {
                        match TcpConn::new(stream) {
                            Ok(c) => {
                                if tcp.len() >= MAX_TCP {
                                    tcp.remove(0);
                                }
                                tcp.push(c);
                            }
                            Err(e) => eprintln!("fili-sidecar: ice-tcp: {e}"),
                        }
                        continue;
                    }
                };
                if session.as_ref().is_some_and(|s| s.rtc.is_alive() && s.connected) {
                    let _ = reply.send(Err("another device is already connected".into()));
                    continue;
                }
                match self.accept(offer) {
                    Ok((s, answer)) => {
                        eprintln!("fili-sidecar: offer from {peer}");
                        session = Some(s);
                        *self.client.lock().unwrap() =
                            Some(Client { address: peer.ip().to_string(), name: String::new(), connected: false });
                        (self.on_client_change)();
                        let _ = reply.send(Ok(answer));
                        // The output appears now, while ICE and DTLS connect, and not before a device is there.
                        if display.as_ref().is_some_and(|d| d.cursor != cursor) {
                            display = None;
                        }
                        if display.is_none() {
                            match (self.open_display)(cursor) {
                                Ok(d) => display = Some(d),
                                Err(e) => {
                                    eprintln!("fili-sidecar: display: {e}");
                                    if let Some(s) = session.as_mut() {
                                        s.rtc.disconnect();
                                    }
                                }
                            }
                        }
                    }
                    Err(e) => {
                        let _ = reply.send(Err(e));
                    }
                }
            }

            while let Ok(ev) = self.frames.try_recv() {
                match ev {
                    VideoEvent::Error(e) => return Err(format!("video: {e}")),
                    VideoEvent::Frame(frame) => {
                        let Some(s) = session.as_mut() else { continue };
                        let (true, Some(mid)) = (s.connected, s.mid) else { continue };
                        if s.need_keyframe && !is_keyframe(&frame.data) {
                            continue;
                        }
                        s.need_keyframe = false;
                        let Some(writer) = s.rtc.writer(mid) else { continue };
                        let Some(pt) = pick_h264(&writer) else {
                            eprintln!("fili-sidecar: the browser offered no usable H.264");
                            s.rtc.disconnect();
                            continue;
                        };
                        let time = MediaTime::from_90khz(frame.rtp_time);
                        s.lat.add(frame.encode, frame.at.elapsed());
                        if let Err(e) = writer.write(pt, frame.at, time, frame.data) {
                            eprintln!("fili-sidecar: write: {e:?}");
                            s.rtc.disconnect();
                        }
                    }
                }
            }

            // Network.
            for sock in &self.sockets {
                loop {
                    let (len, source) = match sock.recv_from(&mut buf) {
                        Ok(v) => v,
                        Err(e) if e.kind() == ErrorKind::WouldBlock => break,
                        Err(e) => {
                            eprintln!("fili-sidecar: udp: {e}");
                            break;
                        }
                    };
                    let Some(s) = session.as_mut() else { continue };
                    let Ok(contents) = buf[..len].try_into() else { continue };
                    let destination = sock.local_addr().map_err(|e| e.to_string())?;
                    let input = Input::Receive(Instant::now(), Receive { proto: Protocol::Udp, source, destination, contents });
                    if s.rtc.accepts(&input)
                        && let Err(e) = {
                            s.last_path = (Protocol::Udp, source);
                            s.rtc.handle_input(input)
                        }
                    {
                        eprintln!("fili-sidecar: rtc: {e:?}");
                        s.rtc.disconnect();
                    }
                }
            }
            tcp.retain_mut(|c| {
                if !c.flush() {
                    return false;
                }
                let Some(frames) = c.read(&mut buf) else { return false };
                let Some(s) = session.as_mut() else { return true };
                for frame in frames {
                    let Ok(contents) = frame.as_slice().try_into() else { continue };
                    let input = Input::Receive(
                        Instant::now(),
                        Receive { proto: Protocol::Tcp, source: c.peer, destination: c.local, contents },
                    );
                    if s.rtc.accepts(&input)
                        && let Err(e) = {
                            s.last_path = (Protocol::Tcp, c.peer);
                            s.rtc.handle_input(input)
                        }
                    {
                        eprintln!("fili-sidecar: rtc: {e:?}");
                        s.rtc.disconnect();
                    }
                }
                true
            });
            if let Some(s) = session.as_mut()
                && Instant::now() >= timeout
            {
                let _ = s.rtc.handle_input(Input::Timeout(Instant::now()));
            }
        }
    }

    fn accept(&self, offer: SdpOffer) -> Result<(Session, SdpAnswer), String> {
        let mut rtc = RtcConfig::new().clear_codecs().enable_h264(true).set_ice_lite(true).build(Instant::now());
        let (udp, tcp) = ice_kinds();
        for sock in &self.sockets {
            let addr = sock.local_addr().map_err(|e| e.to_string())?;
            if udp && let Ok(c) = Candidate::host(addr, "udp") {
                rtc.add_local_candidate(c);
            }
            // The HTTP listener takes the TCP connections on the same address and port.
            if tcp && let Ok(c) = Candidate::builder().tcp().host(addr).tcptype(TcpType::Passive).build() {
                rtc.add_local_candidate(c);
            }
        }
        let answer = rtc.sdp_api().accept_offer(offer).map_err(|e| format!("offer: {e:?}"))?;
        Ok((
            Session {
                rtc,
                mid: None,
                channel: None,
                connected: false,
                need_keyframe: true,
                last_keyframe_request: None,
                last_path: (Protocol::Udp, SocketAddr::from(([0, 0, 0, 0], 0))),
                lat: HostLatency::default(),
            },
            answer,
        ))
    }

    /// Polls str0m: sends what it has to send, handles its events, returns when it next needs time.
    fn drive(&self, s: &mut Session, display: Option<&Display>, tcp: &mut Vec<TcpConn>) -> Instant {
        loop {
            let out = match s.rtc.poll_output() {
                Ok(o) => o,
                Err(e) => {
                    eprintln!("fili-sidecar: rtc: {e:?}");
                    s.rtc.disconnect();
                    return Instant::now() + Duration::from_secs(1);
                }
            };
            match out {
                Output::Timeout(t) => {
                    // Ask for a keyframe until one is written (throttled).
                    if s.connected && s.need_keyframe {
                        let due = s.last_keyframe_request.is_none_or(|t| t.elapsed() > Duration::from_millis(300));
                        if due && let Some(d) = display {
                            d.request_keyframe();
                            s.last_keyframe_request = Some(Instant::now());
                        }
                    }
                    return t;
                }
                Output::Transmit(t) if t.proto == Protocol::Tcp => {
                    if let Some(i) = tcp.iter().position(|c| c.peer == t.destination && c.local == t.source)
                        && !tcp[i].send(&t.contents)
                    {
                        tcp.remove(i);
                    }
                }
                Output::Transmit(t) => {
                    if let Some(sock) = self.sockets.iter().find(|k| k.local_addr().ok() == Some(t.source)) {
                        let _ = sock.send_to(&t.contents, t.destination);
                    }
                }
                Output::Event(ev) => self.event(s, ev, display),
            }
        }
    }

    fn event(&self, s: &mut Session, ev: Event, display: Option<&Display>) {
        match ev {
            Event::IceConnectionStateChange(IceConnectionState::Disconnected) => s.rtc.disconnect(),
            Event::Connected => {
                let (proto, addr) = s.last_path;
                eprintln!("fili-sidecar: device connected ({} from {addr})", if proto == Protocol::Tcp { "tcp" } else { "udp" });
                s.connected = true;
                s.need_keyframe = true;
                if let Some(c) = self.client.lock().unwrap().as_mut() {
                    c.connected = true;
                }
                (self.on_client_change)();
            }
            Event::MediaAdded(m) if m.kind == MediaKind::Video => s.mid = Some(m.mid),
            Event::KeyframeRequest(_) => {
                s.need_keyframe = true;
                s.last_keyframe_request = None;
                if let Some(d) = display {
                    d.request_keyframe();
                }
            }
            Event::ChannelOpen(id, _) => s.channel = Some(id),
            Event::ChannelData(d) => {
                if Some(d.id) != s.channel {
                    return;
                }
                let Ok(text) = std::str::from_utf8(&d.data) else { return };
                if let Ok(ev) = serde_json::from_str::<InputEvent>(text) {
                    if let Some(d) = display {
                        d.input(ev);
                    }
                } else if let Ok(v) = serde_json::from_str::<serde_json::Value>(text)
                    && v["t"] == "h"
                {
                    let name: String = v["name"].as_str().unwrap_or("").chars().take(80).collect();
                    if let Some(c) = self.client.lock().unwrap().as_mut() {
                        c.name = name;
                    }
                    (self.on_client_change)();
                }
            }
            _ => {}
        }
    }
}

/// H.264 payload type of the answer: packetization mode 1, constrained high first, then constrained baseline.
fn pick_h264(writer: &str0m::media::Writer) -> Option<str0m::media::Pt> {
    let mut best: Option<(u8, str0m::media::Pt)> = None;
    for p in writer.payload_params() {
        let spec = p.spec();
        if spec.codec != Codec::H264 || spec.format.packetization_mode != Some(1) {
            continue;
        }
        let rank = match spec.format.profile_level_id.map(|v| v >> 8) {
            Some(0x640c) => 3,
            Some(0x42e0) | Some(0x4de0) => 2,
            _ => 1,
        };
        if best.is_none_or(|(r, _)| rank > r) {
            best = Some((rank, p.pt()));
        }
    }
    best.map(|(_, pt)| pt)
}

/// Whether an Annex B access unit holds an IDR slice (NAL type 5).
fn is_keyframe(au: &[u8]) -> bool {
    let mut i = 0;
    while i + 3 < au.len() {
        if au[i] == 0 && au[i + 1] == 0 && au[i + 2] == 1 {
            if au[i + 3] & 0x1f == 5 {
                return true;
            }
            i += 3;
        } else {
            i += 1;
        }
    }
    false
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn idr_detection() {
        assert!(is_keyframe(&[0, 0, 0, 1, 0x67, 1, 2, 0, 0, 1, 0x68, 3, 0, 0, 1, 0x65, 9]));
        assert!(!is_keyframe(&[0, 0, 0, 1, 0x41, 9, 9, 9]));
    }

    #[test]
    fn rfc4571_framing() {
        let mut buf = vec![0, 3, 1, 2, 3, 0, 1, 9, 0, 4, 7];
        assert_eq!(take_frames(&mut buf), vec![vec![1, 2, 3], vec![9]]);
        assert_eq!(buf, vec![0, 4, 7]);
        buf.extend_from_slice(&[7, 7, 7]);
        assert_eq!(take_frames(&mut buf), vec![vec![7, 7, 7, 7]]);
        assert!(buf.is_empty());
    }

    #[test]
    fn token_comparison() {
        assert!(same(b"abc", b"abc"));
        assert!(!same(b"abc", b"abd"));
        assert!(!same(b"abc", b"abcd"));
    }
}
