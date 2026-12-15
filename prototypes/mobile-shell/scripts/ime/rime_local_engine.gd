# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Real application-local Rime. No editor/native document/context, network or OS IME.
## macOS arm64 remains pinned. Linux requires an explicit trusted build receipt
## and exact adjacent ELF sidecar; preparation is not OS-wide IME acceptance.
const Contract=preload("res://scripts/ime/local_composition_outcome_v2.gd")
const Mapper=preload("res://scripts/ime/rime_observation_v2.gd")
const StrictJson=preload("res://scripts/shared/strict_json.gd")
const Preflight=preload("res://scripts/ime/rime_resource_preflight.gd")
const ASSET_ROOT="res://assets/ime-rime/"
const MANIFEST_URI=ASSET_ROOT+"manifest.json"
const MANIFEST_SHA="dc02ff4e5454af979495bd9ccaf4df2a09dbb8ebc081c2b39cb1eac5b51e946b"
const LEGACY_MANIFEST_SHA="7784463ee8b3f807515267ab549013436ef05b290c2c7a6ebc651646757cb5f7"
const PREBUILT_NAMES=["default.yaml","melt_eng.schema.yaml","melt_eng.table.bin","melt_eng.prism.bin","melt_eng.reverse.bin","plyra_pinyin.schema.yaml","plyra_pinyin.table.bin","plyra_pinyin.prism.bin","plyra_pinyin.reverse.bin"]
const NATIVE_NAMES=["plyra_rime.gdextension","libplyra_rime.dylib","librime.1.17.0.dylib"]
const DATA_NAMES=["default.yaml","plyra_pinyin.schema.yaml","plyra_pinyin.dict.yaml","melt_eng.schema.yaml","melt_eng.dict.yaml","cn_dicts/8105.dict.yaml","cn_dicts/base.dict.yaml","en_dicts/en.dict.yaml","en_dicts/en_ext.dict.yaml"]
const MAX_MANIFEST_BYTES=65536
const MAX_DATA_BYTES=20971520
const MAX_DATA_TOTAL=33554432
const MAX_PROFILE_FILES=256
const MAX_PROFILE_BYTES=134217728
const MAX_PROFILE_DIRECTORIES=64
const LINUX_NATIVE_NAMES=["plyra_rime.gdextension","libplyra_rime.so","librime.1.17.0.so"]
const LINUX_GODOT_CPP_COMMIT="507ed9d840c01a3c5b2a39af8bb4000bfac30bf5"
const MAC_BRIDGE_SHA="3c148443592f7f63d6a2f369adc37f1076dd0201ff95a126ed497d0e43885345"
const LINUX_BRIDGE_SHA="991ef4b9ebe233d4ce1edcc7fd2c40291105655d10fbeac7fa3a8a77fdf93df5"
const PREBUILT_CANONICAL_SHA="88f959120abd3022428da1d823b3d0ac88eccbd89f9b7608734b6bc480efec25"
const PREBUILT_LINUX_SHA="3c00f8b3b9504b645799b7c3d25a8fad4e14e28441363c519c173398640c3ee6"
const MAX_LINUX_NATIVE_BYTES=268435456
const MAX_LINUX_NATIVE_TOTAL=536875008
const MAX_LINUX_DESCRIPTOR_BYTES=4096
const MAX_LINUX_RECEIPT_BYTES=32768 # The shared strict parser's existing bound.
const LINUX_RECEIPT_FIELDS=["schema","version","mode","architecture","godot_api","godot_cpp_commit","rime_version","output_native_files","production_ready","godot_started","os_ime","downloads","accepted","source_dependency_stable","native_files","source_overlay","abi_probe"]
const LINUX_RECEIPT_DIAGNOSTICS=["sdk_build_command","requirements","abi_checks","remaining","scope","phases","runner_sha256","sources_before","sources_after"]
var _native:RefCounted
var _manifest:Dictionary={}
var _initialized:=false
var _calling:=false
var _foreground:=true
var _reason:="not_initialized"
var _profile:=""
var _extension:=""
var _created_profile:=false
var _profile_nonce:=""
var _cleanup_reason:=""
var _linux_parameters: Dictionary={}
var _linux_manifest: Dictionary={}
var _prebuilt_cache:=""
var _preflight_job: RefCounted
var _preflight_generation: int=0
var _preflight_plan: Dictionary={}

static func _main()->bool:return OS.get_thread_caller_id()==OS.get_main_thread_id()
static func _no(reason:String)->Dictionary:return {"accepted":false,"reason":reason}
static func _integer(raw:Variant,maximum:int)->bool:
    return (raw is int or raw is float) and is_finite(float(raw)) and raw==floor(float(raw)) and raw>=0 and raw<=maximum

static func _fixed(raw: Variant,keys: Array) -> bool:
    if not raw is Dictionary or raw.size()!=keys.size(): return false
    for key in keys:
        if not raw.has(key): return false
    return true

static func _digest(raw: Variant) -> bool:
    if not raw is String or raw.length()!=64: return false
    for character in raw:
        if not character in "0123456789abcdef": return false
    return true

