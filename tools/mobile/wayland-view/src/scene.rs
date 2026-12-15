// SPDX-License-Identifier: GPL-3.0-only
//! One nested output per explicitly selected desktop application. The parent
//! keeps control of the shell, its gestures, window stacking and storage.
use smithay::{
    backend::renderer::utils::on_commit_buffer_handler,
    delegate_compositor, delegate_data_device, delegate_fractional_scale, delegate_output,
    delegate_seat, delegate_shm, delegate_text_input_manager, delegate_viewporter,
    delegate_xdg_decoration, delegate_xdg_shell,
    desktop::{
        find_popup_root_surface, PopupGrab, PopupKeyboardGrab, PopupKind, PopupManager,
        PopupPointerGrab, PopupUngrabStrategy, Window, WindowSurfaceType,
    },
    input::{
        pointer::{CursorImageStatus, Focus},
        Seat, SeatHandler, SeatState,
    },
    output::{Mode, Output, PhysicalProperties, Scale, Subpixel},
    reexports::{
        wayland_protocols::xdg::{
            decoration::zv1::server::zxdg_toplevel_decoration_v1::Mode as Decoration,
            shell::server::xdg_toplevel,
        },
        wayland_server::{
            backend::{ClientData, ObjectId},
            protocol::{
                wl_buffer::WlBuffer, wl_output::WlOutput, wl_seat::WlSeat, wl_surface::WlSurface,
            },
            Client, DisplayHandle, Resource,
        },
    },
    utils::{IsAlive, Logical, Physical, Point, Serial, Size, Transform, SERIAL_COUNTER},
    wayland::{
        buffer::BufferHandler,
        compositor::{with_states, CompositorClientState, CompositorHandler, CompositorState},
        fractional_scale::{
            with_fractional_scale, FractionalScaleHandler, FractionalScaleManagerState,
        },
        output::{OutputHandler, OutputManagerState},
        selection::data_device::{
            set_data_device_focus, ClientDndGrabHandler, DataDeviceHandler, DataDeviceState,
            ServerDndGrabHandler,
        },
        shell::xdg::{
            decoration::{XdgDecorationHandler, XdgDecorationState},
            PopupSurface, PositionerState, SurfaceCachedState, ToplevelSurface, XdgShellHandler,
            XdgShellState,
        },
        shm::{ShmHandler, ShmState},
        text_input::{TextInputManagerState, TextInputSeat},
        viewporter::ViewporterState,
    },
};
use std::{
    collections::HashMap,
    time::{Duration, Instant},
};

use crate::{
    input::Held,
    projection::{OpeningWidth, Projection},
    Result,
};

#[derive(Default)]
pub struct ClientState(pub CompositorClientState, pub bool);
impl ClientData for ClientState {}

pub struct Scene {
    pub(crate) dh: DisplayHandle,
    compositor: CompositorState,
    xdg: XdgShellState,
    shm: ShmState,
    seats: SeatState<Self>,
    devices: DataDeviceState,
    pub clipboard: crate::clipboard::Clipboard,
    popups: PopupManager,
    popup_grab: Option<PopupGrab<Self>>,
    pub seat: Seat<Self>,
    pub held: Held,
    pub output: Output,
    pub windows: Vec<Window>,
    pub size: Size<i32, Physical>,
    pub requested_scale: f64,
    pub projection: Projection,
    constraints_dirty: bool,
    // One output. Track also children, popups and not-yet-mapped surfaces.
    fractional: HashMap<ObjectId, WlSurface>,
    // Physical bottom edge of the tiled application's work area. The private
    // output, transport buffer and generation do not change when the OSK opens.
    work_height: i32,
    pub dirty: bool,
    pub visible: bool,
    pub focused: bool,
    refresh_mhz: i32,
    pub started: Instant,
}

