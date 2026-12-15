// SPDX-License-Identifier: GPL-3.0-only
//! One transform shared by configure, output, physical raster and input.
//! Client buffer scales can stay integral even when the requested UI scale
//! is fractional or a desktop toolkit refuses a phone-sized configure.

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Projection {
    pub logical: [i32; 2],
    pub mode: [i32; 2],
    pub client_scale: i32,
    pub pixels_per_unit: f64,
}

/// Some toolkits relax their constraint once a frame loads (measured at
/// 552 -> 500 on Firefox). Its opening dialog can still need the larger
/// width. Round the initial hint out to a layout unit. Keep it only within
/// one eighth of the current hint so responsive UIs can shed a desktop min.
#[derive(Clone, Copy)]
pub struct OpeningWidth(pub i32);
impl OpeningWidth {
    pub fn layout(self, current: i32) -> i32 {
        if current < 1 || current > 8192 {
            return 0;
        }
        let first = (self.0 + 15) / 16 * 16;
        if self.0 > current && first <= current + current / 8 {
            first
        } else {
            current
        }
    }
}

impl Projection {
    pub fn fit(size: [i32; 2], requested: f64, minimum: [i32; 2]) -> Self {
        let requested = requested.clamp(0.5, 4.0);
        let mut factor = requested;
        for (span, min) in size.into_iter().zip(minimum) {
            // One fractional pixel is harmless: configure rounds up, then
            // the destination raster clips the overscan. Extreme client
            // hints must not create huge virtual outputs or unreadable UIs.
            if (1..=8192).contains(&min) && min > (f64::from(span) / requested).ceil() as i32 {
                factor = factor.min(f64::from(span) / f64::from(min));
            }
        }
        let floor = (requested * 0.5)
            .max(0.5)
            .max(f64::from(size[0].max(size[1])) / 8192.0)
            .max((f64::from(size[0]) * f64::from(size[1]) / crate::MAX_PIXELS as f64).sqrt());
        factor = factor.max(floor);
        // Retain sharp glyphs without unbounded oversampling on high-DPI
        // displays. The final compositor buffer never changes dimensions.
        let logical = size.map(|span| ((f64::from(span) / factor - 1e-8).ceil() as i32).max(1));
        let mut client_scale = (factor.round() as i32).clamp(1, 4);
        while client_scale > 1
            && (logical[0].max(logical[1]) * client_scale > 8192
                || i64::from(logical[0]) * i64::from(logical[1]) * i64::from(client_scale).pow(2)
                    > crate::MAX_PIXELS)
        {
            client_scale -= 1;
        }
        let mode = if factor == f64::from(client_scale) {
            size
        } else {
            logical.map(|v| v * client_scale)
        };
        Self {
            logical,
            mode,
            client_scale,
            pixels_per_unit: factor,
        }
    }

    /// Protocol v1 expresses preferred surface density in units of 1/120.
    /// Keep legacy wl_output.scale separate, and never ask a toolkit for a
    /// sub-1x raster when fitting desktop minimums into a narrower window.
    pub fn preferred_density(&self) -> f64 {
        let mut units = (self.pixels_per_unit.max(1.0) * 120.0).round() as i32;
        while units > 120 {
            let [w, h] = self.logical.map(|span| (span * units + 60) / 120);
            if w.max(h) <= 8192 && i64::from(w) * i64::from(h) <= crate::MAX_PIXELS {
                break;
            }
            units -= 1;
        }
        f64::from(units) / 120.0
    }

    pub fn input(&self, t: f64, span: i32) -> f64 {
        (t * f64::from(span)).min(f64::from(span) - 0.01) / self.pixels_per_unit
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn integer_scale_preserves_last_column() {
        let fit = Projection::fit([1280, 2480], 3., [427, 120]);
        assert_eq!(fit.logical, [427, 827]);
        assert_eq!(fit.mode, [1280, 2480]);
        assert_eq!(fit.client_scale, 3);
        assert_eq!(fit.pixels_per_unit, 3.);
        assert_eq!(fit.input(1., 1280).floor(), 426.);
    }

    #[test]
    fn desktop_minimum_uses_uniform_scale_and_matching_input() {
        for (size, scale) in [([432, 828], 1.), ([1280, 2470], 3.), ([610, 801], 1.5)] {
            let fit = Projection::fit(size, scale, [500, 120]);
            assert_eq!(fit.logical[0], 500);
            assert!((fit.input(0.5, size[0]) - 250.).abs() < 1e-6);
            assert!(fit.input(1., size[0]) < 500.);
            assert!(fit.input(1., size[1]) < f64::from(fit.logical[1]));
            for (span, virtual_size) in size.into_iter().zip(fit.logical) {
                let extent = f64::from(virtual_size) * fit.pixels_per_unit;
                assert!(extent >= f64::from(span) - 1e-6);
                assert!(extent < f64::from(span) + fit.pixels_per_unit);
            }
        }
    }

    #[test]
    fn fractional_raster_is_near_native_without_breaking_legacy_output() {
        let fit = Projection::fit([1280, 2772], 1.5, [0, 0]);
        assert_eq!(fit.preferred_density(), 1.5);
        assert_eq!(fit.client_scale, 2);
        assert_eq!(fit.mode, [1708, 3696]);
        let pixels = fit
            .logical
            .map(|n| (f64::from(n) * fit.preferred_density()).round() as i32);
        assert_eq!(pixels, [1281, 2772]);
        assert_eq!(
            Projection::fit([432, 840], 1., [560, 1]).preferred_density(),
            1.
        );
        for size in [[4096, 2048], [8192, 1024], [1280, 2772], [412, 888]] {
            for scale in [1., 1.125, 1.5, 2., 2.143, 2.998, 3.6, 4.] {
                let fit = Projection::fit(size, scale, [0, 0]);
                let density = fit.preferred_density();
                let [w, h] = fit.logical.map(|n| (f64::from(n) * density).round() as i64);
                assert!(w.max(h) <= 8192 && w * h <= crate::MAX_PIXELS);
                assert!((density - scale).abs() < 0.02);
            }
        }
    }

    #[test]
    fn fractional_zoom_reaches_real_layout() {
        let mut previous = i32::MAX;
        for percent in [90., 100., 110., 120.] {
            let fit = Projection::fit([1280, 2470], 3. * percent / 100., [0, 0]);
            assert!(fit.logical[0] < previous);
            previous = fit.logical[0];
        }
        let wide = Projection::fit([2480, 1160], 3., [120, 480]);
        assert_eq!(wide.logical[1], 480);
        assert_eq!(wide.input(0.5, 1160).round(), 240.);
    }

    #[test]
    fn opening_constraint_has_a_bounded_lifetime() {
        let hint = OpeningWidth(552);
        assert_eq!(hint.layout(500), 560);
        assert_eq!(hint.layout(450), 450);
        assert_eq!(hint.layout(0), 0);
        assert_eq!(hint.layout(630), 630);
    }

    #[test]
    fn hints_do_not_amplify_beyond_limits() {
        for min in [[i32::MAX, -25], [8192, 8192], [4096, 4096]] {
            let fit = Projection::fit([1080, 2200], 3., min);
            assert!(fit.pixels_per_unit >= 1.5);
            assert!(fit.mode[0].max(fit.mode[1]) <= 8192);
            assert!(i64::from(fit.mode[0]) * i64::from(fit.mode[1]) <= crate::MAX_PIXELS);
        }
    }
}