static func linux_descriptor(architecture: String) -> String:
    if architecture not in ["arm64","x86_64"]: return ""
    return '[configuration]\nentry_symbol="plyra_local_rime_init"\ncompatibility_minimum="4.7"\nreloadable=false\n[libraries]\nlinux.debug.%s="libplyra_rime.so"\nlinux.release.%s="libplyra_rime.so"\n' % [architecture,architecture]

static func validate_linux_descriptor(raw: Variant,architecture: String) -> bool:
    var expected:=linux_descriptor(architecture).to_utf8_buffer()
    return raw is PackedByteArray and not expected.is_empty() and raw.size()<=MAX_LINUX_DESCRIPTOR_BYTES and raw==expected

static func validate_linux_elf(raw: Variant,architecture: String) -> bool:
    if not raw is PackedByteArray or raw.size()!=64 or architecture not in ["arm64","x86_64"]: return false
    if raw.slice(0,7)!=PackedByteArray([127,69,76,70,2,1,1]): return false
    if raw[16]!=3 or raw[17]!=0 or raw[20]!=1 or raw[21]!=0 or raw[22]!=0 or raw[23]!=0 or raw[52]!=64 or raw[53]!=0: return false
    return (int(raw[18])|(int(raw[19])<<8))==(183 if architecture=="arm64" else 62)

static func validate_linux_receipt(raw: Variant,os_name: String,architecture: String,version: Dictionary) -> Dictionary:
    # Pure projection. Diagnostic fields never become paths, code or authority.
    if os_name!="Linux" or architecture not in ["arm64","x86_64"]: return _no("linux_platform")
    if not _fixed(version,["major","minor","patch"]): return _no("godot_version")
    for key in ["major","minor","patch"]:
        if not version[key] is int: return _no("godot_version")
    # Runtime version is independent of the bridge’s minimum 4.7 API.
    if version.major!=4 or version.minor!=8 or version.patch!=0: return _no("godot_version")
    if not raw is Dictionary: return _no("linux_receipt_shape")
    var compiled: bool=raw.get("version")==2
    if raw.size()>LINUX_RECEIPT_FIELDS.size()+LINUX_RECEIPT_DIAGNOSTICS.size()+int(compiled): return _no("linux_receipt_shape")
    for key in LINUX_RECEIPT_FIELDS:
        if not raw.has(key): return _no("linux_receipt_shape")
    for key in raw:
        if compiled and key=="prebuilt": continue
        if not key is String or (key not in LINUX_RECEIPT_FIELDS and key not in LINUX_RECEIPT_DIAGNOSTICS): return _no("linux_receipt_shape")
    for key in ["schema","mode","architecture","godot_api","godot_cpp_commit","rime_version"]:
        if not raw[key] is String: return _no("linux_receipt_type")
    if raw.schema!="plyra.mobile.linux-rime-preparation" or not _integer(raw.version,2) or raw.version<1 or raw.mode!="build" or raw.architecture!=architecture or raw.godot_api!="4.7" or raw.godot_cpp_commit!=LINUX_GODOT_CPP_COMMIT or raw.rime_version!="1.17.0": return _no("linux_build_pin")
    for key in ["accepted","source_dependency_stable","production_ready","godot_started","os_ime","downloads"]:
        if not raw[key] is bool: return _no("linux_receipt_type")
    if not raw.accepted or not raw.source_dependency_stable or raw.production_ready or raw.godot_started or raw.os_ime or raw.downloads: return _no("linux_build_unaccepted")
    if not raw.output_native_files is Array or raw.output_native_files!=LINUX_NATIVE_NAMES or not _fixed(raw.native_files,LINUX_NATIVE_NAMES): return _no("linux_native_files")
    var total:=0
    for name in LINUX_NATIVE_NAMES:
        var item: Variant=raw.native_files[name]
        var maximum: int=MAX_LINUX_DESCRIPTOR_BYTES if name=="plyra_rime.gdextension" else MAX_LINUX_NATIVE_BYTES
        if not _fixed(item,["bytes","sha256"]) or not _integer(item.bytes,maximum) or item.bytes<(1 if name=="plyra_rime.gdextension" else 64) or not _digest(item.sha256): return _no("linux_native_budget")
        total+=int(item.bytes)
        if total>MAX_LINUX_NATIVE_TOTAL: return _no("linux_native_budget")
    if not _fixed(raw.source_overlay,["canonical_sha256","linux_sha256","change"]): return _no("linux_source_pin")
    for key in ["canonical_sha256","linux_sha256","change"]:
        if not raw.source_overlay[key] is String: return _no("linux_source_pin")
    var original: String=PREBUILT_CANONICAL_SHA if compiled else MAC_BRIDGE_SHA
    var bridge: String=PREBUILT_LINUX_SHA if compiled else LINUX_BRIDGE_SHA
    if compiled:
        if not _valid_tables(raw.get("prebuilt"),raw.native_files["librime.1.17.0.so"].sha256): return _no("linux_tables")
    if raw.source_overlay.canonical_sha256!=original or raw.source_overlay.linux_sha256!=bridge or raw.source_overlay.change!="exact one dlopen filename, dylib -> so": return _no("linux_source_pin")
    if not _fixed(raw.abi_probe,["accepted","api_shape","version_is_1_17_0"]): return _no("linux_abi")
    for key in raw.abi_probe:
        if not raw.abi_probe[key] is bool or not raw.abi_probe[key]: return _no("linux_abi")
    var value:={"architecture":architecture,"godot_api":"4.7","rime_version":"1.17.0","bridge_source_sha256":bridge,"native_files":raw.native_files.duplicate(true),"descriptor":linux_descriptor(architecture)}
    if compiled: value["prebuilt"]=raw.prebuilt.duplicate(true)
    return {"accepted":true,"value":value}