impl Scene {
    pub fn new(dh: DisplayHandle, size: Size<i32, Physical>, scale: f64) -> Result<Self> {
        let mut seats = SeatState::<Self>::new();
        let mut seat = seats.new_wl_seat(&dh, "Plyra");
        seat.add_keyboard(Default::default(), 400, 25)?;
        seat.add_pointer();
        seat.add_touch();
        let output = Output::new(
            "PLYRA-1".into(),
            PhysicalProperties {
                size: (72, 154).into(),
                subpixel: Subpixel::Unknown,
                make: "Plyra".into(),
                model: "Mobile".into(),
            },
        );
        let _ = OutputManagerState::new_with_xdg_output::<Self>(&dh);
        output.create_global::<Self>(&dh);
        XdgDecorationState::new::<Self>(&dh);
        TextInputManagerState::new::<Self>(&dh);
        ViewporterState::new::<Self>(&dh);
        FractionalScaleManagerState::new::<Self>(&dh);
        let mut view = Self {
            compositor: CompositorState::new::<Self>(&dh),
            xdg: XdgShellState::new::<Self>(&dh),
            shm: ShmState::new::<Self>(&dh, vec![]),
            devices: DataDeviceState::new::<Self>(&dh),
            clipboard: Default::default(),
            seats,
            seat,
            dh,
            popups: Default::default(),
            popup_grab: None,
            windows: vec![],
            held: Default::default(),
            output,
            size,
            fractional: HashMap::new(),
            requested_scale: scale,
            projection: Projection::fit([size.w, size.h], scale, [0, 0]),
            constraints_dirty: false,
            work_height: size.h,
            dirty: true,
            visible: false,
            focused: false,
            refresh_mhz: 60_000,
            started: Instant::now(),
        };
        view.resize(size);
        Ok(view)
    }

    pub fn logical(&self) -> Size<i32, Logical> {
        let [w, h] = self.projection.logical;
        let work = (self.work_height as f64 / self.projection.pixels_per_unit - 1e-8).ceil() as i32;
        (w, work.clamp(1, h)).into()
    }

    pub fn work_height(&self) -> i32 {
        self.work_height
    }

    pub fn set_work_height(&mut self, height: i32) {
        if height == self.work_height || !(1..=self.size.h).contains(&height) {
            return;
        }
        self.work_height = height;
        for window in &self.windows {
            if let Some(surface) = window.toplevel() {
                self.configure(surface, false);
            }
        }
        // Do not publish an intermediate frame from an uncommitted client
        // layout. The actual surface commit schedules the next redraw.
    }

    fn fitted(&self) -> Projection {
        let mut minimum = [0, 0];
        for window in &self.windows {
            let Some(toplevel) = window.toplevel() else {
                continue;
            };
            let hint = with_states(toplevel.wl_surface(), |s| {
                s.cached_state
                    .get::<SurfaceCachedState>()
                    .current()
                    .min_size
            });
            let width = if (1..=8192).contains(&hint.w) {
                window
                    .user_data()
                    .get_or_insert(|| OpeningWidth(hint.w))
                    .layout(hint.w)
            } else {
                0
            };
            for (minimum, value) in minimum.iter_mut().zip([width, hint.h]) {
                if (1..=8192).contains(&value) {
                    *minimum = (*minimum).max(value);
                }
            }
        }
        Projection::fit([self.size.w, self.size.h], self.requested_scale, minimum)
    }

    pub fn resize(&mut self, size: Size<i32, Physical>) {
        self.cancel_touch();
        self.size = size;
        self.work_height = size.h;
        self.projection = self.fitted();
        self.constraints_dirty = false;
        self.configure_output();
    }

    pub fn refresh(&self) -> i32 {
        self.refresh_mhz
    }

    pub fn period(&self) -> Duration {
        let mhz = self.refresh_mhz as u64;
        Duration::from_nanos((1_000_000_000_000 + mhz / 2) / mhz)
    }

    pub fn set_refresh(&mut self, mhz: i32) -> bool {
        if !(24_000..=120_000).contains(&mhz) {
            return false;
        }
        if mhz != self.refresh_mhz {
            self.refresh_mhz = mhz;
            // Refresh-only changes must not reconfigure, resize, or invalidate
            // a mapped surface or its input and frame generation.
            self.publish_mode();
        }
        true
    }

    fn publish_mode(&mut self) {
        let [w, h] = self.projection.mode;
        let mode = Mode {
            size: (w, h).into(),
            refresh: self.refresh_mhz,
        };
        self.output.change_current_state(
            Some(mode),
            Some(Transform::Normal),
            Some(Scale::Integer(self.projection.client_scale)),
            Some((0, 0).into()),
        );
        self.output.set_preferred(mode);
        for old in self.output.modes() {
            if old != mode {
                self.output.delete_mode(old);
            }
        }
    }

