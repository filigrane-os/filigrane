//! The receiver's window: an xdg toplevel (full screen unless `--window`) whose pointer becomes the page's input
//! messages. waylandsink has no input of its own: it draws into a subsurface of this window (`GstVideoOverlay` on
//! our `wl_surface`, our `wl_display` passed as a context), at the letterboxed rectangle computed here.

use std::io::Write as _;
use std::os::fd::{AsFd, FromRawFd, OwnedFd};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::Sender;
use std::sync::{Arc, Mutex};

use gstreamer as gst;
use gstreamer::glib;
use gstreamer::prelude::*;
use gstreamer_video::prelude::*;
use wayland_client::globals::{GlobalListContents, registry_queue_init};
use wayland_client::protocol::wl_buffer::WlBuffer;
use wayland_client::protocol::wl_compositor::WlCompositor;
use wayland_client::protocol::wl_pointer::{self, WlPointer};
use wayland_client::protocol::wl_registry::WlRegistry;
use wayland_client::protocol::wl_seat::{self, WlSeat};
use wayland_client::protocol::wl_shm::{self, WlShm};
use wayland_client::protocol::wl_shm_pool::WlShmPool;
use wayland_client::protocol::wl_surface::WlSurface;
use wayland_client::{Connection, Dispatch, EventQueue, Proxy, QueueHandle, WEnum, delegate_noop};
use wayland_protocols::wp::cursor_shape::v1::client::wp_cursor_shape_device_v1::{self, WpCursorShapeDeviceV1};
use wayland_protocols::wp::cursor_shape::v1::client::wp_cursor_shape_manager_v1::WpCursorShapeManagerV1;
use wayland_protocols::wp::viewporter::client::wp_viewport::WpViewport;
use wayland_protocols::wp::viewporter::client::wp_viewporter::WpViewporter;
use wayland_protocols::xdg::shell::client::xdg_surface::{self, XdgSurface};
use wayland_protocols::xdg::shell::client::xdg_toplevel::{self, XdgToplevel};
use wayland_protocols::xdg::shell::client::xdg_wm_base::{self, XdgWmBase};

/// Window and video sizes (logical pixels, video pixels), and the sink that draws into the window.
pub struct Shared {
    win: (i32, i32),
    video: (i32, i32),
    sink: Option<gst::Element>,
    surface: Option<WlSurface>,
}

impl Shared {
    pub fn new() -> Arc<Mutex<Shared>> {
        Arc::new(Mutex::new(Shared { win: (0, 0), video: (0, 0), sink: None, surface: None }))
    }

    pub fn set_sink(&mut self, sink: gst::Element) {
        self.sink = Some(sink);
        self.apply();
    }

    pub fn set_video(&mut self, w: i32, h: i32) {
        if self.video != (w, h) {
            self.video = (w, h);
            self.apply();
        }
    }

    /// The video rectangle in the window, aspect ratio kept.
    fn rect(&self) -> (i32, i32, i32, i32) {
        letterbox(self.win, self.video)
    }

    /// Moves the video to its rectangle; the subsurface position takes effect with our surface's commit.
    fn apply(&self) {
        let (Some(sink), Some(surface)) = (&self.sink, &self.surface) else { return };
        let (x, y, w, h) = self.rect();
        if w > 0
            && h > 0
            && let Some(o) = sink.dynamic_cast_ref::<gstreamer_video::VideoOverlay>()
        {
            let _ = o.set_render_rectangle(x, y, w, h);
            surface.commit();
        }
    }
}

fn letterbox(win: (i32, i32), video: (i32, i32)) -> (i32, i32, i32, i32) {
    let (ww, wh) = win;
    let (vw, vh) = video;
    if vw <= 0 || vh <= 0 || ww <= 0 || wh <= 0 {
        return (0, 0, ww, wh);
    }
    // Width-bound or height-bound, whichever fits.
    let (w, h) = if i64::from(ww) * i64::from(vh) <= i64::from(wh) * i64::from(vw) {
        (ww, i32::try_from(i64::from(ww) * i64::from(vh) / i64::from(vw)).unwrap_or(wh))
    } else {
        (i32::try_from(i64::from(wh) * i64::from(vw) / i64::from(vh)).unwrap_or(ww), wh)
    };
    ((ww - w) / 2, (wh - h) / 2, w, h)
}

