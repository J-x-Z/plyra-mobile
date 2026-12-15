# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Optional signed/sealed paired text. Default constructor is entirely offline.
## No network payload becomes scene, application, resource or input authority.
const Owner=preload("res://scripts/shared/envelope_worker_owner.gd")
const Contract=preload("res://scripts/shared/chat_contract.gd")
const Format=preload("res://scripts/grove-network/envelope_format.gd")
const Transport=preload("res://scripts/grove-network/envelope_tcp_transport.gd")
signal message_received(entry: Dictionary)
signal delivery_changed(result: Dictionary)
signal changed()
var capability:="paired_experimental"
var role:="paired"
var status:="unprovisioned"
var active:=true
var local_name:="Mote"
var room:="lobby"
var provider_epoch:=Contract.new_epoch()
var _owner: RefCounted
var _options: Dictionary={}
var _recipient:=""
var _scope:=""
var _ttl:=3600
var _identity:=""
var _ready:=false
var _enabled:=false
var _sequence:=0
var _pending: Dictionary={}
var _outgoing: Dictionary={}
var _history: Array[Dictionary]=[]
var _seen: Dictionary={}
var _last_send_ms:=-1000
var _clock: Callable
var _reconciling:=false
var _last_dropped:=0
var _invalid_events:=0

func _init(trusted_owner: RefCounted=null,trusted_clock: Callable=Callable()) -> void:
    _owner=trusted_owner if trusted_owner!=null else Owner.new();_clock=trusted_clock
    _owner.worker_event.connect(_event);_owner.changed.connect(_owner_changed)
func configure(name_value: String,room_value: String="lobby") -> bool:
    if not Contract.valid_name(name_value) or not Contract.valid_room(room_value):return false
    local_name=name_value.strip_edges();room=room_value;changed.emit();return true
func retirement_owner() -> RefCounted:return _owner
func replacement_ready() -> bool:return _owner.drained()

func provision_trusted(profile: Dictionary) -> Error:
    if not replacement_ready() or not _pending.is_empty():return ERR_BUSY
    if not Format.exact_fields(profile,["private_key_pem","public_keys","scope","peer_secrets","recipient","ttl"]) or not Format.hex_string(profile.recipient,64) or not Format.integer(profile.ttl,1,Format.MAX_TTL):return ERR_INVALID_PARAMETER
    var options:={"private_key_pem":profile.private_key_pem,"public_keys":profile.public_keys,"scope":profile.scope,"peer_secrets":profile.peer_secrets,"store_name":""}
    if not Owner._options_valid(options) or not options.peer_secrets.has(profile.recipient):return ERR_INVALID_DATA
    _options=options.duplicate(true);_recipient=profile.recipient;_scope=profile.scope;_ttl=int(profile.ttl)
    status="provisioned";changed.emit();return OK
func start_provisioned() -> Error:
    if not active:return ERR_UNAUTHORIZED
    if _options.is_empty() or not replacement_ready():return ERR_UNCONFIGURED
    provider_epoch=Contract.new_epoch();_identity="";_ready=false;_enabled=false;_seen.clear();_outgoing.clear()
    var error: Error=_owner.start_options(_options)
    if error==OK:_options.clear();status="starting"
    else:status="start_refused"
    changed.emit();return error
func set_enabled(value: bool) -> Dictionary:return _control("set_enabled",{"value":value})
func listen_private(address: String,port: int) -> Dictionary:
    if not Transport.private_address(address) or port<1024 or port>65535:return {"ok":false,"reason":"invalid"}
    return _control("listen",{"address":address,"port":port})
func connect_private(address: String,port: int) -> Dictionary:
    if not Transport.private_address(address) or port<1024 or port>65535:return {"ok":false,"reason":"invalid"}
    return _control("connect",{"address":address,"port":port})
func _control(operation: String,arguments: Dictionary={}) -> Dictionary:
    if not active or not _ready:return {"ok":false,"reason":"not_ready"}
    if operation in ["listen","connect"] and not _enabled:return {"ok":false,"reason":"disabled"}
    return _owner.request(operation,arguments)

