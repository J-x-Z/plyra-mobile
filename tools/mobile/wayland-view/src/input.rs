// SPDX-License-Identifier: GPL-3.0-only
//! Only the focused private seat receives events. No device nodes, global
//! emulation or forwarding to an existing system desktop are involved.
use crate::scene::Scene;
use serde_json::Value;
use smithay::{
    backend::input::{Axis, AxisSource, ButtonState, KeyState, Keycode},
    input::{
        keyboard::FilterResult,
        pointer::{AxisFrame, ButtonEvent, MotionEvent},
        touch::{DownEvent, MotionEvent as TouchMotion, UpEvent},
    },
    utils::{Logical, Point, Serial, SERIAL_COUNTER},
    wayland::text_input::TextInputSeat,
};
use std::{
    collections::{BTreeSet, VecDeque},
    time::{Duration, Instant},
};

#[derive(Default)]
pub struct Held {
    keys: BTreeSet<u32>,
    buttons: BTreeSet<u32>,
    preedit: bool,
    native_touch: Option<Point<f64, Logical>>,
    slot: u32,
    presses: VecDeque<(Serial, Instant)>,
}

impl Held {
    fn input_serial(&mut self) -> Serial {
        let serial = SERIAL_COUNTER.next_serial();
        if self.presses.len() >= 16 {
            self.presses.pop_front();
        }
        self.presses.push_back((serial, Instant::now()));
        serial
    }

    pub fn contact_active(&self) -> bool {
        self.native_touch.is_some() || !self.buttons.is_empty()
    }

    pub fn recent(&self, serial: Serial) -> bool {
        self.presses
            .iter()
            .any(|(id, t)| *id == serial && t.elapsed() < Duration::from_secs(4))
    }
}

impl Scene {
    fn button(&mut self, button: u32, down: bool) {
        let changed = if down {
            self.held.buttons.insert(button)
        } else {
            self.held.buttons.remove(&button)
        };
        if !changed {
            return;
        }
        let pointer = self.seat.get_pointer().unwrap();
        let serial = self.held.input_serial();
        pointer.button(
            self,
            &ButtonEvent {
                button,
                serial,
                time: self.started.elapsed().as_millis() as u32,
                state: if down {
                    ButtonState::Pressed
                } else {
                    ButtonState::Released
                },
            },
        );
        pointer.frame(self);
    }

    fn key(&mut self, code: u32, down: bool) {
        let changed = if down {
            self.held.keys.insert(code)
        } else {
            self.held.keys.remove(&code)
        };
        if !changed {
            return;
        }
        let keyboard = self.seat.get_keyboard().unwrap();
        let serial = self.held.input_serial();
        keyboard.input::<(), _>(
            self,
            Keycode::new(code + 8),
            if down {
                KeyState::Pressed
            } else {
                KeyState::Released
            },
            serial,
            self.started.elapsed().as_millis() as u32,
            |_, _, _| FilterResult::Forward,
        );
    }

    pub fn cancel_touch(&mut self) {
        let Some(location) = self.held.native_touch.take() else {
            return;
        };
        let touch = self.seat.get_touch().unwrap();
        // The pinned Smithay only cancels slots with a pending change. Mark
        // the last contact position pending, without a frame or an Up that
        // would falsely activate the widget on resize or loss of focus.
        touch.motion(
            self,
            None,
            &TouchMotion {
                slot: Some(self.held.slot).into(),
                location,
                time: self.started.elapsed().as_millis() as u32,
            },
        );
        touch.cancel(self);
    }

    pub fn release_input(&mut self) {
        self.cancel_touch();
        for code in self.held.keys.clone() {
            self.key(code, false);
        }
        for button in self.held.buttons.clone() {
            self.button(button, false);
        }
        self.held.presses.clear();
        if self.held.preedit {
            let input = self.seat.text_input();
            input.with_active_text_input(|ti, _| ti.preedit_string(None, 0, 0));
            input.done(false);
            self.held.preedit = false;
        }
    }

