# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Bounded display metadata. Launches still require the live ApplicationHost.
## Offline/persisted metadata never restores an external application lease.
const Contract = preload("res://scripts/platform/application_contract.gd")
const Text = preload("res://scripts/shared/chat_contract.gd")
const Host = preload("res://scripts/platform/application_host.gd")
const BUILTIN_IDS = ["notes","chat","settings","files","terminal","clock","calculator","photos","calendar","converter","performance","weather","phone","messages","contacts","camera"]
const LEGACY_IDS = ["browser"]
signal changed()
var _external: Dictionary = {}
var _host: RefCounted
var _authority: Dictionary = {}
var _current_catalogue: Array = []
var _mutating := false
var _refresh_pending := false
var _refresh_scheduled := false

static func builtin_key(app_id: String) -> String:
    if app_id in BUILTIN_IDS: return "builtin:" + app_id
    if app_id in LEGACY_IDS: return "legacy:" + app_id
    return ""

static func _local_metadata(app_id: String) -> Dictionary:
    var title := ""
    match app_id:
        "notes": title = "笔记"
        "chat": title = "聊天"
        "settings": title = "设置"
        "files": title = "文件"
        "terminal": title = "终端"
        "clock": title = "时钟"
        "calculator": title = "计算器"
        "photos": title = "照片"
        "calendar": title = "日历"
        "converter": title = "单位换算"
        "performance": title = "系统监视器"
        "weather": title = "天气"
        "phone": title = "通话"
        "messages": title = "信息"
        "contacts": title = "联系人"
        "camera": title = "相机"
        "browser": title = "浏览器"
        _: return {}
    var local: bool = app_id in BUILTIN_IDS
    return {"key":builtin_key(app_id),"kind":"builtin" if local else "legacy","app_id":app_id,"title":title,"backend_id":"","app_ref":"","default_home":local,"available":local,"launchable":local,"persisted_only":false,"host_epoch":"","capability_revision":0}

static func external_key(backend_id: String,app_ref: String) -> String:
    if not Contract.token(backend_id,48) or not Contract.token(app_ref): return ""
    return "external:" + backend_id + ":" + app_ref

static func _external_identity(key: String) -> Dictionary:
    var parts := key.split(":")
    if parts.size() != 3 or parts[0] != "external" or external_key(parts[1],parts[2]) != key: return {}
    return {"backend_id":parts[1],"app_ref":parts[2]}

static func _external_metadata(backend_id: String,app_ref: String,title: String) -> Dictionary:
    return {"key":external_key(backend_id,app_ref),"kind":"external","app_id":"","title":title,"backend_id":backend_id,"app_ref":app_ref,"default_home":false,"available":false,"launchable":false,"persisted_only":false,"host_epoch":"","capability_revision":0}

func builtin(app_id: String) -> Dictionary:
    return _local_metadata(app_id).duplicate(true)

func import_offline_catalogue(backend_id: String,catalogue: Variant) -> bool:
    # Labels can populate launcher tiles; only the current Host grants launch.
    if _mutating or not Contract.token(backend_id,48) or not Contract.catalogue(catalogue): return false
    var merged: Dictionary=_external.duplicate(true)
    for item in catalogue:
        var key:=external_key(backend_id,item.app_ref)
        merged[key]=_external_metadata(backend_id,item.app_ref,item.title)
    if merged.size()>Contract.MAX_CATALOG: return false
    if merged==_external: return true
    _external=merged;_emit_changed();return true
func replace_offline_catalogue(backend_id: String,catalogue: Variant) -> bool:
    # Explicit launcher selection replacement, not inference that every app
    # missing from a page was uninstalled. Existing window identities persist.
    if _mutating or not Contract.token(backend_id,48) or not Contract.catalogue(catalogue): return false
    var live:=_live_authority()
    if not live.is_empty() and live.capabilities.backend_id==backend_id: return false
    var next: Dictionary={}
    for key in _external:
        if _external[key].backend_id!=backend_id: next[key]=_external[key].duplicate(true)
    for item in catalogue:
        next[external_key(backend_id,item.app_ref)]=_external_metadata(backend_id,item.app_ref,item.title)
    if next.size()>Contract.MAX_CATALOG: return false
    if next==_external: return true
    _external=next;_emit_changed();return true

func _trusted_state(candidate: RefCounted) -> Dictionary:
    if candidate == null or not is_instance_valid(candidate) or not candidate is Host: return {}
    var state: Dictionary = candidate.snapshot()
    if not state.get("active") is bool or not Text.valid_epoch(state.get("epoch")) or not Contract.integer(state.get("epoch_revision")): return {}
    var caps: Variant = state.get("capabilities")
    var catalogue: Variant = state.get("catalogue")
    if not Contract.capabilities(caps) or not Contract.catalogue(catalogue): return {}
    if not caps.catalog and not catalogue.is_empty(): return {}
    return {"active":state.active,"epoch":state.epoch,"epoch_revision":state.epoch_revision,"capabilities":caps.duplicate(true),"catalogue":catalogue.duplicate(true)}

