# SPDX-License-Identifier: GPL-3.0-only
extends Node3D
## Optional tile-only visual consumer of a trusted ComputerSceneSession.
## Legacy actor metadata stays validated data; no character models are loaded.
## No transport, AppHost, payload resource loading or client pose prediction.
const Session=preload("res://scripts/platform/computer_scene_session.gd")
const Contract=preload("res://scripts/platform/computer_scene_contract.gd")
const App=preload("res://scripts/platform/application_contract.gd")
const OWNER_META:="_plyra_scene_presentation_owner"
const DISPLAY_SPAN:=8.0
signal changed()
var active:=true
var status:="offline"
var _session:RefCounted
var _context:Node3D
var _tiles:Dictionary={}
var _confirmed:Dictionary={}
var _fit:Dictionary={}
var _view_generation:=0
var _resume_after:=0
var _confirmed_sequence:=0
var _binding_tag:=""
var _observed:Dictionary={}
var _refreshing:=false
var _refresh_pending:=false
var _exiting:=false

static func _live_ancestry(node:Variant)->bool:
    if not is_instance_valid(node) or not node is Node or not node.is_inside_tree():return false
    var ancestor:Node=node
    while ancestor!=null:
        if not is_instance_valid(ancestor) or ancestor.is_queued_for_deletion():return false
        ancestor=ancestor.get_parent()
    return true

func bind_session(session:Variant)->bool:
    if _exiting or not is_instance_valid(session) or not session is Session:return false
    if not _live_ancestry(self):return false
    if session.has_meta(OWNER_META):
        var marker:Variant=session.get_meta(OWNER_META)
        if not marker is WeakRef or (is_instance_valid(marker.get_ref()) and marker.get_ref()!=self):return false
    detach()
    _session=session
    _session.set_meta(OWNER_META,weakref(self))
    _session.view_changed.connect(_on_view_changed)
    _session.changed.connect(_on_session_changed)
    _view_generation=0;_resume_after=0;_confirmed_sequence=0;_binding_tag=""
    # An already confirmed, fully checked snapshot may be displayed at first bind.
    _observed=_validated()
    if not _observed.is_empty():_view_generation=1;_confirmed_sequence=int(_session.incoming_sequence)
    if not active:_resume_after=_view_generation
    _refresh()
    return true

func set_active(value:bool)->void:
    if active==value:return
    active=value
    if not value:
        _resume_after=_view_generation
        _clear("background")
        changed.emit()
    else:_refresh()

func detach()->void:
    if is_instance_valid(_session):
        if _session.view_changed.is_connected(_on_view_changed):_session.view_changed.disconnect(_on_view_changed)
        if _session.changed.is_connected(_on_session_changed):_session.changed.disconnect(_on_session_changed)
        if _session.has_meta(OWNER_META):
            var marker:Variant=_session.get_meta(OWNER_META)
            if marker is WeakRef and marker.get_ref()==self:_session.remove_meta(OWNER_META)
    _session=null
    _clear("offline")
    _confirmed_sequence=0;_binding_tag="";_view_generation=0;_resume_after=0;_observed.clear()

func _exit_tree()->void:
    _exiting=true
    detach()

func _on_session_changed()->void:_refresh()

func _on_view_changed(_payload:Dictionary)->void:
    var checked:=_validated()
    if not checked.is_empty():
        var tag:String=checked.binding.session_id+":"+checked.binding.connection_epoch
        var seq:int=int(_session.incoming_sequence)
        if tag!=_binding_tag or seq>_confirmed_sequence:
            _view_generation+=1;_confirmed_sequence=seq;_binding_tag=tag
            _observed=checked.duplicate(true)
    else:_observed.clear()
    _refresh()

func _validated()->Dictionary:
    if not _live_ancestry(self) or not is_instance_valid(_session) or not _session is Session:return {}
    if not _session.active or _session.role!="client" or _session.status!="view_contract":return {}
    var binding:Variant=_session.connection
    var view:Variant=_session.view
    if not Contract.binding(binding) or not binding.permissions.observe or not App.integer(_session.incoming_sequence):return {}
    if not App.exact(view,["session_id","connection_epoch","authority_revision","scene","motes"]) or not view.session_id is String or not view.connection_epoch is String or not App.integer(view.authority_revision) or not Contract.view_data(view.scene,view.motes):return {}
    if view.session_id!=binding.session_id or view.connection_epoch!=binding.connection_epoch or view.scene.scene_id!=binding.scene_id or view.authority_revision<int(binding.authority_revision) or view.authority_revision!=_session.authority_revision or _session.session_id!=binding.session_id or _session.scene_id!=binding.scene_id:return {}
    if not Contract.mote(_session.local_mote) or _session.local_mote.mote_id!=binding.mote_id:return {}
    var found:=false
    for mote in view.motes:
        if mote.mote_id==binding.mote_id:found=true
    if not found:return {}
    return {"binding":binding.duplicate(true),"view":view.duplicate(true)}