func send_chat(text: String,draft_revision: int=0) -> Dictionary:
    if not active:return _rejection(text,draft_revision,"inactive")
    if not _ready or not _enabled:return _rejection(text,draft_revision,"disconnected")
    if not Contract.valid_text(text) or draft_revision<0 or draft_revision>Contract.MAX_SEQUENCE:return _rejection(text,draft_revision,"invalid")
    if _pending.size()>=32 or _sequence>=Contract.MAX_SEQUENCE:return _rejection(text,draft_revision,"busy")
    var now: int=_clock.call() if _clock.is_valid() else Time.get_ticks_msec()
    if now-_last_send_ms<Contract.MIN_INTERVAL_MS:return _rejection(text,draft_revision,"rate")
    _sequence+=1;var request_id:=_sequence;var epoch:=provider_epoch
    var context:={"request":request_id,"draft_revision":draft_revision,"provider_epoch":epoch}
    _pending[request_id]={"text":text,"context":context,"generation":_owner.generation,"token":0,"name":local_name,"room":room}
    var admission: Dictionary=_owner.request("queue_text",{"recipient":_recipient,"text":text,"ttl":_ttl},context)
    if not admission.get("ok",false):_pending.erase(request_id);return _rejection(text,draft_revision,"busy" if admission.get("reason")=="queue_full" else "send_failed",request_id)
    _pending[request_id].token=int(admission.token);_last_send_ms=now
    # No signal during admission can clear a draft. Only a later matched
    # queue_text result authorizes the frontend's own revision/epoch check.
    return {"status":"pending" if admission.get("current",false) else "uncertain","reason":"admitted" if admission.get("current",false) else "retiring","request":request_id,"provider_epoch":epoch,"owner_generation":int(admission.generation),"draft_revision":draft_revision,"message_id":"","clear_draft":false}
func _rejection(_text: String,revision: int,reason: String,request_id: int=0) -> Dictionary:
    return {"status":"rejected","reason":reason,"request":request_id,"provider_epoch":provider_epoch,"owner_generation":_owner.generation,"draft_revision":revision,"message_id":"","clear_draft":false}

func poll(_delta: float) -> void:
    _owner.poll(32) # Also runs while inactive: retirement must finish.
    var state: Dictionary=_owner.snapshot()
    if state.drained and status=="retiring":status="stopped";_pending.clear();changed.emit()
    if not active or not _ready:return
    if int(state.dropped_events)>_last_dropped:
        _last_dropped=int(state.dropped_events);_reconciling=true
    if _reconciling:
        var result:=_control("inbox")
        if result.get("ok",false):_reconciling=false
        _control("status")
func set_active(value: bool) -> void:
    if active==value:return
    active=value
    if not value:_retire("background")
    else:changed.emit() # No create, reconnect, resume or draft replay.
func disconnect_network() -> void:_retire("disconnect")
func _retire(reason: String) -> void:
    var state: Dictionary=_owner.snapshot()
    if not state.worker_present and not state.retiring:return
    _ready=false;_enabled=false;status="retiring"
    _owner.retire(reason);provider_epoch=Contract.new_epoch();changed.emit()
func _owner_changed() -> void:
    var state: Dictionary=_owner.snapshot()
    if not state.worker_present:_ready=false;_enabled=false
    if state.retiring:status="retiring"
    changed.emit()

func _event(source: RefCounted,generation: int,value: Dictionary,context: Dictionary) -> void:
    if not _owner.is_current(source,generation):return
    if not value.get("kind") is String:_invalid_events+=1;return
    match value.kind:
        "ready":
            if not active or value.scope!=_scope or value.identity==_recipient:_invalid_events+=1;_retire("identity_refused");return
            _identity=value.identity;_ready=true;status="ready";changed.emit()
        "stopped":
            _ready=false;_enabled=false;status="stopped";changed.emit()
        "command_result":_command_result(source,generation,value,context)
        "received":
            if not Format.exact_fields(value,["kind","message"]) or not value.message is Dictionary:_invalid_events+=1;return
            _receive(value.message)
        "delivery":
            if not Format.exact_fields(value,["kind","id","state","reason"]) or not Format.hex_string(value.id,32) or not value.state is String or value.state not in ["queued","delivered","expired"] or not value.reason is String:_invalid_events+=1;return
            _delivery(value.id,value.state,value.reason,generation)

