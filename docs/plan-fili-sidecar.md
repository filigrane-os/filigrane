# Plan: fili-sidecar, a tablet or laptop as an extended display

Goal: an iPad, an Android tablet or another Linux laptop becomes a real **extended** display of the niri session (not
a mirror), over Wi-Fi or a cable, switched on from the Display panel of the fili-bar. Inspired by
[OpenDisplay](https://github.com/peetzweg/opendisplay) (macOS virtual display + H.264 over one TCP stream).

## Constraints

- niri 26.04 cannot create an output without a monitor. Upstream PR niri-wm/niri#3800 ("Add virtual output support")
  adds them on the TTY backend (`niri msg create-virtual-output`, `remove-virtual-output`, `create-virtual` in an
  `output` block). It is ported onto v26.04 in the fork (`~/Projects/niri`, branch `virtual-outputs`, one commit on
  top of `filigrane`): builds, `cargo test -p niri -p niri-config -p niri-ipc` passes (200 + 21 tests). A virtual
  output renders through the common screencast and screencopy paths, paced by the estimated vblank timer.
- Nothing resident when the sidecar is off: the daemon starts with the switch and exits with it.
- No app to install on the device: browsers only for v1 (iPad Safari, Android Chrome, any Linux browser).

## Architecture

```
fili-sidecar on [--size 2048x1536 --scale 2 --side right]   (HTTP server + code; nothing changes on the desktop)
 when a device's offer is answered (display.rs), until it leaves:
  1. niri msg create-virtual-output --name SIDECAR-1 ...   (fili-niri)
  2. org.gnome.Mutter.ScreenCast RecordMonitor SIDECAR-1    (niri's own D-Bus, no portal dialog) -> PipeWire node
  3. GStreamer: pipewiresrc ! va h264 encoder (low latency, no B-frames, short GOP) ! appsink
  4. WebRTC (str0m, sans-IO) : H.264 video track + data channel for input; signalling over a tiny HTTP server
  5. data channel -> zwlr_virtual_pointer_v1 bound to SIDECAR-1 (motion_absolute, buttons, axis)
device leaves     -> stop stream, remove the output (windows go back to the other screens)
fili-sidecar off  -> the same, then exit
```

- **Why WebRTC, not WebSocket + WebCodecs**: WebCodecs needs a secure context, which `http://192.168.x.y` is not on
  the iPad; a receive-only `RTCPeerConnection` works on a plain http page. WebRTC also brings the jitter buffer and
  hardware decoding everywhere. `str0m` is pure Rust, no runtime, no thread pool of its own.
- **Latency** (OpenDisplay's tricks): hardware encoding, real-time rate control, no B-frames, frame drop under back
  pressure with a keyframe on request (PLI), damage-driven frames (niri sends nothing when the screen is still).
- **Pairing**: the panel shows a URL and a QR code (`http://<ip>:7300/#<token>`); the token is random per session, a
  second device is refused. mDNS name `fili-sidecar.local` for the Linux laptop.
- **Cable**: Android `adb reverse tcp:7300 tcp:7300` (the panel offers it when `adb devices` sees one); a Linux laptop
  over USB-C or Thunderbolt networking is just another IP link. iPad over USB: not in v1 (usbmuxd), Wi-Fi only.
- **Touch**: tap = click, long press = right click, two fingers = scroll, drag = move with the button held. Pen
  pressure later (tablet protocol through uinput).

## Pieces and where they live

| Piece | Place |
|---|---|
| Virtual outputs in niri | fork `filigrane-os/niri`, branch `filigrane` (merge `virtual-outputs`), package `fili-niri` |
| `fili-sidecar` (Rust: CLI + daemon + embedded web page) | `apps/fili-sidecar/` here (no window, so no own repository; see the extraction criteria) |
| Switch, URL/QR, connected device, size | Display panel `bar/modules/display/DisplayPanel.qml` (section "SIDECAR") |
| Position, size, scale, rotation | Settings > Displays (the output is a normal niri output once created) |
| Settings | `~/.config/filigrane/fili-sidecar.toml` (`port`, `size`, `scale`, `side`, `bitrate`), optional |
| Packages | `gstreamer1-pipewire` (pipewiresrc), `gst-plugins-bad1` (va, h264parse); loaded only while on. Optional package (`DISTRO_OPTIONAL_APPS`), `apps/fili-sidecar/package.env` |

## Steps

0. **niri** (done 2026-12-06): port of #3800 in `fili-niri-26.04_203`. Checked live: create, scale, remove; the
   fili-bar and the wallpaper appear on the new output.
   Capture chain checked live with gst-launch: niri's D-Bus `RecordMonitor` -> PipeWire -> `vah264lpenc`, H.264 High,
   2048x1536, zero copy. Findings for step 1:
   - niri offers only `BGRx` dmabufs (modifiers: linear, X-tiled, Y-tiled, CCS); the caps must name the DRM format
     (`format=DMA_DRM,drm-format=XR24:0x0100000000000002`), otherwise pipewiresrc finds no format.
   - The Intel VA driver lists no XR24 in `vapostproc`'s caps: relabel it as `AR24` (same layout, alpha ignored)
     with `capssetter`, then `vapostproc` -> NV12 VA memory -> `vah264lpenc`. No CPU copy.
   - `vah264lpenc` (Ice Lake low-power encoder) only has `rate-control=cqp`: control quality with the QP, not a
     bitrate; `key-int-max` for the keyframe interval.
   - niri sends a frame only on damage: a still screen costs nothing, and the client must keep the last frame.
1. **Stream** (done 2026-12-06): `fili-sidecar on|off|status [--json]`; `on` starts
   `fili-sidecar serve` detached (log `~/.local/state/filigrane/fili-sidecar/sidecar.log`, state
   `$XDG_RUNTIME_DIR/fili-sidecar/state.json`), prints the URL (and a QR with `qrencode` on a terminal). Checked with
   a headless Chrome on the same machine: ICE-lite connects, H.264 High 2048x1536 decoded, device shown by `status`,
   `off` removes the output. Daemon (release, 3.5 MB): 0.7 % CPU and 41 MB RSS streaming a still screen, about
   4 % while it changes (debug build). Findings:
   - `capssetter` is not enough: a pad probe on `vapostproc`'s sink answers the caps queries with the XR24 twins of
     its AR24 formats and relabels the caps event. Its accept-caps answer must only cover XR24 caps: `vapostproc`
     checks the relabelled AR24 caps with the same query, and a "no" there gives `not-negotiated`.
   - niri announces `framerate=0/1` (variable): the encoders refuse it; the probe puts `max-framerate` instead.
   - RTP timestamps come from the wall clock, not the buffer PTS: pipewiresrc's keepalive (500 ms, so a keyframe
     request on a still screen gets a frame) repeats a buffer with its old PTS.
   - No measurable encoder delay: one frame out 3 ms after each frame in (`FILI_SIDECAR_TRACE=1`).
   - The HTTP server takes each connection in its own thread: browsers open silent speculative sockets.
   - Glass-to-glass latency not measured yet (needs the real device).
2. **Input** (done 2026-12-06): data channel `input` -> `zwlr_virtual_pointer_v1`
   created with the output (niri maps the absolute motion onto that output, `compute_absolute_location`). Checked:
   positions land where sent. The virtual pointer moves the seat's only cursor, shared with the laptop's touchpad
   (as on macOS Sidecar). Mouse and pen are direct; touch: tap = click, long press 500 ms = right click, drag past
   10 px = left button held, two fingers = finger scroll with a stop event (kinetic scrolling).
3. **Bar** (done 2026-12-06): section TABLET OR LAPTOP (was EXTENDED DISPLAY) of the Display panel, shown when `fili-sidecar` is installed:
   switch (`on`/`off`, the error of `on` under it), QR code of the address while waiting (`qrcode` crate, SVG next
   to the state, a new file name per pairing code), the address without its code, then the device with Disconnect.
   `fili-sidecar disconnect` (SIGUSR1 to the daemon) changes the pairing code before dropping the session, so the
   page that reconnects at once gets 403 ("scan the code again"). The display icon of the bar gets a tablet glyph
   while the daemon runs (bar-stats reads the state; the daemon sends `fili-shell bar refresh 23` on every change).
   The panel polls `status --json` every 1.5 s while open. Tests in `TestShell.qml` with a fake `fili-sidecar`.
   **Works on a real iPad** (Chrome, 2026-12-06). Findings from that test:
   - Filigrane's firewall drops incoming traffic: the device never reached the page. When `fili-firewall list` shows
     filtering on without `tcp:<port>` and `udp:<port>`, the panel says so and offers "Allow on the local network"
     (`fili-firewall open tcp|udp <port> lan Sidecar`, polkit prompt).
   - The page reports its steps and errors to the daemon's log (`POST /log?t=<code>`, at most 500 characters) and
     shows its errors on screen: the only console a tablet has.
   - Full screen on the first touch or click (Fullscreen API, a user gesture is required; iPadOS allows it for the
     page, iPhone does not). iPadOS keeps its status icons over a full screen page: the picture starts below the top
     safe area (24 px at least) and above the home indicator; touches use the picture's real frame.
   - The panel opened from the keyboard went to the virtual output: `FiliPanel` now follows niri's focused output.
   Still to check: glass-to-glass latency, Android and Linux browsers, touch gestures in daily use.
4. **Cable** (done 2026-12-06, tested with an Android phone; picture over Wi-Fi, see below):
   - ICE-TCP (RFC 6544): the answer offers a passive TCP host candidate next to each UDP one, on the same address
     and port as the page. The HTTP thread peeks at the first byte of each connection: an upper-case letter is a
     request, anything else is RFC 4571 framing (16-bit length, then STUN/DTLS/SRTP) and the stream goes to the
     WebRTC loop. One port, one firewall rule, one `adb reverse`. UDP stays preferred (higher ICE priority); at
     most 8 TCP connections; past 4 MB waiting on one, packets are dropped as on a congested UDP path.
     `FILI_SIDECAR_ICE=tcp|udp` offers one kind only (diagnostics, to test the TCP path on Wi-Fi).
   - `fili-sidecar adb`: checks `adb devices` (unauthorised device: says to accept the prompt), starts the display
     when it is off, runs `adb reverse tcp:P tcp:P` and opens `http://localhost:P/#<code>` on the device
     (`am start -a VIEW`). localhost is a secure context: WebCodecs and full screen work without https. The page
     then reaches the 127.0.0.1 TCP candidate through the forward.
   - Checked 2026-12-06: TCP-only ICE (`FILI_SIDECAR_ICE=tcp`) with a local headless Chrome and with the iPad over
     Wi-Fi (fine in use); `fili-sidecar adb` with an Android 10 phone (Chrome): page from localhost, connected,
     2048x1536 decoded. The log now says which path ICE took (`device connected (tcp from …)`).
   - Panel: `status --json` gives `android` (product name) when a USB interface of class ff/42/01 (ADB) is there,
     read from sysfs so that no adb server starts while the panel polls; the button "Open on the device" runs
     `fili-sidecar adb`. `off` removes the forward, and stops the adb server if `fili-sidecar adb` started it.
   - To check: whether the Android picture came over the cable or Wi-Fi (now in the log), latency over ICE-TCP
     (head-of-line blocking).
   - USB-C laptop: a link-local address (169.254/16) only gets a UDP socket if it exists at `on` (sockets are bound
     per address at start) and is not shown by the panel (default-route address). Left for step 5, where the
     native receiver can find the host itself.
5. **Native receiver** (started 2026-12-06): `fili-sidecar receive http://HOST:PORT/#CODE` on a Linux laptop. Same
   protocol as the page (str0m as a full ICE agent posts the offer to `/offer`, receive-only H.264, data channel
   `input` with the page's messages and a hello naming the machine). GStreamer `appsrc ! h264parse ! vah264dec
   ! waylandsink fullscreen=true sync=false`: frames go to the decoder as soon as they are complete, no jitter
   buffer. Pointer: waylandsink's navigation events (video pixels) become the page's `m`/`d`/`u`/`s` messages.
   `FILI_SIDECAR_SINK` replaces the window (`fakesink` for tests). Checked locally with fakesink: connected over
   UDP, first frame, decoding 1-2 ms from the last packet (the iPad's browser: 23-51 ms).
   waylandsink has no input of its own (no wl_pointer in the plugin), so the window is ours (`window.rs`,
   wayland-client: xdg toplevel, full screen unless `--window`) and waylandsink draws into a subsurface of it
   (GstVideoOverlay, display passed as a `GstWlDisplayHandleContextType` context), at a letterboxed rectangle.
   The receiver asks for `cursor=local`: the host casts without its pointer (cursor-mode hidden) and the window
   draws the local one (cursor-shape-v1), so the pointer has no round trip. Video in the window checked on the
   host itself; the pointer cannot be judged there (one seat: the injected pointer moves the host's own cursor
   onto the virtual output). Measured meanwhile: at most ~14 frames/s reach the encoder while things move on a
   60 Hz output, to explain (niri's cast pacing?). To do: pointer and latency on a real second Linux machine,
   the frame rate, keyboard, discovery of the host (no address to type), a launcher entry.
   Later: pen pressure, iPad over USB.

Output on demand (2026-12-06): the output used to exist from `on` to `off`. While no device showed it, the pointer
went past the right edge onto it and vanished, and a panel opened from the keyboard could land there. The output,
cast, encoder and virtual pointer now live in `Display` (`display.rs`): made when the offer is answered (while ICE
and DTLS connect), dropped when the device disconnects or is sent away. `on` still checks the size and the encoder
at once. Checked with headless Chrome: no SIDECAR-1 after `on`, present while connected, gone after it left. Tested by Thomas
with the Android phone over adb: fine; its media went over Wi-Fi (`udp from` the phone's LAN address), not the
cable, since ICE picks the UDP pair first.

Latency (2026-12-06): the page logs every 10 s `stats:` (path, RTT, last packet to display through
requestVideoFrameCallback, jitter buffer, decoding, fps, losses) and the daemon `host:` (conversion and encoding,
time before handing the frame to WebRTC). Measured while moving windows:

| Device, path | Encode | RTT | Receive to display | Jitter buffer | Decode |
|---|---|---|---|---|---|
| iPad (Chrome, WebKit), Wi-Fi UDP | 0.7 ms | 6 ms (peaks 21-49) | 23-51 ms | 14-39 ms | ~10 ms |
| Android 10 phone, Wi-Fi UDP | 1 ms | 16-59 ms | 69-97 ms | 27 ms | 17-18 ms |
| Same phone, adb cable, ICE-TCP only | 1 ms | 4-7 ms | 91-170 ms | 57 ms | 21 ms |

About 40-70 ms glass to glass on the iPad, plus its panel. The host part is negligible; the device's jitter buffer
is the largest part (`jitterBufferTarget = 0` is not honoured by WebKit). The cable is worse than Wi-Fi: adb delivers
the TCP stream in bursts and the jitter buffer grows (Thomas felt the pointer lag), so adb sessions keep UDP; the
cable only opens the page. Lower latency is for the native receiver of step 5.

## Open risks

- #3800 is not merged upstream: the fork carries it at each niri release (same daily CI and issue as the CRTC patch).
- Pipes: a virtual output uses no CRTC, so the T2 MacBook's 3-pipe limit does not apply.
- Safari's WebRTC H.264 profile: encode constrained baseline or constrained high, level matched to the size.

## Mirroring (done 2026-12-07)

`fili-sidecar on --mirror` (or `adb --mirror`) casts the focused screen instead of creating a virtual output; Extend or
Mirror is chosen in the Display panel and in Settings > Display. Switching keeps the pairing code and the cable forward,
so the device reconnects by itself. Tried with an Android phone (Chrome, port forwarded by adb, picture over Wi-Fi):
2560x1600, about 3 % of a core for the daemon.
