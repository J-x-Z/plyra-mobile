# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Experimental data-only computer scene protocol. No terrain/game/application authority.
const Text = preload("res://scripts/shared/chat_contract.gd")
const App = preload("res://scripts/platform/application_contract.gd")
const StrictJson = preload("res://scripts/shared/strict_json.gd")
const MoteTemplates = preload("res://scripts/mote_templates.gd")
const VERSION := 1
const MAX_BYTES := 32768
const MAX_TILES := 128
const MAX_MOTES := 8
const MAX_BINDINGS := 8
const MAX_PROPOSALS := 32
const MIN_PROPOSAL_INTERVAL_MS := 200
const REASONS := ["accepted","permission_denied","stale_revision","rate","invalid","busy","disconnected","background","timeout","superseded"]

static func number(value: Variant, low: float, high: float) -> bool:
    return (value is int or value is float) and is_finite(float(value)) and value >= low and value <= high

static func vector(value: Variant, low: float, high: float) -> bool:
    if not value is Array or value.size() != 3: return false
    for item in value:
        if not number(item,low,high): return false
    return true

static func color(value: Variant) -> bool:
    if not value is String or value.length() != 7 or value[0] != "#": return false
    for ch in value.substr(1):
        if not ch.to_lower() in "0123456789abcdef": return false
    return true

static func appearance(value: Variant) -> bool:
    if not App.exact(value,["template","primary_color","secondary_color","accent_color","body_scale","head_scale","ear_scale","limb_scale","width_cells","depth_cells","height_cells"]): return false
    if not MoteTemplates.valid(value.template) or not color(value.primary_color) or not color(value.secondary_color) or not color(value.accent_color): return false
    for key in ["body_scale","head_scale","ear_scale","limb_scale"]:
        if not number(value[key],.5,1.5): return false
    return number(value.width_cells,.5,1.0) and number(value.depth_cells,.5,1.0) and number(value.height_cells,.75,2.0)

static func presence(value: Variant) -> bool:
    return App.exact(value,["position","yaw","activity","walk","push"]) and vector(value.position,-256,256) and number(value.yaw,-PI,PI) and value.activity is String and value.activity in ["idle","walk","push"] and number(value.walk,0,1) and number(value.push,0,1)

static func mote(value: Variant) -> bool:
    return App.exact(value,["mote_id","name","appearance","presence"]) and Text.valid_epoch(value.mote_id) and Text.valid_name(value.name) and appearance(value.appearance) and presence(value.presence)

static func default_mote(name_value := "Mote", id := "") -> Dictionary:
    return {"mote_id":Text.new_epoch() if id.is_empty() else id,"name":name_value,"appearance":{"template":"bear","primary_color":"#c9dfe4","secondary_color":"#f2f8f7","accent_color":"#8dafb5","body_scale":1.0,"head_scale":.95,"ear_scale":.9,"limb_scale":1.0,"width_cells":.9,"depth_cells":.9,"height_cells":1.1},"presence":{"position":[0,0,0],"yaw":0.0,"activity":"idle","walk":0.0,"push":0.0}}

static func scene(value: Variant) -> bool:
    if not App.exact(value,["scene_id","label","extent","background","tiles"]) or not App.token(value.scene_id,64) or not Text.valid_text(value.label,64,256) or not vector(value.extent,1,128) or not color(value.background) or not value.tiles is Array or value.tiles.size() > MAX_TILES: return false
    var ids: Dictionary = {}
    for tile in value.tiles:
        if not App.exact(tile,["id","kind","label","position","size","color"]) or not App.token(tile.id,64) or ids.has(tile.id) or not tile.kind is String or not tile.kind in ["glass","paper","light"] or not Text.valid_text(tile.label,48,192) or not vector(tile.position,-128,128) or not vector(tile.size,.05,16) or not color(tile.color): return false
        ids[tile.id] = true
    return true

static func motes(value: Variant) -> bool:
    if not value is Array or value.is_empty() or value.size() > MAX_MOTES: return false
    var ids: Dictionary = {}
    for item in value:
        if not mote(item) or ids.has(item.mote_id): return false
        ids[item.mote_id] = true
    return true

static func view_data(scene_value: Variant, motes_value: Variant) -> bool:
    # Leave room for the maximum bounded envelope identifiers/counters.
    return scene(scene_value) and motes(motes_value) and JSON.stringify({"scene":scene_value,"motes":motes_value}).to_utf8_buffer().size() <= MAX_BYTES - 512

static func permissions(value: Variant) -> bool:
    return App.exact(value,["observe","propose_presence"]) and value.observe is bool and value.propose_presence is bool and (not value.propose_presence or value.observe)

static func binding(value: Variant) -> bool:
    return App.exact(value,["connection_key","session_id","connection_epoch","scene_id","mote_id","authority_revision","permissions"]) and App.token(value.connection_key,48) and Text.valid_epoch(value.session_id) and Text.valid_epoch(value.connection_epoch) and App.token(value.scene_id,64) and Text.valid_epoch(value.mote_id) and App.integer(value.authority_revision) and permissions(value.permissions)

static func packet(value: Variant) -> bool:
    if not App.exact(value,["schema","version","plane","kind","session_id","connection_epoch","scene_id","authority_revision","sequence","payload"]): return false
    if not value.schema is String or not value.plane is String or not value.kind is String: return false
    if value.schema != "plyra.computer-scene" or not App.integer(value.version,VERSION,VERSION) or value.plane != "scene" or not Text.valid_epoch(value.session_id) or not Text.valid_epoch(value.connection_epoch) or not App.token(value.scene_id,64) or not App.integer(value.authority_revision) or not App.integer(value.sequence): return false
    match value.kind:
        "snapshot":
            if not App.exact(value.payload,["scene","motes"]) or not scene(value.payload.scene) or value.payload.scene.scene_id != value.scene_id or not motes(value.payload.motes): return false
        "presence_proposal":
            if not App.exact(value.payload,["request_id","mote_id","based_on_revision","presence"]) or not App.integer(value.payload.request_id) or not Text.valid_epoch(value.payload.mote_id) or not App.integer(value.payload.based_on_revision) or value.payload.based_on_revision != value.authority_revision or not presence(value.payload.presence): return false
        "proposal_result":
            if not App.exact(value.payload,["request_id","mote_id","accepted","reason"]) or not App.integer(value.payload.request_id) or not Text.valid_epoch(value.payload.mote_id) or not value.payload.accepted is bool or not value.payload.reason is String or not value.payload.reason in REASONS or value.payload.accepted != (value.payload.reason == "accepted"): return false
        "revoked":
            if not App.exact(value.payload,["reason"]) or not value.payload.reason is String or not value.payload.reason in ["disconnected","background","permission_denied","superseded"]: return false
        _: return false
    return JSON.stringify(value).to_utf8_buffer().size() <= MAX_BYTES

static func decode(bytes: PackedByteArray) -> Dictionary:
    var parsed:=StrictJson.decode_json(bytes,MAX_BYTES)
    if parsed.error!=OK: return {}
    var value: Variant = parsed.value
    return value if packet(value) else {}
