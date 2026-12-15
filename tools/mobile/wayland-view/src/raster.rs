// SPDX-License-Identifier: GPL-3.0-only
//! One RGBA staging buffer and a single outstanding frame credit. The parent
//! copies a frame, acknowledges it, then the newest damage may replace it.
use crate::{scene::Scene, Result};
use pixman::{FormatCode, Image};
use rustix::fs::{memfd_create, MemfdFlags};
use smithay::{
    backend::renderer::{
        damage::OutputDamageTracker,
        element::{surface::WaylandSurfaceRenderElement, AsRenderElements},
        pixman::PixmanRenderer,
        Bind, Color32F,
    },
    utils::{Physical, Rectangle, Size, Transform},
};
use std::{
    fs::File,
    ops::Range,
    os::{fd::AsRawFd, unix::fs::FileExt},
};

pub struct Raster {
    renderer: PixmanRenderer,
    pixels: Image<'static, 'static>,
    file: File,
    damage: OutputDamageTracker,
    scale: f64,
    work_height: i32,
}

impl Raster {
    pub fn new(size: Size<i32, Physical>) -> Result<Self> {
        let renderer = PixmanRenderer::new()?;
        let pixels = Self::allocate(size)?;
        let file = File::from(memfd_create("plyra-application", MemfdFlags::CLOEXEC)?);
        Ok(Self {
            renderer,
            pixels,
            file,
            damage: OutputDamageTracker::new(size, 1.0, Transform::Normal),
            scale: 1.0,
            work_height: 0,
        })
    }
    fn allocate(size: Size<i32, Physical>) -> Result<Image<'static, 'static>> {
        Ok(Image::new(
            FormatCode::A8B8G8R8,
            size.w as usize,
            size.h as usize,
            true,
        )?)
    }
    pub fn fd(&self) -> i32 {
        self.file.as_raw_fd()
    }
    /// The same initialized target survives the single-credit handoff, so
    /// its buffer age is one. Never apply incremental damage across a change
    /// of projection, host generation or visibility, even at an identical size.
    pub fn draw(&mut self, view: &Scene, fresh: bool) -> Result<Option<Range<usize>>> {
        if view.windows.is_empty() {
            self.work_height = 0;
            return Ok(None);
        }
        let size = view.size;
        let resized =
            self.pixels.width() != size.w as usize || self.pixels.height() != size.h as usize;
        let scale = view.projection.pixels_per_unit;
        if resized {
            self.pixels = Self::allocate(size)?;
        }
        if resized || self.scale != scale {
            self.damage = OutputDamageTracker::new(size, scale, Transform::Normal);
            self.scale = scale;
            self.work_height = 0;
        }
        let mut elements: Vec<WaylandSurfaceRenderElement<PixmanRenderer>> = Vec::new();
        for window in view.windows.iter().rev() {
            elements.extend(
                window.render_elements::<WaylandSurfaceRenderElement<PixmanRenderer>>(
                    &mut self.renderer,
                    view.origin(window)
                        .to_f64()
                        .to_physical(scale)
                        .to_i32_round(),
                    scale.into(),
                    1.0,
                ),
            );
        }
        if elements.is_empty() {
            self.work_height = 0;
            return Ok(None);
        }
        let age = usize::from(!fresh && self.work_height == view.work_height());
        let stride = (size.w as usize) * 4;
        let rows = {
            let mut target = self.renderer.bind(&mut self.pixels)?;
            let result = self.damage.render_output(
                &mut self.renderer,
                &mut target,
                age,
                &elements,
                Color32F::new(0.055, 0.057, 0.068, 1.0),
            )?;
            let Some(rects) = result.damage else {
                // Commits with only a frame callback still need wl_callback.done
                // (served in Pipe::frame) but no texture upload.
                return Ok(None);
            };
            let bounds = Rectangle::from_size(size);
            let mut top = size.h;
            let mut bottom = 0;
            for rect in rects.iter().filter_map(|r| r.intersection(bounds)) {
                top = top.min(rect.loc.y);
                bottom = bottom.max(rect.loc.y + rect.size.h);
            }
            if bottom <= top {
                return Ok(None);
            }
            top as usize * stride..bottom as usize * stride
        };
        self.work_height = view.work_height();
        if self.pixels.stride() != stride {
            return Err("unexpected RGBA stride".into());
        }
        let length = stride * size.h as usize;
        // SAFETY: this is our own initialized, tightly packed Pixman target.
        // Frame and binding have been dropped. No client-supplied offsets,
        // lengths or storage are used to construct this slice.
        let bytes = unsafe { std::slice::from_raw_parts(self.pixels.data().cast::<u8>(), length) };
        if age == 0 {
            self.file.set_len(length as u64)?;
        }
        self.file
            .write_all_at(&bytes[rows.clone()], rows.start as u64)?;
        Ok(Some(rows))
    }
}
