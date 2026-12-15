# SPDX-License-Identifier: GPL-3.0-only
extends AudioStreamPlayer
## Only physical contacts enter here. The Shell's synthetic GUI mouse
## companions, drags, long holds and extra contacts never get a second sound.
const TOUCH:="res://assets/lock/touch.pcm"
const CRYSTAL:="res://assets/lock/crystal.pcm"
var _contacts:Dictionary={}
var _last:=-100
var _start:=0
var _origin:=Vector2.ZERO
var _armed:=false

static func cue(file:String)->AudioStreamWAV:
    var wave:=AudioStreamWAV.new()
    wave.mix_rate=32000
    wave.format=AudioStreamWAV.FORMAT_16_BITS
    wave.stereo=false
    wave.data=FileAccess.get_file_as_bytes(file)
    return wave

func _ready()->void:
    name="TapFeedback"
    stream=cue(TOUCH)
    max_polyphony=2
    volume_db=-3.5

func reset()->void:
    _armed=false
    _contacts.clear()

func observe(event:InputEvent,dp:float,now:int)->bool:
    var touch:=event is InputEventScreenTouch or event is InputEventScreenDrag
    if not touch and not event is InputEventMouseButton and not event is InputEventMouseMotion:return false
    if event is InputEventMouseButton and event.button_index!=MOUSE_BUTTON_LEFT:return false
    var id:int=event.index if touch else -1
    var move:=event is InputEventScreenDrag or event is InputEventMouseMotion
    if not move and event.pressed and not event.canceled:
        _armed=_contacts.is_empty()
        if _contacts.size()<16:_contacts[id]=true
        _start=now
        _origin=event.position
        return false
    if not _contacts.has(id):return false
    if _origin.distance_squared_to(event.position)>pow(9*dp,2) or now<_start or now-_start>300:_armed=false
    if move:return false
    _contacts.erase(id)
    var tap:bool=_armed and not event.canceled and now-_last>=43
    _armed=false
    if tap:_last=now
    return tap
