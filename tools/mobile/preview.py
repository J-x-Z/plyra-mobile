#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Build a local desktop preview from tracked sources. No downloads or installation."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import tempfile

TOOLS = Path(__file__).resolve().parent
ROOT = TOOLS.parents[1]
APP = ROOT / "prototypes/mobile-shell"


def sha(path):
    with path.open("rb") as src:
        return hashlib.file_digest(src, "sha256").hexdigest()


def run(argv, where):
    subprocess.run(argv, cwd=where, check=True)


def terminal(tmp, arch, apple):
    """Build the local PTY and describe only the current host's binary."""
    src = TOOLS / "terminal"
    lib = src / "vendor/libvterm"
    name = ("macos" if apple else "linux") + "_" + arch
    exe = tmp / ("plyra-terminal-" + name.replace("_", "-", 1))
    run(["cc", "-std=c99", "-O2", "-I", lib / "include", "-I", lib / "src",
         src / "plyra_terminal.c", *sorted((lib / "src").glob("*.c")),
         *([] if apple else ["-lutil"]), "-o", exe], tmp)
    entry = {"path": "bin/" + exe.name, "bytes": exe.stat().st_size, "sha256": sha(exe)}
    manifest = tmp / "terminal.json"
    manifest.write_text(json.dumps({"schema": "plyra.mobile.terminal-helper", "version": 1,
                                    "protocol": 1, "runtime_files": {name: entry}}))
    return {"assets/terminal/" + entry["path"]: exe, "assets/terminal/manifest.json": manifest}


def aether_veil(tmp, dest, compiler, target, apple):
    """Build the companion extension and bind both platform files to this PCK."""
    src = ROOT / "third_party/aether-veil"
    api = src / "plyra"
    obj = tmp / "aether_veil.o"
    lib = dest / ("libaether_veil.dylib" if apple else "libaether_veil.so")
    run([compiler, "-I", src / "field", "-O", "2", "--target", target, "--emit-obj",
         src / "field/portable.aeth", "-o", obj], tmp)
    options = (["-dynamiclib", "-install_name", "@rpath/" + lib.name,
                "-Wl,-exported_symbols_list," + str(api / "exports.macos")] if apple else
               ["-shared", "-Wl,-z,relro,-z,now,-z,noexecstack,--version-script=" + str(api / "exports.map")])
    run(["cc", *options, "-fPIC", "-fvisibility=hidden", "-O2", "-std=c11", "-I", tmp,
         api / "extension.c", api / "av_field.c", obj, "-lm", "-o", lib], tmp)
    desc = dest / "aether_veil.gdextension"
    shutil.copyfile(api / (desc.name + ".in"), desc)
    shutil.copyfile(src / "LICENSE", dest / "AetherVeil-LICENSE")
    source = (APP / "scripts/aether/veil.gd").read_text()
    for file in (desc, dest / "libaether_veil.dylib", dest / "libaether_veil.so"):
        token = "@" + file.name + "@"
        if source.count(token) != 1:
            raise SystemExit("Unexpected Aether Veil digest template")
        source = source.replace(token, sha(file) if file.exists() else "")
    (tmp / "veil.gd").write_text(source)


