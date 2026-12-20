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
const ArtGrain=preload("res://scripts/art_grain.gd")
const INK=preload("res://shaders/ink.gdshader")
const FIELDS=preload("res://scripts/storage/preferences_codec.gd").FIELD_IDS
const Field=preload("res://scripts/veil_field.gd")
const Gallery=preload("res://scripts/aether/gallery.gd")
const Canvas=preload("res://scripts/aether/particle_canvas.gd")
const BACKDROP=preload("res://shaders/aether/backdrop.gdshader")
var _owner:Node
var _canvas:Canvas
var _av_time:=0.
var _classic_tick:=-1
var _classic_left:=PackedVector4Array()
var _classic_right:=PackedVector4Array()
var _field:Field
var native_fields:Dictionary={}
var _field_seconds:=0.0
const ECLIPSE=preload("res://shaders/mobile_backdrop.gdshader")
var kind := ""
var light_photo:=false

# Shoal has a dark blue horizon above bright sand. Strata has a pale
# sky above a dark foreground. Keep the status strip and tile ink separate.
func light_header()->bool:
    return kind=="av_strata" or (light_photo and kind!="av_shoal")

func protect_tile_ink()->bool:
    return kind.begins_with("photo:") or light_photo or kind=="av_strata"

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

func _init(owner:Node=null) -> void:
    _owner=owner
    select("silk")

static func is_field(key:String)->bool:
    return key in FIELDS

static func simulated(key:String)->bool:
    return is_field(key) or Gallery.has(key)

static func choices()->Array:
    var keys:=WALLS.keys().filter(func(key):return not Gallery.has(key))
    for key in FIELDS:keys.erase(key)
    if Field.available():keys=FIELDS.keys()+keys
    return keys+Gallery.keys()

static func displayed(value:String)->String:
    # Report the actual fallback without invalidating a saved native choice.
    if Gallery.has(value) and not Gallery.available():return "silk"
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
    var program:Shader
    var spatial:=Gallery.SPATIAL.has(next)
    if Gallery.has(next):
        program=Gallery.shader(next)
        if program==null or (spatial and not is_instance_valid(_owner)):return false
    if not spatial and is_instance_valid(_canvas):
        _canvas.render_target_update_mode=SubViewport.UPDATE_DISABLED
        material.set_shader_parameter("image",null)
        _canvas.queue_free()
        _canvas=null
    kind=next
    _sample_elapsed=0.
    light_photo=(custom and photo_is_light(selected)) or next in Gallery.LIGHT
    if spatial:
        if not is_instance_valid(_canvas):
            _canvas=Canvas.new()
            _owner.add_child(_canvas)
        material.shader=BACKDROP
        material.set_shader_parameter("image",_canvas.get_texture())
        _canvas.configure(next,program)
        _canvas.sample(_av_time)
    elif Gallery.CLASSIC.has(next):
        material.shader=program
        _classic_tick=-1
        _update_classic()
    elif custom:
        material.shader=PHOTO
        material.set_shader_parameter("light_photo",light_photo)
        material.set_shader_parameter("photo",ImageTexture.create_from_image(selected))
        material.set_shader_parameter("aspect",float(selected.get_width())/selected.get_height())
    elif is_field(kind):
        if _field==null:_field=Field.new()
        _field.configure(qubits)
        material.shader=native_fields.get(kind,INK if kind=="ink" else VEIL)
        material.set_shader_parameter("art_grain",ArtGrain.texture())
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
    if Gallery.has(kind):material.set_shader_parameter("art_grain",ArtGrain.texture())
    if not custom and not simulated(kind): material.set_shader_parameter("uTime",time)
    var previous:=_view
    _view=Vector2.ZERO;_pan=-1.0
    set_view(previous,_pages)
    loaded=true
    return true

# A classic frame contains four signed vectors. Interpolate adjacent
# circuit samples rather than running two 14-qubit endpoints every frame.
func _update_classic()->void:
    var clock:float=(_av_time+Gallery.CLASSIC[kind])/Field.INTERVAL
    var tick:=floori(clock)
    if tick!=_classic_tick:
        var key:=kind.trim_prefix("av_")
        _classic_left=_classic_right if tick==_classic_tick+1 and _classic_tick>=0 else Gallery.API.sample_frame(key,tick*Field.INTERVAL)
        _classic_right=Gallery.API.sample_frame(key,(tick+1)*Field.INTERVAL)
        _classic_tick=tick
    var frame:=PackedVector4Array()
    for i in 4:frame.append(_classic_left[i].lerp(_classic_right[i],clock-tick))
    material.set_shader_parameter("veil_field",frame)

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
    if Gallery.has(kind):
        _av_time+=step
        if _canvas!=null:sample_interval_seconds=maxf(sample_interval_seconds,1./30.)
    if is_finite(sample_interval_seconds) and sample_interval_seconds > 0.0:
        _sample_elapsed += step
        if _sample_elapsed + 0.000000001 < sample_interval_seconds: return
        # Keep fractional phase without catch-up writes after a long frame.
        _sample_elapsed = fmod(maxf(0.0, _sample_elapsed - sample_interval_seconds), sample_interval_seconds)
    else:
        _sample_elapsed = 0.0
    illumination=time
    if _canvas!=null:
        _canvas.sample(_av_time,_canvas.civil_seconds())
    elif Gallery.CLASSIC.has(kind):
        _update_classic()
    elif is_field(kind):
        _field.upload(material,_field_seconds)
    elif not kind.begins_with("photo:"): material.set_shader_parameter("uTime", time)

func set_view(size: Vector2, home_pages: float) -> void:
    if size.x <= 0 or size.y <= 0: return
    _pages=home_pages
    if size != _view:
        _view = size
        if _canvas==null:material.set_shader_parameter("uResolution", size)
    # A slower layer moves with the Home grid, within the source's cover crop;
    # never stretch the image or expose a repeated/clamped edge strip.
    var crop_width := minf(1.0, (size.x / size.y) / (1376.0 / 768.0))
    var pan := clampf(home_pages * .08, 0.0, maxf(0.0, (1.0 - crop_width) * .5 - .002))
    if kind!="eclipse": pan=0.16*tanh(home_pages*.72)
    if pan != _pan:
        _pan = pan
        if _canvas==null:material.set_shader_parameter("uPan", pan)
    if _canvas!=null:_canvas.set_view(size,pan)

# FVPROV1 9751 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI1ZTY5MTExZjRmZjYzMmVlYjYzMzg3ZDQ4Zjk4NGJhMTJkYWJiN2U1M2YyYTJmMjM3OGI0ODFmNTlmZjE4NWZmIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL2R5bmFtaWNfd2FsbHBhcGVyLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiMWNkNzBiOGZkN2E0MTk4ODA3NGI2N2IyZDM1ZDVkYmRlNzdhMjZkNWRmNTY3OGE5ODVjN2QwYmM0ZWQ3MjkzOWQyZTk2NzhkMzMyMmZkYmRiNGQ1MTkyNzUxMTBlZTVlZDY0YTQ3NzVlZTZhNTcwMTY4NzNjNjJhYWIwMjdkMDcifV19XQ== FVPROV1-END
