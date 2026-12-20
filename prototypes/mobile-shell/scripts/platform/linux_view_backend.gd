# SPDX-License-Identifier: GPL-3.0-only
extends "res://scripts/platform/application_backend.gd"
## Each app owns a private nested Wayland server. Only the package launcher
## opts in. App metadata, UI events and saved tiles cannot supply executables.
const Contract=preload("res://scripts/platform/application_contract.gd")
const Index=preload("res://scripts/platform/linux_app_index.gd")
signal scan_finished(success:bool)
var index:=Index.new()
var _bundle:Dictionary={}
var last_scan_ms:=0
var changed_desktop:=false
const Keys=preload("res://scripts/platform/linux_keymap.gd")
const FrameTexture=preload("res://scripts/platform/wayland_texture.gd")
signal icon_ready(key:String,texture:Texture2D)
signal artwork_ready
var artwork_complete:=false
const BACKEND:="linux-desktop"
const FILES:=["plyra-wayland","catalogue.py","linux_desktop_catalog.py","linux_catalog_selection.py"]
const SYSTEM_FILE:="system_controls.py"
const NOTIFICATION_FILE:="notifications.py"
var _system_hash:=""
var _notification_hash:=""
const MAX_PIXELS:=8388608
const MAX_CONNECTIONS:=8
const MAX_LINE:=65536
const ICON_EDGE:=192
const ICON_ENCODED:=ICON_EDGE*ICON_EDGE*16/3
const MAX_WRITE:=2048 # Atomic nonblocking writes, smaller than Linux PIPE_BUF.
var density:=1.0
var _executable:=""
var _catalogue:Array=[]
var _hashes:Dictionary={}
var _discovery:Dictionary={}
var icons:Dictionary={}
var _views:Dictionary={}
var _owners:Dictionary={}
var _retiring:Array[int]=[]
var _revision:=1
var _next_reap:=0
var _next_rate_sample:=0
var refresh_millihz:=60000
var _next_instance:=1
var _enabled:=false
var launch_status:="disabled"
var clipboard:RefCounted
var clipboard_foreground:Callable

func session_clipboard(foreground:Callable) -> RefCounted:
    clipboard_foreground=foreground
    if clipboard==null:
        clipboard=preload("res://scripts/platform/session_clipboard.gd").new(_clipboard_focus,_clipboard_write)
    return clipboard

func _clipboard_focus() -> String:
    if not clipboard_foreground.is_valid() or _views.is_empty():return ""
    var id:String=clipboard_foreground.call()
    var state:Dictionary=_views.get(id,{})
    if state.is_empty() or state.epoch.is_empty() or not state.get("clipboard",false):return ""
    return id if state.visible and state.focused and not state.sensitive and not state.parked else ""

func _clipboard_write(id:String,packet:Dictionary) -> bool:
    var state:Dictionary=_views.get(id,{})
    if state.is_empty() or not state.get("clipboard",false) or state.parked or state.epoch.is_empty():return false
    return _write(state,packet)

func start(positions:Dictionary={}) -> bool:
    if OS.get_name()!="Linux" or not _executable.is_empty(): return false
    var digests:=PackedStringArray()
    for arg in OS.get_cmdline_user_args():
        if arg.begins_with("--wayland-apps="): digests.append(arg.trim_prefix("--wayland-apps="))
    if digests.is_empty():return false
    launch_status="invalid_bundle"
    if digests.size()!=1 or not _digest(digests[0]): return false
    var base:=ProjectSettings.globalize_path("res://")
    var argv:=OS.get_cmdline_args()
    var pos:=argv.find("--main-pack")
    if pos>=0 and pos+1<argv.size():
        if not argv[pos+1].is_absolute_path(): return false
        base=argv[pos+1].get_base_dir()
    # The engine can consume --main-pack before exposing arguments. The
    # adjacent bundle uses the same explicit absolute pack anchor as Rime.
    var args:=OS.get_cmdline_user_args()
    if args.count("--plyra-pack")>1:return false
    var pack:=args.find("--plyra-pack")
    if pack>=0:
        if pack+1>=args.size() or not args[pack+1].is_absolute_path() or not FileAccess.file_exists(args[pack+1]):return false
        base=args[pack+1].get_base_dir()
    if not base.is_absolute_path() or base.begins_with("res://"):return false
    var directory:=base.path_join("linux-apps")
    var root:=DirAccess.open(directory)
    if root==null or root.is_link("manifest.json"):return false
    var manifest:=directory.path_join("manifest.json")
    var handle:=FileAccess.open(manifest,FileAccess.READ)
    if handle==null or handle.get_length()>4096 or FileAccess.get_sha256(manifest)!=digests[0]:return false
    var parsed:Variant=JSON.parse_string(handle.get_as_text())
    if not parsed is Dictionary:return false
    var expected:Array=FILES+[SYSTEM_FILE] if parsed.has(SYSTEM_FILE) else FILES
    if parsed.has(NOTIFICATION_FILE):expected=expected+[NOTIFICATION_FILE]
    if not Contract.exact(parsed,expected):return false
    for file in expected:
        if root.is_link(file) or not _digest(parsed[file]) or FileAccess.get_sha256(directory.path_join(file))!=parsed[file]:return false
    _executable=directory.path_join(FILES[0])
    _system_hash=parsed.get(SYSTEM_FILE,"")
    _notification_hash=parsed.get(NOTIFICATION_FILE,"")
    _bundle=parsed
    return scan(positions.keys())

