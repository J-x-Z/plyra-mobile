# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Sole logical owner of the mobile shell. An app surface adapter remains separate.
const Store=preload("res://scripts/storage/mobile_store.gd")
const Recovery=preload("res://scripts/storage/storage_recovery.gd")
const Registry=preload("res://scripts/platform/application_registry.gd")
const Contract=preload("res://scripts/platform/application_contract.gd")
const StrictJson=preload("res://scripts/shared/strict_json.gd")
signal changed
signal window_removed(id: int)
const HOME:="home"
const FULLSCREEN:="fullscreen"
const TILING:="tiling"
# Overview has no foreground client. It is a presentation of the task list,
# never a saved workspace and never an implicit grant of keyboard focus.
const OVERVIEW:="overview"
var handheld:=false
const DEFAULT_EXTENT:=Vector2(.84,.82)
const WORLD_LIMIT:=100000.0
# Layout cues are transient. A saved position or user drag always wins.
var _automatic:Dictionary={}
const APPS:={"notes":"笔记","chat":"聊天","settings":"设置","files":"文件","terminal":"终端","browser":"浏览器","clock":"时钟","calculator":"计算器","photos":"照片","calendar":"日历","converter":"单位换算","performance":"系统监视器","weather":"天气","phone":"通话","messages":"信息","contacts":"联系人","camera":"相机"}
var application_registry:=Registry.new()
var mode:=HOME
var windows: Dictionary={}
var focused:=-1
var next_id:=1
var launch_pending:=-1
var pending_created:=false
var pending_previous_focus:=-1
var camera_offset:=Vector2.ZERO
var viewport_size:=Vector2(432,900)
var safe_top:=44.0
var safe_bottom:=24.0
var content_area:=Rect2()
var persisted:=true
var last_error: Error=OK
var restore_failed:=false
var storage_path:="user://mobile-layout-v1.json"
var storage_fingerprint:=Store.MISSING
var recovery_fingerprint:=""
func launch(app: String, new_instance: bool=false) -> int:
    var key:=Registry.builtin_key(app) if APPS.has(app) else app
    var metadata:=application_registry.resolve(key)
    # Legacy placeholders are explicit compatibility views, never processes.
    if metadata.is_empty() or (not metadata.launchable and metadata.kind!="legacy") or launch_pending>=0: return -1
    # A former legacy terminal tile resolves to the canonical built-in identity.
    # Compare the resolved key so aliases cannot open competing local sessions.
    key=metadata.key
    # Built-in documents intentionally retain one writer. A native application
    # backend can create distinct instances without duplicating a notes path.
    if new_instance and metadata.kind!="external": return -1
    pending_previous_focus=focused
    for id in windows:
        if not new_instance and windows[id].application_key==key:
            _refresh_record(windows[id],metadata)
            focused=id;launch_pending=id;pending_created=false;changed.emit();return id
    if windows.size()>=32 or next_id>1000000: return -1
    var id:=next_id;next_id+=1;pending_created=true
    var record:=_make_record(id,metadata,_free_location(windows))
    _automatic[id]=true
    record.created=Time.get_unix_time_from_system();windows[id]=record
    focused=id;launch_pending=id;changed.emit();return id
# Search from the first column after every close. The next app can fill a
# hole without changing any surviving app's position or explicit dimensions.
func _free_location(records:Dictionary) -> Vector2:
    var area:=display_area().size
    var extent:=(area*DEFAULT_EXTENT).max(Vector2.ONE)
    var gap:=clampf(minf(area.x,area.y)*.042,10.0,54.0)
    # At rest each centered window has an uninterrupted canvas margin. A
    # clipped strip of a neighbor's red close button must not fill that margin.
    var stride:=(extent+Vector2.ONE*gap).max((area+extent)*.5+Vector2.ONE).ceil()
    var occupied:Array[Rect2]=[]
    for item in records.values():
        var footprint:Vector2=extent if item.size==Vector2.ZERO else item.size.min(area)
        occupied.append(Rect2(item.position-footprint*.5,footprint).grow(gap-.5))
    var columns:=clampi(floori(WORLD_LIMIT/stride.x)+1,1,128)
    var rows:=clampi(floori(WORLD_LIMIT/stride.y)+1,1,128)
    for i in mini(columns*rows,256):
        var pos:=Vector2(i%columns,floori(float(i)/columns))*stride
        var candidate:=Rect2(pos-extent*.5,extent)
        var free:=true
        for rect in occupied:
            if rect.intersects(candidate):
                free=false
                break
        if free:return pos
    return Vector2.ZERO