    pub fn send_input(&mut self, kind: &str, args: &Value) -> bool {
        if !self.visible || !self.focused || self.windows.is_empty() {
            return false;
        }
        let phase = args["phase"].as_str().unwrap_or_default();
        match kind {
            "touch" | "pointer" => {
                let Some(x) = args["position"][0].as_f64() else {
                    return false;
                };
                let Some(y) = args["position"][1].as_f64() else {
                    return false;
                };
                if !(0.0..=1.0).contains(&x) || !(0.0..=1.0).contains(&y) {
                    return false;
                }
                // Input follows the unrounded physical extent of the
                // viewport, including at a non-divisible integer scale.
                let location = Point::from((
                    self.projection.input(x, self.size.w),
                    self.projection.input(y, self.size.h),
                ));
                if matches!(phase, "down" | "begin") && self.dismiss_outside_popup(location) {
                    return true;
                }
                let focus = self.hit(location);
                let time = self.started.elapsed().as_millis() as u32;
                if kind == "touch" {
                    if phase == "begin" {
                        if self.held.native_touch.is_some() || self.held.buttons.contains(&272) {
                            return false;
                        }
                        self.held.native_touch = focus
                            .as_ref()
                            .is_some_and(|(surface, _)| self.accepts_touch(surface))
                            .then_some(location);
                    }
                    if self.held.native_touch.is_some() {
                        if phase == "update" {
                            self.held.native_touch = Some(location);
                        }
                        // One primary contact is owned by the surface chosen at
                        // Down. Moving outside it must not start a mouse drag.
                        let touch = self.seat.get_touch().unwrap();
                        // A just-dismissed popup can retain a client-side
                        // sequence until after the next Down. Keep slot IDs
                        // bounded but distinct across successive contacts.
                        if phase == "begin" {
                            self.held.slot = (self.held.slot + 1) % 16;
                        }
                        let slot = Some(self.held.slot).into();
                        let at = focus.map(|(surface, origin)| (surface, origin.to_f64()));
                        match phase {
                            "begin" => {
                                let serial = self.held.input_serial();
                                touch.down(
                                    self,
                                    at,
                                    &DownEvent {
                                        slot,
                                        location,
                                        time,
                                        serial,
                                    },
                                );
                            }
                            "update" => touch.motion(
                                self,
                                at,
                                &TouchMotion {
                                    slot,
                                    location,
                                    time,
                                },
                            ),
                            "end" => {
                                self.held.native_touch = None;
                                let serial = self.held.input_serial();
                                touch.up(self, &UpEvent { slot, time, serial });
                            }
                            "cancel" => {
                                self.cancel_touch();
                                return true;
                            }
                            _ => return false,
                        }
                        touch.frame(self);
                        return true;
                    }
                }
                let pointer = self.seat.get_pointer().unwrap();
                pointer.motion(
                    self,
                    focus,
                    &MotionEvent {
                        location,
                        time,
                        serial: SERIAL_COUNTER.next_serial(),
                    },
                );
                pointer.frame(self);
                // Project the one primary touch onto a pointer so that a
                // desktop client with no wl_touch listener remains usable.
                let button = if kind == "touch" {
                    272
                } else {
                    match args["button"].as_u64().unwrap_or_default() {
                        1 => 272,
                        2 => 273,
                        3 => 274,
                        _ => 0,
                    }
                };
                match phase {
                    "begin" | "down" if button != 0 => self.button(button, true),
                    "end" | "up" | "cancel" if button != 0 => self.button(button, false),
                    "update" | "move" => {}
                    "scroll" => {
                        let mut axis = AxisFrame::new(time).source(AxisSource::Wheel);
                        for (i, direction) in [(0, Axis::Horizontal), (1, Axis::Vertical)] {
                            let amount = args["scroll"][i]
                                .as_f64()
                                .unwrap_or_default()
                                .clamp(-32., 32.);
                            if amount != 0. {
                                axis = axis
                                    .value(direction, amount * 15.0)
                                    .v120(direction, (amount * 120.0).round() as i32);
                            }
                        }
                        pointer.axis(self, axis);
                        pointer.frame(self);
                    }
                    _ => return false,
                }
            }
            "key" => {
                let Some(code) = args["evdev"].as_u64().filter(|n| *n > 0 && *n < 256) else {
                    return false;
                };
                match phase {
                    "down" => self.key(code as u32, true),
                    "repeat" => return self.held.keys.contains(&(code as u32)),
                    "up" | "cancel" => self.key(code as u32, false),
                    _ => return false,
                }
            }
            "text" | "preedit" => {
                let Some(s) = args["text"]
                    .as_str()
                    .filter(|s| s.len() <= 4096 && !s.contains('\0'))
                else {
                    return false;
                };
                if !self.text_active() {
                    return false;
                }
                let input = self.seat.text_input();
                if kind == "text" {
                    input.with_active_text_input(|ti, _| ti.commit_string(Some(s.to_owned())));
                    self.held.preedit = false;
                } else {
                    let byte = |key: &str| {
                        s.chars()
                            .take(args[key].as_u64().unwrap_or(0) as usize)
                            .map(char::len_utf8)
                            .sum::<usize>() as i32
                    };
                    input.with_active_text_input(|ti, _| {
                        ti.preedit_string(
                            (phase != "clear").then(|| s.to_owned()),
                            byte("cursor"),
                            byte("anchor"),
                        )
                    });
                    self.held.preedit = phase != "clear";
                }
                input.done(false);
            }
            _ => return false,
        }
        true
    }
}
