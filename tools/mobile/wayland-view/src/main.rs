// SPDX-License-Identifier: GPL-3.0-only
//! A single display for one app. No DRM, seat access, system display socket,
//! or global environment mutation. The shell is the sole control peer.
mod clipboard;
mod ime;
mod input;
mod projection;
mod raster;
mod scene;
#[cfg(test)]
mod test_raster;

use crate::{
    raster::Raster,
    scene::{ClientState, Scene},
};
use rustix::event::{poll, PollFd, PollFlags, Timespec};
use serde_json::{json, Value};
use smithay::{
    reexports::wayland_server::{Display, ListeningSocket},
    utils::{Physical, Size},
};
use std::{
    env, fs,
    io::{self, Write},
    os::unix::fs::PermissionsExt,
    path::PathBuf,
    process::{Child, Command, Stdio},
    sync::Arc,
    time::{Duration, Instant},
};
type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;
const STARTUP: Duration = Duration::from_secs(12);
const MAX_LINE: usize = 24_576;
const MAX_PIXELS: i64 = 8_388_608;

/// Keep a monotonic presentation phase. Carry ordinary wake-up error into
/// the next interval, never a backlog from a blocked receiver or an idle app.
fn next_deadline(previous: Instant, now: Instant, period: Duration) -> Instant {
    if now.saturating_duration_since(previous) >= period {
        return now + period;
    }
    (previous + period).max(now + period / 2)
}

/// A coarse timer can oversleep a requested interval substantially. Estimate
/// the late fraction only from finished, uninterrupted frame waits. Leave
/// precise timers and idle sessions alone. An early return blocks again on
/// the same fds until the deadline, never spins or presents early.
#[derive(Default)]
struct FrameWait {
    late: f64,
}
impl FrameWait {
    fn delay(&self, remaining: Duration) -> Duration {
        if remaining < Duration::from_millis(2) || self.late < 0.08 {
            remaining
        } else {
            remaining.div_f64(1. + self.late)
        }
    }
    fn observe(&mut self, requested: Duration, actual: Duration) {
        if requested < Duration::from_millis(1) {
            return;
        }
        let excess = actual.saturating_sub(requested);
        let ratio = if excess < Duration::from_micros(180) {
            0.
        } else {
            (excess.as_secs_f64() / requested.as_secs_f64()).min(0.6)
        };
        self.late = ratio.max(self.late * 0.94);
    }
}

fn geometry(w: i32, h: i32) -> Result<Size<i32, Physical>> {
    if !(1..=8192).contains(&w) || !(1..=8192).contains(&h) || w as i64 * h as i64 > MAX_PIXELS {
        return Err("invalid size".into());
    }
    Ok((w, h).into())
}
fn script() -> Result<Command> {
    let here = env::current_exe()?
        .parent()
        .ok_or("missing application directory")?
        .to_owned();
    let mut cmd = Command::new("/usr/bin/python3");
    cmd.args(["-I", "-B"])
        .arg(here.join("catalogue.py"))
        .stdin(Stdio::null());
    Ok(cmd)
}
fn send(data: Value) -> Result<()> {
    let mut stdout = io::stdout().lock();
    serde_json::to_writer(&mut stdout, &data)?;
    stdout.write_all(b"\n")?;
    stdout.flush()?;
    Ok(())
}
fn answer(id: u64, ok: bool) -> Result<()> {
    if id == 0 {
        return Ok(());
    }
    send(json!({"event":"reply","id":id,"ok":ok}))
}
fn token(v: &str, n: usize) -> bool {
    v.len() == n
        && v.bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}
