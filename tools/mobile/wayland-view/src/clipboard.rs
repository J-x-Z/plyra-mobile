// SPDX-License-Identifier: GPL-3.0-only
//! Text-only wl_data_device bridge between private displays. A selection is
//! only advertised until a receiver asks for its bytes. No worker threads,
//! primary selection, shell commands, persistence or outer-seat clipboard.
use crate::{scene::Scene, send, Result};
use rustix::fs::{fcntl_getfl, fcntl_setfl, fstat, FileType, OFlags};
use serde_json::{json, Value};
use smithay::{
    input::Seat,
    wayland::selection::{
        data_device::{
            clear_data_device_selection, request_data_device_client_selection,
            set_data_device_selection,
        },
        SelectionHandler, SelectionSource, SelectionTarget,
    },
};
use std::{
    io::{ErrorKind, Read},
    os::{fd::OwnedFd, unix::net::UnixStream},
    time::{Duration, Instant},
};

const FORMATS: [&str; 3] = ["text/plain;charset=utf-8", "UTF8_STRING", "text/plain"];
const LIMIT: usize = 16_384;
const DEADLINE: Duration = Duration::from_millis(1800);

fn valid(s: &str) -> bool {
    s.len() <= LIMIT
        && s.chars().count() <= 4096
        && s.chars().all(|c| {
            (c >= ' ' || matches!(c, '\t' | '\n' | '\r'))
                && !matches!(c,'\u{7f}'..='\u{9f}'|'\u{202a}'..='\u{202e}'|'\u{2066}'..='\u{2069}')
        })
}
fn preferred(types: &[String]) -> Option<String> {
    FORMATS
        .iter()
        .find_map(|ty| types.iter().find(|m| m.eq_ignore_ascii_case(ty)).cloned())
}

struct ReadJob {
    ticket: u64,
    source: UnixStream,
    body: Vec<u8>,
    until: Instant,
}
impl ReadJob {
    // Only authorize a complete, valid document. Never return a truncated
    // multi-byte character or a prefix of an oversized or timed-out source.
    fn poll(&mut self, now: Instant) -> Option<Option<String>> {
        if now >= self.until {
            return Some(None);
        }
        let mut buf = [0; 4096];
        loop {
            match self.source.read(&mut buf) {
                Ok(0) => {
                    return Some(
                        std::str::from_utf8(&self.body)
                            .ok()
                            .filter(|t| valid(t))
                            .map(str::to_owned),
                    )
                }
                Ok(n) if self.body.len() + n <= LIMIT => self.body.extend_from_slice(&buf[..n]),
                Err(e) if e.kind() == ErrorKind::WouldBlock => return None,
                _ => return Some(None),
            }
        }
    }
}
struct Delivery {
    id: u64,
    fd: OwnedFd,
    until: Instant,
    notified: bool,
    body: Option<Vec<u8>>,
    offset: usize,
}
impl Delivery {
    fn keep(&mut self, now: Instant) -> bool {
        if now >= self.until {
            return false;
        }
        let Some(bytes) = self.body.as_ref() else {
            return true;
        };
        match rustix::io::write(&self.fd, &bytes[self.offset..]) {
            Ok(0) => false,
            Ok(n) => {
                self.offset += n;
                self.offset < bytes.len()
            }
            Err(rustix::io::Errno::AGAIN) => true,
            Err(_) => false,
        }
    }
}

#[derive(Default)]
pub struct Clipboard {
    // Local source revisions and remote offers are disjoint namespaces.
    version: u64,
    changed: bool,
    mime: Option<String>,
    reading: Option<ReadJob>,
    remote: u64,
    serial: u64,
    pending: Vec<Delivery>,
}
impl Clipboard {
    pub fn busy(&self) -> bool {
        self.reading.is_some() || !self.pending.is_empty()
    }
}

impl SelectionHandler for Scene {
    type SelectionUserData = u64;
    fn new_selection(
        &mut self,
        ty: SelectionTarget,
        source: Option<SelectionSource>,
        _: Seat<Self>,
    ) {
        if ty != SelectionTarget::Clipboard {
            return;
        }
        // Smithay checks client keyboard focus before accepting SetSelection.
        let clip = &mut self.clipboard;
        clip.remote = 0;
        clip.pending.clear();
        clip.version += 1;
        clip.changed = true;
        clip.mime = source.and_then(|s| preferred(&s.mime_types()));
    }
    fn allow_selection_receive(&mut self, ty: SelectionTarget, _: &Seat<Self>) -> bool {
        ty == SelectionTarget::Clipboard && self.visible && self.focused
    }
    fn send_selection(
        &mut self,
        ty: SelectionTarget,
        mime: String,
        fd: OwnedFd,
        _: Seat<Self>,
        offer: &u64,
    ) {
        let c = &mut self.clipboard;
        if ty != SelectionTarget::Clipboard
            || !self.visible
            || !self.focused
            || c.remote == 0
            || c.remote != *offer
            || !FORMATS.contains(&mime.as_str())
            || c.pending.len() >= 4
        {
            return;
        }
        // Bound both work and lifetime, including receivers which never drain.
        let Ok(stat) = fstat(&fd) else { return };
        if !matches!(
            FileType::from_raw_mode(stat.st_mode),
            FileType::Fifo | FileType::Socket
        ) {
            return;
        }
        let Ok(flags) = fcntl_getfl(&fd) else { return };
        if fcntl_setfl(&fd, flags | OFlags::NONBLOCK).is_err() {
            return;
        }
        c.serial += 1;
        c.pending.push(Delivery {
            id: c.serial,
            fd,
            until: Instant::now() + DEADLINE,
            notified: false,
            body: None,
            offset: 0,
        });
    }
}

