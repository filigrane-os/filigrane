//! Input from the device: a wlr virtual pointer bound to the sidecar output (coordinates map to that output).

use serde::Deserialize;
use std::sync::mpsc::Receiver;
use std::time::Instant;
use wayland_client::protocol::{wl_output, wl_pointer, wl_registry, wl_seat};
use wayland_client::{Connection, Dispatch, QueueHandle, globals};
use wayland_protocols_wlr::virtual_pointer::v1::client::{
    zwlr_virtual_pointer_manager_v1::ZwlrVirtualPointerManagerV1, zwlr_virtual_pointer_v1::ZwlrVirtualPointerV1,
};

/// One message of the data channel (see page.html).
#[derive(Debug, Deserialize)]
#[serde(tag = "t")]
pub enum InputEvent {
    /// Absolute move, `x` and `y` in 0..1 of the output.
    #[serde(rename = "m")]
    Move { x: f64, y: f64 },
    /// Button down: `b` = "l", "r" or "m".
    #[serde(rename = "d")]
    Down { b: String },
    #[serde(rename = "u")]
    Up { b: String },
    /// Scroll by a fraction of the output size; `end` stops a finger scroll (kinetic scrolling in clients),
    /// `w` marks a mouse wheel.
    #[serde(rename = "s")]
    Scroll {
        dx: f64,
        dy: f64,
        #[serde(default)]
        end: bool,
        #[serde(default)]
        w: bool,
    },
}

const EXTENT: u32 = 65535;
const BTN_LEFT: u32 = 0x110;
const BTN_RIGHT: u32 = 0x111;
const BTN_MIDDLE: u32 = 0x112;

struct State {
    outputs: Vec<(wl_output::WlOutput, Option<String>)>,
}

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

impl Dispatch<wl_output::WlOutput, ()> for State {
    fn event(
        state: &mut Self,
        output: &wl_output::WlOutput,
        event: wl_output::Event,
        (): &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let wl_output::Event::Name { name } = event
            && let Some(entry) = state.outputs.iter_mut().find(|(o, _)| o == output)
        {
            entry.1 = Some(name);
        }
    }
}

impl Dispatch<wl_seat::WlSeat, ()> for State {
    fn event(_: &mut Self, _: &wl_seat::WlSeat, _: wl_seat::Event, (): &(), _: &Connection, _: &QueueHandle<Self>) {}
}

impl Dispatch<ZwlrVirtualPointerManagerV1, ()> for State {
    fn event(
        _: &mut Self,
        _: &ZwlrVirtualPointerManagerV1,
        _: <ZwlrVirtualPointerManagerV1 as wayland_client::Proxy>::Event,
        (): &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<ZwlrVirtualPointerV1, ()> for State {
    fn event(
        _: &mut Self,
        _: &ZwlrVirtualPointerV1,
        _: <ZwlrVirtualPointerV1 as wayland_client::Proxy>::Event,
        (): &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

// `pointer` is the virtual-pointer protocol object, the natural name inside a Pointer
#[allow(clippy::struct_field_names)]
pub struct Pointer {
    conn: Connection,
    queue: wayland_client::EventQueue<State>,
    state: State,
    pointer: ZwlrVirtualPointerV1,
    start: Instant,
    /// Logical size of the output, to turn scroll fractions into pixels.
    logical: (f64, f64),
}

impl Pointer {
    pub fn new(output_name: &str, logical: (f64, f64)) -> Result<Pointer, String> {
        let conn = Connection::connect_to_env().map_err(|e| format!("wayland: {e}"))?;
        let (globals, mut queue) = globals::registry_queue_init::<State>(&conn).map_err(|e| format!("wayland: {e}"))?;
        let qh = queue.handle();
        let manager: ZwlrVirtualPointerManagerV1 = globals
            .bind(&qh, 2..=2, ())
            .map_err(|_| "wayland: the compositor has no virtual pointer (zwlr_virtual_pointer_manager_v1 v2)")?;
        let seat: wl_seat::WlSeat = globals.bind(&qh, 1..=7, ()).map_err(|e| format!("wayland seat: {e}"))?;
        let mut state = State { outputs: Vec::new() };
        globals.contents().with_list(|list| {
            for g in list.iter().filter(|g| g.interface == "wl_output" && g.version >= 4) {
                let o: wl_output::WlOutput = globals.registry().bind(g.name, 4, &qh, ());
                state.outputs.push((o, None));
            }
        });
        queue.roundtrip(&mut state).map_err(|e| format!("wayland: {e}"))?;
        let output = state
            .outputs
            .iter()
            .find(|(_, n)| n.as_deref() == Some(output_name))
            .map(|(o, _)| o.clone())
            .ok_or_else(|| format!("wayland: output {output_name} not found"))?;
        let pointer = manager.create_virtual_pointer_with_output(Some(&seat), Some(&output), &qh, ());
        conn.flush().map_err(|e| format!("wayland: {e}"))?;
        Ok(Pointer { conn, queue, state, pointer, start: Instant::now(), logical })
    }

    // wayland timestamps are u32 milliseconds that wrap by design
    #[allow(clippy::cast_possible_truncation)]
    fn time(&self) -> u32 {
        self.start.elapsed().as_millis() as u32
    }

    // saturates, NaN becomes 0, intended clamp
    #[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)]
    pub fn handle(&mut self, ev: InputEvent) {
        let t = self.time();
        let p = &self.pointer;
        let button = |b: &str| match b {
            "r" => BTN_RIGHT,
            "m" => BTN_MIDDLE,
            _ => BTN_LEFT,
        };
        match ev {
            InputEvent::Move { x, y } => {
                let x = (x.clamp(0.0, 1.0) * f64::from(EXTENT)) as u32;
                let y = (y.clamp(0.0, 1.0) * f64::from(EXTENT)) as u32;
                p.motion_absolute(t, x, y, EXTENT, EXTENT);
            }
            InputEvent::Down { b } => p.button(t, button(&b), wl_pointer::ButtonState::Pressed),
            InputEvent::Up { b } => p.button(t, button(&b), wl_pointer::ButtonState::Released),
            InputEvent::Scroll { dx, dy, end, w } => {
                let (dx, dy) = (dx.clamp(-1.0, 1.0) * self.logical.0, dy.clamp(-1.0, 1.0) * self.logical.1);
                p.axis_source(if w { wl_pointer::AxisSource::Wheel } else { wl_pointer::AxisSource::Finger });
                if end {
                    p.axis_stop(t, wl_pointer::Axis::VerticalScroll);
                    p.axis_stop(t, wl_pointer::Axis::HorizontalScroll);
                } else {
                    if dy != 0.0 {
                        p.axis(t, wl_pointer::Axis::VerticalScroll, dy);
                    }
                    if dx != 0.0 {
                        p.axis(t, wl_pointer::Axis::HorizontalScroll, dx);
                    }
                }
            }
        }
        p.frame();
    }

    /// Applies the events until the channel closes.
    // the input thread owns its channel end and drops it when done
    #[allow(clippy::needless_pass_by_value)]
    pub fn run(mut self, rx: Receiver<InputEvent>) {
        while let Ok(ev) = rx.recv() {
            self.handle(ev);
            while let Ok(ev) = rx.try_recv() {
                self.handle(ev);
            }
            if self.conn.flush().is_err() {
                break;
            }
            // Drain what the compositor sent (output changes), so its buffer never fills.
            if self.queue.dispatch_pending(&mut self.state).is_err() {
                break;
            }
            if let Some(guard) = self.queue.prepare_read() {
                let _ = guard.read();
            }
        }
        self.pointer.destroy();
        let _ = self.conn.flush();
    }
}