def native(tmp, out, args, godot, apple, arch):
    """Compile opt-in AetherLang modules for the current host."""
    exe = shutil.which("aethc")
    if not exe:
        raise SystemExit("This option requires aethc 0.3.2 on PATH.")
    compiler = Path(exe).resolve()
    sdk = compiler.parent
    version = subprocess.check_output([compiler, "--version"], text=True).strip()
    if version not in ("aethc 0.3.0", "aethc 0.3.2"):
        raise SystemExit("Use the AetherLang 0.3.2 SDK with the LLVM backend.")
    target = "aarch64-apple-macosx11.0.0" if apple else {
        "arm64": "aarch64-unknown-linux-gnu", "x86_64": "x86_64-unknown-linux-gnu"
    }[arch]
    dest = out / "native"
    dest.mkdir()

    def compile_object(src):
        obj = tmp / (src.stem + ".o")
        run([compiler, src, "--sysroot", sdk, "--backend", "llvm", "-O2",
             "--emit-obj", "--target", target, "-o", obj], tmp)
        return obj

    flags = []
    if args.quantum:
        field = APP / "native/field"
        run([godot, "--headless", "--dump-gdextension-interface"], tmp)
        obj = compile_object(field / "veil.aeth")
        lib = dest / ("libplyra_veil.dylib" if apple else "libplyra_veil.so")
        opts = ["-dynamiclib", "-install_name", "@rpath/" + lib.name] if apple else ["-shared", "-fPIC"]
        run(["cc", *opts, "-std=c11", "-O2", "-I", tmp, field / "godot_bridge.c",
             obj, "-lm", "-o", lib], tmp)
        shutil.copyfile(field / "plyra_veil.gdextension.in", dest / "plyra_veil.gdextension")
        shutil.copyfile(field / "AetherLang-LICENSE", dest / "AetherLang-LICENSE")
        flags.append("--plyra-veil=" + sha(lib))
        if version == "aethc 0.3.2":
            aether_veil(tmp, dest, compiler, target, apple)
        else:
            print("AetherLang 0.3.0: building the original two wallpapers only. Use 0.3.2 for Aether Veil.")
    if args.pin:
        handset = APP / "native/handset"
        shim = handset / ("pin-macos.aeth" if apple else "pin-linux.aeth")
        source = tmp / "local_pin.aeth"
        source.write_text(shim.read_text() + "\n" + (handset / "pin.aeth").read_text())
        helper = dest / "plyra-pin"
        run(["cc", compile_object(source), *([] if apple else ["-lcrypto"]), "-o", helper], tmp)
        flags.append("--plyra-pin=" + sha(helper))
    return flags


def linux_apps(tmp, out):
    """Use the same hash-gated, local Wayland helper as the handset."""
    source = TOOLS / "wayland-view"
    dest = out / "linux-apps"
    dest.mkdir()
    target = tmp / "cargo-desktop"
    run(["cargo", "build", "--locked", "--release", "--bin", "plyra-wayland",
         "--manifest-path", source / "Cargo.toml", "--target-dir", target], ROOT)
    files = [target / "release/plyra-wayland", source / "catalogue.py",
             TOOLS / "linux_desktop_catalog.py", TOOLS / "linux_catalog_selection.py",
             source / "system_controls.py"]
    for path in files:
        shutil.copy2(path, dest / path.name)
    manifest = dest / "manifest.json"
    manifest.write_text(json.dumps({p.name: sha(dest / p.name) for p in files}, sort_keys=True))
    return ["--wayland-apps=" + sha(manifest), "--plyra-system-controls", "--no-session-clipboard"]


def launcher_header(out):
    script = '#!/bin/sh\nset -eu\ncd -P -- "$(dirname -- "$0")"\np="$PWD/plyra-mobile.pck"\n'
    if (out / "runtime" / "godot").is_file():
        script += 'if [ -z "${GODOT:-}" ]; then GODOT="$PWD/runtime/godot"; fi\n'
    return script