    fn offer_density(surface: &WlSurface, density: f64) {
        with_states(surface, |states| {
            with_fractional_scale(states, |info| info.set_preferred_scale(density));
        });
    }

    fn configure_output(&mut self) {
        self.publish_mode();
        let density = self.projection.preferred_density();
        for surface in self.fractional.values() {
            Self::offer_density(surface, density);
        }
        for window in &self.windows {
            if let Some(surface) = window.toplevel() {
                self.configure(surface, false);
            }
        }
        self.dirty = true;
    }

    fn configure(&self, surface: &ToplevelSurface, first: bool) {
        let active = self.focused && self.visible;
        let main = surface.parent().is_none();
        surface.with_pending_state(|state| {
            if main {
                state.size = Some(self.logical());
                state.states.set(xdg_toplevel::State::Maximized);
            }
            if active {
                state.states.set(xdg_toplevel::State::Activated);
            } else {
                state.states.unset(xdg_toplevel::State::Activated);
            }
            state.bounds = Some(self.logical());
        });
        if first {
            surface.send_configure();
        } else {
            surface.send_pending_configure();
        }
    }

    /// Origin of the complete surface tree, excluding any client frame shadows.
    pub fn origin(&self, window: &Window) -> Point<i32, Logical> {
        let rect = window.geometry();
        // Maximized clients stay top-aligned between a work-area configure
        // and their next commit. Dialogs continue to be centered.
        if window.toplevel().is_some_and(|s| s.parent().is_none()) {
            return (-rect.loc.x, -rect.loc.y).into();
        }
        let size = self.logical();
        (
            (size.w - rect.size.w).max(0) / 2 - rect.loc.x,
            (size.h - rect.size.h).max(0) / 2 - rect.loc.y,
        )
            .into()
    }

    /// The display has exactly one seat. Some legacy clients only bind
    /// wl_pointer. Check once per contact and never double-send to a toolkit.
    pub fn accepts_touch(&self, surface: &WlSurface) -> bool {
        let Some(client) = surface.client() else {
            return false;
        };
        let mut bound = false;
        self.dh
            .backend_handle()
            .with_all_objects_for(client.id(), |id| {
                bound |= id.interface().name == "wl_touch";
            })
            .is_ok()
            && bound
    }

    pub fn hit(&self, at: Point<f64, Logical>) -> Option<(WlSurface, Point<f64, Logical>)> {
        self.windows.iter().rev().find_map(|window| {
            let origin = self.origin(window);
            let (target, offset) =
                window.surface_under(at - origin.to_f64(), WindowSurfaceType::ALL)?;
            Some((target, (origin + offset).to_f64()))
        })
    }

    pub fn change_focus(&mut self, focused: bool) {
        if !focused {
            self.drop_popup_grab();
            self.release_input();
            self.focused = false;
            self.set_work_height(self.size.h);
        }
        self.focused = focused;
        let target = if focused && self.visible {
            self.windows
                .last()
                .and_then(Window::toplevel)
                .map(|s| s.wl_surface().clone())
        } else {
            None
        };
        let keyboard = self.seat.get_keyboard().unwrap();
        if keyboard.current_focus() != target {
            keyboard.set_focus(self, target, SERIAL_COUNTER.next_serial());
        }
        for window in &self.windows {
            if let Some(surface) = window.toplevel() {
                let active = focused && self.visible && Some(window) == self.windows.last();
                surface.with_pending_state(|state| {
                    if active {
                        state.states.set(xdg_toplevel::State::Activated);
                    } else {
                        state.states.unset(xdg_toplevel::State::Activated);
                    }
                });
                surface.send_pending_configure();
            }
        }
        self.dirty = true;
    }

    pub fn cleanup(&mut self) {
        let previous = self.windows.len();
        self.windows.retain(|window| window.alive());
        self.popups.cleanup();
        let ended = self
            .popup_grab
            .as_ref()
            .is_some_and(|grab| grab.has_ended());
        if ended || previous != self.windows.len() {
            self.drop_popup_grab();
            self.change_focus(self.focused);
            self.constraints_dirty = true;
        }
        // xdg_toplevel constraints are double-buffered. Use the committed
        // values after dispatch and never remap an in-progress touch.
        if self.constraints_dirty && !self.held.contact_active() {
            self.constraints_dirty = false;
            let next = self.fitted();
            if next != self.projection {
                self.projection = next;
                self.configure_output();
            }
        }
    }