static func _linux_parameter_shape(raw: Variant) -> bool:
    return _fixed(raw,["receipt_path","receipt_sha256"]) and raw.receipt_path is String and raw.receipt_path.length()<=4096 and raw.receipt_path.is_absolute_path() and raw.receipt_path.simplify_path()==raw.receipt_path and not raw.receipt_path.contains("\\") and raw.receipt_path.get_extension()=="json" and _digest(raw.receipt_sha256)

static func parse_linux_sidecar_arguments(raw: Variant) -> Dictionary:
    if not raw is Array and not raw is PackedStringArray: return _no("linux_arguments")
    if raw.size()>128: return _no("linux_arguments")
    var value: Dictionary={}
    var skip:=false
    for index in range(raw.size()):
        if not raw[index] is String or raw[index].length()>4096: return _no("linux_arguments")
        if skip: skip=false;continue
        var argument: String=raw[index]
        if not argument.begins_with("--plyra-linux-ime"): continue
        var key: String="receipt_path" if argument=="--plyra-linux-ime-receipt" else ("receipt_sha256" if argument=="--plyra-linux-ime-sha256" else "")
        if key.is_empty() or value.has(key) or index+1>=raw.size(): return _no("linux_arguments")
        value[key]=raw[index+1];skip=true
    if value.is_empty(): return {"accepted":true,"value":{}}
    return {"accepted":true,"value":value.duplicate(true)} if _linux_parameter_shape(value) else _no("linux_arguments")

static func _linux_architecture() -> String:
    if OS.get_name()!="Linux": return ""
    if OS.has_feature("arm64"): return "arm64"
    if OS.has_feature("x86_64"): return "x86_64"
    return ""

func configure_linux_sidecar(parameters: Variant) -> Dictionary:
    # Trusted local launcher/host only. Never call with UI, preference or network
    # data. Configure cannot execute/load an extension or start an engine.
    if not _main(): return _no("wrong_thread")
    if _calling or _initialized or _native!=null or _created_profile or _preflight_job!=null: return _no("busy")
    if _linux_architecture().is_empty(): return _no("linux_platform")
    if not _linux_parameter_shape(parameters): return _no("linux_arguments")
    _linux_parameters=parameters.duplicate(true)
    return {"accepted":true}

func _read_linux_receipt(verify_binaries: bool=true) -> bool:
    var parameters:=_linux_parameters.duplicate(true)
    if parameters.is_empty():
        var supplied:=parse_linux_sidecar_arguments(OS.get_cmdline_user_args())
        if not supplied.accepted or supplied.value.is_empty(): return false
        parameters=supplied.value
    if not _linux_parameter_shape(parameters) or not _safe_absolute(parameters.receipt_path): return false
    var file:=FileAccess.open(parameters.receipt_path,FileAccess.READ)
    if file==null: return false
    var length:=file.get_length();file.close()
    if length<=0 or length>MAX_LINUX_RECEIPT_BYTES: return false
    var bytes:=_blob(parameters.receipt_path,{"bytes":length,"sha256":parameters.receipt_sha256},MAX_LINUX_RECEIPT_BYTES)
    if bytes.is_empty(): return false
    var decoded:=StrictJson.decode_json(bytes,MAX_LINUX_RECEIPT_BYTES)
    if decoded.error!=OK: return false
    var info:=Engine.get_version_info()
    var validated:=validate_linux_receipt(decoded.value,OS.get_name(),_linux_architecture(),{"major":info.major,"minor":info.minor,"patch":info.patch})
    if not validated.accepted: return false
    var directory: String=parameters.receipt_path.get_base_dir().path_join("ime-native")
    if not _safe_absolute(directory): return false
    var projected: Dictionary=validated.value
    for name in LINUX_NATIVE_NAMES:
        var path:=directory.path_join(name)
        var descriptor: Dictionary=projected.native_files[name]
        if not _safe_absolute(path): return false
        if name=="plyra_rime.gdextension":
            if not validate_linux_descriptor(_blob(path,descriptor,MAX_LINUX_DESCRIPTOR_BYTES),projected.architecture): return false
        elif verify_binaries and not _linux_binary_matches(path,descriptor,projected.architecture): return false
    projected["directory"]=directory
    _linux_manifest=projected
    return true