def build(out, godot, args, arch, apple):
    with tempfile.TemporaryDirectory(prefix="plyra-build-") as work:
        tmp = Path(work)
        files = {"LICENSE": ROOT / "LICENSE", "main.tscn": APP / "main.tscn"}
        flags = native(tmp, out, args, godot, apple, arch) if args.quantum or args.pin else []
        gallery = (tmp / "veil.gd").exists()
        # Explicit resource types. Never package an editor cache, settings file,
        # test profile, developer executable or native IME directory.
        for folder, extensions in {
            "scripts": {".gd"}, "shaders": {".gdshader", ".gdshaderinc"},
            "assets/lock": {".pcm"}, "assets/terminal-fonts": {".ttf", ".txt"},
            "assets/backgrounds": {".jpg"}, "assets/assistantproof": {".jpg", ".json"},
            "assets/screen-power": {".py"},
        }.items():
            for f in sorted((APP / folder).rglob("*")):
                if not gallery and f.parent == APP / "assets/backgrounds/aether":
                    continue
                if f.suffix in extensions and f.is_file() and not f.is_symlink():
                    files[f.relative_to(APP).as_posix()] = f
        files["assets/terminal/LICENSE.libvterm"] = TOOLS / "terminal/vendor/libvterm/LICENSE"
        if not args.no_terminal:
            files.update(terminal(tmp, arch, apple))
        if gallery:
            files["scripts/aether/veil.gd"] = tmp / "veil.gd"
            files["licenses/AetherVeil-LICENSE"] = ROOT / "third_party/aether-veil/LICENSE"
        if getattr(args, "bundle_runtime", False):
            runtime = out / "runtime"
            runtime.mkdir()
            shutil.copy2(godot, runtime / "godot")
            run([runtime / "godot", "--headless", "--path", tmp, "--script",
                 TOOLS / "runtime_notices.gd", "--", runtime / "NOTICES.txt"], tmp)
        if args.linux_apps:
            flags += linux_apps(tmp, out)
        # Respect explicit driver and window choices on multi-output Niri sessions.
        output_setup = ""
        if args.outputs:
            output_setup = (
                'outputs=\n'
                'if [ -n "${WAYLAND_DISPLAY:-}" ] && [ -n "${NIRI_SOCKET:-}" ] && '
                '[ "${PLYRA_SINGLE_OUTPUT:-0}" != 1 ]; then\n'
                '  outputs=--plyra-outputs\n'
                '  if [ "$#" = 0 ]; then set -- --display-driver wayland --fullscreen; fi\n'
                'fi\n'
            )
        config = (APP / "project.godot").read_text().replace(
            "[application]\n", '[application]\nplyra/resource_pack=true\n'
            'config/use_custom_user_dir=true\nconfig/custom_user_dir_name="PlyraMobilePreview"\n', 1)
        if args.desktop:
            desktop = APP / "desktop"
            files["main.tscn"] = desktop / "desktop.tscn"
            for script in sorted(desktop.iterdir()):
                if script.suffix in (".gd", ".gdshader") and script.is_file() and not script.is_symlink():
                    files["desktop/" + script.name] = script
            config = config.replace("PlyraMobilePreview", "PlyraMobileDesktopPreview")
            for axis, old, new in (("width", 432, 1280), ("height", 900, 720)):
                for key in ("viewport_" + axis, "window_" + axis + "_override"):
                    config = config.replace(f"window/size/{key}={old}", f"window/size/{key}={new}")
        # This is a source preview, not an official release tag. Give About
        # a stable local content identifier without leaking host/user paths.
        source_id = hashlib.sha256()
        for key, path in sorted(files.items()):
            source_id.update((key+"="+sha(path)+"\n").encode())
        config = config.replace("[application]\n", '[application]\nconfig/version="dev+' +
                                source_id.hexdigest()[:10] + '"\n', 1)
        project = tmp / "project.godot"
        project.write_text(config)
        files["project.godot"] = project
        records = [{"pack_path": "res://" + k, "source_path": str(v)} for k, v in sorted(files.items())]
        index = tmp / "index.json"
        index.write_text(json.dumps(records))
        pack = out / "plyra-mobile.pck"
        run([godot, "--headless", "--path", tmp, "--script", TOOLS / "create_pack.gd",
             "--", index, pack], tmp)
        # Resolve the archive relative to this launcher, even after moving it.
        launcher = out / ("start-desktop" if args.desktop else "start-mobile")
        profile = ("--plyra-auto " if getattr(args, "auto", False) else
                   "--plyra-desktop " if args.desktop else "--plyra-handheld ")
        launcher.write_text(
            launcher_header(out) + output_setup +
            'exec "${GODOT:-godot}" "$@" --main-pack "$p" -- ' + profile + '--plyra-pack "$p" '
            + " ".join(flags) + (" $outputs" if args.outputs else "") + "\n")
        launcher.chmod(0o755)
        print(f"PCK SHA-256 {sha(pack)}", flush=True)