    fn drop_popup_grab(&mut self) {
        if let Some(mut grab) = self.popup_grab.take() {
            grab.ungrab(PopupUngrabStrategy::All);
            let keyboard = self.seat.get_keyboard().unwrap();
            if keyboard.has_grab(grab.serial()) {
                keyboard.unset_grab(self);
            }
            let pointer = self.seat.get_pointer().unwrap();
            if pointer.has_grab(grab.serial()) {
                pointer.unset_grab(
                    self,
                    SERIAL_COUNTER.next_serial(),
                    self.started.elapsed().as_millis() as u32,
                );
            }
            self.dirty = true;
        }
    }

    pub fn dismiss_outside_popup(&mut self, at: Point<f64, Logical>) -> bool {
        if self.popup_grab.is_none() {
            return false;
        }
        if self.windows.iter().rev().any(|window| {
            window
                .surface_under(
                    at - self.origin(window).to_f64(),
                    WindowSurfaceType::POPUP | WindowSurfaceType::SUBSURFACE,
                )
                .is_some()
        }) {
            return false;
        }
        self.drop_popup_grab();
        self.change_focus(self.focused);
        true
    }

    pub fn close(&self) {
        for window in self.windows.iter().rev() {
            if let Some(top) = window.toplevel() {
                top.send_close();
            }
        }
    }

    pub fn release_callbacks(&self) {
        for window in &self.windows {
            window.send_frame(
                &self.output,
                self.started.elapsed(),
                Some(self.period()),
                |_, _| Some(self.output.clone()),
            );
        }
    }

    pub fn text_active(&self) -> bool {
        let mut active = false;
        self.seat
            .text_input()
            .with_active_text_input(|_, _| active = true);
        self.visible && self.focused && active
    }
}

