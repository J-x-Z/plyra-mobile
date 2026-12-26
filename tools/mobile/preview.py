#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Build a local Plyra preview from tracked sources. No downloads or installation."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import re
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
        raise SystemExit("This option requires aethc 0.3.2 or 0.3.3 on PATH.")
    compiler = Path(exe).resolve()
    sdk = compiler.parent
    version = subprocess.check_output([compiler, "--version"], text=True).strip()
    if version not in ("aethc 0.3.0", "aethc 0.3.2", "aethc 0.3.3"):
        raise SystemExit("Use the AetherLang 0.3.2 or 0.3.3 SDK with the LLVM backend.")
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
        if version in ("aethc 0.3.2", "aethc 0.3.3"):
            aether_veil(tmp, dest, compiler, target, apple)
        else:
            print("AetherLang 0.3.0: building the original two wallpapers only. Use 0.3.2 or 0.3.3 for Aether Veil.")
    if args.pin:
        handset = APP / "native/handset"
        shim = handset / ("pin-macos.aeth" if apple else "pin-linux.aeth")
        source = tmp / "local_pin.aeth"
        source.write_text(shim.read_text() + "\n" + (handset / "pin.aeth").read_text())
        helper = dest / "plyra-pin"
        run(["cc", compile_object(source), *([] if apple else ["-lcrypto"]), "-o", helper], tmp)
        flags.append("--plyra-pin=" + sha(helper))
    return flags


def linux_apps(tmp, out, notifications=False):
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
    if notifications:
        files.append(source / "notifications.py")
    for path in files:
        shutil.copy2(path, dest / path.name)
    manifest = dest / "manifest.json"
    manifest.write_text(json.dumps({p.name: sha(dest / p.name) for p in files}, sort_keys=True))
    flags = ["--wayland-apps=" + sha(manifest), "--plyra-system-controls", "--no-session-clipboard"]
    if notifications:
        flags.append("--plyra-notifications")
    return flags


def rime_assets():
    """Use the phone's pinned data set. The Linux extension stays outside the pack."""
    base = APP / "assets/ime-rime"
    manifest = base / "manifest.json"
    if manifest.is_symlink() or sha(manifest) != "dc02ff4e5454af979495bd9ccaf4df2a09dbb8ebc081c2b39cb1eac5b51e946b":
        raise SystemExit("Unexpected Rime data manifest")
    files = {"assets/ime-rime/manifest.json": manifest}
    index = json.loads(manifest.read_bytes())
    for section, prefix in (("runtime_files", "shared/"), ("source_and_licenses", "licenses/")):
        for name, entry in index[section].items():
            if not name.startswith(prefix):
                continue
            path = base / name
            if (path.resolve() != path or not path.is_file() or path.stat().st_size != entry["bytes"]
                    or sha(path) != entry["sha256"]):
                raise SystemExit(f"Unexpected Rime asset: {name}")
            files["assets/ime-rime/" + name] = path
    return files


def stage_rime(source, digest, arch, out):
    """Only copy receipt-bound Linux libraries and tables, never a user profile."""
    source = source.resolve(strict=True)
    receipt = source / "receipt.json"
    if not receipt.is_file() or receipt.is_symlink() or receipt.stat().st_size > 32768:
        raise SystemExit("Expected a Linux Rime receipt in the sidecar directory.")
    data = receipt.read_bytes()
    if hashlib.sha256(data).hexdigest() != digest:
        raise SystemExit("Rime receipt does not match the trusted SHA-256 digest.")
    info = json.loads(data)
    if (info.get("schema") != "plyra.mobile.linux-rime-preparation" or info.get("version") != 2
            or info.get("accepted") is not True or info.get("architecture") != arch):
        raise SystemExit("Expected a prebuilt Linux Rime v2 receipt for " + arch)
    tables = info["prebuilt"]
    identity = tables["identity"]
    native_names = {"plyra_rime.gdextension", "libplyra_rime.so", "librime.1.17.0.so"}
    table_names = {"default.yaml"} | {name + suffix for name in ("melt_eng", "plyra_pinyin")
                                    for suffix in (".schema.yaml", ".table.bin", ".prism.bin", ".reverse.bin")}
    if (not re.fullmatch("[0-9a-f]{64}", identity) or set(info["native_files"]) != native_names
            or set(tables["files"]) != table_names):
        raise SystemExit("Unexpected Rime library or table layout.")
    dest = out / "rime"
    dest.mkdir()
    (dest / "receipt.json").write_bytes(data)
    for folder, entries in (("ime-native", info["native_files"]),
                            ("ime-prebuilt/" + identity, tables["files"])):
        target = dest / folder
        target.mkdir(parents=True)
        for name, spec in entries.items():
            src = source / folder / name
            if (src.resolve() != src or not src.is_file() or src.stat().st_size != spec["bytes"]
                    or not 0 < spec["bytes"] <= 268435456):
                raise SystemExit("Invalid Rime component: " + name)
            shutil.copyfile(src, target / name)
            if sha(target / name) != spec["sha256"]:
                raise SystemExit("Rime checksum mismatch: " + name)
            (target / name).chmod(0o444)
        # The native engine rejects writable prebuilt tables. File copies across
        # volumes often lose the source mode, so restore it on the staged copy.
        if folder != "ime-native":
            target.chmod(0o555)
            if any(p.stat().st_mode & 0o222 for p in (target, *target.iterdir())):
                raise SystemExit("Rime tables require a filesystem that preserves read-only permissions.")


