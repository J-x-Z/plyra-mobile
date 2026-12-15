# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## One trusted worker owner. Construction creates no worker/thread/socket.
## A tree-level reaper must retain this owner until drained() is really true.
const Worker=preload("res://scripts/grove-network/envelope_worker.gd")
const Format=preload("res://scripts/grove-network/envelope_format.gd")
const Transport=preload("res://scripts/grove-network/envelope_tcp_transport.gd")
const MAX_PENDING:=32
const MAX_SETTLEMENTS:=64
const MAX_GENERATION:=2147483647
signal worker_event(source: RefCounted,generation: int,value: Dictionary,context: Dictionary)
signal changed()
var generation:=0
var _current: RefCounted
var _retired: Array[Dictionary]=[]
var _pending: Dictionary={}
var _settlements: Array[Dictionary]=[]
var _next_request:=0
var _ready:=false
var _polling:=false
var _dispatching:=false
var _factory: Callable
var _rejected_events:=0
var _dropped_events:=0
var _last_reason:=""
var _authenticated_peers:=0

func _init(trusted_fixture_factory: Callable=Callable()) -> void:
    _factory=trusted_fixture_factory

func start_options(options: Dictionary) -> Error:
    if not drained() or generation>=MAX_GENERATION or not _options_valid(options):return ERR_INVALID_PARAMETER
    var candidate: Variant=_factory.call() if _factory.is_valid() else Worker.new()
    if not candidate is RefCounted:return ERR_INVALID_PARAMETER
    for method in ["start","request","poll_events","status","stop","join_if_stopped"]:
        if not candidate.has_method(method):return ERR_INVALID_PARAMETER
    generation+=1;_current=candidate;_ready=false;_last_reason="starting"
    var error: Error=candidate.start(options.duplicate(true))
    if error!=OK:_current=null;_last_reason="start_refused"
    changed.emit();return error

func request(operation: String,arguments: Dictionary={},context: Dictionary={}) -> Dictionary:
    if _dispatching:return {"ok":false,"reason":"busy"}
    if _current==null or not _ready:return {"ok":false,"reason":"not_ready"}
    if _pending.size()>=MAX_PENDING or _next_request>=MAX_GENERATION:return {"ok":false,"reason":"queue_full"}
    if not _request_valid(operation,arguments) or not _context_valid(context):return {"ok":false,"reason":"invalid"}
    var source:=_current;var lease:=generation;_next_request+=1;var ticket:=_next_request
    # Register context before dispatch. Vendor results are read from its queue
    # only on a subsequent poll; even a synchronous fixture cannot acknowledge
    # an unbound frontend request through a direct signal connection.
    _pending[ticket]={"source":source,"generation":lease,"token":0,"operation":operation,"context":context.duplicate(true)}
    _dispatching=true
    var admission: Variant=source.request(operation,arguments.duplicate(true))
    _dispatching=false
    if not admission is Dictionary or not admission.get("ok") is bool or not admission.ok or not Format.integer(admission.get("token"),1,MAX_GENERATION):
        _pending.erase(ticket)
        return {"ok":false,"reason":str(admission.get("reason","refused")) if admission is Dictionary else "invalid_result"}
    _pending[ticket].token=int(admission.token)
    var current:=is_current(source,lease)
    return {"ok":true,"token":int(admission.token),"owner_request":ticket,"generation":lease,"current":current,"state":"submitted" if current else "uncertain"}

func is_current(source: RefCounted,lease: int) -> bool:
    return source!=null and source==_current and lease==generation
func stop(reason: String="stopped") -> void:retire(reason)
func retire(reason: String="stopped") -> void:
    if _current==null:return
    var source:=_current;var lease:=generation
    _current=null;_ready=false;_authenticated_peers=0;_last_reason=reason
    _retired.append({"source":source,"generation":lease})
    source.stop() # Cooperative: never wait on a live thread in a frame/exit.
    changed.emit()
func drained() -> bool:return _current==null and _retired.is_empty() and _pending.is_empty()

func poll(budget: int=32) -> void:
    if _polling or _dispatching:return
    _polling=true
    var limit:=clampi(budget,0,32)
    var slots: Array[Dictionary]=_retired.duplicate()
    if _current!=null:slots.push_front({"source":_current,"generation":generation})
    for slot in slots:
        var source: RefCounted=slot.source;var lease: int=slot.generation
        var events: Variant=source.poll_events(limit)
        if not events is Array or events.size()>limit:_rejected_events+=1
        else:
            for value in events:
                if not value is Dictionary:_rejected_events+=1;continue
                _consume(source,lease,value)
        var status: Variant=source.status()
        if status is Dictionary and Format.integer(status.get("dropped_events",0),0,MAX_GENERATION):_dropped_events=maxi(_dropped_events,int(status.get("dropped_events",0)))
        if is_current(source,lease) and status is Dictionary and status.get("transport") is Dictionary and Format.integer(status.transport.get("authenticated"),0,8):
            var peers: int=int(status.transport.authenticated)
            if peers!=_authenticated_peers:_authenticated_peers=peers;changed.emit()
    # A stopped thread can still have definitive results queued. Drain first.
    for slot in _retired.duplicate():
        var source: RefCounted=slot.source;var status: Variant=source.status()
        if not status is Dictionary or not Format.integer(status.get("pending_events"),0,MAX_GENERATION) or int(status.pending_events)>0:continue
        if not source.join_if_stopped():continue
        for ticket in _pending.keys():
            var record: Dictionary=_pending[ticket]
            if record.source==source and record.generation==slot.generation:
                _remember(ticket,record,{"ok":false,"reason":"unknown"},true);_pending.erase(ticket)
        _retired.erase(slot);changed.emit()
    _polling=false

