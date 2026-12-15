# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Original shader time advances independently of idle input animation policy.
## No browser, external URL, audio, imported texture cache or global timer.
const MASTER := "res://assets/backgrounds/black-hole/master.jpg"
const SPEED := 1.25
var material := ShaderMaterial.new()
var time := 0.0
var illumination:=0.0
var loaded := false
var _view := Vector2.ZERO
var _pan := -1.0
var _sample_elapsed := 0.0

const Photos=preload("res://scripts/storage/photo_store.gd")
const PHOTO=preload("res://shaders/photo_wallpaper.gdshader")
const WALLS=preload("res://scripts/storage/preferences_codec.gd").WALLPAPERS
const POLAR=preload("res://shaders/polar.gdshader")
const SILK=preload("res://shaders/silk.gdshader")
const VEIL=preload("res://shaders/veil.gdshader")
const INK=preload("res://shaders/ink.gdshader")
const FIELDS=preload("res://scripts/storage/preferences_codec.gd").FIELD_IDS
const Field=preload("res://scripts/veil_field.gd")
var _field:Field
var _field_seconds:=0.0
const ECLIPSE=preload("res://shaders/mobile_backdrop.gdshader")
var kind := ""
var light_photo:=false

# Keep the foreground stable while swiping. Pick a polarity once from the
# decoded photo, never by reading rendered pixels back from the GPU.
static func photo_is_light(image: Image) -> bool:
    const COLUMNS:=23
    const ROWS:=31
    var total:=0.0
    for row in ROWS:
        var y:=floori((row+.5)*image.get_height()/ROWS)
        for col in COLUMNS:
            var pixel:=image.get_pixel(floori((col+.5)*image.get_width()/COLUMNS),y)
            total+=lerpf(.22,pixel.get_luminance(),pixel.a)
    return total/(ROWS*COLUMNS)>=.60

var _master: Texture2D
var _pages:=0.0

func _init() -> void:
    select("silk")

static func is_field(key:String)->bool:
    return key in FIELDS

static func choices()->Array:
    var keys:=WALLS.keys()
    for key in FIELDS:keys.erase(key)
    if Field.available():keys=FIELDS.keys()+keys
    return keys

static func displayed(value:String)->String:
    # Report the actual fallback without invalidating a saved native choice.
    return "silk" if is_field(value) and not Field.available() else value

func select(next: String,qubits:=Field.MIN_QUBITS,blend:=false) -> bool:
    if is_field(next) and not Field.valid_count(qubits):return false
    if next==kind and loaded:
        if is_field(next) and (_field.qubits!=qubits or (not blend and _field.transitioning())):
            _field.configure(qubits,material if blend else null,_field_seconds)
            _field.upload(material,_field_seconds,true)
        return true
    var custom:=next.begins_with("photo:")
    if not custom and not WALLS.has(next): return false
    if is_field(next) and not Field.available():return false
    var selected: Image
    if custom:
        selected=Photos.load_image(next.trim_prefix("photo:"))
        if selected==null: return false
        var length:=maxi(selected.get_width(),selected.get_height())
        if length>3072:
            var target:=Vector2(selected.get_size())*3072.0/length
            selected.resize(maxi(1,roundi(target.x)),maxi(1,roundi(target.y)),Image.INTERPOLATE_BILINEAR)
        selected.generate_mipmaps()
    if next=="eclipse" and _master==null:
        var image:=Image.new()
        var bytes:=FileAccess.get_file_as_bytes(MASTER)
        if bytes.is_empty() or image.load_jpg_from_buffer(bytes)!=OK: return false
        _master=ImageTexture.create_from_image(image)
    kind=next
    light_photo=custom and photo_is_light(selected)
    if custom:
        material.shader=PHOTO
        material.set_shader_parameter("light_photo",light_photo)
        material.set_shader_parameter("photo",ImageTexture.create_from_image(selected))
        material.set_shader_parameter("aspect",float(selected.get_width())/selected.get_height())
    elif is_field(kind):
        if _field==null:_field=Field.new()
        _field.configure(qubits)
        material.shader=INK if kind=="ink" else VEIL
        _field.upload(material,_field_seconds,true)
    elif kind=="polar":
        material.shader=POLAR
    elif kind=="eclipse":
        material.shader=ECLIPSE
        material.set_shader_parameter("uTex",_master)
        material.set_shader_parameter("uHasTex",1.0)
    else:
        material.shader=SILK
        material.set_shader_parameter("cool",1.0 if kind=="tide" else 0.0)
    if not custom and not is_field(kind): material.set_shader_parameter("uTime",time)
    var previous:=_view
    _view=Vector2.ZERO;_pan=-1.0
    set_view(previous,_pages)
    loaded=true
    return true

func advance(delta: float, foreground: bool, reduce_motion: bool, sample_interval_seconds: float = 0.0) -> void:
    if not loaded or not foreground or reduce_motion:
        _sample_elapsed = 0.0
        return
    if not is_finite(delta) or delta <= 0: return
    # Keep animation time continuous while independently sampling its GPU
    # uniform during idle. Active input uses the default per-frame upload.
    # Bound stalls and never accumulate time across a suspended presentation.
    var step := minf(delta, .1)
    time += step * SPEED
    if is_field(kind):
        _field_seconds=fmod(_field_seconds+step*(.44 if kind=="ink" else 1.),Field.CYCLE*Field.INTERVAL)
    if is_finite(sample_interval_seconds) and sample_interval_seconds > 0.0:
        _sample_elapsed += step
        if _sample_elapsed + 0.000000001 < sample_interval_seconds: return
        # Keep fractional phase without catch-up writes after a long frame.
        _sample_elapsed = fmod(maxf(0.0, _sample_elapsed - sample_interval_seconds), sample_interval_seconds)
    else:
        _sample_elapsed = 0.0
    illumination=time
    if is_field(kind):
        _field.upload(material,_field_seconds)
    elif not kind.begins_with("photo:"): material.set_shader_parameter("uTime", time)

func set_view(size: Vector2, home_pages: float) -> void:
    if size.x <= 0 or size.y <= 0: return
    _pages=home_pages
    if size != _view:
        _view = size
        material.set_shader_parameter("uResolution", size)
    # A slower layer moves with the Home grid, within the source's cover crop;
    # never stretch the image or expose a repeated/clamped edge strip.
    var crop_width := minf(1.0, (size.x / size.y) / (1376.0 / 768.0))
    var pan := clampf(home_pages * .08, 0.0, maxf(0.0, (1.0 - crop_width) * .5 - .002))
    if kind!="eclipse": pan=0.16*tanh(home_pages*.72)
    if pan != _pan:
        _pan = pan
        material.set_shader_parameter("uPan", pan)