def standalone(tmp, out):
    """Build a seat package without changing the caller's session or system."""
    src = TOOLS / "direct"
    work = tmp / "direct"
    work.mkdir()
    for item in src.iterdir():
        if (item.name == "Makefile" or item.suffix in (".c", ".h")) and not item.name.startswith("fifo-protocol."):
            if item.is_file() and not item.is_symlink():
                shutil.copyfile(item, work / item.name)
    run(["make", "plyra-display"], work)
    dest = out / "session"
    dest.mkdir()
    shutil.copy2(work / "plyra-display", dest / "plyra-display")
    for name in ("login", "runner", "action", "seat_runtime.py", "tray.py", "plyra-mobile.desktop"):
        shutil.copy2(TOOLS / "desktop-session" / name, dest / name)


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
            flags += linux_apps(tmp, out, args.notifications)
        ime_hash = getattr(args, "linux_ime_sha256", None)
        if ime_hash is not None:
            if apple or args.desktop or not re.fullmatch("[0-9a-f]{64}", ime_hash):
                raise SystemExit("Expected a Linux handset and a lowercase SHA-256 receipt digest.")
            stage_rime(args.linux_ime, ime_hash, arch, out)
            files.update(rime_assets())
            flags += ["--plyra-linux-ime-receipt", '"$PWD/rime/receipt.json"',
                      "--plyra-linux-ime-sha256", ime_hash]
        if getattr(args, "standalone", False):
            standalone(tmp, out)
        # Only the authenticated desktop process can claim the physical outputs.
        output_setup = ""
        if args.outputs:
            output_setup = (
                'outputs=\n'
                'if [ -n "${WAYLAND_DISPLAY:-}" ] && [ -S "${PLYRA_CONTROL:-/nonexistent}" ] && '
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
    parser.add_argument("--notifications", action="store_true",
                        help="Opt into session notifications with --linux-apps when the bus name is free")
    parser.add_argument("--linux-ime", type=Path, metavar="DIR",
                        help="Stage a verified Linux Rime v2 sidecar from DIR (handheld only)")
    parser.add_argument("--linux-ime-sha256", metavar="SHA256",
                        help="Pack Pinyin data and trust the specified Linux rime/receipt.json digest")
    parser.add_argument("--outputs", action="store_true", help="Use each output of a managed Plyra session")
    parser.add_argument("--standalone", action="store_true",
                        help="Build the independent GNU/Linux Wayland login package (implies --outputs --bundle-runtime)")
    parser.add_argument("--quantum", action="store_true", help="Build the simulated wallpaper galleries (AetherLang 0.3.2 or 0.3.3)")
    parser.add_argument("--pin", action="store_true", help="Build the experimental local PIN helper on ARM64")
    parser.add_argument("--no-terminal", action="store_true", help="Skip compiling the local PTY")
    args = parser.parse_args()
    apple = platform.system() == "Darwin"
    if args.standalone:
        if not args.output or args.handheld or args.pin or not linux_glibc():
            parser.error("--standalone requires a GNU/Linux desktop build with --output.")
        args.bundle_runtime = True
        args.outputs = True
    if (args.linux_ime is None) != (args.linux_ime_sha256 is None):
        parser.error("--linux-ime and --linux-ime-sha256 must be supplied together.")
    if args.linux_ime_sha256 is not None and (
            not args.handheld or not args.output or not linux_glibc()
            or not re.fullmatch("[0-9a-f]{64}", args.linux_ime_sha256)):
        parser.error("--linux-ime-sha256 requires --handheld --output on GNU/Linux and a lowercase SHA-256 digest.")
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
    if args.outputs and (not args.desktop or apple):
        parser.error("--outputs requires --desktop or --auto on GNU/Linux.")
    if args.notifications and not args.linux_apps:
        parser.error("--notifications requires --linux-apps.")
    if args.linux_apps and apple:
        parser.error("--linux-apps requires GNU/Linux.")
    if args.linux_apps and not shutil.which("cargo"):
        parser.error("--linux-apps requires Cargo and the Wayland, Pixman and xkbcommon development libraries.")
    path = shutil.which(args.godot)
    if not path:
        parser.error("Set GODOT or pass --godot with the path to Godot 4.8.")
    godot = str(Path(path).resolve())
    godot_version = subprocess.check_output([godot, "--version"], text=True).strip()
    if args.linux_ime and godot_version.split(".")[:3] != ["4", "8", "0"] and not godot_version.startswith("4.8.stable"):
        parser.error("The Linux Rime bridge requires Godot 4.8.0.")
    if not godot_version.startswith("4.8."):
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

# FVPROV1 22399 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJmYzNkMDlmZDUzMGFmZWIwMDkwNzMyZDVhODBkNWRlYWZkZThlOWNlZjU1NTg1NzA2OTc1MmJmYmVlYTAyMzFhIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNiIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTI2VDExOjE4OjQzWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yNiIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Rvb2xzL21vYmlsZS9wcmV2aWV3LnB5In0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiNGRhZGRhZjEwZTUxNjJlZmRiZGM4NTc5OTEyNTgxMTg4MTNmZTYyNTRjNmJkZWI5MTA1OTFkYzE2NWI5MTdmYzljN2I3ZTMwMTgyYWFhMzNmZDA3NjE5ZTdiYzQ3ZTc0MTdjMGJhYTFhNmI3ZjhhNGRlNzk4Nzc5NzlmNjk3MDYifV19XQ== FVPROV1-END