static func _linux_binary_matches(path: String,descriptor: Dictionary,architecture: String) -> bool:
    # Bounded streaming digest; never buffer an entire native library in RAM.
    if not _main() or not _fixed(descriptor,["bytes","sha256"]) or not _integer(descriptor.bytes,MAX_LINUX_NATIVE_BYTES) or descriptor.bytes<64 or not _digest(descriptor.sha256): return false
    var file:=FileAccess.open(path,FileAccess.READ)
    if file==null: return false
    if file.get_length()!=int(descriptor.bytes) or not validate_linux_elf(file.get_buffer(64),architecture): file.close();return false
    file.seek(0)
    var hash:=HashingContext.new()
    if hash.start(HashingContext.HASH_SHA256)!=OK: file.close();return false
    var remaining: int=int(descriptor.bytes)
    while remaining>0:
        var block:=file.get_buffer(mini(65536,remaining))
        if block.is_empty() or hash.update(block)!=OK: file.close();return false
        remaining-=block.size()
    var valid: bool=file.get_length()==int(descriptor.bytes) and file.get_error()==OK and hash.finish().hex_encode()==descriptor.sha256
    file.close();return valid

func capabilities()->Dictionary:
    return {"schema":2,"local":true,"network":false,"context":"composition_only","actions":Contract.V1.ACTIONS.duplicate(),"outcomes":Contract.OUTCOMES.duplicate()}

static func _safe_absolute(path:String)->bool:
    if not path.is_absolute_path() or path.simplify_path()!=path or path.contains("\\"):return false
    var cursor:="/"
    var parts:=path.substr(1).split("/",false)
    for index in range(parts.size()):
        var parent:=DirAccess.open(cursor)
        if parent==null or parent.is_link(parts[index]):return false
        cursor=cursor.path_join(parts[index])
    return true

static func _blob(path:String,item:Variant,maximum:int)->PackedByteArray:
    if not item is Dictionary or item.size()!=2 or not _integer(item.get("bytes"),maximum) or not item.get("sha256") is String or item.sha256.length()!=64:return PackedByteArray()
    var file:=FileAccess.open(path,FileAccess.READ)
    if file==null or file.get_length()!=int(item.bytes):return PackedByteArray()
    var raw:=file.get_buffer(int(item.bytes))
    if raw.size()!=int(item.bytes):return PackedByteArray()
    var hash:=HashingContext.new()
    if hash.start(HashingContext.HASH_SHA256)!=OK or hash.update(raw)!=OK or hash.finish().hex_encode()!=item.sha256:return PackedByteArray()
    return raw

func _read_manifest()->bool:
    var file:=FileAccess.open(MANIFEST_URI,FileAccess.READ)
    if file==null or file.get_length()>MAX_MANIFEST_BYTES or file.get_length()<=0:return false
    var raw:=file.get_buffer(file.get_length())
    var hash:=HashingContext.new()
    if hash.start(HashingContext.HASH_SHA256)!=OK or hash.update(raw)!=OK or hash.finish().hex_encode() not in [MANIFEST_SHA,LEGACY_MANIFEST_SHA]:return false
    var parsed:Variant=JSON.parse_string(raw.get_string_from_utf8())
    if not parsed is Dictionary or parsed.get("schema")!="plyra.mobile.ime-rime-assets" or parsed.get("version")!=1 or parsed.get("engine_version")!="1.17.0" or parsed.get("schema_id")!="plyra_pinyin":return false
    if not parsed.get("runtime_files") is Dictionary or parsed.runtime_files.size()!=DATA_NAMES.size() or not parsed.get("native_files") is Dictionary or parsed.native_files.size()!=NATIVE_NAMES.size():return false
    for name in DATA_NAMES:
        if not parsed.runtime_files.has("shared/"+name):return false
    for name in NATIVE_NAMES:
        if not parsed.native_files.has("native/"+name):return false
    if not parsed.get("bridge_source_sha256") is String or parsed.bridge_source_sha256.length()!=64:return false
    _manifest=parsed.duplicate(true);return true

static func _valid_tables(metadata: Variant,engine_sha: String) -> bool:
    if not _fixed(metadata,["format","identity","engine_sha256","files"]) or not _integer(metadata.format,1) or metadata.format!=1 or not _digest(metadata.identity) or not _digest(metadata.engine_sha256): return false
    if metadata.engine_sha256!=engine_sha or not _fixed(metadata.files,PREBUILT_NAMES):return false
    var total:=0
    for name in PREBUILT_NAMES:
        var descriptor: Variant=metadata.files[name]
        if not _fixed(descriptor,["bytes","sha256"]) or not _integer(descriptor.bytes,MAX_DATA_BYTES) or descriptor.bytes<1 or not _digest(descriptor.sha256):return false
        total+=int(descriptor.bytes)
        if total>MAX_DATA_TOTAL:return false
    return true