func scan(pins:Array) -> bool:
    if _executable.is_empty() or scanning():return false
    # A scan that already published its complete list may still be streaming
    # cosmetic icons. A user refresh supersedes that optional work.
    if not _discovery.is_empty():_close(_discovery)
    last_scan_ms=Time.get_ticks_msec()
    for file in FILES:
        if _verified_helper(file,_bundle.get(file,"")).is_empty():return false
    var args:=PackedStringArray(["--catalogue"])
    var preferred:Array=[]
    for key in pins:
        if preferred.size()>=Contract.MAX_CATALOG:break
        if not key is String or not key.begins_with(Index.PREFIX+"desktop."):continue
        var ref:String=key.trim_prefix(Index.PREFIX)
        if ref.length()==40 and ref.substr(8).is_valid_hex_number(false):
            args.append(ref.to_lower())
            preferred.append(ref.to_lower())
    _discovery=_spawn(args)
    if _discovery.is_empty():
        if not _enabled:launch_status="not_installed"
        return false
    _discovery.index=Index.new()
    artwork_complete=false
    _discovery.preferred=preferred
    _discovery.published=false
    if not _enabled:launch_status="scanning"
    return true

func scanning() -> bool:
    return not _discovery.is_empty() and not _discovery.get("published",false)

func _owners_in_use() -> Array:
    var refs:Array=[]
    for state in _views.values():
        if not state.eof and not refs.has(state.app_ref):refs.append(state.app_ref)
    return refs

func choose(key:String,pins:Array) -> bool:
    if not key.begins_with(Index.PREFIX):return false
    var ref:String=key.trim_prefix(Index.PREFIX)
    if not index.hashes.has(ref):return false
    for item in _catalogue:
        if item.app_ref==ref:return true
    var preferred:Array=[]
    for pinned in pins:
        if pinned is String and pinned.begins_with(Index.PREFIX):preferred.append(pinned.trim_prefix(Index.PREFIX))
    var chosen:=index.select(_catalogue,_owners_in_use(),preferred,ref)
    if chosen.is_empty():return false
    _catalogue=chosen.items
    catalogue_changed.emit()
    return true

func system_helper() -> String:
    return _verified_helper(SYSTEM_FILE,_system_hash)

func notification_helper() -> String:
    return _verified_helper(NOTIFICATION_FILE,_notification_hash)

func _verified_helper(file:String,digest:String) -> String:
    if digest.is_empty() or _executable.is_empty():return ""
    var root:=DirAccess.open(_executable.get_base_dir())
    if root==null or root.is_link(file):return ""
    var path:=_executable.get_base_dir().path_join(file)
    return path if FileAccess.get_sha256(path)==digest else ""

func retire_provider(pid:int) -> void:
    if pid>0 and not _retiring.has(pid):_retiring.append(pid)

func _digest(value:Variant) -> bool:
    return value is String and value.length()==64 and value.is_valid_hex_number(false)