def linux_glibc():
    """Only GNU libc builds have a Linux preview target here."""
    if platform.system() != "Linux":
        return False
    try:
        return (os.confstr("CS_GNU_LIBC_VERSION") or "").startswith("glibc ")
    except (AttributeError, OSError, ValueError):
        return False


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.getenv("GODOT", "godot"), help="Godot 4.8 executable")
    parser.add_argument("--bundle-runtime", action="store_true", help="Copy a standalone Linux Godot executable and its notices into the preview")
    parser.add_argument("--output", type=Path, help="Build only, in a new directory")
    profile = parser.add_mutually_exclusive_group()
    profile.add_argument("--desktop", action="store_true", help="Prefer the desktop on all screens")
    profile.add_argument("--auto", action="store_true", help="Adapt to each display (default on GNU/Linux without PIN)")
    profile.add_argument("--handheld", action="store_true", help="Build the original phone-only preview")
    parser.add_argument("--linux-apps", action="store_true", help="Build the local Wayland application bridge (requires Rust)")
    parser.add_argument("--outputs", action="store_true", help="Ask Niri to place one preview on each connected output")
    parser.add_argument("--quantum", action="store_true", help="Build the simulated wallpaper galleries (AetherLang 0.3.2)")
    parser.add_argument("--pin", action="store_true", help="Build the experimental local PIN helper on ARM64")
    parser.add_argument("--no-terminal", action="store_true", help="Skip compiling the local PTY")
    args = parser.parse_args()
    apple = platform.system() == "Darwin"
    if args.bundle_runtime and (not args.output or not linux_glibc()):
        parser.error("--bundle-runtime requires --output on GNU/Linux with glibc.")
    if not (args.desktop or args.handheld or args.pin or apple):
        args.auto = True
    args.desktop = args.desktop or args.auto
    arch = {"arm64": "arm64", "aarch64": "arm64", "x86_64": "x86_64"}.get(platform.machine())
    if not ((apple and arch == "arm64") or (linux_glibc() and arch)):
        parser.error("Use GNU/Linux (glibc) ARM64 or x86-64, or Apple Silicon for development. "
                     "Android/Linux (Bionic) is still in development.")
    if args.pin and (arch != "arm64" or args.desktop):
        parser.error("The optional handset PIN helper requires an ARM64 mobile preview.")
    if (args.outputs or args.linux_apps) and (not args.desktop or apple):
        parser.error("--outputs and --linux-apps require --desktop or --auto on GNU/Linux.")
    if args.linux_apps and not shutil.which("cargo"):
        parser.error("--linux-apps requires Cargo and the Wayland, Pixman and xkbcommon development libraries.")
    path = shutil.which(args.godot)
    if not path:
        parser.error("Set GODOT or pass --godot with the path to Godot 4.8.")
    godot = str(Path(path).resolve())
    if not subprocess.check_output([godot, "--version"], text=True).startswith("4.8."):
        parser.error("Godot 4.8 is required.")
    launcher = "start-desktop" if args.desktop else "start-mobile"
    if args.output:
        out = args.output.resolve()
        if out.exists():
            parser.error("--output must name a new directory.")
        out.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=out.parent, prefix=".plyra-") as work:
            staging = Path(work) / "preview"
            staging.mkdir()
            build(staging, godot, args, arch, apple)
            staging.rename(out)
        print(out / launcher)
    else:
        with tempfile.TemporaryDirectory(prefix="plyra-run-") as work:
            build(Path(work), godot, args, arch, apple)
            subprocess.run([Path(work) / launcher], env={**os.environ, "GODOT": godot}, check=True)


if __name__ == "__main__":
    main()