func _make_record(id: int,metadata: Dictionary,position_value: Vector2) -> Dictionary:
    return {"id":id,"application_key":metadata.key,"kind":metadata.kind,"app":metadata.app_id,"title":metadata.title,"backend_id":metadata.backend_id,"app_ref":metadata.app_ref,"position":position_value,"size":Vector2.ZERO}
func _refresh_record(record: Dictionary,metadata: Dictionary) -> void:
    if record.application_key!=metadata.key or record.kind!=metadata.kind: return
    record.title=metadata.title
func refresh_metadata() -> void:
    var different:=false
    for record in windows.values():
        var metadata:=application_registry.resolve(record.application_key)
        if not metadata.is_empty() and metadata.kind==record.kind and record.title!=metadata.title:
            _refresh_record(record,metadata);different=true
    if different: changed.emit()
func finish_launch(id: int) -> bool:
    if id!=launch_pending or not windows.has(id): return false
    focused=id;launch_pending=-1;pending_created=false;mode=FULLSCREEN;changed.emit();return true
func cancel_launch(keep_created: bool=false) -> void:
    # A trusted Host transaction may retain its logical owner until close ACK.
    # This is a layout placeholder, never restored backend or input authority.
    if pending_created and not keep_created and windows.has(launch_pending):
        _automatic.erase(launch_pending)
        windows.erase(launch_pending);window_removed.emit(launch_pending)
    if launch_pending>=0:
        focused=pending_previous_focus if windows.has(pending_previous_focus) else -1
    launch_pending=-1;pending_created=false;changed.emit()
func show_overview() -> bool:
    if not handheld or launch_pending>=0: return false
    focused=-1
    mode=OVERVIEW
    changed.emit()
    return true

func enter_tiling() -> bool:
    if mode!=FULLSCREEN or focused<0 or not windows.has(focused): return false
    return show_workspace(focused)
func show_workspace(id:int) -> bool:
    # Choosing Running Apps from Home never briefly exposes a full-size
    # client or grants it a transient text-input lease.
    if launch_pending>=0 or not windows.has(id):return false
    focused=id;mode=TILING;camera_offset=windows[focused].position
    changed.emit();return true
func return_home() -> void:
    if launch_pending>=0:cancel_launch()
    mode=HOME;changed.emit()
func focus(id: int) -> bool:
    if not windows.has(id) or mode not in [FULLSCREEN,TILING]: return false
    if focused==id: return true
    focused=id;changed.emit();return true
func fullscreen(id: int) -> bool:
    if not windows.has(id): return false
    focused=id;mode=FULLSCREEN;changed.emit();return true
func close(id: int) -> bool:
    if not windows.has(id): return false
    _automatic.erase(id)
    windows.erase(id);window_removed.emit(id)
    if focused==id and handheld and mode in [FULLSCREEN,TILING]:
        # Never promote a hidden task to a visible, input-owning window.
        focused=-1
        mode=HOME
    if focused==id:
        focused=windows.keys().back() if not windows.is_empty() else -1
        if mode==TILING and focused>=0:
            var nearest:=INF
            var area:=display_area()
            for item in windows.values():
                var distance:float=camera_offset.distance_squared_to(item.position)
                if distance<nearest:
                    nearest=distance
                    focused=item.id
            # Do not strand the user on an empty canvas when the last
            # visible card closes. Keep already visible cards stationary.
            if not area.intersects(visible_rect(focused)):
                camera_offset=windows[focused].position
    if launch_pending==id: launch_pending=-1;pending_created=false
    if windows.is_empty() and mode!=OVERVIEW: mode=HOME
    changed.emit();return true
