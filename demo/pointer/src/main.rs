//! Virtual mouse for the demo session (`zwlr_virtual_pointer_v1`). One command per line on standard input, "ok" on
//! standard output once it is done (logical pixels, milliseconds):
//!   move X Y [MS]        glides to a point along an eased, slightly curved path
//!   click [left|right]   presses and releases
//!   down | up            holds and releases the left button (drags)
//!   scroll DY [MS]       scrolls smoothly, as a touchpad does (positive = down)
//! Arguments: WIDTH HEIGHT of the output in logical pixels.
use std::io::BufRead;
use std::thread::sleep;
use std::time::{Duration, Instant};
use wayland_client::protocol::{wl_pointer, wl_registry, wl_seat};
use wayland_client::{globals, Connection, Dispatch, EventQueue, QueueHandle};
use wayland_protocols_wlr::virtual_pointer::v1::client::{
    zwlr_virtual_pointer_manager_v1::ZwlrVirtualPointerManagerV1 as Manager,
    zwlr_virtual_pointer_v1::ZwlrVirtualPointerV1 as Pointer,
};

struct State;
impl Dispatch<wl_registry::WlRegistry, globals::GlobalListContents> for State {
    fn event(
        _: &mut Self,
        _: &wl_registry::WlRegistry,
        _: wl_registry::Event,
        _: &globals::GlobalListContents,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}
wayland_client::delegate_noop!(State: ignore wl_seat::WlSeat);
wayland_client::delegate_noop!(State: ignore Manager);
wayland_client::delegate_noop!(State: ignore Pointer);

const FRAME: Duration = Duration::from_millis(8);
const LEFT: u32 = 0x110;
const RIGHT: u32 = 0x111;

struct Mouse {
    ptr: Pointer,
    queue: EventQueue<State>,
    start: Instant,
    size: (f64, f64),
    at: (f64, f64),
}

impl Mouse {
    // wayland timestamps are u32 milliseconds that wrap by design
    #[allow(clippy::cast_possible_truncation)]
    fn now(&self) -> u32 {
        self.start.elapsed().as_millis() as u32
    }
    fn flush(&mut self) {
        self.ptr.frame();
        self.queue.roundtrip(&mut State).expect("compositor gone");
    }
    // saturates, NaN becomes 0, intended clamp
    #[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)]
    fn put(&mut self, x: f64, y: f64) {
        // Extents ten times the output: a tenth of a pixel, for slow movements without steps
        let (w, h) = ((self.size.0 * 10.0) as u32, (self.size.1 * 10.0) as u32);
        let (px, py) = ((x.max(0.0) * 10.0) as u32, (y.max(0.0) * 10.0) as u32);
        self.ptr
            .motion_absolute(self.now(), px.min(w), py.min(h), w, h);
        self.at = (x, y);
        self.flush();
    }
    fn glide(&mut self, x: f64, y: f64, ms: f64) {
        let (x0, y0) = self.at;
        let (dx, dy) = (x - x0, y - y0);
        // A hand does not draw straight lines: a slight arc, 4 % of the distance
        let t0 = Instant::now();
        loop {
            let t = (t0.elapsed().as_secs_f64() * 1000.0 / ms.max(1.0)).min(1.0);
            let e = t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
            let arc = (e * std::f64::consts::PI).sin() * 0.04;
            self.put(x0 + dx * e - dy * arc, y0 + dy * e + dx * arc);
            if t >= 1.0 {
                break;
            }
            sleep(FRAME);
        }
        self.put(x, y);
    }
    fn button(&mut self, b: u32, down: bool) {
        let s = if down {
            wl_pointer::ButtonState::Pressed
        } else {
            wl_pointer::ButtonState::Released
        };
        self.ptr.button(self.now(), b, s);
        self.flush();
    }
    fn scroll(&mut self, dy: f64, ms: f64) {
        let t0 = Instant::now();
        let mut done = 0.0;
        loop {
            let t = (t0.elapsed().as_secs_f64() * 1000.0 / ms.max(1.0)).min(1.0);
            let want = dy * t * t * (3.0 - 2.0 * t);
            self.ptr.axis_source(wl_pointer::AxisSource::Finger);
            self.ptr
                .axis(self.now(), wl_pointer::Axis::VerticalScroll, want - done);
            self.flush();
            done = want;
            if t >= 1.0 {
                break;
            }
            sleep(FRAME);
        }
        self.ptr.axis_source(wl_pointer::AxisSource::Finger);
        self.ptr
            .axis_stop(self.now(), wl_pointer::Axis::VerticalScroll);
        self.flush();
    }
}

fn main() {
    let arg = |n: usize, d: f64| {
        std::env::args()
            .nth(n)
            .and_then(|v| v.parse().ok())
            .unwrap_or(d)
    };
    let size = (arg(1, 1462.0), arg(2, 914.0));
    let conn = Connection::connect_to_env().expect("no Wayland session");
    let (list, queue) = globals::registry_queue_init::<State>(&conn).expect("registry");
    let qh = queue.handle();
    let manager: Manager = list
        .bind(&qh, 1..=2, ())
        .expect("no virtual pointer in this compositor");
    let seat: wl_seat::WlSeat = list.bind(&qh, 1..=1, ()).expect("no seat");
    let ptr = manager.create_virtual_pointer(Some(&seat), &qh, ());
    let mut m = Mouse {
        ptr,
        queue,
        start: Instant::now(),
        size,
        at: (size.0 / 2.0, size.1 / 2.0),
    };
    let at = m.at;
    m.put(at.0, at.1);
    for line in std::io::stdin().lock().lines().map_while(Result::ok) {
        let w: Vec<&str> = line.split_whitespace().collect();
        let n = |i: usize, d: f64| w.get(i).and_then(|v| v.parse().ok()).unwrap_or(d);
        match w.first().copied() {
            Some("move") => m.glide(n(1, at.0), n(2, at.1), n(3, 500.0)),
            Some("click") => {
                let b = if w.get(1) == Some(&"right") {
                    RIGHT
                } else {
                    LEFT
                };
                m.button(b, true);
                sleep(Duration::from_millis(60));
                m.button(b, false);
            }
            Some("down") => m.button(LEFT, true),
            Some("up") => m.button(LEFT, false),
            Some("scroll") => m.scroll(n(1, 0.0), n(2, 400.0)),
            None => {}
            Some(other) => eprintln!("unknown command: {other}"),
        }
        println!("ok");
    }
}