func _spawn(args:PackedStringArray) -> Dictionary:
    var child:=OS.execute_with_pipe(_executable,args,false)
    if not child.get("stdio") is FileAccess or not child.get("stderr") is FileAccess or int(child.get("pid",0))<=0:return {}
    return {"io":child.stdio,"err":child.stderr,"pid":int(child.pid),"bytes":PackedByteArray(),
            "writes":[],"deadline":Time.get_ticks_msec()+13000,"eof":false}

func _accept_catalogue(data:Dictionary) -> bool:
    var next:Index=_discovery.index
    if not next.accept(data):return false
    if not next.complete:return true
    var chosen:=next.select(_catalogue,_owners_in_use(),_discovery.preferred)
    if chosen.is_empty():return false
    changed_desktop=next.hashes!=_hashes or next.records!=index.records
    for key in icons.keys():
        var ref:String=key.trim_prefix(Index.PREFIX)
        if next.hashes.get(ref)!=_hashes.get(ref):icons.erase(key)
    index=next
    _hashes=index.hashes
    _catalogue=chosen.items
    _discovery.published=true
    launch_status="ready"
    if _enabled:
        catalogue_changed.emit()
    else:
        _revision+=1
        _enabled=true
        capabilities_changed.emit()
    scan_finished.emit(true)
    return true

func _accept_icon(data:Dictionary) -> void:
    if not _hashes.has(data.get("app_ref")) or not Contract.integer(data.get("width"),1,ICON_EDGE) or not Contract.integer(data.get("height"),1,ICON_EDGE):return
    var key:String="external:"+BACKEND+":"+data.app_ref
    if icons.has(key) or icons.size()>=Contract.MAX_CATALOG or not data.get("rgba") is String or data.rgba.length()>ICON_ENCODED:return
    var bytes:=Marshalls.base64_to_raw(data.rgba)
    if bytes.size()!=int(data.width)*int(data.height)*4:return
    var bitmap:=Image.create_from_data(int(data.width),int(data.height),false,Image.FORMAT_RGBA8,bytes)
    if bitmap==null:return
    bitmap.generate_mipmaps()
    var texture:=ImageTexture.create_from_image(bitmap)
    # Shared artwork needs a caption on Start. Compare decoded bytes once,
    # without reading any textures back from the GPU at layout time.
    texture.set_meta("artwork_id",hash(bytes))
    icons[key]=texture
    icon_ready.emit(key,texture)

func capabilities() -> Dictionary:
    var result:={"schema":"plyra.mobile.application-capabilities","version":2,"backend_id":BACKEND,"revision":_revision}
    for flag in Contract.FLAGS+Contract.V2_FLAGS:result[flag]=_enabled
    return result

func catalogue() -> Array:
    return _catalogue.duplicate(true)

func associate_window(request_id:int,epoch:String,logical_id:int,app_ref:String) -> void:
    # Only a fresh, explicit launch through the window driver can reattach
    # the same logical window after backgrounding. A bare app_ref cannot.
    _owners={request_id:{"epoch":epoch,"logical":logical_id,"app_ref":app_ref}}

func owns_applications() -> bool:
    # Includes a pending launch or a parked process, excludes the XDG scanner.
    return not _views.is_empty()

func has_parked(logical_id:int,app_ref:String) -> bool:
    for item in _views.values():
        if item.parked and not item.eof and item.logical==logical_id and item.app_ref==app_ref:
            return true
    return false

# Closing a backgrounded owner is never authority to spawn a new process.
# Bind permission to this exact host request, as for an explicit relaunch.
func associate_parked(request_id:int,epoch:String,logical_id:int,app_ref:String) -> bool:
    if not has_parked(logical_id,app_ref):return false
    associate_window(request_id,epoch,logical_id,app_ref)
    _owners[request_id].resume_only=true
    return true

static func output_rate(hz:float) -> int:
    # Wayland may report an unknown mode before the first output enter.
    if not is_finite(hz) or hz<24.:return 60000
    return roundi(minf(hz,120.)*1000.)

func _refresh_output(now:int) -> void:
    if now<_next_rate_sample or DisplayServer.get_name()=="headless":return
    _next_rate_sample=now+750
    var screen:=DisplayServer.window_get_current_screen()
    if screen<0 or screen>=DisplayServer.get_screen_count():return
    refresh_millihz=output_rate(DisplayServer.screen_get_refresh_rate(screen))
    for state in _views.values():
        if state.eof or state.parked or state.get("millihz",0)<=0 or state.millihz==refresh_millihz:continue
        if _write(state,{"op":"refresh","millihz":refresh_millihz}):state.millihz=refresh_millihz