func pan(delta: Vector2) -> void:
    if mode!=TILING or not delta.is_finite(): return
    camera_offset-=delta;camera_offset=camera_offset.clamp(Vector2(-100000,-100000),Vector2(100000,100000));changed.emit()
func move_window(id: int,delta: Vector2) -> void:
    if mode!=TILING or not windows.has(id) or not delta.is_finite(): return
    if not delta.is_zero_approx():_automatic.erase(id)
    windows[id].position=(windows[id].position+delta).clamp(Vector2(-100000,-100000),Vector2(100000,100000));focused=id;changed.emit()
func resize_window(id: int,extent: Vector2) -> bool:
    if mode!=TILING or not windows.has(id) or not extent.is_finite() or extent.x<120 or extent.y<120 or extent.x>8192 or extent.y>8192: return false
    if windows[id].size==extent: return true
    _automatic.erase(id)
    windows[id].size=extent;focused=id;changed.emit();return true
func reset_window_size(id: int) -> bool:
    if not windows.has(id) or mode!=TILING: return false
    windows[id].size=Vector2.ZERO;changed.emit();return true
func resize(size: Vector2, area: Rect2 = Rect2()) -> void:
    if size.x<240 or size.y<240 or not size.is_finite(): return
    if area.has_area() and (not area.position.is_finite() or not area.size.is_finite() or not Rect2(Vector2.ZERO,size).encloses(area)): return
    var previous_size:=viewport_size
    var anchor:=focused if mode==TILING and windows.has(focused) else -1
    var offset:Vector2=windows[anchor].position-camera_offset if anchor>=0 else Vector2.ZERO
    viewport_size=size;content_area=area
    if area.has_area():
        safe_top=area.position.y;safe_bottom=size.y-area.end.y
    if previous_size!=size and not _automatic.is_empty():
        # Reflow only untouched auto cards. Preserve user-dragged locations,
        # old snapshots, and the point in the focused card below the finger.
        var staged:Dictionary={}
        for id in windows:
            if not _automatic.has(id):staged[id]=windows[id]
        for id in windows:
            if not _automatic.has(id):continue
            windows[id].position=_free_location(staged)
            staged[id]=windows[id]
        if anchor>=0:camera_offset=(windows[anchor].position-offset).clamp(Vector2.ONE*-WORLD_LIMIT,Vector2.ONE*WORLD_LIMIT)
    changed.emit()
func display_area() -> Rect2:
    return content_area if content_area.has_area() else Rect2(Vector2(0,safe_top),Vector2(viewport_size.x,maxf(1,viewport_size.y-safe_top-safe_bottom)))
func visible_rect(id: int,native_minimum: Vector2 = Vector2.ZERO) -> Rect2:
    if not windows.has(id): return Rect2()
    if not native_minimum.is_finite() or native_minimum.x<0 or native_minimum.y<0: return Rect2()
    var area:=display_area()
    if mode==FULLSCREEN:
        return area
    # This transient trusted GUI constraint never changes persisted positions.
    # A small viewport can keep a legible native row without enlarging it past
    # the available plane. User pan/drag still moves the centered rectangle.
    var preferred: Vector2=windows[id].size
    if preferred==Vector2.ZERO: preferred=area.size*DEFAULT_EXTENT
    var extent: Vector2=preferred.max(native_minimum).min(area.size)
    var start: Vector2=area.position+(area.size-extent)*.5+windows[id].position-camera_offset
    return Rect2(start,extent)
func snapshot() -> Dictionary:
    var records: Array=[]
    var identities: Dictionary={};var extended:=false
    for record in windows.values():
        if record.size!=Vector2.ZERO or identities.has(record.application_key): extended=true
        identities[record.application_key]=true
    for id in windows:
        var record: Dictionary=windows[id]
        var item:={"id":id,"application_key":record.application_key,"metadata_title":record.title,"position":[record.position.x,record.position.y]}
        if extended: item["size"]=[record.size.x,record.size.y]
        records.append(item)
    # Capability epochs, instance IDs, textures and executable paths are never persisted.
    return {"schema":"plyra.mobile.layout","version":3 if extended else 2,"mode":HOME if mode==OVERVIEW else mode,"focused":focused,"windows":records}
