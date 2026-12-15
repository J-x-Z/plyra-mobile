# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
## Identity, old layout compatibility and Home placement. No shell process starts.
const Registry=preload("res://scripts/platform/application_registry.gd")
const Model=preload("res://scripts/session_model.gd")
const Grid=preload("res://scripts/home_grid.gd")
const Defaults=preload("res://scripts/home_tile_defaults.gd")
const Preferences=preload("res://scripts/storage/preferences_codec.gd")
const Icon=preload("res://scripts/tile_icon.gd")
var checks:=0
var failures: Array[String]=[]
var preference_observation: Dictionary={}
func check(value: bool,label: String) -> void:
    checks+=1
    if not value: failures.append(label);push_error("TERMINAL REGISTRY FAILED "+label)
func _initialize() -> void: run.call_deferred()
func snapshot(version: int,key: String) -> Dictionary:
    var item:={"id":8,"application_key":key,"metadata_title":"Saved terminal","position":[12,24]}
    if version==1: item={"id":8,"app":"terminal","position":[12,24]}
    if version==3: item["size"]=[240,320]
    return {"schema":"plyra.mobile.layout","version":version,"mode":"fullscreen","focused":8,"windows":[item]}
func run() -> void:
    var registry:=Registry.new()
    var expected: Array=["builtin:notes","builtin:chat","builtin:settings","builtin:files","builtin:terminal","builtin:clock","builtin:calculator","builtin:photos","builtin:calendar","builtin:converter","builtin:performance","builtin:weather","builtin:phone","builtin:messages","builtin:contacts","builtin:camera"]
    check(registry.entries().map(func(item):return item.key)==expected,"sixteen builtins retain the previous terminal position")
    var terminal:=registry.resolve("builtin:terminal")
    check(terminal.kind=="builtin" and terminal.app_id=="terminal" and terminal.default_home and terminal.launchable,"terminal is an actual local builtin entry")
    check(registry.resolve("legacy:terminal")==terminal and Registry.builtin_key("terminal")==terminal.key,"old explicit identity maps to exactly the same canonical metadata")
    for key in ["builtin:terminal","legacy:terminal"]:
        var restored:=registry.resolve_persisted(key,"Saved terminal")
        check(restored.key=="builtin:terminal" and restored.kind=="builtin" and restored.persisted_only and not restored.launchable and restored.host_epoch.is_empty(),"restored terminal is canonical but never process authority "+key)
    check(registry.resolve("legacy:browser").kind=="legacy" and not registry.resolve("legacy:browser").launchable,"browser compatibility placeholder remains unchanged")
    var model:=Model.new()
    for version in [1,2,3]:
        var parsed:=model.parse_snapshot(snapshot(version,"legacy:terminal"))
        check(parsed.ok and parsed.windows[8].application_key=="builtin:terminal" and parsed.windows[8].kind=="builtin" and parsed.windows[8].app=="terminal","old terminal layout canonicalizes in memory, version %d" % version)
        check(model.windows.is_empty() and model.mode==Model.HOME and model.launch_pending==-1,"parse alone never creates windows, process or pending launch %d" % version)
    for version in [2,3]:
        var duplicate:=snapshot(version,"legacy:terminal")
        var second: Dictionary=duplicate.windows[0].duplicate(true);second.id=9;second.application_key="builtin:terminal";duplicate.windows.append(second)
        check(not model.parse_snapshot(duplicate).ok,"canonical+alias duplicate atomically refused, version %d" % version)
    var id:=model.launch("legacy:terminal")
    check(id>0 and model.windows[id].application_key=="builtin:terminal" and model.windows[id].kind=="builtin","explicit old key launch creates one canonical logical window")
    check(model.finish_launch(id) and model.launch("terminal")==id and model.windows.size()==1,"canonical open reuses old-key window")
    check(model.finish_launch(id) and model.launch("legacy:terminal")==id and model.windows.size()==1,"old-key open reuses canonical window")
    model.cancel_launch(true)
    check(model.launch("terminal",true)==-1,"terminal remains a single local writer/session window")
    var encoded:=model.snapshot()
    check(encoded.version==2 and encoded.windows[0].application_key=="builtin:terminal" and encoded.windows[0].keys().size()==4,"ordinary current layout keeps v2 fields; no persistence schema change")
    var spans:=Defaults.spans({})
    check(spans["builtin:terminal"]==1 and spans["builtin:files"]==2,"terminal is small and files is medium by default")
    var saved_positions: Dictionary={"builtin:notes":{"column":4,"row":0},"builtin:chat":{"column":0,"row":0},"builtin:settings":{"column":0,"row":3},"builtin:files":{"column":3,"row":6}}
    var supplied:=saved_positions.duplicate(true)
    var entries: Array=[]
    for key in expected: entries.append({"key":key,"span":spans[key]})
    var grid:=Grid.new()
    check(grid.configure(entries,Rect2(0,44,432,828),1.0,saved_positions),"new terminal packs beside existing saved anchors")
    for slot in grid.slots:
        if supplied.has(slot.key): check(slot.column==supplied[slot.key].column and slot.row==supplied[slot.key].row,"custom old anchor unchanged "+slot.key)
    check(saved_positions==supplied,"packing never mutates user preference dictionaries")
    var full: Array=[];var positions: Dictionary={};var sizes: Dictionary={}
    for key in expected: full.append({"key":key,"span":2})
    for index in range(64): full.append({"key":"external:test.host:app-%d" % index,"span":2})
    check(grid.configure(full,Rect2(0,0,432,96)) and grid.rows==2 and grid.slots.size()==80 and grid.slots.back().column==158,"sixteen builtins plus 64 external entries fit the minimum two-row grid")
    for slot in grid.slots:
        positions[slot.key]={"column":slot.column,"row":slot.row};sizes[slot.key]=2
    check(Preferences.home_positions(positions) and Preferences._home_sizes(sizes),"all 80 visible identities may be saved without changing encoding")
    var preference_document:=Preferences.default_document()
    preference_document.preferences["home_tile_positions"]=positions.duplicate(true);preference_document.preferences["home_tile_sizes"]=sizes.duplicate(true)
    preference_document.preferences["mote_template"]="legacy-inert-extension"
    var preference_encoding:=Preferences.encode(preference_document)
    var preference_decoding:=Preferences.decode(preference_encoding.text) if preference_encoding.ok else {}
    var preference_roundtrip: bool=preference_encoding.ok and preference_decoding.get("ok",false)
    if preference_roundtrip:
        var decoded_document: Dictionary=preference_decoding.document
        preference_roundtrip=float(decoded_document.version)==1 and decoded_document.preferences.get("mote_template")=="legacy-inert-extension" and decoded_document.preferences.home_tile_positions.size()==80 and decoded_document.preferences.home_tile_sizes.size()==80
        for key in positions:
            preference_roundtrip=preference_roundtrip and int(decoded_document.preferences.home_tile_positions[key].column)==int(positions[key].column) and int(decoded_document.preferences.home_tile_positions[key].row)==int(positions[key].row) and float(decoded_document.preferences.home_tile_sizes[key])==2
    preference_observation={"encoded_ok":preference_encoding.ok,"encoded_reason":preference_encoding.reason,"decoded_ok":preference_decoding.get("ok",false),"decoded_reason":preference_decoding.get("reason","not_decoded"),"all_values_roundtrip":preference_roundtrip}
    # JSON numeric subtypes are explicitly not a wire guarantee; compare their
    # exact integral values and every key, rather than Dictionary int/float tags.
    check(preference_roundtrip,"full 80-entry preference encode/decode preserves v1 and inert extensions")
    var proposal:=grid.propose_move(full.back().key,319,0)
    check(proposal.ok and proposal.positions[full.back().key].column==319,"new last-column coordinate participates in normal drag proposals")
    positions["external:test.host:overflow"]={"column":0,"row":0};sizes["external:test.host:overflow"]=1
    check(not Preferences.home_positions(positions) and not Preferences._home_sizes(sizes),"81-entry preference maps still refuse atomically")
    full.append({"key":"external:test.host:overflow","span":1})
    check(not grid.configure(full,Rect2(0,0,432,96)),"81-entry runtime grid still refuses")
    check(Preferences.canonical_application_key("legacy:terminal") and Preferences.canonical_application_key("builtin:terminal"),"both bounded old and current names are readable without migrating extension data")
    var icon:=Icon.mesh("terminal")
    check(icon!=null and icon.get_surface_count()==1 and icon.get_aabb().size.x>0 and Icon.mesh("terminal")==icon,"terminal uses the established cached vector icon geometry")
    Icon._cache.clear()
    print("MOBILE_TERMINAL_REGISTRY "+JSON.stringify({"passed":failures.is_empty(),"checks":checks,"failures":failures,"schema_changed":false,"processes_started":false,"default_builtin_count":16,"external_limit":64,"home_limit":80,"preference_observation":preference_observation}))
    quit(0 if failures.is_empty() else 1)
