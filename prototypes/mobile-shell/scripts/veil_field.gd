# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Each Color carries four signed field values, without color conversion.
## Band 0 drives the primary folds. The other bands hold a Z moment per
## added wire. Only the Aether driver computes or simulates any quantum state.
const MIN_QUBITS:=4
const MAX_QUBITS:=14
const BANDS:=[&"uField",&"uDetailA",&"uDetailB",&"uDetailC"]
const DESCRIPTOR_SHA256:="9c87e0fa7eeee045cc9d2ff8ed36a6b028dac83633e4ecd2ce1b01f46f5b4582"
const INTERVAL:=0.125
const CYCLE:=16384
static var _checked:=false
static var _ready:=false
var _index:=-1
var qubits:=MIN_QUBITS
var _left:=PackedVector4Array()
var _right:=PackedVector4Array()
var _fade_from:=PackedVector4Array()
var _fade_start:=0.

func _init() -> void:
    _left.resize(BANDS.size())
    _right.resize(BANDS.size())

static func valid_count(value:Variant) -> bool:
    return (value is int or value is float) and value>=MIN_QUBITS and value<=MAX_QUBITS and value==int(value)

func configure(count:int,material:ShaderMaterial=null,seconds:=0.) -> bool:
    if not valid_count(count):return false
    _fade_from.clear()
    if count!=qubits:
        # Only interactive previews crossfade, using the last submitted
        # shader parameters. A second drag interrupts the first smoothly.
        if material!=null:
            for key in BANDS:_fade_from.append(material.get_shader_parameter(key))
            _fade_start=seconds
        qubits=count
        _index=-1
    return true

func transitioning() -> bool:
    return not _fade_from.is_empty()

static func _matches(path:String,digest:String)->bool:
    if not FileAccess.file_exists(path):return false
    var parent:=DirAccess.open(path.get_base_dir())
    if parent==null or parent.is_link(path.get_file()):return false
    var f:=FileAccess.open(path,FileAccess.READ)
    if f==null or f.get_length()>524288:return false
    f.close()
    return FileAccess.get_sha256(path)==digest

static func _descriptor(args:PackedStringArray)->String:
    # Like the IME, anchor sidecars to the launcher's absolute pack path.
    # Saved preferences can select a wallpaper, never a library path.
    var pack:=""
    var hash_arg:=""
    for i in args.size():
        if args[i].begins_with("--plyra-pack"):
            if args[i]!="--plyra-pack" or not pack.is_empty() or i+1>=args.size():return ""
            pack=args[i+1]
        if args[i].begins_with("--plyra-veil"):
            if not hash_arg.is_empty() or not args[i].begins_with("--plyra-veil="):return ""
            hash_arg=args[i]
    var digest:=hash_arg.trim_prefix("--plyra-veil=")
    if digest.length()!=64 or not digest.is_valid_hex_number(false):return ""
    if not pack.begins_with("/") or pack!=pack.simplify_path() or not FileAccess.file_exists(pack):return ""
    if pack.get_file()!="plyra-mobile.pck":return ""
    var parent:=DirAccess.open(pack.get_base_dir())
    if parent==null or parent.is_link(pack.get_file()) or parent.is_link("native"):return ""
    var folder:=pack.get_base_dir().path_join("native")
    var descriptor:=folder.path_join("plyra_veil.gdextension")
    var binary:="libplyra_veil.dylib" if OS.get_name()=="macOS" else "libplyra_veil.so"
    if not _matches(descriptor,DESCRIPTOR_SHA256) or not _matches(folder.path_join(binary),digest):return ""
    return descriptor

static func available()->bool:
    if _checked:return _ready
    _checked=true
    var args:=OS.get_cmdline_user_args()
    if not ProjectSettings.get_setting("application/plyra/resource_pack",false) and not "--verify" in args:return false
    if not OS.get_name() in ["macOS","Linux"] or not OS.has_feature("arm64"):return false
    var path:=_descriptor(args)
    if path.is_empty():return false
    var status:=GDExtensionManager.load_extension(path)
    if not status in [GDExtensionManager.LOAD_STATUS_OK,GDExtensionManager.LOAD_STATUS_ALREADY_LOADED]:return false
    _ready=ClassDB.class_has_method(&"PlyraVeilField",&"sample_band")
    return _ready

func _sample(index:int,band:int)->Vector4:
    var lanes:Color=ClassDB.class_call_static(&"PlyraVeilField",&"sample_band",float(index%CYCLE)*INTERVAL,qubits,band)
    return Vector4(lanes.r,lanes.g,lanes.b,lanes.a)

func at(seconds:float,band:=0)->Vector4:
    if band<0 or band>=BANDS.size() or band*4>=qubits:return Vector4.ZERO
    # No timer or worker. One new circuit point per tick. Seeking, changing
    # the wire count or resuming cannot accumulate a backlog of missed ticks.
    var t:=seconds/INTERVAL
    var cursor:=floori(t)%CYCLE
    if cursor!=_index:
        var adjacent:=_index>=0 and cursor==(_index+1)%CYCLE
        for i in ceili(qubits/4.):
            _left[i]=_right[i] if adjacent else _sample(cursor,i)
            _right[i]=_sample(cursor+1,i)
        _index=cursor
    return _left[band].lerp(_right[band],t-floor(t))

func upload(material:ShaderMaterial,seconds:float,reset:=false) -> void:
    if not _fade_from.is_empty():
        var elapsed:=fposmod(seconds-_fade_start,CYCLE*INTERVAL)
        var amount:=smoothstep(0.,.16,elapsed)
        for i in BANDS.size():
            material.set_shader_parameter(BANDS[i],_fade_from[i].lerp(at(seconds,i),amount))
        if amount>=1.:_fade_from.clear()
        return
    # Reset inactive bands once when switching, never on the per-frame path.
    for i in (BANDS.size() if reset else ceili(qubits/4.)):
        material.set_shader_parameter(BANDS[i],at(seconds,i))

# FVPROV1 5430 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI1YWM2NjQwZmM3ZTQxNDU1MjkyM2QwMjg5MzUxZjlkY2ZjMDg3ZDQ0NWEzMGNhNjc1NTUwOWM4NTNmYWM0ZDcxIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3ZlaWxfZmllbGQuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiJlZDg5YjZlOGI4NmNhYTQzNTIyYmZiNDZiMmQ0MDllYTllNDBlYmM0MmE3OWU5ZDBlMGQ1MWJjYWZiN2YzZGE3NDBhMDAyMmNiZTUyZjA1Y2NlZTVlMzliOGNjY2JlMDkxOWFmOTc1MDk0MjJlN2RjYWFmOGE2ZmE2NjJmZmMwYyJ9XX1d FVPROV1-END