func parse_snapshot(data: Variant) -> Dictionary:
    var refusal:={"ok":false,"windows":{},"next_id":1}
    if not Contract.exact(data,["schema","version","mode","focused","windows"]): return refusal
    if not data.schema is String or data.schema!="plyra.mobile.layout" or not Contract.integer(data.version,1,3): return refusal
    if not data.mode is String or data.mode not in [HOME,FULLSCREEN,TILING] or not Contract.integer(data.focused,-1,1000000): return refusal
    if not data.windows is Array or data.windows.size()>32: return refusal
    var restored: Dictionary={};var highest:=0;var identities: Dictionary={}
    for entry in data.windows:
        var fields: Array=["id","app","position"] if int(data.version)==1 else ["id","application_key","metadata_title","position"]
        if int(data.version)==3: fields=fields.duplicate();fields.append("size")
        if not Contract.exact(entry,fields) or not Contract.integer(entry.id,1,1000000) or restored.has(int(entry.id)): return refusal
        var metadata: Dictionary
        if int(data.version)==1:
            if not entry.app is String or not APPS.has(entry.app): return refusal
            metadata=application_registry.resolve_persisted(Registry.builtin_key(entry.app),APPS[entry.app])
        else: metadata=application_registry.resolve_persisted(entry.application_key,entry.metadata_title)
        if metadata.is_empty() or (identities.has(metadata.key) and (int(data.version)<3 or metadata.kind!="external")): return refusal
        var at: Variant=entry.position
        if not at is Array or at.size()!=2: return refusal
        for n in at:
            if not (n is float or n is int) or not is_finite(float(n)) or absf(float(n))>100000: return refusal
        identities[metadata.key]=true
        restored[int(entry.id)]=_make_record(int(entry.id),metadata,Vector2(at[0],at[1]))
        if int(data.version)==3:
            var extent: Variant=entry.size
            if not extent is Array or extent.size()!=2: return refusal
            for n in extent:
                if not (n is float or n is int) or not is_finite(float(n)) or float(n)<0 or float(n)>8192: return refusal
            var auto_size: bool=float(extent[0])==0.0 and float(extent[1])==0.0
            if not auto_size and (float(extent[0])<120 or float(extent[1])<120): return refusal
            restored[int(entry.id)].size=Vector2(extent[0],extent[1])
        highest=maxi(highest,int(entry.id))
    if int(data.focused)!=-1 and not restored.has(int(data.focused)): return refusal
    if data.mode!=HOME and (restored.is_empty() or int(data.focused)<1): return refusal
    return {"ok":true,"windows":restored,"next_id":highest+1}
func save() -> Error:
    if restore_failed:
        last_error=ERR_FILE_CORRUPT;persisted=false;return last_error
    var result:=Store.write_text(storage_path,JSON.stringify(snapshot()),32768,storage_fingerprint)
    last_error=result.error
    if last_error==OK: storage_fingerprint=result.fingerprint
    persisted=last_error==OK;return last_error
func restore() -> bool:
    restore_failed=true
    var read:=Store.read_text(storage_path,32768)
    if not read.ok:
        recovery_fingerprint=read.fingerprint if not read.fingerprint.is_empty() else Recovery.raw_fingerprint(storage_path,1048576).fingerprint;return false
    storage_fingerprint=read.fingerprint
    recovery_fingerprint=read.fingerprint
    if not read.exists:
        restore_failed=false;return true
    var decoded:=StrictJson.decode_json(read.text.to_utf8_buffer(),32768)
    if decoded.error!=OK: return false
    var result:=parse_snapshot(decoded.value)
    if not result.ok: return false
    _automatic.clear()
    windows=result.windows;next_id=result.next_id;focused=-1;mode=HOME;launch_pending=-1;pending_created=false;pending_previous_focus=-1;camera_offset=Vector2.ZERO;restore_failed=false;changed.emit();return true
