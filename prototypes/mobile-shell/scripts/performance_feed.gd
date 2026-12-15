# SPDX-License-Identifier: GPL-3.0-only
extends Node
## The quick card and full monitor share one sampler. Retire the CPU
## baseline and any inflight result when the last observer leaves.
const Readings=preload("res://scripts/platform/performance_readings.gd")
signal updated
const PERIOD:=1000
const HISTORY:=60
var samples:Array[Dictionary]=[]
var _users:Dictionary={}
var _due:=0
var _worker:=Thread.new()
var _zone:="?"
var _before:Array=[]
var _epoch:=0
var _launched:=-1
var _live:=false
var allowed:Callable

func _init() -> void:
    name="PerformanceFeed"
    set_process(false)

func watch(observer:Control) -> void:
    observer.tree_entered.connect(_observe.bind(observer))
    observer.visibility_changed.connect(_observe.bind(observer))
    observer.tree_exiting.connect(_leave.bind(observer.get_instance_id()))
    _observe(observer)

func _observe(observer:Control) -> void:
    if observer.is_visible_in_tree():
        _users[observer.get_instance_id()]=true
        set_process(true)
    else:_leave(observer.get_instance_id())

func reconsider() -> void:
    if _users.is_empty():return
    if not allowed.is_valid() or allowed.call():set_process(true)
    else:
        _pause()
        set_process(_worker.is_started())

func _leave(id:int) -> void:
    _users.erase(id)
    if _users.is_empty():
        _pause()
        set_process(_worker.is_started())

func _pause() -> void:
    if not _live:return
    _epoch+=1
    _live=false
    _before=[]
    _due=0

func _accept(data:Dictionary,now:int) -> void:
    var point:={"when":now,"fps":Engine.get_frames_per_second(),"step":Performance.get_monitor(Performance.TIME_PROCESS)*1000.0}
    if data.has("zone"):_zone=data.zone
    var ticks:Array=data.get("ticks",[])
    if not ticks.is_empty():
        var busy:=Readings.busy(_before,ticks)
        if busy>=0.:point.cpu=busy
    _before=ticks
    if not data.get("memory",{}).is_empty():
        point.ram=data.memory.load
        point.used=data.memory.used
        point.total=data.memory.total
    else:
        var allocation:=int(Performance.get_monitor(Performance.MEMORY_STATIC))
        if allocation>0:point.heap=allocation
    if data.has("temp"):
        point.temp=data.temp
        point.sensor=data.sensor
    if not samples.is_empty() and now-samples.back().when>PERIOD*2:samples.clear()
    samples.append(point)
    if samples.size()>HISTORY:samples.pop_front()
    updated.emit()

func _process(_delta:float) -> void:
    var now:=Time.get_ticks_msec()
    if _users.is_empty() or (allowed.is_valid() and not allowed.call()):_pause()
    else:_live=true
    if _worker.is_started():
        if _worker.is_alive():return
        var result:Variant=_worker.wait_to_finish()
        if _live and _launched==_epoch and result is Dictionary:_accept(result,now)
    if not _live:
        set_process(false)
        return
    if now<_due:return
    # Need two aggregate readings for CPU. Prime once on open, then
    # settle to a 1 Hz cadence. Never carry a baseline across app suspension.
    _due=now+(260 if _before.is_empty() and _due==0 and OS.get_name()=="Linux" else PERIOD)
    _launched=_epoch
    if OS.get_name()=="Linux":
        if _worker.start(Readings.snapshot.bind(_zone),Thread.PRIORITY_LOW)==OK:return
    _accept({},now)

func _exit_tree() -> void:
    if _worker.is_started():_worker.wait_to_finish()