func _read_prebuilt_cache(directory: String,verify_files: bool=true) -> bool:
    var metadata: Variant
    if OS.get_name()=="Linux":
        metadata=_linux_manifest.get("prebuilt")
        if not _valid_tables(metadata,_linux_manifest.native_files["librime.1.17.0.so"].sha256):return false
    else:
        var platforms: Variant=_manifest.get("prebuilt")
        if not _fixed(platforms,["macos.arm64"]): return false
        metadata=platforms["macos.arm64"]
        if not _valid_tables(metadata,_manifest.native_files["native/librime.1.17.0.dylib"].sha256):return false
    var cache:=directory.get_base_dir().path_join("ime-prebuilt/"+metadata.identity)
    if not _safe_absolute(cache): return false
    var folder:=DirAccess.open(cache)
    if folder==null: return false
    folder.include_hidden=true
    if not folder.get_directories().is_empty(): return false
    var names:=folder.get_files();names.sort()
    var expected:=PackedStringArray(PREBUILT_NAMES);expected.sort()
    if names!=expected: return false
    for name in PREBUILT_NAMES:
        var descriptor: Variant=metadata.files[name]
        var path:=cache.path_join(name)
        if not _safe_absolute(path): return false
        if not verify_files: continue
        var file:=FileAccess.open(path,FileAccess.READ)
        if file==null: return false
        if file.get_length()!=int(descriptor.bytes): file.close();return false
        var hash:=HashingContext.new()
        if hash.start(HashingContext.HASH_SHA256)!=OK: file.close();return false
        var remaining: int=int(descriptor.bytes)
        while remaining>0:
            var block:=file.get_buffer(mini(65536,remaining))
            if block.is_empty() or hash.update(block)!=OK: file.close();return false
            remaining-=block.size()
        var valid: bool=file.get_length()==int(descriptor.bytes) and file.get_error()==OK and hash.finish().hex_encode()==descriptor.sha256
        file.close()
        if not valid: return false
    _prebuilt_cache=cache
    return true

func _native_directory()->String:
    # Godot consumes its built-in pack flag. The trusted launcher supplies a
    # separate user argument as the absolute adjacent-native location anchor.
    var args:=OS.get_cmdline_user_args()
    var main_pack:=""
    var supplied:=false
    for index in range(args.size()):
        if args[index].begins_with("--plyra-pack"):
            if args[index]!="--plyra-pack" or supplied or index+1>=args.size():return ""
            supplied=true
            main_pack=args[index+1]
    var packaged:Variant=ProjectSettings.get_setting("application/plyra/resource_pack",false)
    if not packaged is bool:return ""
    if supplied:
        # Native libraries cannot be loaded from PCK. Never fall back to an
        # unrelated source/research directory when this explicit sidecar is absent.
        if not main_pack.is_absolute_path() or not _safe_absolute(main_pack) or not FileAccess.file_exists(main_pack):return ""
        return main_pack.get_base_dir().path_join("ime-native")
    # An empty global resource root is the observed standalone PCK context.
    # It has no source directory fallback, and requires the explicit anchor.
    if packaged or ProjectSettings.globalize_path("res://").is_empty():return ""
    return ProjectSettings.globalize_path(ASSET_ROOT+"native")

func _prepare_profile()->bool:
    if _created_profile:return false
    var base:=ProjectSettings.globalize_path("user://ime-rime")
    if not _safe_absolute(base):return false
    if DirAccess.make_dir_recursive_absolute(base)!=OK:return false
    if FileAccess.set_unix_permissions(base,FileAccess.UNIX_READ_OWNER|FileAccess.UNIX_WRITE_OWNER|FileAccess.UNIX_EXECUTE_OWNER)!=OK:return false
    var random:=Crypto.new().generate_random_bytes(16)
    if random.size()!=16:return false
    var candidate:=base.path_join("deploy-"+random.hex_encode())
    if DirAccess.make_dir_absolute(candidate)!=OK:return false
    _profile=candidate;_profile_nonce=random.hex_encode();_created_profile=true
    if not _safe_absolute(_profile):return false
    if FileAccess.set_unix_permissions(_profile,FileAccess.UNIX_READ_OWNER|FileAccess.UNIX_WRITE_OWNER|FileAccess.UNIX_EXECUTE_OWNER)!=OK:return false
    if not _prebuilt_cache.is_empty():
        # Compiled configuration and tables live in the verified read-only
        # sidecar. Runtime keeps only this process's fresh empty private data.
        var shared:=_profile.path_join("shared")
        return DirAccess.make_dir_absolute(shared)==OK and FileAccess.set_unix_permissions(shared,FileAccess.UNIX_READ_OWNER|FileAccess.UNIX_WRITE_OWNER|FileAccess.UNIX_EXECUTE_OWNER)==OK
    var total:=0
    for name in DATA_NAMES:
        var descriptor:Dictionary=_manifest.runtime_files["shared/"+name]
        var raw:=_blob(ASSET_ROOT+"shared/"+name,descriptor,MAX_DATA_BYTES)
        if raw.is_empty():return false
        total+=raw.size()
        if total>MAX_DATA_TOTAL:return false
        var path:=_profile.path_join("shared/"+name)
        if DirAccess.make_dir_recursive_absolute(path.get_base_dir())!=OK or not _safe_absolute(path):return false
        var file:=FileAccess.open(path,FileAccess.WRITE)
        if file==null:return false
        file.store_buffer(raw)
        if file.get_error()!=OK:return false
        file.close()
        if FileAccess.set_unix_permissions(path,FileAccess.UNIX_READ_OWNER|FileAccess.UNIX_WRITE_OWNER)!=OK:return false
        if _blob(path,descriptor,MAX_DATA_BYTES).is_empty():return false
    return true

