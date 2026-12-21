//! Screen cast of one output through niri's own `org.gnome.Mutter.ScreenCast` (no portal dialog).
//! The `PipeWire` node lives as long as the D-Bus connection and the session do.

use std::collections::HashMap;
use std::sync::mpsc;
use std::time::Duration;
use zbus::blocking::{Connection, Proxy};
use zbus::zvariant::{OwnedObjectPath, Value};

const DEST: &str = "org.gnome.Mutter.ScreenCast";

pub struct Cast {
    conn: Connection,
    session: OwnedObjectPath,
    pub node_id: u32,
}

/// Cursor drawn into the frames: the device shows where the pointer is.
const CURSOR_HIDDEN: u32 = 0;
const CURSOR_EMBEDDED: u32 = 1;

/// `cursor`: the pointer drawn in the picture; without it the receiver draws its own (no round trip).
pub fn record_monitor(connector: &str, cursor: bool) -> Result<Cast, String> {
    fn err(what: &'static str) -> impl Fn(zbus::Error) -> String {
        move |e| format!("screen cast ({what}): {e}")
    }
    let conn = Connection::session().map_err(err("session bus"))?;
    let root = Proxy::new(&conn, DEST, "/org/gnome/Mutter/ScreenCast", DEST).map_err(err("proxy"))?;
    let session: OwnedObjectPath = root.call("CreateSession", &(HashMap::<&str, Value>::new(),)).map_err(err("CreateSession"))?;
    let sproxy = Proxy::new(&conn, DEST, session.clone().into_inner(), "org.gnome.Mutter.ScreenCast.Session")
        .map_err(err("session proxy"))?;
    let mut props = HashMap::<&str, Value>::new();
    props.insert("cursor-mode", Value::U32(if cursor { CURSOR_EMBEDDED } else { CURSOR_HIDDEN }));
    let stream: OwnedObjectPath = sproxy.call("RecordMonitor", &(connector, props)).map_err(err("RecordMonitor"))?;

    let stream_proxy =
        Proxy::new(&conn, DEST, stream.into_inner(), "org.gnome.Mutter.ScreenCast.Stream").map_err(err("stream proxy"))?;
    let mut signals = stream_proxy.receive_signal("PipeWireStreamAdded").map_err(err("subscribe"))?;
    let (tx, rx) = mpsc::channel();
    std::thread::spawn(move || {
        if let Some(msg) = signals.next() {
            let _ = tx.send(msg.body().deserialize::<u32>().map_err(|e| e.to_string()));
        }
    });
    let _: () = sproxy.call("Start", &()).map_err(err("Start"))?;
    let node_id =
        rx.recv_timeout(Duration::from_secs(5)).map_err(|_| "screen cast: niri announced no PipeWire stream".to_string())??;
    Ok(Cast { conn, session, node_id })
}

impl Drop for Cast {
    fn drop(&mut self) {
        if let Ok(p) = Proxy::new(&self.conn, DEST, self.session.as_str(), "org.gnome.Mutter.ScreenCast.Session") {
            let _: Result<(), _> = p.call("Stop", &());
        }
    }
}