func _consume(source: RefCounted,lease: int,value: Dictionary) -> void:
    if not value.get("kind") is String:_rejected_events+=1;return
    var kind: String=value.kind
    if kind=="command_result":
        if not Format.exact_fields(value,["kind","token","operation","result"]) or not Format.integer(value.token,1,MAX_GENERATION) or not value.operation is String or not value.result is Dictionary or not value.result.get("ok") is bool:_rejected_events+=1;return
        var ticket:=-1
        for key in _pending:
            var record: Dictionary=_pending[key]
            if record.source==source and record.generation==lease and record.token==int(value.token) and record.operation==value.operation:ticket=key;break
        if ticket<0:_rejected_events+=1;return
        var record: Dictionary=_pending[ticket];_pending.erase(ticket)
        var current:=is_current(source,lease)
        _remember(ticket,record,value.result,not current)
        if current:worker_event.emit(source,lease,value.duplicate(true),record.context.duplicate(true))
    elif kind=="ready":
        if not Format.exact_fields(value,["kind","identity","scope"]) or not Format.hex_string(value.identity,64) or not Format.hex_string(value.scope,64):_rejected_events+=1;return
        if is_current(source,lease):_ready=true;_last_reason="ready";worker_event.emit(source,lease,value.duplicate(true),{})
    elif kind=="stopped":
        if not Format.exact_fields(value,["kind","reason"]) or not value.reason is String or value.reason.length()>64:_rejected_events+=1;return
        if is_current(source,lease):
            worker_event.emit(source,lease,value.duplicate(true),{})
            if is_current(source,lease):retire("stopped")
    elif kind in ["received","delivery"]:
        # Pair validates the bounded plaintext/receipt event schema. A changed
        # current worker during an earlier callback must silence this old batch.
        if is_current(source,lease):worker_event.emit(source,lease,value.duplicate(true),{})
    else:_rejected_events+=1

func _remember(ticket: int,record: Dictionary,result: Dictionary,retired: bool) -> void:
    var ok: bool=result.get("ok",false)==true
    var message_id: String=result.get("id","") if result.get("id","") is String and Format.hex_string(result.get("id",""),32) else ""
    var state:="committed" if ok and record.operation=="queue_text" and not message_id.is_empty() else ("completed" if ok else ("cancelled" if result.get("reason") is String and result.reason=="cancelled" else "refused"))
    if result.get("reason") is String and result.reason=="unknown":state="uncertain"
    _settlements.append({"owner_request":ticket,"token":record.token,"generation":record.generation,"operation":record.operation,"request":record.context.get("request",0),"draft_revision":record.context.get("draft_revision",0),"provider_epoch":record.context.get("provider_epoch",""),"state":state,"message_id":message_id,"retired":retired,"clear_draft":false})
    if _settlements.size()>MAX_SETTLEMENTS:_settlements.pop_front()
func snapshot() -> Dictionary:
    return {"generation":generation,"worker_present":_current!=null,"ready":_ready,"retiring":not _retired.is_empty(),"retired_workers":_retired.size(),"pending_commands":_pending.size(),"drained":drained(),"authenticated_peers":_authenticated_peers,"dropped_events":_dropped_events,"rejected_events":_rejected_events,"reason":_last_reason,"settlements":_settlements.duplicate(true)}

static func _options_valid(options: Dictionary) -> bool:
    if not Format.exact_fields(options,["private_key_pem","public_keys","scope","peer_secrets","store_name"]) or not options.store_name is String or options.store_name!="":return false
    if not options.private_key_pem is String or options.private_key_pem.length()>4096 or not options.public_keys is Array or options.public_keys.is_empty() or options.public_keys.size()>32 or not Format.hex_string(options.scope,64) or not options.peer_secrets is Dictionary or options.peer_secrets.is_empty() or options.peer_secrets.size()>32:return false
    for pem in options.public_keys:
        if not pem is String or pem.length()>1024:return false
    for id in options.peer_secrets:
        if not Format.hex_string(id,64) or not options.peer_secrets[id] is PackedByteArray or options.peer_secrets[id].size()!=32:return false
    return true
static func _context_valid(value: Dictionary) -> bool:
    if value.is_empty():return true
    return Format.exact_fields(value,["request","draft_revision","provider_epoch"]) and Format.integer(value.request,1,MAX_GENERATION) and Format.integer(value.draft_revision,0,MAX_GENERATION) and Format.hex_string(value.provider_epoch,32)
static func _request_valid(operation: String,value: Dictionary) -> bool:
    match operation:
        "set_enabled":return Format.exact_fields(value,["value"]) and value.value is bool
        "listen","connect":return Format.exact_fields(value,["address","port"]) and value.address is String and Transport.private_address(value.address) and Format.integer(value.port,1024,65535)
        "queue_text":return Format.exact_fields(value,["recipient","text","ttl"]) and Format.hex_string(value.recipient,64) and Format.valid_text(value.text) and Format.integer(value.ttl,1,Format.MAX_TTL)
        "status","inbox","stop_transport":return value.is_empty()
    return false