func _profile_inventory(path:String,folders:Array[String],files:Array[Dictionary],budget:Dictionary,depth:int)->bool:
    if depth>8 or not path.begins_with(_profile+"/") and path!=_profile or not _safe_absolute(path):return false
    var directory:=DirAccess.open(path)
    if directory==null:return false
    directory.include_hidden=true
    folders.append(path)
    if folders.size()>MAX_PROFILE_DIRECTORIES:return false
    var names:=directory.get_files();names.sort()
    for name in names:
        if name.is_empty() or name in [".",".."] or name.get_file()!=name or name.length()>240 or directory.is_link(name):return false
        var file_path:=path.path_join(name)
        if not _safe_absolute(file_path) or not FileAccess.file_exists(file_path):return false
        var file:=FileAccess.open(file_path,FileAccess.READ)
        if file==null:return false
        var size:=file.get_length();file.close()
        budget["bytes"]=int(budget.bytes)+size
        files.append({"path":file_path,"bytes":size})
        if files.size()>MAX_PROFILE_FILES or int(budget.bytes)>MAX_PROFILE_BYTES:return false
    names=directory.get_directories();names.sort()
    for name in names:
        if name.is_empty() or name in [".",".."] or name.get_file()!=name or name.length()>240 or directory.is_link(name):return false
        if not _profile_inventory(path.path_join(name),folders,files,budget,depth+1):return false
    return _safe_absolute(path)

func _cleanup_profile()->bool:
    _cleanup_reason=""
    if not _created_profile:return true
    var base:=ProjectSettings.globalize_path("user://ime-rime")
    if _profile_nonce.length()!=32 or _profile!=base.path_join("deploy-"+_profile_nonce) or not _safe_absolute(_profile):
        _cleanup_reason="profile_identity";return false
    for index in range(_profile_nonce.length()):
        if not _profile_nonce.substr(index,1) in "0123456789abcdef":_cleanup_reason="profile_nonce";return false
    if not DirAccess.dir_exists_absolute(_profile):
        _cleanup_reason="profile_missing";return false
    var folders:Array[String]=[];var files:Array[Dictionary]=[];var budget:Dictionary={"bytes":0}
    if not _profile_inventory(_profile,folders,files,budget,0):_cleanup_reason="profile_inventory";return false
    var checked_folders:Array[String]=[];var checked_files:Array[Dictionary]=[];var checked_budget:Dictionary={"bytes":0}
    if not _profile_inventory(_profile,checked_folders,checked_files,checked_budget,0) or folders!=checked_folders or files!=checked_files or budget!=checked_budget:
        _cleanup_reason="profile_changed";return false
    # This instance created this exact nonce directory; no parent/profile sweep.
    # Recheck ancestry before each removal and refuse any encountered symlink.
    for item in files:
        if not _safe_absolute(item.path) or not FileAccess.file_exists(item.path):_cleanup_reason="profile_changed";return false
        var file:=FileAccess.open(item.path,FileAccess.READ)
        if file==null:_cleanup_reason="profile_changed";return false
        var size:=file.get_length();file.close()
        if size!=item.bytes or DirAccess.remove_absolute(item.path)!=OK:_cleanup_reason="profile_remove";return false
    folders.reverse()
    for path in folders:
        if not _safe_absolute(path) or DirAccess.remove_absolute(path)!=OK:_cleanup_reason="profile_remove";return false
    _profile="";_profile_nonce="";_created_profile=false
    return true

func _stop_native()->bool:
    if _native==null:return true
    var closed:Variant=_native.shutdown()
    if not closed is Dictionary or closed.get("accepted")!=true:return false
    var state:Variant=_native.status()
    return state is Dictionary and state.get("owned")==false and state.get("active")==false

func _plan_resources()->Dictionary:
    if not _read_manifest(): return _no("asset_manifest")
    var directory: String=""
    var bridge_sha: String=_manifest.bridge_source_sha256
    var entries: Array=[]
    _prebuilt_cache=""
    if OS.get_name()=="Linux":
        if not _read_linux_receipt(false): return _no("linux_sidecar_unavailable")
        directory=_linux_manifest.directory;bridge_sha=_linux_manifest.bridge_source_sha256
        for name in LINUX_NATIVE_NAMES:
            var item: Dictionary=_linux_manifest.native_files[name]
            entries.append({"path":directory.path_join(name),"bytes":int(item.bytes),"sha256":item.sha256,
                "architecture":"" if name=="plyra_rime.gdextension" else _linux_manifest.architecture})
    else:
        directory=_native_directory()
        if directory.is_empty() or not _safe_absolute(directory): return _no("native_sidecar_unavailable")
        for name in NATIVE_NAMES:
            var item: Variant=_manifest.native_files["native/"+name]
            var path:=directory.path_join(name)
            if not _fixed(item,["bytes","sha256"]) or not _integer(item.bytes,MAX_DATA_BYTES) or item.bytes<1 or not _digest(item.sha256) or not _safe_absolute(path): return _no("native_asset_mismatch")
            entries.append({"path":path,"bytes":int(item.bytes),"sha256":item.sha256})
    var tables:Dictionary=_linux_manifest.get("prebuilt",{}) if OS.get_name()=="Linux" else _manifest.get("prebuilt",{}).get("macos.arm64",{})
    if not tables.is_empty():
        if not _read_prebuilt_cache(directory,false): return _no("prebuilt_cache_invalid")
        for name in PREBUILT_NAMES:
            var item: Dictionary=tables.files[name]
            entries.append({"path":_prebuilt_cache.path_join(name),"bytes":int(item.bytes),"sha256":item.sha256})
    return {"accepted":true,"directory":directory,"bridge_sha":bridge_sha,"cache":_prebuilt_cache,"entries":entries}

