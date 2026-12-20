# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Each Color carries four signed field values, without color conversion.
## Band 0 drives the primary folds. The other bands hold a Z moment per
## added wire. Only the Aether driver computes or simulates any quantum state.
const MIN_QUBITS:=4
const MAX_QUBITS:=14
const BANDS:=[&"uField",&"uDetailA",&"uDetailB",&"uDetailC"]
const DESCRIPTOR_SHA256:="8eeffad8e4c35c0c8dc78560a89286b46defd02c9bbecf202dc141ddcdc7c96f"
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
    if not OS.get_name() in ["macOS","Linux"]:return false
    if not OS.has_feature("arm64") and not (OS.get_name()=="Linux" and OS.has_feature("x86_64")):return false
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

# FVPROV1 5509 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIzNGU0MmU2OWE1Y2Y2MmFkMGNiOGRiNjFjNzkyMzYwMWY5MmM2NWIzMjIzOTZlMzQ0MWQ5NzM2YWE4M2QwN2FmIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMCIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTIwVDE1OjQ1OjAwWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yMCIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NjcmlwdHMvdmVpbF9maWVsZC5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6ImI2NjE4YzQ1YzBmNGM3ZmUzMWNhOTVkYjYzNGMzZmU1YjQ5OGJhYjQ5ZTVkNTBiOWM5MDU5MmFiYzM1ZDM5ODRlZGU2N2M3NDI1YTg5N2FhN2M0MWIzMTcxNDgyNjI2NmNjMDMyNWE1YThiMGJhYzE1MjE0MzRkZTBkZjMyZDA1In1dfV0= FVPROV1-END