func _launch(req:Dictionary) -> bool:
    var size:Array=req.payload.size
    if size[0]*size[1]>MAX_PIXELS:return false
    var owner:Dictionary=_owners.get(req.request_id,{})
    _owners.erase(req.request_id)
    var logical:int=owner.logical if owner.get("epoch")==req.epoch and owner.get("app_ref")==req.app_ref else 0
    var id:="view-%d"%_next_instance
    _next_instance+=1
    if logical>0:
        for old in _views.keys():
            var prior:Dictionary=_views[old]
            if not prior.parked or not prior.epoch.is_empty() or prior.logical!=logical or prior.app_ref!=req.app_ref:continue
            if not _write(prior,{"op":"resize","payload":{"size":size,"scale":clampf(density,.5,4.0),"generation":1}}):return false
            _views.erase(old)
            prior.parked=false
            prior.id=id
            prior.epoch=req.epoch
            prior.size=size.duplicate()
            prior.generation=1
            prior.work_height=0
            prior.text_active=false
            _views[id]=prior
            _reply(req,id,true)
            return true
    if owner.get("resume_only",false):return false
    if not _hashes.has(req.app_ref) or _views.size()+_retiring.size()>=MAX_CONNECTIONS: return false
    if not _catalogue.any(func(entry):return entry.app_ref==req.app_ref):return false
    var scale:=clampf(density,.5,4.0)
    _refresh_output(Time.get_ticks_msec())
    var state:=_spawn(PackedStringArray(["--view",req.app_ref,_hashes[req.app_ref],str(size[0]),str(size[1]),str(scale),str(refresh_millihz)]))
    if state.is_empty():return false
    state.merge({"id":id,"app_ref":req.app_ref,"logical":logical,"epoch":req.epoch,"generation":1,"size":size.duplicate(),
                 "parked":false,"visible":false,"focused":false,"text_active":false,"sensitive":false,"file":null,"texture":null,"launch":req,"pending":{}})
    _views[id]=state
    return true

func submit(req:Dictionary) -> bool:
    if not _enabled or not Contract.request(req) or req.backend_id!=BACKEND or req.capability_revision!=_revision:return false
    if req.operation=="launch":return _launch(req)
    var state:Dictionary=_views.get(req.instance_id,{})
    if state.is_empty() or state.epoch!=req.epoch or state.app_ref!=req.app_ref or state.generation!=req.instance_generation:return false
    var data:Dictionary=req.payload.duplicate(true)
    data.erase("frame")
    if req.operation=="resize":
        if int(data.size[0])*int(data.size[1])>MAX_PIXELS:return false
        data["scale"]=clampf(density,.5,4.0)
    if req.operation=="key":
        data.evdev=Keys.evdev(data)
        if data.evdev==0:
            _reply(req,state.id,false,"unsupported")
            return true
    if req.operation=="focus":
        for other in _views.values():
            if other.id!=state.id and other.focused:
                _write(other,{"op":"blur"})
                other.focused=false
                other.work_height=0
    if not _write(state,{"id":req.request_id,"op":req.operation,"generation":req.instance_generation,"payload":data}):return false
    state.pending[req.request_id]=req
    return true

func _reply(req:Dictionary,id:String,ok:bool,reason:="backend_error") -> void:
    var event:=req.duplicate(true)
    event.schema="plyra.mobile.application-event"
    # Brackets keep these new wire keys as String (dot assignment creates
    # StringName keys, which are rejected by the strict application contract).
    event["kind"]="result"
    event["ok"]=ok
    event["reason"]="" if ok else reason
    if not ok:event.payload={}
    elif req.operation=="launch":
        event.instance_id=id
        event.payload={"size":req.payload.size.duplicate(),"generation":1}
    event_received.emit(event)

func _write(state:Dictionary,data:Dictionary) -> bool:
    if state.eof or state.writes.size()>128:return false
    var bytes:PackedByteArray=(JSON.stringify(data)+"\n").to_utf8_buffer()
    if bytes.size()>24576:return false
    for i in range(0,bytes.size(),MAX_WRITE):
        state.writes.append(bytes.slice(i,mini(i+MAX_WRITE,bytes.size())))
    _flush(state)
    return true