func _refresh()->void:
    if _exiting:return
    if not _live_ancestry(self):
        detach()
        return
    if _refreshing:_refresh_pending=true;return
    _refreshing=true
    var before:=snapshot()
    var checked:=_validated()
    # A changed/ACK notification does not authorize a new visual frame. Only
    # the Session's confirmed snapshot notification (or initial bind) does.
    if checked!=_observed:checked={}
    if not active:_clear("background")
    elif checked.is_empty():
        # Restoring previously revoked metadata is not a new confirmation.
        _observed.clear();_resume_after=_view_generation
        _clear("awaiting_snapshot" if is_instance_valid(_session) else "offline")
    elif _view_generation<=_resume_after:_clear("awaiting_fresh_snapshot")
    elif not _apply(checked):_clear("presentation_unavailable")
    # Keep the guard through notification; listeners may detach or background.
    if before!=snapshot():changed.emit()
    if not is_instance_valid(self):return
    _refreshing=false
    if _refresh_pending:_refresh_pending=false;_refresh.call_deferred()

func _apply(checked:Dictionary)->bool:
    var view:Dictionary=checked.view
    var binding:Dictionary=checked.binding
    if not _live_ancestry(self):return false
    if is_instance_valid(_context) and (not _live_ancestry(_context) or _context.get_parent()!=self):return false
    if not is_instance_valid(_context):
        _context=Node3D.new();_context.name="ConfirmedComputerScene";add_child(_context)
    for node in _tiles.values():
        if is_instance_valid(node):node.free()
    _tiles.clear()
    for tile in view.scene.tiles:
        var node:=_tile(tile);_context.add_child(node);_tiles[tile.id]=node
    var box:=_world_bounds(view)
    var factor:=DISPLAY_SPAN/maxf(box.size.x,maxf(box.size.y,box.size.z))
    _context.scale=Vector3.ONE*factor;_context.position=-box.get_center()*factor
    _fit={"source_bounds":box,"scale":factor,"presented_bounds":_context.transform*box,"background":Color(view.scene.background),"camera_hint":{"target":Vector3.ZERO,"radius":DISPLAY_SPAN*.85,"near":.01,"far":DISPLAY_SPAN*8}}
    _confirmed=view.duplicate(true);_binding_tag=binding.session_id+":"+binding.connection_epoch
    status="confirmed_view"
    return true

func _vector(value:Array)->Vector3:return Vector3(float(value[0]),float(value[1]),float(value[2]))

func _world_bounds(view:Dictionary)->AABB:
    var extent:=_vector(view.scene.extent)
    var box:=AABB(Vector3(-extent.x*.5,0,-extent.z*.5),extent)
    for tile in view.scene.tiles:
        var size:=_vector(tile.size)
        box=box.merge(AABB(_vector(tile.position)-size*.5,size))
    return box

func _tile(data:Dictionary)->Node3D:
    var tile:=Node3D.new();tile.name="SceneTile";tile.position=_vector(data.position)
    var mesh:=MeshInstance3D.new();var box:=BoxMesh.new();box.size=_vector(data.size);mesh.mesh=box
    var material:=StandardMaterial3D.new();material.albedo_color=Color(data.color)
    match data.kind:
        "glass":
            material.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA;material.albedo_color.a=.55;material.roughness=.18;material.metallic=.08
        "paper":material.roughness=.94
        "light":material.emission_enabled=true;material.emission=Color(data.color);material.emission_energy_multiplier=.65;material.roughness=.5
    mesh.material_override=material;tile.add_child(mesh)
    if not data.label.is_empty():
        var label:=Label3D.new();label.name="SceneLabel";label.text=data.label
        # A thick default outline overtakes these small projected glyphs.
        # Fixed presentation styling remains independent of payload metadata.
        label.font_size=48;label.outline_size=0;label.pixel_size=.006
        label.position.y=box.size.y*.5+.12;label.billboard=BaseMaterial3D.BILLBOARD_ENABLED
        label.modulate=Color(.14,.19,.22);tile.add_child(label)
    return tile

func _clear(reason:String)->void:
    if is_instance_valid(_context):_context.free()
    _context=null;_tiles.clear();_confirmed.clear();_fit.clear();status=reason

func snapshot()->Dictionary:
    return {"status":status,"active":active,"transport_available":false,"view_owned":_live_ancestry(_context) and not _confirmed.is_empty(),"local_instance_id":0,"local_owned":false,"remote_count":0,"tile_count":_tiles.size(),"confirmed":_confirmed.duplicate(true),"fit":_fit.duplicate(true),"restore_complete":true}
