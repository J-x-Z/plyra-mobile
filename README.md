# Plyra Mobile

> [!IMPORTANT]
> **Phones require GNU/Linux with glibc.** Android/Linux (Bionic) is still in development. Plyra Mobile is a desktop shell. You cannot install it on Android as a theme, launcher or APK.

[简体中文](README.zh-CN.md)　·　[Run the preview](#run-a-development-preview)　·　[Quantum wallpapers](#enable-the-simulated-wallpapers)

Plyra Mobile is a touch-first Linux desktop built around a horizontal wall of glass tiles. The grid fills from top to bottom and grows to the right. Swipe left to explore it, or turn a tile to use a small control without opening the app.

<p align="center">
  <img src="docs/screens/en-lock.jpg" width="23%" alt="The animated thread lock screen">
  <img src="docs/screens/en-start.jpg" width="23%" alt="Home with the Veil wallpaper behind glass tiles">
  <img src="docs/screens/en-command.jpg" width="23%" alt="Terminal running fastfetch with the on-screen keyboard">
  <img src="docs/screens/en-ink.jpg" width="23%" alt="Ink Tide wallpaper preview with 14 simulated qubits">
</p>

## A short tour

Unlock, check Weather and run `fastfetch` in Terminal. Swipe up from the bottom center to open Recents, select Weather, then close both tasks. On Home, swipe left to see the tiles on the right. Pull down the quick panel and use Settings to switch from **Veil** to **Ink Tide**.

The screenshots above come from the Apple Silicon development preview using Metal. Terminal runs a real local shell, so the output describes the host Mac. Weather uses [Open-Meteo](https://open-meteo.com/) and [GeoNames](https://www.geonames.org/) data under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

## Run a development preview

The phone target is **ARM64 GNU/Linux with glibc, Wayland and Vulkan**. This source preview opens a window in your current desktop session. It does not install a login session, replace your desktop or modify the boot process.

For local development use GNU/Linux with glibc on ARM64 or x86-64, or a Mac with Apple Silicon. Install [Godot 4.8](https://godotengine.org/), Python 3.11 or later and a C compiler available as `cc`. A font with Chinese glyphs is helpful on Linux. Run as a regular user.

```sh
git clone https://github.com/J-x-Z/plyra-mobile.git
cd plyra-mobile
python3 tools/mobile/preview.py
```

- If Godot is outside your `PATH`, set `GODOT` to the executable's absolute path. Use `--no-terminal` for a plain UI preview without a C compiler.
- The first launch uses Simplified Chinese. Tap the gear, then **语言与键盘 → 语言 / Language → English**. The preview saves preferences under Godot's `PlyraMobilePreview` user directory.
- Terminal opens a real shell with your account's permissions. Install `fastfetch` separately to see the same system summary. The preview starts with English text input. The [Rime integration and dictionaries](prototypes/mobile-shell/assets/ime-rime/) require a separate native build for Chinese candidate conversion.
- To keep a build, add `--output build/preview` and run `./build/preview/start-mobile`. Choose a new directory each time. Godot must remain available at launch.

### Enable the simulated wallpapers

Install the [AetherLang 0.3.2](https://github.com/J-x-Z/AetherLang) SDK with its standard library and LLVM backend. Put `aethc` on `PATH`. The preview builds the two native extensions from source on GNU/Linux (glibc, ARM64 or x86-64) and Apple Silicon.

```sh
python3 tools/mobile/preview.py --quantum
```

In **Settings → Wallpaper → Aether Veil**, tap a cover to switch immediately. To try a scene first, open **Preview**, swipe horizontally, then tap **Set wallpaper**. With the full build you can choose from **26 wallpapers**.

<p>
  <img src="prototypes/mobile-shell/assets/backgrounds/aether/roses.jpg" width="23%" alt="Rosarium">
  <img src="prototypes/mobile-shell/assets/backgrounds/aether/pelagia.jpg" width="23%" alt="Pelagia">
  <img src="prototypes/mobile-shell/assets/backgrounds/aether/taiji.jpg" width="23%" alt="Taiji">
  <img src="prototypes/mobile-shell/assets/backgrounds/aether/strata.jpg" width="23%" alt="Strata">
</p>

[Aether Veil 0.6.0](https://github.com/J-x-Z/AetherVeil/tree/v0.6.0/plyra) adds 20 scenes. Its [local simulation](third_party/aether-veil/field/) drives the [Godot shaders](prototypes/mobile-shell/shaders/aether/) in real time. The particle and line scenes use eight simulated qubits. Six more skies use fourteen. The images above are stills from the renderer.

**Plyra** keeps the four standard backgrounds and the two shared scenes, Veil and Ink Tide. In Preview you can adjust those two from **4 to 14 simulated qubits**. The [sampler](prototypes/mobile-shell/scripts/veil_field.gd) interpolates between values computed every 125 ms. All simulations run locally on a classical processor.

A plain build offers the four standard backgrounds. AetherLang 0.3.0 with `--quantum` also enables Veil and Ink Tide. If the selected extension is missing or fails its integrity check, Home displays Silk and preserves your choice until the next compatible launch.

## Interaction and implementation

| Gesture | Result |
| --- | --- |
| Hold and drag a tile | Rearrange Home |
| Make a short vertical stroke on a supported tile | Turn the tile over for a control or live information |
| On Home, swipe up just to the left or right of the bottom center | Search apps |
| Swipe inward from a side until the arrow lights up, then release | Dismiss the keyboard or go back. Slide back to the edge to cancel |
| Tap the bottom center in an app | Go Home |
| Swipe up from the bottom center | Open Recents |
| Swipe across Recents, then tap a card | Switch tasks and move the selected app to the front |
| Pull down from the status bar | Inspect status, edit shortcuts or open Settings |

[Godot and GDScript](prototypes/mobile-shell/) own the interface, touch routing and animation. The phone renderer uses Vulkan. A [C PTY adapter and libvterm](tools/mobile/terminal/) power the terminal. The [Rust and Smithay helper](tools/mobile/wayland-view/) hosts individual Wayland applications inside an existing session. That helper and device services are separate integrations. The quick preview runs the built-in apps and does not provision cellular service, cameras or power management.

**Lock screen work is ongoing.** Swipe unlock and the optional local PIN protect the shell UI only. Your operating system still needs its own session lock. On ARM64, `--pin` builds the local helper and requires the AetherLang SDK plus the OpenSSL development library on Linux. **Bioelectric unlock is unimplemented.** The public preview leaves the experimental waveform disabled and performs no biometric identification. The research reference is [*Touchscreens Can Reveal User Identity: Capacitive Plethysmogram-Based Biometrics*](https://doi.org/10.1109/TMC.2022.3214846), IEEE Transactions on Mobile Computing, January 2024.

## Verifying the artwork and source

The screenshots, Aether Veil covers, simulated wallpapers and their high-quality glass tiles carry fixed [FileVeil](https://github.com/J-x-Z/fileveil) artwork marks. They contain no user or device identifiers. Personal photos are unaffected. The [signed inventory](provenance/source-catalog.toml) covers this source snapshot. You can check the [evidence](provenance/source-catalog.evidence.json) against the [release key](provenance/release-key.json). The license remains unchanged.

## Credits and licenses

- The tile layout draws on [Windows 10 and Windows 10 Mobile Start](https://learn.microsoft.com/en-us/windows/uwp/launch-resume/live-tile-icons). [Samsung One UI](https://developer.samsung.com/one-ui) informed Recents and the quick panel.
- [Apple Design Resources](https://developer.apple.com/design/resources/) informed the transparent materials. The thread motion during unlock draws on [Bungie's Strand in Destiny 2](https://www.bungie.net/7/en/News/Article/inside-strand). Plyra renders the effect with its own shaders.
- Development assistance came from GPT-6 Astra, GPT-6.2 Astra, Gemini and GPT-6.3 Astra.

Plyra Mobile is licensed under [GPL-3.0-only](LICENSE). Bundled components retain their own terms, including [Aether Veil](third_party/aether-veil/LICENSE), [Smithay](third_party/smithay/LICENSE.txt), [libvterm](tools/mobile/terminal/vendor/libvterm/LICENSE), [DejaVu Sans Mono](prototypes/mobile-shell/assets/terminal-fonts/LICENSE.txt), [Rime and Rime Ice](prototypes/mobile-shell/assets/ime-rime/licenses/) and [AetherLang](prototypes/mobile-shell/native/field/AetherLang-LICENSE).