func _flush(state:Dictionary) -> void:
    while not state.writes.is_empty() and not state.eof:
        if not state.io.store_buffer(state.writes[0]):return
        state.writes.pop_front()

func _message(state:Dictionary,packet:Dictionary) -> void:
    match packet.get("event"):
        "ready":
            var fd:=int(packet.get("fd",-1))
            if fd<3 or fd>65535 or state.launch.is_empty():
                _close(state)
                return
            state.has_work_area=packet.get("work_area",false)==true
            state.clipboard=packet.get("clipboard",false)==true
            state.millihz=int(packet.get("millihz",0))
            state.work_height=0
            state.file=FileAccess.open("/proc/%d/fd/%d"%[state.pid,fd],FileAccess.READ)
            if state.file==null:
                _close(state)
                return
            var request:Dictionary=state.launch
            state.launch={}
            _reply(request,state.id,true)
        "reply":
            var key:=int(packet.get("id",0))
            if not state.pending.has(key):return
            var req:Dictionary=state.pending[key]
            state.pending.erase(key)
            var ok:bool=packet.get("ok")==true
            if ok:
                match req.operation:
                    "show","resize":
                        state.generation=req.payload.generation
                        state.work_height=0
                        if req.operation=="resize":state.size=req.payload.size.duplicate()
                        else:state.visible=req.payload.visible
                        if not state.visible:
                            state.focused=false
                            state.texture=null
                    "focus":state.focused=true
                    "close":state.epoch=""
            var reason:="unsupported" if req.operation in Contract.INPUT_OPERATIONS else "backend_error"
            if req.operation=="close":reason="busy"
            _reply(req,state.id,ok,reason)
        "frame":
            var number:=int(packet.get("frame",0))
            # Show/resize/close retire the old frame before their ACK.
            # Return the producer credit even while the surface is withdrawn.
            var changing:=false
            for pending in state.pending.values():
                if pending.operation in ["show","resize","close"]:changing=true
            if not changing and state.visible and not state.epoch.is_empty() and packet.get("generation")==state.generation:
                _frame(state,packet,number)
            _write(state,{"op":"consumed","frame":number})
        "clip_changed","clip_request","clip_text":
            if clipboard!=null and not state.epoch.is_empty() and state.get("clipboard",false):clipboard.receive(state.id,packet)
        "text_input":
            if state.epoch.is_empty():return
            state.text_active=packet.get("enabled")==true
            state.sensitive=packet.get("sensitive",true)==true
        "closed","unavailable":_close(state)

func _frame(state:Dictionary,packet:Dictionary,number:int) -> void:
    var w:int=state.size[0]
    var h:int=state.size[1]
    if state.file==null or number<1 or packet.get("width")!=w or packet.get("height")!=h or w*h>MAX_PIXELS:return
    # Exactly one frame can be in flight. Never apply partial changes after
    # a dropped frame, another host generation or a texture replacement.
    var reusable:bool=state.texture!=null and state.texture.get_width()==w and state.texture.get_height()==h
    var changed:=Vector2i(0,h)
    if reusable and state.texture is FrameTexture and state.get("painted_generation",-1)==state.generation and state.get("painted_sequence",0)==number-1:
        changed=FrameTexture.band(packet.get("rows"),h)
    if not _upload(state,w,h,changed,reusable,packet.has("rows")):return
    state.painted_generation=state.generation
    state.painted_sequence=number
    # Clip only the newly painted occluded strip. It contains the private
    # compositor's clear colour and must not show through rounded key edges.
    var active_height:=clampi(int(packet.get("work_height",h)),1,h)
    state.texture.set_meta(&"plyra_content_height",active_height)
    frame_received.emit({"schema":"plyra.mobile.application-frame","version":1,"backend_id":BACKEND,
                         "epoch":state.epoch,"capability_revision":_revision,"instance_id":state.id,
                         "generation":state.generation,"frame_sequence":number,"size":state.size.duplicate()},state.texture)