func request_initialize()->Dictionary:
    if not _main(): return _no("wrong_thread")
    if _calling: return _no("busy")
    if _initialized: return {"accepted":true,"pending":false,"generation":_preflight_generation}
    if _preflight_job!=null: return {"accepted":true,"pending":true,"generation":_preflight_generation}
    if Engine.is_editor_hint(): return _no("editor_hint")
    if not _foreground: return _no("background")
    if (not OS.has_feature("macos") or not OS.has_feature("arm64")) and _linux_architecture().is_empty():
        _reason="unsupported_platform";return _no(_reason)
    _calling=true
    var plan:=_plan_resources()
    _calling=false
    if not plan.get("accepted",false):
        _reason=str(plan.get("reason","unavailable"));return plan
    _preflight_generation+=1
    _preflight_plan=plan
    _preflight_job=Preflight.new(plan.entries)
    if not _preflight_job.start():
        _preflight_job=null;_preflight_plan={};_reason="preflight_start"
        return _no(_reason)
    _reason="preparing"
    return {"accepted":true,"pending":true,"generation":_preflight_generation}

func poll_initialize()->Dictionary:
    if not _main(): return _no("wrong_thread")
    if _calling: return _no("busy")
    if _initialized: return {"accepted":true,"pending":false,"generation":_preflight_generation}
    if _preflight_job==null: return _no(_reason)
    if not _preflight_job.completed(): return {"accepted":true,"pending":true,"generation":_preflight_generation}
    var job: RefCounted=_preflight_job
    var verified: Dictionary=job.result()
    var plan: Dictionary=_preflight_plan
    _preflight_job=null;_preflight_plan={}
    if not verified.get("accepted",false):
        _reason=str(verified.get("reason","preflight_canceled"));return _no(_reason)
    _calling=true
    var current: bool=Preflight.still_current(verified.stamps)
    # Repeat the exact directory inventory and no-symlink checks before native
    # activation; all large content reads and hashes have already completed.
    if current and not str(plan.cache).is_empty(): current=_read_prebuilt_cache(plan.directory,false)
    var result: Dictionary=_no("preflight_changed")
    if current and _foreground:
        _prebuilt_cache=plan.cache
        result=_activate_resources(plan.directory,plan.bridge_sha,true)
    if not result.get("accepted",false):
        if _stop_native():
            _native=null
            if not _cleanup_profile(): result["cleanup_reason"]=_cleanup_reason
        else: result["cleanup_reason"]="native_shutdown"
    _calling=false
    _reason="" if result.get("accepted",false) else str(result.get("reason","unavailable"))
    result["pending"]=false
    result["generation"]=_preflight_generation
    result["preflight_bytes"]=verified.bytes
    result["preflight_worker_us"]=verified.worker_us
    return result

func cancel_initialize()->Dictionary:
    if not _main(): return _no("wrong_thread")
    if _calling: return _no("busy")
    _preflight_generation+=1
    if _preflight_job!=null: _preflight_job.cancel()
    # Worker owns only its file plan; it cannot publish into this engine or
    # initialize Rime. Its one-shot main-thread reaper closes the pool task.
    _preflight_job=null;_preflight_plan={}
    if not _initialized: _reason="not_initialized"
    return {"accepted":true}

func initialize()->Dictionary:
    # Explicit synchronous compatibility API; interactive consumers use request/poll.
    if not _main():return _no("wrong_thread")
    if _calling or _preflight_job!=null:return _no("busy")
    if _initialized:return {"accepted":true}
    if Engine.is_editor_hint():return _no("editor_hint")
    if (not OS.has_feature("macos") or not OS.has_feature("arm64")) and _linux_architecture().is_empty():
        _reason="unsupported_platform";return _no(_reason)
    _calling=true
    var result:=_initialize_once()
    if result.get("accepted")!=true:
        if _stop_native():
            _native=null
            if not _cleanup_profile():result["cleanup_reason"]=_cleanup_reason
        else:result["cleanup_reason"]="native_shutdown"
    _calling=false
    _reason="" if result.get("accepted")==true else str(result.get("reason","unavailable"))
    return result

func _initialize_once()->Dictionary:
    if not _read_manifest():return _no("asset_manifest")
    var linux: bool=OS.get_name()=="Linux"
    var directory: String=""
    var bridge_sha: String=_manifest.bridge_source_sha256
    if linux:
        if not _read_linux_receipt(): return _no("linux_sidecar_unavailable")
        directory=_linux_manifest.directory;bridge_sha=_linux_manifest.bridge_source_sha256
    else:
        directory=_native_directory()
        if directory.is_empty() or not _safe_absolute(directory):return _no("native_sidecar_unavailable")
        for name in NATIVE_NAMES:
            var path:=directory.path_join(name)
            if not _safe_absolute(path) or _blob(path,_manifest.native_files["native/"+name],MAX_DATA_BYTES).is_empty():return _no("native_asset_mismatch")
    return _activate_resources(directory,bridge_sha)

