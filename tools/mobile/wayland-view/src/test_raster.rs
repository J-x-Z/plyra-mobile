// SPDX-License-Identifier: GPL-3.0-only
//! Real xdg-shell + wl_shm over a private socket pair. No host display,
//! test-only server globals or process environment changes.
use super::{
    raster::Raster,
    scene::{ClientState, Scene},
};
use smithay::reexports::{
    wayland_protocols::{
        wp::fractional_scale::v1::client::{
            wp_fractional_scale_manager_v1::WpFractionalScaleManagerV1, wp_fractional_scale_v1,
        },
        xdg::shell::client::{xdg_surface, xdg_toplevel, xdg_wm_base},
    },
    wayland_server::Display,
};
use std::{
    os::fd::AsFd,
    os::unix::{fs::FileExt, net::UnixStream},
    sync::Arc,
    thread,
    time::{Duration, Instant},
};
use wayland_client::{
    delegate_noop,
    globals::{registry_queue_init, GlobalListContents},
    protocol::{
        wl_buffer, wl_callback, wl_compositor, wl_registry, wl_shm, wl_shm_pool, wl_surface,
    },
    Connection, Dispatch, QueueHandle,
};
const W: i32 = 1280;
const H: i32 = 2500;
const LENGTH: usize = (4 * W * H) as usize;
const LINE: usize = (4 * W) as usize;
#[derive(Default)]
struct App {
    configured: bool,
    frames: usize,
    offers: Vec<(u8, u32)>,
}
impl Dispatch<wl_registry::WlRegistry, GlobalListContents> for App {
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
delegate_noop!(App: ignore WpFractionalScaleManagerV1);
impl Dispatch<wp_fractional_scale_v1::WpFractionalScaleV1, u8> for App {
    fn event(
        state: &mut Self,
        _: &wp_fractional_scale_v1::WpFractionalScaleV1,
        event: wp_fractional_scale_v1::Event,
        id: &u8,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let wp_fractional_scale_v1::Event::PreferredScale { scale } = event {
            state.offers.push((*id, scale));
        }
    }
}

#[test]
fn density_offers_before_map_and_updates_all_remaining_surfaces() {
    let (server, peer) = UnixStream::pair().unwrap();
    let mut display = Display::<Scene>::new().unwrap();
    let mut scene = Scene::new(display.handle(), (1280, 2772).into(), 1.5).unwrap();
    display
        .handle()
        .insert_client(server, Arc::new(ClientState::default()))
        .unwrap();
    let (tx, rx) = std::sync::mpsc::channel();
    let consumer = thread::spawn(move || {
        let connection = Connection::from_socket(peer).unwrap();
        let (globals, mut queue) = registry_queue_init::<App>(&connection).unwrap();
        let q = &queue.handle();
        let mut app = App::default();
        let compositor: wl_compositor::WlCompositor = globals.bind(q, 4..=4, ()).unwrap();
        let manager: WpFractionalScaleManagerV1 = globals.bind(q, 1..=1, ()).unwrap();
        let first = compositor.create_surface(q, ());
        let second = compositor.create_surface(q, ());
        let a = manager.get_fractional_scale(&first, q, 1u8);
        let b = manager.get_fractional_scale(&second, q, 2u8);
        queue.roundtrip(&mut app).unwrap();
        assert_eq!(app.offers, [(1, 180), (2, 180)]);
        tx.send(1.25).unwrap();
        while app.offers.len() < 4 {
            queue.blocking_dispatch(&mut app).unwrap();
        }
        app.offers[2..].sort_unstable();
        assert_eq!(app.offers[2..], [(1, 150), (2, 150)]);
        b.destroy();
        second.destroy();
        a.destroy();
        let _replacement = manager.get_fractional_scale(&first, q, 3u8);
        queue.roundtrip(&mut app).unwrap();
        assert_eq!(app.offers[4..], [(3, 150)]);
        tx.send(2.0).unwrap();
        while app.offers.len() < 6 {
            queue.blocking_dispatch(&mut app).unwrap();
        }
        queue.roundtrip(&mut app).unwrap();
        assert_eq!(app.offers[5..], [(3, 240)]);
    });
    let start = Instant::now();
    while !consumer.is_finished() && start.elapsed() < Duration::from_secs(5) {
        display.dispatch_clients(&mut scene).unwrap();
        if let Ok(next) = rx.try_recv() {
            scene.requested_scale = next;
            scene.resize(scene.size);
            scene.set_refresh(90_000);
        }
        display.flush_clients().unwrap();
        thread::sleep(Duration::from_millis(1));
    }
    assert!(consumer.is_finished(), "density listener stalled");
    consumer.join().unwrap();
}

delegate_noop!(App: ignore wl_compositor::WlCompositor);
delegate_noop!(App: ignore wl_shm::WlShm);
delegate_noop!(App: ignore wl_shm_pool::WlShmPool);
delegate_noop!(App: ignore wl_buffer::WlBuffer);
delegate_noop!(App: ignore wl_surface::WlSurface);
delegate_noop!(App: ignore xdg_toplevel::XdgToplevel);
impl Dispatch<xdg_wm_base::XdgWmBase, ()> for App {
    fn event(
        _: &mut Self,
        wm: &xdg_wm_base::XdgWmBase,
        e: xdg_wm_base::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let xdg_wm_base::Event::Ping { serial } = e {
            wm.pong(serial)
        }
    }
}
impl Dispatch<xdg_surface::XdgSurface, ()> for App {
    fn event(
        state: &mut Self,
        surface: &xdg_surface::XdgSurface,
        e: xdg_surface::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let xdg_surface::Event::Configure { serial } = e {
            surface.ack_configure(serial);
            state.configured = true;
        }
    }
}
impl Dispatch<wl_callback::WlCallback, ()> for App {
    fn event(
        state: &mut Self,
        _: &wl_callback::WlCallback,
        _: wl_callback::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        state.frames += 1;
    }
}
fn content(step: usize, rgba: bool) -> Vec<u8> {
    let mut bytes = if rgba {
        [0x10, 0x20, 0x30, 0xff]
    } else {
        [0x30, 0x20, 0x10, 0xff]
    }
    .repeat(LENGTH / 4);
    if (2..=3).contains(&step) {
        for y in 40..56 {
            bytes[y * LINE + 4 * 8..y * LINE + 4 * 24].fill(255);
        }
    }
    bytes
}
fn client(sock: UnixStream) {
    let transport = Connection::from_socket(sock).unwrap();
    let (globals, mut queue) = registry_queue_init::<App>(&transport).unwrap();
    let q = &queue.handle();
    let mut app = App::default();
    let compositor: wl_compositor::WlCompositor = globals.bind(q, 4..=4, ()).unwrap();
    let shm: wl_shm::WlShm = globals.bind(q, 1..=1, ()).unwrap();
    let wm: xdg_wm_base::XdgWmBase = globals.bind(q, 1..=1, ()).unwrap();
    let surface = compositor.create_surface(q, ());
    let role = wm.get_xdg_surface(&surface, q, ());
    let _window = role.get_toplevel(q, ());
    surface.commit();
    while !app.configured {
        queue.blocking_dispatch(&mut app).unwrap();
    }
    for step in 0..5 {
        if step % 2 == 0 {
            let file = tempfile::tempfile().unwrap();
            file.write_all_at(&content(step, false), 0).unwrap();
            let pool = shm.create_pool(file.as_fd(), LENGTH as i32, q, ());
            let buffer = pool.create_buffer(0, W, H, LINE as i32, wl_shm::Format::Argb8888, q, ());
            surface.attach(Some(&buffer), 0, 0);
            if step == 0 {
                surface.damage_buffer(0, 0, W, H)
            } else {
                surface.damage_buffer(8, 40, 16, 16)
            }
            pool.destroy();
        }
        surface.frame(q, ());
        surface.commit();
        while app.frames <= step {
            queue.blocking_dispatch(&mut app).unwrap();
        }
    }
    assert_eq!(app.frames, 5);
}
#[test]
fn retained_target_matches_full_pixels_and_releases_clean_callbacks() {
    let (server, peer) = UnixStream::pair().unwrap();
    let mut display = Display::<Scene>::new().unwrap();
    let mut scene = Scene::new(display.handle(), (W, H).into(), 1.0).unwrap();
    let mut raster = Raster::new(scene.size).unwrap();
    let mut bytes = vec![0; LENGTH];
    scene.visible = true;
    display
        .handle()
        .insert_client(server, Arc::new(ClientState::default()))
        .unwrap();
    let producer = thread::spawn(move || client(peer));
    let mut writes = vec![];
    let start = Instant::now();
    while !producer.is_finished() && start.elapsed() < Duration::from_secs(6) {
        display.dispatch_clients(&mut scene).unwrap();
        scene.cleanup();
        if scene.dirty {
            let step = writes.len();
            let fresh = step == 3; // A new host generation with unchanged client pixels.
            let span = raster.draw(&scene, fresh).unwrap();
            if span.is_some() || (step > 0 && !scene.windows.is_empty()) {
                let file = std::fs::File::open(format!("/proc/self/fd/{}", raster.fd())).unwrap();
                file.read_exact_at(&mut bytes, 0).unwrap();
                let expected = content(step, true);
                if let Some(pos) = bytes.iter().zip(&expected).position(|(a, b)| a != b) {
                    panic!(
                        "frame {step} byte {pos}, got {}, expected {}",
                        bytes[pos], expected[pos]
                    );
                }
                writes.push(span);
            }
            scene.dirty = false;
            scene.release_callbacks();
        }
        display.flush_clients().unwrap();
        thread::sleep(Duration::from_millis(1));
    }
    assert!(
        producer.is_finished(),
        "client stalled waiting for frame feedback"
    );
    producer.join().unwrap();
    let partial = Some(40 * LINE..56 * LINE);
    assert_eq!(
        writes,
        vec![
            Some(0..LENGTH),
            None,
            partial.clone(),
            Some(0..LENGTH),
            partial
        ]
    );
}

#[test]
fn variable_output_mode_keeps_geometry_and_credit() {
    let display = Display::<Scene>::new().unwrap();
    let mut view = Scene::new(display.handle(), (1280, 2772).into(), 3.).unwrap();
    let original = view.logical();
    let mut pipe = super::Pipe {
        credit: Some(7),
        generation: 32,
        ..Default::default()
    };
    view.dirty = false;
    assert_eq!(view.refresh(), 60_000);
    for hz in [120_000, 90_000, 59_940, 60_000, 24_000, 119_880] {
        pipe.command(&mut view, &serde_json::json!({"op":"refresh","millihz":hz}))
            .unwrap();
        assert_eq!(view.output.current_mode().unwrap().refresh, hz);
        assert_eq!(view.output.modes().len(), 1);
        assert_eq!(view.logical(), original);
        assert_eq!(pipe.generation, 32);
        assert_eq!(pipe.credit, Some(7));
        assert!(!view.dirty);
        let ns = view.period().as_nanos() as i64;
        assert!((ns * hz as i64 - 1_000_000_000_000_i64).abs() <= hz as i64 / 2);
    }
    for raw in [-1i64, 0, 10_000, 120_001, 1 << 35] {
        pipe.command(
            &mut view,
            &serde_json::json!({"op":"refresh","millihz":raw}),
        )
        .unwrap();
        assert_eq!(view.refresh(), 119_880);
    }
    view.resize((2772, 1280).into());
    assert_eq!(view.output.current_mode().unwrap().refresh, 119_880);
}

#[test]
fn late_wakeups_do_not_accumulate_or_cause_catch_up_bursts() {
    let start = Instant::now();
    let period = Duration::from_micros(8333);
    let mut next = start;
    for sample in 0..256 {
        let now = next + Duration::from_micros(870);
        next = super::next_deadline(next, now, period);
        assert_eq!(next, start + period * (sample + 1));
    }
    let late = next + period * 9 / 10;
    next = super::next_deadline(next, late, period);
    assert!(next >= late + period / 2);
    let resumed = next + Duration::from_secs(80);
    assert_eq!(
        super::next_deadline(next, resumed, period),
        resumed + period
    );
}

#[test]
fn precise_timers_and_small_tail_waits_keep_blocking_normally() {
    let mut wait = super::FrameWait::default();
    let sample = Duration::from_micros(8100);
    wait.observe(sample, sample + Duration::from_micros(100));
    assert_eq!(wait.delay(sample), sample);
    wait.observe(sample, sample + sample / 2);
    assert_eq!(wait.delay(sample), Duration::from_micros(5400));
    let tail = Duration::from_micros(740);
    assert_eq!(wait.delay(tail), tail);
    wait.observe(sample, sample * 10);
    assert!(wait.delay(sample) > sample / 2);
    for _ in 0..40 {
        wait.observe(sample, sample)
    }
    assert_eq!(wait.delay(sample), sample);
}