fn launch(path: PathBuf, app: &str, hash: &str) -> Result<Child> {
    let mut cmd = script()?;
    // This private display currently offers wl_shm only. Some GTK4
    // builds abort inside libepoxy before renderer fallback if GLES is absent.
    // Leave an explicit user or desktop renderer selection alone.
    if env::var_os("GSK_RENDERER").is_none() {
        cmd.env("GSK_RENDERER", "cairo");
    }
    cmd.args(["--open", app, hash])
        .env("WAYLAND_DISPLAY", path)
        .env("XDG_SESSION_TYPE", "wayland")
        .env("GDK_BACKEND", "wayland")
        .env("QT_QPA_PLATFORM", "wayland")
        .env("MOZ_ENABLE_WAYLAND", "1")
        .env("ELECTRON_OZONE_PLATFORM_HINT", "wayland")
        .env_remove("LD_LIBRARY_PATH")
        .env_remove("DISPLAY")
        .env_remove("WAYLAND_SOCKET")
        .env_remove("WAYLAND_DEBUG")
        .env_remove("XDG_ACTIVATION_TOKEN")
        .env_remove("DESKTOP_STARTUP_ID")
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    Ok(cmd.spawn()?)
}

#[derive(Default)]
struct Pipe {
    sequence: u64,
    generation: u64,
    credit: Option<u64>,
    close_id: Option<u64>,
    ready: bool,
    fresh: bool,
    text: u8,
    stopping: bool,
    closed_at: Option<Instant>,
    close_sent: Option<Instant>,
}
impl Pipe {
    fn command(&mut self, view: &mut Scene, msg: &Value) -> Result<()> {
        let id = msg["id"].as_u64().unwrap_or_default();
        let kind = msg["op"].as_str().unwrap_or_default();
        let payload = &msg["payload"];
        let ok = match kind {
            "clip_offer" | "clip_fetch" | "clip_deliver" | "clip_cancel" if id == 0 => {
                return view.clipboard_command(kind, msg)
            }
            "refresh" if id == 0 => {
                if let Some(rate) = msg["millihz"].as_i64().and_then(|n| i32::try_from(n).ok()) {
                    view.set_refresh(rate);
                }
                return Ok(());
            }
            "consumed" => {
                if self.credit.is_some() && self.credit == msg["frame"].as_u64() {
                    self.credit = None;
                }
                return Ok(());
            }
            "finish" => {
                view.close();
                self.stopping = true;
                return Ok(());
            }
            "cancel" => {
                view.release_input();
                return Ok(());
            }
            "blur" => {
                view.change_focus(false);
                return Ok(());
            }
            "abandon_close" => {
                self.close_id = None;
                self.fresh = true;
                view.dirty = true;
                return Ok(());
            }
            "focus" if view.visible => {
                view.change_focus(true);
                true
            }
            "work_area" if id == 0 => {
                if self.generation == msg["generation"].as_u64().unwrap_or_default()
                    && view.visible
                    && view.focused
                {
                    if let Some(height) = payload["height"]
                        .as_i64()
                        .and_then(|v| i32::try_from(v).ok())
                    {
                        view.set_work_height(height);
                    }
                }
                return Ok(());
            }
            "show" | "resize" => {
                let Some(number) = payload["generation"].as_u64() else {
                    return answer(id, false);
                };
                if number == 0 || number > i32::MAX as u64 {
                    return answer(id, false);
                }
                if kind == "resize" {
                    let size = |n: usize| {
                        payload["size"][n]
                            .as_i64()
                            .and_then(|v| i32::try_from(v).ok())
                            .unwrap_or(-1)
                    };
                    let Ok(dim) = geometry(size(0), size(1)) else {
                        return answer(id, false);
                    };
                    if let Some(scale) = payload.get("scale") {
                        let Some(n) = scale.as_f64().filter(|v| (0.5..=4.0).contains(v)) else {
                            return answer(id, false);
                        };
                        // Same ordered transaction as the new frame size, so
                        // fractional input and output geometry stay in sync.
                        view.requested_scale = n;
                    }
                    view.resize(dim);
                } else {
                    let Some(visible) = payload["visible"].as_bool() else {
                        return answer(id, false);
                    };
                    if !visible {
                        view.change_focus(false);
                    }
                    view.visible = visible;
                    view.dirty = true;
                }
                self.generation = number;
                self.fresh = true;
                true
            }
            "close" if id != 0 && self.close_id.is_none() => {
                // xdg_toplevel.close is a request. Keep the surface interactive
                // if the application asks its owner about unsaved changes.
                self.close_id = Some(id);
                self.close_sent = Some(Instant::now());
                view.close();
                return Ok(());
            }
            "touch" | "pointer" | "key" | "text" | "preedit" => {
                msg["generation"].as_u64() == Some(self.generation)
                    && view.send_input(kind, payload)
            }
            _ => false,
        };
        answer(id, ok)
    }