/// A pointer position in the window as the page's normalized coordinates.
fn normalize(rect: (i32, i32, i32, i32), x: f64, y: f64) -> (f64, f64) {
    let (rx, ry, rw, rh) = rect;
    let n = |v: f64, o: i32, s: i32| if s > 0 { ((v - f64::from(o)) / f64::from(s)).clamp(0.0, 1.0) } else { 0.0 };
    (n(x, rx, rw), n(y, ry, rh))
}

pub struct Window {
    conn: Connection,
    queue: EventQueue<State>,
    state: State,
}

// Independent facts of the window (configured, pointer place, wheel, stop), not a state machine
#[allow(clippy::struct_excessive_bools)]
struct State {
    surface: WlSurface,
    viewport: WpViewport,
    buffer: WlBuffer,
    xdg_surface: XdgSurface,
    pending: (i32, i32),
    configured: bool,
    closed: Arc<AtomicBool>,
    shared: Arc<Mutex<Shared>>,
    input: Sender<String>,
    pointer: Option<WlPointer>,
    cursor_shape: Option<WpCursorShapeManagerV1>,
    qh: QueueHandle<State>,
    /// Whether the pointer is over our surface (else over the video subsurface, at the rectangle's origin).
    on_parent: bool,
    axis: (f64, f64),
    wheel: bool,
    stop: bool,
}

impl Window {
    pub fn open(
        fullscreen: bool,
        shared: Arc<Mutex<Shared>>,
        closed: Arc<AtomicBool>,
        input: Sender<String>,
    ) -> Result<Window, String> {
        let conn = Connection::connect_to_env().map_err(|e| format!("wayland: {e}"))?;
        let (globals, mut queue) = registry_queue_init::<State>(&conn).map_err(|e| format!("wayland: {e}"))?;
        let qh = queue.handle();
        let bind_err = |what: &str| format!("wayland: the compositor has no {what}");
        let compositor: WlCompositor = globals.bind(&qh, 4..=6, ()).map_err(|_| bind_err("wl_compositor"))?;
        let shm: WlShm = globals.bind(&qh, 1..=1, ()).map_err(|_| bind_err("wl_shm"))?;
        let base: XdgWmBase = globals.bind(&qh, 1..=6, ()).map_err(|_| bind_err("xdg_wm_base"))?;
        let viewporter: WpViewporter = globals.bind(&qh, 1..=1, ()).map_err(|_| bind_err("wp_viewporter"))?;
        let _seat: Option<WlSeat> = globals.bind(&qh, 5..=7, ()).ok();
        let cursor_shape: Option<WpCursorShapeManagerV1> = globals.bind(&qh, 1..=1, ()).ok();

        let surface = compositor.create_surface(&qh, ());
        let viewport = viewporter.get_viewport(&surface, &qh, ());
        let xdg_surface = base.get_xdg_surface(&surface, &qh, ());
        let top = xdg_surface.get_toplevel(&qh, ());
        top.set_title("Sidecar".into());
        top.set_app_id("fili-sidecar".into());
        if fullscreen {
            top.set_fullscreen(None);
        }
        surface.commit();

        // One black pixel, stretched to the window by the viewport: the bars around the video.
        // SAFETY: memfd_create returns a new fd we own (or -1, checked).
        let fd = unsafe { libc::memfd_create(c"fili-sidecar".as_ptr(), libc::MFD_CLOEXEC) };
        if fd < 0 {
            return Err("memfd_create failed".into());
        }
        // SAFETY: fd is the fresh descriptor memfd_create returned (checked above), owned by nobody else
        let fd = unsafe { OwnedFd::from_raw_fd(fd) };
        let file = std::fs::File::from(fd);
        (&file).write_all(&[0, 0, 0, 255]).map_err(|e| e.to_string())?;
        let pool = shm.create_pool(file.as_fd(), 4, &qh, ());
        let buffer = pool.create_buffer(0, 1, 1, 4, wl_shm::Format::Xrgb8888, &qh, ());
        pool.destroy();

        shared.lock().unwrap().surface = Some(surface.clone());
        let mut state = State {
            surface,
            viewport,
            buffer,
            xdg_surface,
            pending: (0, 0),
            configured: false,
            closed,
            shared,
            input,
            pointer: None,
            cursor_shape,
            qh: qh.clone(),
            on_parent: true,
            axis: (0.0, 0.0),
            wheel: false,
            stop: false,
        };
        while !state.configured {
            queue.blocking_dispatch(&mut state).map_err(|e| format!("wayland: {e}"))?;
        }
        Ok(Window { conn, queue, state })
    }