impl BufferHandler for Scene {
    fn buffer_destroyed(&mut self, _: &WlBuffer) {}
}
impl ShmHandler for Scene {
    fn shm_state(&self) -> &ShmState {
        &self.shm
    }
}
impl OutputHandler for Scene {}
impl DataDeviceHandler for Scene {
    fn data_device_state(&self) -> &DataDeviceState {
        &self.devices
    }
}
impl ClientDndGrabHandler for Scene {}
impl ServerDndGrabHandler for Scene {}
impl SeatHandler for Scene {
    type KeyboardFocus = WlSurface;
    type PointerFocus = WlSurface;
    type TouchFocus = WlSurface;
    fn seat_state(&mut self) -> &mut SeatState<Self> {
        &mut self.seats
    }
    fn focus_changed(&mut self, seat: &Seat<Self>, focused: Option<&WlSurface>) {
        set_data_device_focus(&self.dh, seat, focused.and_then(Resource::client));
    }
    fn cursor_image(&mut self, _: &Seat<Self>, _: CursorImageStatus) {}
}
impl FractionalScaleHandler for Scene {
    fn new_fractional_scale(&mut self, surface: WlSurface) {
        Self::offer_density(&surface, self.projection.preferred_density());
        self.fractional.insert(surface.id(), surface);
    }
}
impl CompositorHandler for Scene {
    fn destroyed(&mut self, surface: &WlSurface) {
        self.fractional.remove(&surface.id());
    }
    fn compositor_state(&mut self) -> &mut CompositorState {
        &mut self.compositor
    }
    fn client_compositor_state<'a>(&self, client: &'a Client) -> &'a CompositorClientState {
        &client.get_data::<ClientState>().expect("private client").0
    }
    fn commit(&mut self, surface: &WlSurface) {
        on_commit_buffer_handler::<Self>(surface);
        self.popups.commit(surface);
        self.output.enter(surface);
        for window in &self.windows {
            window.on_commit();
            if window
                .toplevel()
                .is_some_and(|top| top.wl_surface() == surface)
            {
                self.constraints_dirty = true;
            }
        }
        self.dirty = true;
    }
}
impl XdgShellHandler for Scene {
    fn xdg_shell_state(&mut self) -> &mut XdgShellState {
        &mut self.xdg
    }
    fn new_toplevel(&mut self, surface: ToplevelSurface) {
        if self.windows.len() >= 16 {
            surface.send_close();
            return;
        }
        self.configure(&surface, true);
        self.windows.push(Window::new_wayland_window(surface));
        if self.focused {
            self.change_focus(true);
        }
    }
    fn new_popup(&mut self, surface: PopupSurface, positioner: PositionerState) {
        surface.with_pending_state(|state| {
            state.geometry = positioner
                .get_unconstrained_geometry(smithay::utils::Rectangle::from_size(self.logical()));
        });
        let _ = surface.send_configure();
        let _ = self.popups.track_popup(PopupKind::Xdg(surface));
        self.dirty = true;
    }
    fn reposition_request(
        &mut self,
        surface: PopupSurface,
        positioner: PositionerState,
        token: u32,
    ) {
        surface.with_pending_state(|state| {
            state.geometry = positioner
                .get_unconstrained_geometry(smithay::utils::Rectangle::from_size(self.logical()));
            state.positioner = positioner;
        });
        surface.send_repositioned(token);
        let _ = surface.send_configure();
        self.dirty = true;
    }
    fn grab(&mut self, surface: PopupSurface, seat: WlSeat, serial: Serial) {
        let popup = PopupKind::Xdg(surface);
        let Ok(root) = find_popup_root_surface(&popup) else {
            return;
        };
        let active = self
            .windows
            .last()
            .and_then(Window::toplevel)
            .is_some_and(|top| top.wl_surface() == &root);
        if !self.focused
            || !self.visible
            || !active
            || !self.held.recent(serial)
            || !seat.id().same_client_as(&root.id())
        {
            let _ = PopupManager::dismiss_popup(&root, &popup);
            return;
        }
        let Ok(mut grab) = self.popups.grab_popup(root, popup, &self.seat, serial) else {
            return;
        };
        let keyboard = self.seat.get_keyboard().unwrap();
        let pointer = self.seat.get_pointer().unwrap();
        let prior = grab.previous_serial().unwrap_or(serial);
        if (keyboard.is_grabbed() && !keyboard.has_grab(serial) && !keyboard.has_grab(prior))
            || (pointer.is_grabbed() && !pointer.has_grab(serial) && !pointer.has_grab(prior))
        {
            grab.ungrab(PopupUngrabStrategy::All);
            return;
        }
        keyboard.set_focus(self, grab.current_grab(), serial);
        keyboard.set_grab(self, PopupKeyboardGrab::new(&grab), serial);
        pointer.set_grab(self, PopupPointerGrab::new(&grab), serial, Focus::Keep);
        self.popup_grab = Some(grab);
    }
    fn maximize_request(&mut self, surface: ToplevelSurface) {
        self.configure(&surface, true);
    }
    fn fullscreen_request(&mut self, surface: ToplevelSurface, _: Option<WlOutput>) {
        surface.with_pending_state(|state| {
            state.states.set(xdg_toplevel::State::Fullscreen);
        });
        self.configure(&surface, true);
    }
    fn unfullscreen_request(&mut self, surface: ToplevelSurface) {
        surface.with_pending_state(|state| {
            state.states.unset(xdg_toplevel::State::Fullscreen);
        });
        self.configure(&surface, true);
    }
}
impl XdgDecorationHandler for Scene {
    fn new_decoration(&mut self, surface: ToplevelSurface) {
        surface.with_pending_state(|state| state.decoration_mode = Some(Decoration::ServerSide));
        surface.send_pending_configure();
    }
    fn request_mode(&mut self, surface: ToplevelSurface, _: Decoration) {
        self.new_decoration(surface);
    }
    fn unset_mode(&mut self, surface: ToplevelSurface) {
        self.new_decoration(surface);
    }
}
delegate_compositor!(Scene);
delegate_xdg_shell!(Scene);
delegate_shm!(Scene);
delegate_seat!(Scene);
delegate_output!(Scene);
delegate_data_device!(Scene);
delegate_xdg_decoration!(Scene);
delegate_text_input_manager!(Scene);
delegate_viewporter!(Scene);
delegate_fractional_scale!(Scene);
