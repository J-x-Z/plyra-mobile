# Plyra Mobile

> [!IMPORTANT]
> **The phone and PC targets require GNU/Linux with glibc.** Android/Linux (Bionic) is still in development. Plyra Mobile is a desktop shell. You cannot install it on Android as a theme, launcher or APK.

[简体中文](README.zh-CN.md)　·　[Watch the demo on YouTube Shorts](https://youtube.com/shorts/9mCbA33zGRs)　·　[Run the preview](#run-a-development-preview)　·　[Desktop canvas](#desktop-canvas)　·　[Quantum wallpapers](#enable-the-simulated-wallpapers)

Plyra Mobile is a touch-first Linux desktop built around a horizontal wall of glass tiles. The grid fills from top to bottom and grows to the right. Swipe left to explore it, or turn a tile to use a small control without opening the app. On a PC, the same Start grid opens over a two-dimensional tiling workspace.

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
python3 tools/mobile/preview.py --handheld
```

- If Godot is outside your `PATH`, set `GODOT` to the executable's absolute path. Use `--no-terminal` for a plain UI preview without a C compiler.
- The first launch uses Simplified Chinese. Tap the gear, then **语言与键盘 → 语言 / Language → English**. The preview saves preferences under Godot's `PlyraMobilePreview` user directory.
- Terminal opens a real shell with your account's permissions. Install `fastfetch` separately to see the same system summary. The preview starts with English text input. The [Rime integration and dictionaries](prototypes/mobile-shell/assets/ime-rime/) require a separate native build for Chinese candidate conversion.
- To keep a build, add `--output build/preview` and run `./build/preview/start-mobile`. Choose a new directory each time. Godot must remain available at launch.

### Phone builds on GNU/Linux

The home screen and keyboard run inside a Wayland session. Use `--handheld --linux-apps` to discover installed desktop applications. Add `--notifications` only if Plyra should receive session notifications. It leaves an existing notification service in place.

For Chinese input on Godot 4.8.0, use a trusted, architecture-matched Rime 1.17.0 build with a v2 receipt. Supply the directory containing `receipt.json`, `ime-native/` and `ime-prebuilt/` along with the receipt digest from the build. The packer checks the libraries and tables, sets the copied tables read-only and leaves the source untouched. The system must provide the shared library dependencies. This repository contains no native Rime binaries.

```sh
python3 tools/mobile/preview.py --handheld --output build/phone \
  --linux-ime "$RIME_DIR" --linux-ime-sha256 "$RIME_RECEIPT_SHA256"
```

When a compatible display power service reports a blank screen, Plyra suspends wallpaper updates and performance sampling. Locking hides notification text. A wake gesture stays separate from the next tap. Screen power and wake support depend on the device session.

### Desktop canvas

Run `python3 tools/mobile/preview.py --desktop` to start on an empty workspace. Click **Start** at the top left or press and release **Super**. Open a few apps, then click **Overview** or press **Super+Tab**. Drag a window next to another to join its row. Drop it further away to start a group. Select empty space and open a new app to place it there.

| Action | Control |
| --- | --- |
| Scroll through Start or move across the workspace | Shift + wheel |
| Turn a supported tile | Hover over it and scroll |
| Switch between tiling and Overview | Super+Tab or Super+O |
| Pan and zoom in Overview | Drag empty space and scroll over the point of interest |
| Fit all groups, select a window, return | Home, arrow keys, Enter |
| Cancel a drag or leave Overview | Esc |
| Focus a nearby window or move it | Super + arrow, Super+Shift + arrow |
| Open Terminal or search | Super+T, Super+Space |

If the host reserves Super, run `PLYRA_DESKTOP_F12=1 python3 tools/mobile/preview.py --desktop` and use F12 in its place. The canvas saves the layout. Restoring it does not restart shell processes. Each workspace supports up to 32 Plyra windows.

- **Choose a layout.** On GNU/Linux, the default `--auto` uses screen dimensions, orientation and scaling. Use `--handheld` for the phone layout. Desktop and auto builds use `PlyraMobileDesktopPreview` and the `start-desktop` launcher. Both layouts support `--quantum`.
- **Try Linux applications.** Add `--linux-apps` on GNU/Linux with Cargo and the Wayland, Pixman and xkbcommon development libraries. The bridge allows up to eight connections. Apps opened directly by your host desktop stay in its own overview.
- **Use multiple displays.** In the independent session each display gets a canvas. Start opens on the display under the pointer. A windowed preview leaves display, lock and power management to the host.

### Independent Wayland session

The [Plyra compositor](tools/mobile/direct/) runs on DRM and libinput without Niri. Along with the application bridge dependencies above, install Make, pkg-config, the Wayland scanner, Wayland protocols with FIFO v1, and development files for wlroots 0.20, Wayland server, xkbcommon, libinput and json-c.

```sh
python3 tools/mobile/preview.py --desktop --standalone --linux-apps --output build/seat
```

The command creates a package and leaves the current login unchanged. It includes Godot, the compositor and a [session entry](tools/mobile/desktop-session/plyra-mobile.desktop) for packaging under `/opt/plyra-mobile/standalone`. Start it through a display manager as a regular user with an active seat. The session uses systemd/logind, swaylock and swayidle. The tray needs Python D-Bus and PyGObject. X11 clients can use Xwayland and xwayland-satellite. Set connector positions, scale and the primary display in the optional `/etc/plyra-mobile/outputs.json`.

### Enable the simulated wallpapers

Install the [AetherLang 0.3.2 or 0.3.3](https://github.com/J-x-Z/AetherLang) SDK with its standard library and LLVM backend. Put `aethc` on `PATH`. The preview builds the two native extensions from source on GNU/Linux (glibc, ARM64 or x86-64) and Apple Silicon.

```sh
python3 tools/mobile/preview.py --handheld --quantum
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

[Godot and GDScript](prototypes/mobile-shell/) own the interface, touch routing and animation. The phone renderer uses Vulkan. A [C PTY adapter and libvterm](tools/mobile/terminal/) power the terminal. The [Rust and Smithay helper](tools/mobile/wayland-view/) hosts individual Wayland applications inside an existing session. Build the optional bridge with `--linux-apps`. The quick preview runs the built-in apps and does not provision cellular service, cameras or power management.

**Phone lock screen work is ongoing.** Swipe unlock and the optional local PIN protect the shell UI only. Your operating system still needs its own session lock. On ARM64, `--pin` builds the local helper and requires the AetherLang SDK plus the OpenSSL development library on Linux. **Bioelectric unlock is unimplemented.** The public preview leaves the experimental waveform disabled and performs no biometric identification. The research reference is [*Touchscreens Can Reveal User Identity: Capacitive Plethysmogram-Based Biometrics*](https://doi.org/10.1109/TMC.2022.3214846), IEEE Transactions on Mobile Computing, January 2024.

## Verifying the artwork and source

The screenshots, Aether Veil covers, simulated wallpapers and their high-quality glass tiles carry fixed [FileVeil](https://github.com/J-x-Z/fileveil) artwork marks. They contain no user or device identifiers. Personal photos are unaffected. The [signed inventory](provenance/source-catalog.toml) covers this source snapshot. You can check the [evidence](provenance/source-catalog.evidence.json) against the [release key](provenance/release-key.json). The license remains unchanged.

## Credits and licenses

- The tile layout draws on [Windows 10 and Windows 10 Mobile Start](https://learn.microsoft.com/en-us/windows/uwp/launch-resume/live-tile-icons). [Samsung One UI](https://developer.samsung.com/one-ui) informed Recents and the quick panel.
- [Apple Design Resources](https://developer.apple.com/design/resources/) informed the transparent materials. The thread motion during unlock draws on [Bungie's Strand in Destiny 2](https://www.bungie.net/7/en/News/Article/inside-strand). Plyra renders the effect with its own shaders.
- Development assistance came from GPT-6 Astra, GPT-6.2 Astra, Gemini and GPT-6.3 Astra.

Plyra Mobile is licensed under [GPL-3.0-only](LICENSE). Bundled components retain their own terms, including [Aether Veil](third_party/aether-veil/LICENSE), [Smithay](third_party/smithay/LICENSE.txt), [libvterm](tools/mobile/terminal/vendor/libvterm/LICENSE), [DejaVu Sans Mono](prototypes/mobile-shell/assets/terminal-fonts/LICENSE.txt), [Rime and Rime Ice](prototypes/mobile-shell/assets/ime-rime/licenses/) and [AetherLang](prototypes/mobile-shell/native/field/AetherLang-LICENSE).