func _command_result(source: RefCounted,generation: int,value: Dictionary,context: Dictionary) -> void:
    if not _owner.is_current(source,generation) or not active:return
    var result: Dictionary=value.result
    if value.operation=="queue_text":
        if not Owner._context_valid(context) or context.is_empty() or not _pending.has(context.request):_invalid_events+=1;return
        var pending: Dictionary=_pending[context.request]
        if pending.context!=context or pending.generation!=generation or pending.token!=int(value.token) or context.provider_epoch!=provider_epoch:return
        _pending.erase(context.request)
        var id: String=result.get("id","") if result.get("id","") is String else ""
        var committed: bool=result.ok and Format.hex_string(id,32) and result.get("state") is String and result.state=="queued"
        var delivery:={"status":"queued" if committed else "rejected","reason":"committed" if committed else str(result.get("reason","send_failed")),"request":int(context.request),"provider_epoch":context.provider_epoch,"owner_generation":generation,"draft_revision":int(context.draft_revision),"message_id":id if committed else "","clear_draft":committed}
        if committed:
            _outgoing[id]=delivery.duplicate(true)
            if _outgoing.size()>128:_outgoing.erase(_outgoing.keys()[0])
            _append({"id":id,"speaker":"local","name":pending.name,"text":pending.text,"room":pending.room,"source":"paired_experimental","epoch":provider_epoch,"sequence":context.request})
            if not _owner.is_current(source,generation) or not active:return
        delivery_changed.emit(delivery)
    elif value.operation=="set_enabled":
        if result.ok:
            # The desired value is recovered from the worker's status, not an
            # unbound control result. Ask for one explicit status snapshot.
            _control("status")
        changed.emit()
    elif value.operation=="status":
        if not result.ok or not result.get("router") is Dictionary:return
        var router: Dictionary=result.router
        if not router.get("enabled") is bool or not router.get("identity") is String or not router.get("scope") is String or router.identity!=_identity or router.scope!=_scope:return
        _enabled=router.enabled;status="enabled" if _enabled else "ready"
        var states: Variant=router.get("states",{})
        if states is Dictionary and states.size()<=128:
            for id in states:
                if Format.hex_string(id,32) and states[id] is String and states[id] in ["queued","delivered"]:_delivery(id,states[id],"",generation)
                if not _owner.is_current(source,generation) or not active:return
        changed.emit()
    elif value.operation=="inbox":
        if not result.ok or not result.get("messages") is Array or result.messages.size()>128:return
        for entry in result.messages:
            if not _owner.is_current(source,generation) or not active:return
            if entry is Dictionary:_receive(entry)
    else:changed.emit()

func _delivery(id: String,state: String,reason: String,generation: int) -> void:
    if not active or not _ready or not _outgoing.has(id):return
    var original: Dictionary=_outgoing[id]
    if original.owner_generation!=generation or original.provider_epoch!=provider_epoch:return
    if state=="queued":return # Pre-commit queued notification is never enough.
    var result:=original.duplicate(true);result.status=state;result.reason=reason;result.clear_draft=false
    delivery_changed.emit(result)
func _receive(entry: Dictionary) -> void:
    if not active or not _ready or not Format.exact_fields(entry,["id","author","text","issued","expires"]) or not Format.hex_string(entry.id,32) or not entry.get("author") is String or entry.author!=_recipient or not Contract.valid_text(entry.text) or not Format.integer(entry.issued,0,Format.MAX_TIME) or not Format.integer(entry.expires,1,Format.MAX_TIME):_invalid_events+=1;return
    var now:=int(Time.get_unix_time_from_system())
    if int(entry.expires)<=now or int(entry.expires)<=int(entry.issued):return
    for id in _seen.keys():
        if _seen[id]<=now:_seen.erase(id)
    if _seen.has(entry.id) or _seen.size()>=128:return
    _seen[entry.id]=int(entry.expires)
    _append({"id":entry.id,"speaker":"peer","name":_recipient.left(12),"text":entry.text,"room":room,"source":"paired_experimental","epoch":provider_epoch,"sequence":0})
func _append(entry: Dictionary) -> void:
    _history.append(entry.duplicate(true))
    if _history.size()>Contract.MAX_HISTORY:_history.pop_front()
    message_received.emit(entry.duplicate(true))
func display_history() -> Array[Dictionary]:return _history.duplicate(true)
func snapshot() -> Dictionary:
    var owner: Dictionary=_owner.snapshot()
    return {"capability":capability,"role":role,"status":status,"active":active,"room":room,"name":local_name,"players":1+int(owner.authenticated_peers),"connected":int(owner.authenticated_peers)>0,"provider_epoch":provider_epoch,"owner_generation":owner.generation,"ready":_ready,"usable":active and _ready and _enabled,"pending_count":_pending.size(),"history_count":_history.size(),"retiring":owner.retiring,"replacement_ready":replacement_ready(),"store":"memory","invalid_events":_invalid_events}
