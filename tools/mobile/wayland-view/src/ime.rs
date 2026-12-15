// SPDX-License-Identifier: GPL-3.0-only
//! The built-in IME is the sole input-method client. Bind it on a private
//! socket pair; a launched application can bind text-input-v3 but can neither
//! register as our IME nor access any other application's surrounding text.
use crate::{
    scene::{ClientState, Scene},
    Result,
};
use smithay::{
    delegate_input_method_manager,
    reexports::wayland_server::{protocol::wl_surface::WlSurface, Display},
    utils::{Logical, Rectangle},
    wayland::input_method::{InputMethodHandler, InputMethodManagerState, PopupSurface},
};
use std::{
    os::unix::net::UnixStream,
    sync::{
        atomic::{AtomicU8, Ordering},
        Arc,
    },
    thread,
};
use wayland_client::{
    delegate_noop,
    globals::{registry_queue_init, GlobalListContents},
    protocol::{wl_registry, wl_seat::WlSeat},
    Connection, Dispatch, QueueHandle,
};
use wayland_protocols_misc::zwp_input_method_v2::client::{
    zwp_input_method_manager_v2::ZwpInputMethodManagerV2,
    zwp_input_method_v2::{Event, ZwpInputMethodV2},
};

pub type InputMode = Arc<AtomicU8>;
struct Ime {
    published: InputMode,
    pending: u8,
}
impl Dispatch<wl_registry::WlRegistry, GlobalListContents> for Ime {
    fn event(
        _: &mut Self,
        _: &wl_registry::WlRegistry,
        _: wl_registry::Event,
        _: &GlobalListContents,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}
delegate_noop!(Ime: ignore WlSeat);
delegate_noop!(Ime: ignore ZwpInputMethodManagerV2);
impl Dispatch<ZwpInputMethodV2, ()> for Ime {
    fn event(
        state: &mut Self,
        _: &ZwpInputMethodV2,
        event: Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        match event {
            Event::Activate => state.pending = 1,
            Event::Deactivate => state.pending = 0,
            Event::ContentType { hint, purpose } if state.pending != 0 => {
                // zwp_text_input_v3: hidden_text | sensitive_data, password or pin.
                state.pending =
                    if u32::from(hint) & 0xc0 != 0 || matches!(u32::from(purpose), 8 | 9) {
                        2
                    } else {
                        1
                    };
            }
            Event::Done => state.published.store(state.pending, Ordering::Release),
            // Discard surrounding text immediately. No shell route for it.
            _ => {}
        }
    }
}

fn connect(transport: UnixStream, published: InputMode) -> Result<()> {
    let conn = Connection::from_socket(transport)?;
    let (globals, mut queue) = registry_queue_init::<Ime>(&conn)?;
    let qh = queue.handle();
    let seat: WlSeat = globals.bind(&qh, 1..=7, ())?;
    let manager: ZwpInputMethodManagerV2 = globals.bind(&qh, 1..=1, ())?;
    let _method = manager.get_input_method(&seat, &qh, ());
    // All events (including private surrounding text) stay in this process.
    // The compositor commits only through its current active text-input handle.
    let mut ime = Ime {
        published,
        pending: 0,
    };
    while queue.blocking_dispatch(&mut ime).is_ok() {}
    Ok(())
}

pub fn attach(display: &mut Display<Scene>) -> Result<InputMode> {
    let (local, remote) = UnixStream::pair()?;
    let mut dh = display.handle();
    InputMethodManagerState::new::<Scene, _>(&dh, |client| {
        client.get_data::<ClientState>().is_some_and(|data| data.1)
    });
    dh.insert_client(local, Arc::new(ClientState(Default::default(), true)))?;
    let mode = InputMode::default();
    let handle = mode.clone();
    thread::Builder::new()
        .name("local-ime".into())
        .spawn(move || {
            if connect(remote, handle.clone()).is_err() {
                eprintln!("Plyra input-method binding unavailable");
            }
            handle.store(0, Ordering::Release);
        })?;
    Ok(mode)
}

impl InputMethodHandler for Scene {
    fn new_popup(&mut self, _: PopupSurface) {}
    fn dismiss_popup(&mut self, _: PopupSurface) {}
    fn popup_repositioned(&mut self, _: PopupSurface) {}
    fn parent_geometry(&self, _: &WlSurface) -> Rectangle<i32, Logical> {
        Rectangle::from_size(self.logical())
    }
}
delegate_input_method_manager!(Scene);