func _upload(state:Dictionary,w:int,h:int,band:Vector2i,reusable:bool,advertised:bool) -> bool:
    state.file.seek(band.x*w*4)
    var bytes:PackedByteArray=state.file.get_buffer(band.y*w*4)
    if bytes.size()!=band.y*w*4:return false
    if not state.get("software_upload",false) and advertised:
        if reusable and state.texture is FrameTexture:
            if state.texture.write(band.x,band.y,bytes):return true
        elif not reusable and FrameTexture.supported():
            var target:=FrameTexture.new()
            if target.prepare(w,h,bytes):
                state.texture=target
                return true
        state.software_upload=true
    # Headless, compatibility, threaded rendering or a rejected copy. The
    # full backing file remains valid until we acknowledge this exact frame.
    if band.y!=h:
        state.file.seek(0)
        bytes=state.file.get_buffer(w*h*4)
        if bytes.size()!=w*h*4:return false
    var image:=Image.create_from_data(w,h,false,Image.FORMAT_RGBA8,bytes)
    if image==null:return false
    if reusable and state.texture is ImageTexture:state.texture.update(image)
    else:state.texture=ImageTexture.create_from_image(image)
    return state.texture!=null

# A docked keyboard occludes the bottom of the private output. Reconfigure
# the maximized client inside the existing surface rather than withdrawing
# a valid host frame and its input lease for every IME height change.
func supports_work_area(id:String,epoch:String) -> bool:
    var state:Dictionary=_views.get(id,{})
    return not state.is_empty() and not epoch.is_empty() and state.epoch==epoch and state.get("has_work_area",false)

func set_work_area(id:String,epoch:String,generation:int,extent:int) -> void:
    if not supports_work_area(id,epoch):return
    var state:Dictionary=_views[id]
    if not state.visible or not state.focused or state.generation!=generation:return
    var full:int=state.size[1]
    var height:int=extent if extent>0 and extent<full else full
    if state.work_height==height or (state.work_height==0 and height==full):return
    if _write(state,{"op":"work_area","generation":generation,"payload":{"height":height}}):
        state.work_height=height

func accepts_text(id:String,epoch:String) -> bool:
    var state:Dictionary=_views.get(id,{})
    return not state.is_empty() and state.epoch==epoch and state.focused and state.visible and state.text_active

func private_field(id:String,epoch:String) -> bool:
    return accepts_text(id,epoch) and _views[id].sensitive

func _read(state:Dictionary,scan:=false) -> void:
    var skipped:=mini(int(state.err.get_length()),8192)
    if skipped>0:state.err.get_buffer(skipped)
    var count:=mini(int(state.io.get_length()),MAX_LINE)
    if count<=0:return
    state.bytes.append_array(state.io.get_buffer(count))
    var start:=0
    while not state.eof:
        var end:int=state.bytes.find(10,start)
        if end<0:break
        if end-start>(ICON_ENCODED+512 if scan and state.published else MAX_LINE):
            _close(state)
            return
        var raw:PackedByteArray=state.bytes.slice(start,end)
        var packet:Variant=JSON.parse_string(raw.get_string_from_utf8())
        if not packet is Dictionary:
            _close(state)
            return
        if scan:
            if not state.published:
                if not _accept_catalogue(packet):
                    if not _enabled:launch_status="invalid_catalogue"
                    _close(state)
                    return
            elif packet.get("event")=="icon":
                _accept_icon(packet)
            elif packet.get("event")=="done":
                artwork_complete=true
                _close(state)
                artwork_ready.emit()
                return
            else:
                _close(state)
                return
        else:
            _message(state,packet)
        start=end+1
    if start>0:state.bytes=state.bytes.slice(start)
    if state.bytes.size()>(ICON_ENCODED+512 if scan and state.published else MAX_LINE):_close(state)

func cancel_request(id:int,epoch:String) -> void:
    for state in _views.values():
        if state.epoch!=epoch:continue
        if state.launch.get("request_id")==id:
            state.epoch=""
            _close(state)
            return
        if not state.pending.has(id):continue
        var op:String=state.pending[id].operation
        state.pending.erase(id)
        if op=="close":_write(state,{"op":"abandon_close"})
        elif op=="focus":_write(state,{"op":"blur"})
        elif op in Contract.INPUT_OPERATIONS:_write(state,{"op":"cancel"})
        return