    fn frame(&mut self, view: &mut Scene, raster: &mut Raster) -> Result<()> {
        let changed = raster.draw(view, self.fresh)?;
        if changed.is_some() {
            self.fresh = false;
        }
        if changed.is_some() && !self.ready {
            self.ready = true;
            self.generation = 1;
            send(
                json!({"event":"ready","fd":raster.fd(),"work_area":true,"clipboard":true,"millihz":view.refresh()}),
            )?;
        }
        if let Some(span) = changed.filter(|_| view.visible) {
            let stride = 4 * view.size.w as usize;
            self.sequence += 1;
            self.credit = Some(self.sequence);
            send(
                json!({"event":"frame","frame":self.sequence,"generation":self.generation,
                        "width":view.size.w,"height":view.size.h,"work_height":view.work_height(),
                        "rows":[span.start/stride,span.end/stride]}),
            )?;
        }
        view.dirty = false;
        view.release_callbacks();
        Ok(())
    }
}

fn run(args: &[String]) -> Result<()> {
    if (args.len() == 1 && args[0] == "--list")
        || ((1..=65).contains(&args.len())
            && args[0] == "--catalogue"
            && args[1..]
                .iter()
                .all(|id| id.strip_prefix("desktop.").is_some_and(|s| token(s, 32))))
    {
        if !script()?.args(args).status()?.success() {
            return Err("catalogue unavailable".into());
        }
        return Ok(());
    }
    if !matches!(args.len(), 6 | 7)
        || args[0] != "--view"
        || !args[1]
            .strip_prefix("desktop.")
            .is_some_and(|s| token(s, 32))
        || !token(&args[2], 64)
    {
        return Err("expected local application identity, digest, dimensions and scale".into());
    }
    let size = geometry(args[3].parse()?, args[4].parse()?)?;
    let scale = args[5].parse::<f64>()?;
    if !(0.5..=4.0).contains(&scale) {
        return Err("invalid display scale".into());
    }
    let mut display = Display::<Scene>::new()?;
    let mut view = Scene::new(display.handle(), size, scale)?;
    if let Some(value) = args.get(6) {
        if !view.set_refresh(value.parse()?) {
            return Err("invalid output refresh".into());
        }
    }
    let input_mode = ime::attach(&mut display)?;
    let mut raster = Raster::new(size)?;
    let base = PathBuf::from(env::var_os("XDG_RUNTIME_DIR").ok_or("no desktop session")?);
    if !base.is_absolute() {
        return Err("invalid runtime directory".into());
    }
    let private = tempfile::Builder::new()
        .prefix("plyra-")
        .permissions(fs::Permissions::from_mode(0o700))
        .tempdir_in(base)?;
    let path = private.path().join("display");
    let listener = ListeningSocket::bind_absolute(path.clone())?;
    let mut launcher = Some(launch(path, &args[1], &args[2])?);
    let stdin = io::stdin();
    let mut line = Vec::<u8>::with_capacity(1024);
    let mut pipe = Pipe::default();
    let mut next_frame = Instant::now();
    let mut frame_wait = FrameWait::default();
    loop {
        let mut fds = [
            PollFd::new(&stdin, PollFlags::IN),
            PollFd::new(&listener, PollFlags::IN),
            PollFd::new(&display, PollFlags::IN),
        ];
        let pacing = view.dirty && pipe.credit.is_none() && (view.visible || !pipe.ready);
        let wait_start = Instant::now();
        let delay = if pacing {
            frame_wait.delay(
                next_frame
                    .saturating_duration_since(wait_start)
                    .min(view.period()),
            )
        } else {
            Duration::from_millis(200)
        };
        let delay = if view.clipboard.busy() {
            delay.min(Duration::from_millis(6))
        } else {
            delay
        };
        let timeout = Timespec {
            tv_sec: 0,
            tv_nsec: delay.as_nanos() as _,
        };
        match poll(&mut fds, Some(&timeout)) {
            Err(rustix::io::Errno::INTR) => continue,
            Err(e) => return Err(e.into()),
            Ok(0) if pacing => frame_wait.observe(delay, wait_start.elapsed()),
            Ok(_) => {}
        }
        let commands = fds[0].revents();
        let connect = fds[1].revents();
        if commands.intersects(PollFlags::HUP | PollFlags::ERR) && !commands.contains(PollFlags::IN)
        {
            break;
        }
        if commands.contains(PollFlags::IN) {
            let mut data = [0_u8; 8192];
            let count = rustix::io::read(&stdin, &mut data[..])?;
            if count == 0 {
                break;
            }
            for &byte in &data[..count] {
                if byte == b'\n' {
                    let msg = serde_json::from_slice(&line)?;
                    pipe.command(&mut view, &msg)?;
                    line.clear();
                } else if line.len() >= MAX_LINE {
                    return Err("control message too long".into());
                } else {
                    line.push(byte);
                }
            }
        }
        if pipe.stopping {
            break;
        }
        if connect.contains(PollFlags::IN) {
            for _ in 0..8 {
                let Some(stream) = listener.accept()? else {
                    break;
                };
                display
                    .handle()
                    .insert_client(stream, Arc::new(ClientState::default()))?;
            }
        }
        display.dispatch_clients(&mut view)?;
        if let Some(child) = &mut launcher {
            if let Some(status) = child.try_wait()? {
                launcher = None;
                if !status.success() && !pipe.ready {
                    return Err("launch declined".into());
                }
            }
        }
        view.cleanup();
        if pipe.ready && view.windows.is_empty() {
            // Give a departing toolkit time to finish its last roundtrip.
            // A replacement toplevel (e.g. a splash) may still be mapping.
            if pipe.closed_at.get_or_insert_with(Instant::now).elapsed()
                > Duration::from_millis(250)
            {
                if let Some(id) = pipe.close_id {
                    answer(id, true)?;
                }
                send(json!({"event":"closed"}))?;
                return Ok(());
            }
        } else {
            pipe.closed_at = None;
            // A client may decline or prompt to save. Restore its interactive
            // frame instead of forcing the app to exit or leaving a blank view.
            if pipe.close_id.is_some()
                && pipe
                    .close_sent
                    .is_some_and(|t| t.elapsed() > Duration::from_millis(750))
            {
                answer(pipe.close_id.take().unwrap(), false)?;
                pipe.fresh = true;
                view.dirty = true;
            }
        }
        if !pipe.ready && view.started.elapsed() > STARTUP {
            return Err("no mapped Wayland surface".into());
        }
        let text = if view.text_active() {
            input_mode.load(std::sync::atomic::Ordering::Acquire)
        } else {
            0
        };
        if pipe.text != text {
            pipe.text = text;
            send(json!({"event":"text_input","enabled":text!=0,"sensitive":text==2}))?;
        }
        view.clipboard_tick(text == 2)?;
        if view.dirty
            && pipe.credit.is_none()
            && (view.visible || !pipe.ready)
            && Instant::now() >= next_frame
        {
            // Pace from the beginning of rendering. Otherwise the time spent
            // by Pixman is added to every interval on top of the 60 Hz cap.
            // The single frame credit still prevents drawing a queue.
            next_frame = next_deadline(next_frame, Instant::now(), view.period());
            pipe.frame(&mut view, &mut raster)?;
        }
        display.flush_clients()?;
    }
    view.close();
    display.flush_clients()?;
    Ok(())
}

fn main() {
    if let Err(error) = run(&env::args().skip(1).collect::<Vec<_>>()) {
        let _ = send(json!({"event":"unavailable"}));
        eprintln!("Plyra Wayland view: {error}");
        std::process::exit(1);
    }
}