    /// Gives waylandsink our display and surface: it draws into a subsurface.
    pub fn attach(&self, sink: &gst::Element) {
        let display = self.conn.backend().display_ptr() as usize;
        let mut ctx = gst::Context::new("GstWlDisplayHandleContextType", true);
        // A pointer value is not Send in glib-rs; the display is safe to share (libwayland is thread-safe).
        // SAFETY: the GValue holds a plain pointer, valid while the connection lives (the whole run).
        let value = unsafe { (display as glib::ffi::gpointer).to_value().into_send_value() };
        ctx.get_mut().unwrap().structure_mut().set_value("handle", value);
        sink.set_context(&ctx);
        if let Some(o) = sink.dynamic_cast_ref::<gstreamer_video::VideoOverlay>() {
            // SAFETY: the surface lives as long as the window, which outlives the pipeline (dropped first).
            unsafe { o.set_window_handle(self.state.surface.id().as_ptr() as usize) };
        }
    }

    /// Dispatches the window's events on a thread until it closes.
    pub fn run(mut self) {
        std::thread::spawn(move || {
            while !self.state.closed.load(Ordering::Relaxed) {
                if self.queue.blocking_dispatch(&mut self.state).is_err() {
                    break;
                }
            }
            self.state.closed.store(true, Ordering::Relaxed);
        });
    }
}

impl State {
    fn send(&self, msg: String) {
        let _ = self.input.send(msg);
    }

    fn rect(&self) -> (i32, i32, i32, i32) {
        let r = self.shared.lock().unwrap().rect();
        if self.on_parent { r } else { (0, 0, r.2, r.3) }
    }
}