func revoke_input(lease:Dictionary,_reason:String) -> void:
    var frame:Dictionary=lease.get("frame",{})
    var state:Dictionary=_views.get(frame.get("instance_id",""),{})
    if not state.is_empty() and state.epoch==frame.get("epoch"):_write(state,{"op":"cancel"})

func revoke_epoch(epoch:String,reason:String) -> void:
    _owners.clear()
    for state in _views.values():
        if state.parked and reason!="background":
            _close(state)
            continue
        if state.epoch!=epoch:continue
        if clipboard!=null:clipboard.retire(state.id)
        state.epoch=""
        state.pending.clear()
        if reason!="background" or state.logical<=0 or not state.launch.is_empty():
            _close(state)
            continue
        _write(state,{"op":"cancel"})
        _write(state,{"op":"abandon_close"})
        _write(state,{"op":"show","payload":{"visible":false,"generation":1}})
        state.parked=true
        state.visible=false
        state.focused=false
        state.text_active=false
        state.sensitive=false
        state.texture=null

func _close(state:Dictionary) -> void:
    if state.eof:return
    _write(state,{"op":"finish"})
    state.eof=true
    state.io.close()
    state.err.close()
    _retiring.append(int(state.pid))
    if not state.has("id"):
        _discovery={}
        if launch_status=="scanning":launch_status="scan_failed"
        if not state.get("published",false):scan_finished.emit(false)
        return
    _views.erase(state.id)
    if clipboard!=null:clipboard.retire(state.id)
    if state.file!=null:state.file.close()
    if state.epoch.is_empty():return
    if not state.launch.is_empty():
        _reply(state.launch,"",false)
        return
    event_received.emit({"schema":"plyra.mobile.application-event","version":1,"kind":"lifecycle","backend_id":BACKEND,
                         "epoch":state.epoch,"capability_revision":_revision,"instance_id":state.id,
                         "event_sequence":1,"event":"closed","payload":{}})

func poll(_delta:float) -> void:
    var now:=Time.get_ticks_msec()
    var reap:=now>=_next_reap
    if not _views.is_empty():_refresh_output(now)
    if reap:
        _next_reap=now+250
        for pid in _retiring.duplicate():
            if not OS.is_process_running(pid):_retiring.erase(pid)
    poll_discovery(reap)
    for state in _views.values():
        if state.eof:continue
        _flush(state)
        _read(state)
        if state.eof:continue
        if not state.launch.is_empty() and now>=state.deadline:_close(state)
        elif reap and not OS.is_process_running(state.pid) and state.io.get_length()==0:_close(state)

# Only drain the catalogue job already started by start(). A mapped kiosk
# may have no keyboard focus until a physical touch. Do not poll client
# surfaces, grant input, or start applications on its behalf.
func poll_discovery(reap:bool=false) -> void:
    if _discovery.is_empty():return
    var request:=_discovery
    # Pipe capacities vary. Drain short reads until we finish one icon or
    # hit the small per-frame budget; never spin on a pending child.
    var deadline:=Time.get_ticks_usec()+1600
    var count:=icons.size()
    for part in 32:
        _read(request,true)
        if request.eof or count!=icons.size() or request.io.get_length()<=0 or Time.get_ticks_usec()>=deadline:break
    if not request.eof and (Time.get_ticks_msec()>=request.deadline or (reap and not OS.is_process_running(request.pid) and request.io.get_length()==0)):_close(request)

func shutdown() -> void:
    if not _discovery.is_empty():_close(_discovery)
    for state in _views.values():
        state.epoch=""
        _close(state)
    _enabled=false

# FVPROV1 29131 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJiOGU3ZmM3NWI3ZjBkNDY5ZWNmMTM0ZGZhNmQzMDkwZTVhYzYyYWIwODA3ODNjNjllZGI5ZWQxNWI2MzAyNzkwIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3BsYXRmb3JtL2xpbnV4X3ZpZXdfYmFja2VuZC5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6IjQ3ZjgyZDBjMDVlOWU5Mzc0MmJjNjkzZTM3ZmUyNDgxYWEyNDEzNDY5NmU1NDk4ZmJiZDQyYTA4NzAxNDhmODc1YTkyNThhZTM3ZDI5ZTU2MzZhNzVlMmJkYWExNzU3ZmY3NmU4Njg4OTA1Y2QxYWY4YWJjYWEwZTQ4NjYzODA5In1dfV0= FVPROV1-END