func _disconnect_host() -> void:
    if _host != null and is_instance_valid(_host) and _host.changed.is_connected(_host_changed): _host.changed.disconnect(_host_changed)

func _emit_changed() -> void:
    # Readers observe a committed snapshot. Mutations from a subscriber are
    # refused; Host changes during the callback are coalesced after emission.
    _mutating = true
    changed.emit()
    _mutating = false
    if _refresh_pending and not _refresh_scheduled:
        _refresh_scheduled = true
        _refresh_bound_host.call_deferred()

func sync_host(candidate: RefCounted) -> bool:
    if _mutating: return false
    if candidate == null:
        var had_authority := _host != null or not _authority.is_empty()
        _disconnect_host(); _host = null; _authority = {}; _current_catalogue = []
        _refresh_pending = false
        if had_authority: _emit_changed()
        return true
    var state := _trusted_state(candidate)
    if state.is_empty(): return false
    var merged: Dictionary = _external.duplicate(true)
    if candidate.replaces_catalogue:
        for key in merged.keys():
            if merged[key].backend_id==state.capabilities.backend_id:merged.erase(key)
    for item in state.catalogue:
        var key := external_key(state.capabilities.backend_id,item.app_ref)
        merged[key] = _external_metadata(state.capabilities.backend_id,item.app_ref,item.title)
    # One bound over the entire retained cache, not 64 new entries per backend.
    # A caller may still resolve a persisted key without adding it to this cache.
    if merged.size() > Contract.MAX_CATALOG: return false
    var different: bool = candidate != _host or merged != _external or state != _authority
    if candidate != _host:
        _disconnect_host(); _host = candidate; _host.changed.connect(_host_changed)
    _external = merged; _authority = state; _current_catalogue = state.catalogue.duplicate(true)
    if different: _emit_changed()
    return true

func detach() -> bool:
    return sync_host(null)

func _host_changed() -> void:
    if _mutating:
        _refresh_pending = true; return
    if not sync_host(_host):
        # Keep the previously vetted labels untouched. Live validation in
        # resolve/entries withdraws authority even when this update is refused.
        _emit_changed()

func _refresh_bound_host() -> void:
    _refresh_scheduled = false
    if not _refresh_pending: return
    _refresh_pending = false
    if _host != null: _host_changed()

func _live_authority() -> Dictionary:
    var live := _trusted_state(_host)
    if live.is_empty() or _authority.is_empty() or not live.active: return {}
    if live.epoch != _authority.epoch or live.epoch_revision != _authority.epoch_revision or live.capabilities != _authority.capabilities or live.catalogue != _current_catalogue: return {}
    if not live.capabilities.available or not live.capabilities.catalog: return {}
    return live

func _resolved_external(metadata: Dictionary,live: Dictionary) -> Dictionary:
    var result: Dictionary = metadata.duplicate(true)
    if live.is_empty() or result.backend_id != live.capabilities.backend_id: return result
    var known := false
    for item in live.catalogue:
        if item.app_ref == result.app_ref: known = true; break
    if not known: return result
    result.available = true; result.launchable = live.capabilities.launch
    result.host_epoch = live.epoch; result.capability_revision = int(live.capabilities.revision)
    return result

func entries() -> Array[Dictionary]:
    var result: Array[Dictionary] = []
    for app_id in BUILTIN_IDS: result.append(_local_metadata(app_id))
    var live := _live_authority()
    for key in _external: result.append(_resolved_external(_external[key],live))
    return result.duplicate(true)

func resolve(key: String) -> Dictionary:
    # Old layouts used a non-executable terminal placeholder. Resolve that
    # identity to the single current local terminal without launching it.
    if key == "legacy:terminal": key = "builtin:terminal"
    for app_id in BUILTIN_IDS + LEGACY_IDS:
        if key == builtin_key(app_id): return _local_metadata(app_id).duplicate(true)
    if not _external.has(key): return {}
    return _resolved_external(_external[key],_live_authority())

func resolve_persisted(key: Variant,title: Variant) -> Dictionary:
    # A restore parser accepts only bounded display identity. It does not
    # mutate this cache, reconnect a backend, submit launch or mint an epoch.
    if not key is String or not Text.valid_text(title,80,320): return {}
    # Canonicalize only this former built-in placeholder, never external keys.
    # The caller still receives persisted_only and launchable=false.
    if key == "legacy:terminal": key = "builtin:terminal"
    var result: Dictionary = {}
    for app_id in BUILTIN_IDS + LEGACY_IDS:
        if key == builtin_key(app_id): result = _local_metadata(app_id); break
    if result.is_empty():
        var identity := _external_identity(key)
        if identity.is_empty(): return {}
        if _external.has(key): result = _external[key].duplicate(true)
        else: result = _external_metadata(identity.backend_id,identity.app_ref,title)
    result.launchable = false; result.persisted_only = true
    result.host_epoch = ""; result.capability_revision = 0
    if result.kind == "external": result.available = false
    return result.duplicate(true)