impl Scene {
    pub fn clipboard_command(&mut self, kind: &str, msg: &Value) -> Result<()> {
        let offer = msg["offer"].as_u64().unwrap_or(0);
        let ticket = msg["ticket"].as_u64().unwrap_or(0);
        let c = &mut self.clipboard;
        match kind {
            "clip_offer" if c.remote != offer => {
                if offer == 0 {
                    clear_data_device_selection(&self.dh, &self.seat);
                } else if self.focused && self.visible {
                    set_data_device_selection(
                        &self.dh,
                        &self.seat,
                        FORMATS.iter().map(|t| t.to_string()).collect(),
                        offer,
                    );
                } else {
                    return Ok(());
                }
                c.pending.clear();
                c.remote = offer;
                c.mime = None;
            }
            "clip_fetch" if ticket != 0 => {
                let mut started = false;
                if offer != 0 && offer == c.version && c.remote == 0 && c.reading.is_none() {
                    if let (Some(mime), Ok((rx, tx))) = (c.mime.clone(), UnixStream::pair()) {
                        if rx.set_nonblocking(true).is_ok()
                            && request_data_device_client_selection(&self.seat, mime, tx.into())
                                .is_ok()
                        {
                            c.reading = Some(ReadJob {
                                ticket,
                                source: rx,
                                body: Vec::new(),
                                until: Instant::now() + DEADLINE,
                            });
                            started = true;
                        }
                    }
                }
                if !started {
                    send(json!({"event":"clip_text","ticket":ticket,"text":null}))?
                }
            }
            "clip_deliver" if offer != 0 && offer == c.remote && self.focused && self.visible => {
                if let Some(job) = c
                    .pending
                    .iter_mut()
                    .find(|p| p.id == ticket && p.notified && p.body.is_none())
                {
                    if let Some(text) = msg["text"].as_str().filter(|s| valid(s)) {
                        job.body = Some(text.as_bytes().to_vec());
                    } else {
                        job.until = Instant::now()
                    }
                }
            }
            "clip_cancel" => {
                if c.reading.as_ref().is_some_and(|q| q.ticket == ticket) {
                    c.reading = None
                }
            }
            _ => {}
        }
        Ok(())
    }
    pub fn clipboard_tick(&mut self, sensitive: bool) -> Result<()> {
        let c = &mut self.clipboard;
        let now = Instant::now();
        let share = self.focused && self.visible && !sensitive;
        if c.changed {
            c.changed = false;
            if !share {
                c.mime = None
            }
            if share {
                send(
                    json!({"event":"clip_changed","offer":c.version,"available":c.mime.is_some()}),
                )?
            }
            if let Some(old) = c.reading.take() {
                send(json!({"event":"clip_text","ticket":old.ticket,"text":null}))?
            }
        }
        if let Some(job) = &mut c.reading {
            if let Some(text) = job.poll(now) {
                send(json!({"event":"clip_text","ticket":job.ticket,"text":text}))?;
                c.reading = None;
            }
        }
        if !share {
            c.pending.clear();
            return Ok(());
        }
        for job in &mut c.pending {
            if !job.notified {
                job.notified = true;
                send(json!({"event":"clip_request","ticket":job.id,"offer":c.remote}))?;
            }
        }
        c.pending.retain_mut(|j| j.keep(now));
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;

    #[test]
    fn exact_text_only() {
        assert!(valid("1\n你好\r\n\t☃️"));
        assert!(valid(&"🌐".repeat(4096)));
        assert!(!valid(&"x".repeat(4097)));
        for text in ["\0", "a\u{7f}", "\u{202e}", "\u{2066}", "\u{0090}"] {
            assert!(!valid(text))
        }
        assert_eq!(
            preferred(&["text/plain".into(), "text/plain;charset=UTF-8".into()]),
            Some("text/plain;charset=UTF-8".into())
        );
        assert!(preferred(&["image/png".into(), "text/uri-list".into()]).is_none());
    }
    #[test]
    fn nonblocking_reads_wait_for_eof_and_reject_bad_utf8_or_oversize() {
        for (bytes, ok) in [
            ("🦦".repeat(4096).into_bytes(), true),
            (vec![0xff], false),
            (vec![b'a'; LIMIT + 1], false),
        ] {
            let (rx, mut tx) = UnixStream::pair().unwrap();
            rx.set_nonblocking(true).unwrap();
            let now = Instant::now();
            let mut job = ReadJob {
                ticket: 2,
                source: rx,
                body: Vec::new(),
                until: now + DEADLINE,
            };
            tx.write_all(&bytes[..1]).unwrap();
            assert_eq!(job.poll(now), None);
            tx.write_all(&bytes[1..]).unwrap();
            drop(tx);
            assert_eq!(job.poll(now).unwrap().is_some(), ok);
        }
    }
    #[test]
    fn stale_or_stalled_source_is_never_delivered() {
        let (rx, _tx) = UnixStream::pair().unwrap();
        rx.set_nonblocking(true).unwrap();
        let now = Instant::now();
        let mut job = ReadJob {
            ticket: 3,
            source: rx,
            body: b"early".to_vec(),
            until: now + DEADLINE,
        };
        assert_eq!(job.poll(now), None);
        assert_eq!(job.poll(now + DEADLINE), Some(None));
    }
}
