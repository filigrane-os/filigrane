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
fili-sidecar on [--size 2048x1536 --scale 2 --side right]
  1. niri msg create-virtual-output --name SIDECAR-1 ...   (fili-niri)
  2. org.gnome.Mutter.ScreenCast RecordMonitor SIDECAR-1    (niri's own D-Bus, no portal dialog) -> PipeWire node
  3. GStreamer: pipewiresrc ! va h264 encoder (low latency, no B-frames, short GOP) ! appsink
  4. WebRTC (str0m, sans-IO) : H.264 video track + data channel for input; signalling over a tiny HTTP server
  5. data channel -> zwlr_virtual_pointer_v1 bound to SIDECAR-1 (motion_absolute, buttons, axis)
fili-sidecar off  -> stop stream, remove the output, exit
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
| Packages | `gstreamer1`, `gst-plugins-bad1` (va encoders), pipewire's gst plugin; runtime only while on |

## Steps

0. **niri** (done locally): port of #3800; to do: merge into `filigrane`, push the fork, bump `distro/niri/upstream`,
   build `fili-niri`, restart the session, check `niri msg create-virtual-output` live with the 3 monitors.
1. **Stream**: `fili-sidecar on|off|status`, virtual output + RecordMonitor + GStreamer + str0m, web page with the
   video only. Measure glass-to-glass latency (target < 60 ms on Wi-Fi 5) and CPU.
2. **Input**: data channel + virtual pointer bound to the output, gestures above.
3. **Bar**: panel section (switch, QR, device name, disconnect), bar status in the display module icon, tests in
   `tests/fili-shell/run.sh`, i18n.
4. **Cable**: adb reverse for Android, link-local detection for a USB-C laptop.
5. Later: native Linux receiver (`fili-sidecar receive`, VAAPI decoding, lower latency than a browser), pen pressure,
   iPad over USB.

## Open risks

- #3800 is not merged upstream: the fork carries it at each niri release (same daily CI and issue as the CRTC patch).
- Pipes: a virtual output uses no CRTC, so the T2 MacBook's 3-pipe limit does not apply.
- Safari's WebRTC H.264 profile: encode constrained baseline or constrained high, level matched to the size.