func _activate_resources(directory: String,bridge_sha: String,verified: bool=false)->Dictionary:
    # GDExtension/ClassDB and all native Rime calls remain on main.
    if not _main(): return _no("wrong_thread")
    _extension=directory.path_join("plyra_rime.gdextension")
    # Godot keys loaded extensions by the supplied path, including resource URIs.
    # Reuse an editor-discovered URI for this exact pinned absolute file.
    for loaded_key in GDExtensionManager.get_loaded_extensions():
        if ProjectSettings.globalize_path(loaded_key).simplify_path()==_extension:
            _extension=loaded_key
            break
    if not GDExtensionManager.is_extension_loaded(_extension):GDExtensionManager.load_extension(_extension)
    if not GDExtensionManager.is_extension_loaded(_extension) or not ClassDB.class_exists("PlyraLocalRime"):return _no("native_extension_unavailable")
    var object:Variant=ClassDB.instantiate("PlyraLocalRime")
    if not object is RefCounted:return _no("native_class")
    _native=object
    var state:Variant=_native.status()
    if not state is Dictionary or state.get("bridge_source_sha256")!=bridge_sha or state.get("engine_version")!="1.17.0":
        return _no("native_build_mismatch")
    if not verified: _prebuilt_cache=""
    if (_linux_manifest.has("prebuilt") if OS.get_name()=="Linux" else _manifest.has("prebuilt")):
        if not _native.has_method("initialize_prebuilt") or (not verified and not _read_prebuilt_cache(directory)): return _no("prebuilt_cache_invalid")
    if not _prepare_profile():return _no("dictionary_copy")
    var installed:Variant=_native.initialize_prebuilt(_profile,_prebuilt_cache) if not _prebuilt_cache.is_empty() else _native.initialize(_profile)
    if not installed is Dictionary or not installed.get("accepted") is bool or not installed.accepted:
        return _no(str(installed.get("reason","dictionary_deploy")) if installed is Dictionary else "native_result")
    var foreground_result:Variant=_native.set_foreground(_foreground)
    if not foreground_result is Dictionary or foreground_result.get("accepted")!=true:
        return _no("native_foreground")
    _initialized=true
    return {"accepted":true}

func begin_field(epoch:Variant,sensitive:Variant=false)->Dictionary:
    if not _main():return _no("wrong_thread")
    if _calling:return _no("busy")
    if not _initialized or _native==null:return _no(_reason if not _reason.is_empty() else "unavailable")
    if not Contract.V1.counter(epoch) or not sensitive is bool:return _no("field_type")
    _calling=true
    var result:Variant=_native.begin_field(epoch,sensitive)
    _calling=false
    return result if result is Dictionary else _no("native_result")

func perform(packet:Variant)->Dictionary:
    if not _main():return _no("wrong_thread")
    if _calling:return _no("busy")
    if not _initialized or _native==null:return _no("unavailable")
    var verified:Dictionary=Contract.packet(packet)
    if not verified.accepted:return verified
    _calling=true
    var reply:Variant=_native.perform(verified.value)
    if not reply is Dictionary or not reply.get("accepted") is bool or not reply.accepted:
        _calling=false;return _no(str(reply.get("reason","native_result")) if reply is Dictionary else "native_result")
    var normalized:Dictionary=Mapper.normalize(verified.value,reply.get("observation"))
    if not normalized.accepted:
        _native.end_field();_calling=false;return _no("engine_observation")
    _calling=false
    return {"accepted":true,"result":normalized.value}

func end_field()->Dictionary:
    if not _main():return _no("wrong_thread")
    if _calling:return _no("busy")
    if not _initialized or _native==null:return _no("unavailable")
    _calling=true
    var result:Variant=_native.end_field()
    _calling=false
    return result if result is Dictionary else _no("native_result")

func set_foreground(value:Variant)->Dictionary:
    if not _main():return _no("wrong_thread")
    if not value is bool:return _no("foreground_type")
    if _calling:return _no("busy")
    _foreground=value
    if not value: cancel_initialize()
    if not _initialized or _native==null:return {"accepted":true}
    _calling=true
    var result:Variant=_native.set_foreground(value)
    _calling=false
    return result if result is Dictionary else _no("native_result")

func status()->Dictionary:
    if not _main():return _no("wrong_thread")
    if _native!=null:
        var result:Variant=_native.status()
        if result is Dictionary:return result.duplicate(true)
    return {"accepted":true,"owned":false,"active":false,"foreground":_foreground,"generation":0,"field_epoch":-1,"reason":_reason,"initializing":_preflight_job!=null}

func shutdown()->Dictionary:
    if not _main():return _no("wrong_thread")
    if _calling:return _no("busy")
    cancel_initialize()
    _calling=true
    if not _stop_native():_calling=false;return _no("native_shutdown")
    _native=null;_initialized=false
    var cleaned:=_cleanup_profile()
    _calling=false;_reason="not_initialized"
    return {"accepted":true,"profile_cleanup":true} if cleaned else {"accepted":false,"reason":"profile_cleanup_refused","cleanup_reason":_cleanup_reason}

func dispose()->Dictionary:return shutdown()