impl Dispatch<WlRegistry, GlobalListContents> for State {
    fn event(
        _: &mut Self,
        _: &WlRegistry,
        _: <WlRegistry as Proxy>::Event,
        _: &GlobalListContents,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

delegate_noop!(State: WlCompositor);
delegate_noop!(State: WlShmPool);
delegate_noop!(State: WpViewporter);
delegate_noop!(State: WpViewport);
delegate_noop!(State: WpCursorShapeManagerV1);
delegate_noop!(State: WpCursorShapeDeviceV1);
delegate_noop!(State: ignore WlSurface);
delegate_noop!(State: ignore WlShm);
delegate_noop!(State: ignore WlBuffer);

impl Dispatch<XdgWmBase, ()> for State {
    fn event(_: &mut Self, base: &XdgWmBase, ev: xdg_wm_base::Event, (): &(), _: &Connection, _: &QueueHandle<Self>) {
        if let xdg_wm_base::Event::Ping { serial } = ev {
            base.pong(serial);
        }
    }
}

impl Dispatch<XdgToplevel, ()> for State {
    fn event(s: &mut Self, _: &XdgToplevel, ev: xdg_toplevel::Event, (): &(), _: &Connection, _: &QueueHandle<Self>) {
        match ev {
            xdg_toplevel::Event::Configure { width, height, .. } => s.pending = (width, height),
            xdg_toplevel::Event::Close => s.closed.store(true, Ordering::Relaxed),
            _ => {}
        }
    }
}

impl Dispatch<XdgSurface, ()> for State {
    fn event(s: &mut Self, xs: &XdgSurface, ev: xdg_surface::Event, (): &(), _: &Connection, _: &QueueHandle<Self>) {
        let xdg_surface::Event::Configure { serial } = ev else { return };
        xs.ack_configure(serial);
        let _ = &s.xdg_surface;
        let mut sh = s.shared.lock().unwrap();
        let size = match s.pending {
            (w, h) if w > 0 && h > 0 => (w, h),
            _ if sh.win.0 > 0 => sh.win,
            _ => (1280, 800),
        };
        s.viewport.set_destination(size.0, size.1);
        if !s.configured {
            s.surface.attach(Some(&s.buffer), 0, 0);
            s.configured = true;
        }
        s.surface.damage(0, 0, i32::MAX, i32::MAX);
        sh.win = size;
        sh.apply();
        s.surface.commit();
    }
}

impl Dispatch<WlSeat, ()> for State {
    fn event(s: &mut Self, seat: &WlSeat, ev: wl_seat::Event, (): &(), _: &Connection, qh: &QueueHandle<Self>) {
        if let wl_seat::Event::Capabilities { capabilities: WEnum::Value(c) } = ev
            && c.contains(wl_seat::Capability::Pointer)
            && s.pointer.is_none()
        {
            s.pointer = Some(seat.get_pointer(qh, ()));
        }
    }
}

impl Dispatch<WlPointer, ()> for State {
    fn event(s: &mut Self, p: &WlPointer, ev: wl_pointer::Event, (): &(), _: &Connection, _: &QueueHandle<Self>) {
        match ev {
            wl_pointer::Event::Enter { serial, surface, surface_x, surface_y } => {
                s.on_parent = surface == s.surface;
                // The host sends the picture without its pointer: ours is drawn here, with no round trip.
                if let Some(d) = &s.cursor_shape {
                    let dev = d.get_pointer(p, &s.qh, ());
                    dev.set_shape(serial, wp_cursor_shape_device_v1::Shape::Default);
                    dev.destroy();
                }
                let (x, y) = normalize(s.rect(), surface_x, surface_y);
                s.send(format!(r#"{{"t":"m","x":{x:.5},"y":{y:.5}}}"#));
            }
            wl_pointer::Event::Motion { surface_x, surface_y, .. } => {
                let (x, y) = normalize(s.rect(), surface_x, surface_y);
                s.send(format!(r#"{{"t":"m","x":{x:.5},"y":{y:.5}}}"#));
            }
            wl_pointer::Event::Button { button, state, .. } => {
                // BTN_LEFT, BTN_RIGHT, BTN_MIDDLE.
                let b = match button {
                    0x111 => "r",
                    0x112 => "m",
                    _ => "l",
                };
                let t = if state == WEnum::Value(wl_pointer::ButtonState::Pressed) { "d" } else { "u" };
                s.send(format!(r#"{{"t":"{t}","b":"{b}"}}"#));
            }
            wl_pointer::Event::Axis { axis, value, .. } => match axis {
                WEnum::Value(wl_pointer::Axis::VerticalScroll) => s.axis.1 += value,
                WEnum::Value(wl_pointer::Axis::HorizontalScroll) => s.axis.0 += value,
                _ => {}
            },
            wl_pointer::Event::AxisSource { axis_source } => {
                s.wheel = matches!(axis_source, WEnum::Value(wl_pointer::AxisSource::Wheel | wl_pointer::AxisSource::WheelTilt));
            }
            wl_pointer::Event::AxisStop { .. } => s.stop = true,
            wl_pointer::Event::Frame => {
                let (_, _, w, h) = s.rect();
                if (s.axis.0 != 0.0 || s.axis.1 != 0.0) && w > 0 && h > 0 {
                    let (dx, dy) = (s.axis.0 / f64::from(w), s.axis.1 / f64::from(h));
                    let wheel = if s.wheel { r#","w":true"# } else { "" };
                    s.send(format!(r#"{{"t":"s","dx":{dx:.5},"dy":{dy:.5}{wheel}}}"#));
                }
                if s.stop && !s.wheel {
                    s.send(r#"{"t":"s","dx":0,"dy":0,"end":true}"#.into());
                }
                s.axis = (0.0, 0.0);
                s.stop = false;
            }
            _ => {}
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn video_letterboxed_in_window() {
        // 4:3 video in a 16:10 window: bars left and right.
        assert_eq!(letterbox((1280, 800), (2048, 1536)), (107, 0, 1066, 800));
        // Same ratio: the whole window.
        assert_eq!(letterbox((1024, 768), (2048, 1536)), (0, 0, 1024, 768));
        // Unknown video size: the whole window.
        assert_eq!(letterbox((1280, 800), (0, 0)), (0, 0, 1280, 800));
    }

    #[test]
    fn pointer_normalized_in_video() {
        let r = (107, 0, 1066, 800);
        assert_eq!(normalize(r, 107.0 + 533.0, 400.0), (0.5, 0.5));
        assert_eq!(normalize(r, 10.0, -5.0), (0.0, 0.0));
        assert_eq!(normalize(r, 2000.0, 900.0), (1.0, 1.0));
    }
}
