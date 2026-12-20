# SPDX-License-Identifier: MIT
extends RefCounted
## Signed AetherLang field samples. Does not register or replace PlyraVeilField.
const KEYS := ["roses", "pelagia", "eclipse", "hopf", "surge", "dunes", "moth", "crown", "bloom", "prism", "ray", "poles", "taiji", "sigil", "veil", "ink", "selene", "strata", "aurora", "porcelain", "aria", "shoal"]
const DESCRIPTOR := "aether_veil.gdextension"
const DIGESTS := {
    DESCRIPTOR: "@aether_veil.gdextension@",
    "libaether_veil.dylib": "@libaether_veil.dylib@",
    "libaether_veil.so": "@libaether_veil.so@",
}
const API := &"AetherVeilField"
static var _ready := false

static func _load(descriptor: String) -> bool:
    var status := GDExtensionManager.load_extension(descriptor)
    _ready = (status in [GDExtensionManager.LOAD_STATUS_OK, GDExtensionManager.LOAD_STATUS_ALREADY_LOADED]
        and ClassDB.class_has_method(API, &"sample_band") and ClassDB.class_has_method(API, &"time_effect")
        and ClassDB.class_has_method(API, &"sample_strokes"))
    return _ready

## Only the validated launcher path may load a native extension in Plyra.
static func available() -> bool:
    return _ready

## For Plyra's desktop .pck launcher, only accept a sidecar that matches this build.
## Embed this script in the pack. Never pass a wallpaper setting as the pack path.
static func load_for_plyra(pack: String) -> bool:
    if _ready:
        return true
    if OS.get_name() not in ["macOS", "Linux"] or not (OS.has_feature("arm64") or (OS.get_name()=="Linux" and OS.has_feature("x86_64"))):
        return false
    if not pack.is_absolute_path() or not pack.begins_with("/") or pack != pack.simplify_path() or pack.get_file() != "plyra-mobile.pck" or not FileAccess.file_exists(pack):
        return false
    var parent := DirAccess.open(pack.get_base_dir())
    if parent == null or parent.is_link(pack.get_file()) or parent.is_link("native"):
        return false
    var folder := pack.get_base_dir().path_join("native")
    var root := DirAccess.open(folder)
    if root == null:
        return false
    var library := "libaether_veil.dylib" if OS.get_name() == "macOS" else "libaether_veil.so"
    for name: String in [DESCRIPTOR, library]:
        var file := folder.path_join(name)
        if root.is_link(name) or not FileAccess.file_exists(file) or DIGESTS[name].length() != 64 or FileAccess.get_sha256(file) != DIGESTS[name]:
            return false
    return _load(folder.path_join(DESCRIPTOR))

static func sample_band(key: String, seconds: float, band: int = 0) -> Vector4:
    var scene := KEYS.find(key)
    if scene < 0 or not is_finite(seconds) or seconds < 0.0 or band < 0 or band >= (20 if scene < 14 else 4) or not available():
        return Vector4.ZERO
    var lanes: Variant = ClassDB.class_call_static(API, &"sample_band", seconds, scene, band)
    if not lanes is Color:
        return Vector4.ZERO
    return Vector4(lanes.r, lanes.g, lanes.b, lanes.a)

static func sample_frame(key: String, seconds: float) -> PackedVector4Array:
    var values := PackedVector4Array()
    var scene := KEYS.find(key)
    if scene < 0 or not is_finite(seconds) or seconds < 0.0 or not available():
        return values
    for band in (20 if scene < 14 else 4):
        values.append(sample_band(key, seconds, band))
    return values

static func time_effect(seconds_in_hour: float) -> float:
    if not is_finite(seconds_in_hour) or seconds_in_hour < 0 or seconds_in_hour >= 3600 or not available():
        return 0.0
    return ClassDB.class_call_static(API, &"time_effect", seconds_in_hour)

static func apply_to(material: ShaderMaterial, key: String, seconds: float, seconds_in_hour: float = -1.0) -> bool:
    if material == null or material.shader == null:
        return false
    var frame := sample_frame(key, seconds)
    if frame.is_empty():
        return false
    var scene := KEYS.find(key)
    frame.resize(20)
    material.set_shader_parameter(&"veil_scene", scene)
    material.set_shader_parameter(&"veil_field", frame)
    material.set_shader_parameter(&"veil_event", time_effect(seconds_in_hour) if scene < 13 else 0.0)
    return true
