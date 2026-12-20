# Aether Veil for Plyra Mobile

This directory contains the [MIT-licensed](LICENSE) sources used from [Aether Veil v0.6.0](https://github.com/J-x-Z/AetherVeil/tree/3d2efa54a02c3f485cfe9f2ff2d0ae2132ada2ef) by J-x-Z. The AetherLang runtime uses the [Apache-2.0 license](../../prototypes/mobile-shell/native/field/AetherLang-LICENSE).

- `field/` provides the portable AetherLang circuits and the clock signal.
- `plyra/` implements the [upstream field API](https://github.com/J-x-Z/AetherVeil/blob/v0.6.0/plyra/README.md). Plyra adds a packed stroke buffer using `shared/engrave.h` for the Proteus scene. The build binds the platform library and its descriptor to the resource pack by SHA-256.
- The [Godot adapter](../../prototypes/mobile-shell/scripts/aether/) preserves the 22 upstream scene keys. It prefixes new preference IDs with `av_` to avoid a collision with Plyra's original Eclipse. Veil and Ink Tide keep their existing IDs and adjustable circuits.
- The [shader ports](../../prototypes/mobile-shell/shaders/aether/) derive from the upstream GPU and classic materials. The [gallery covers](../../prototypes/mobile-shell/assets/backgrounds/aether/) are stills rendered by Plyra.

Run `python3 tools/mobile/preview.py --quantum` from the repository root with AetherLang 0.3.2. No prebuilt extension or network download is required.
