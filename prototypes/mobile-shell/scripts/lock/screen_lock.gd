# SPDX-License-Identifier: GPL-3.0-only
extends ColorRect
## Private local UI. The CPG demonstration drives artwork only. It is never
## an input to unlock, set, change or remove a credential.
const Pin=preload("res://scripts/lock/pin_store.gd")
const Weave=preload("res://scripts/lock/pulse_weave.gd")
const Face=preload("res://scripts/lock/lock_face.gd")
const Motion=preload("res://scripts/phone_motion.gd")
signal closed(result:String)
var pin:=Pin.new()
var weave:Weave
var face:Face
var phase:=""
var purpose:=""
var preview_enabled:=false
var _digits:=PackedByteArray()
var _first:=PackedByteArray()
var _touch:=-1
var _start:=Vector2.ZERO
var _last:=Vector2.ZERO
var _stamp:=0
var _sample_at:=0
var _selected:=""
var _consumed:=false
var _allow_sound:=true
var _english:=false
var _reduced:=false
var _rate:=1.
var _error:=""
var _stamp_ui:=[]
var _suspended:=false
var _fit_signature:=[]
var _leaving:=""
var _fade:=1.0
# Motion speed applies only to presentation, never to credential verification.
const RELEASE_SECONDS:=.55
var _tug:=Vector2.ZERO

func _init()->void:
    name="ScreenLock"
    mouse_filter=MOUSE_FILTER_IGNORE
    color=Color("080f14")
    hide()
    add_child(pin)
    pin.finished.connect(_verified)
    set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    z_index=100

func _ready()->void:set_process(false)

func configure(isolated:bool)->void:
    pin.configure("user://verification-lock-%d"%OS.get_process_id() if isolated else Pin.PATH)
    preview_enabled="--plyra-cpg-preview" in OS.get_cmdline_user_args()

func _build()->void:
    weave=Weave.new()
    add_child(weave)
    weave.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    face=Face.new()
    add_child(face)
    face.set_anchors_and_offsets_preset(PRESET_FULL_RECT)

func prepare_optics()->void:
    # Hidden one-shot draw on the native handset. It uses the same bounded
    # viewport as the next lock, never a copy of the desktop or a PIN prompt.
    if visible or face!=null:return
    _build()
    weave.setup(false)
    weave.update(0.,size*.5,false,0.,false,0.)

func present(operation:String,bounds:Rect2,dp:float,prefs:Dictionary)->void:
    if operation not in ["lock","setup","remove"]:return
    if face==null:_build()
    _reduced=prefs.get("reduce_motion",false)
    _rate=Motion.speed(prefs)
    _english=str(prefs.get("locale","zh_CN")).begins_with("en")
    _allow_sound=prefs.get("tap_sound",true)
    _suspended=false
    _leaving=""
    _reset_cover()
    _fit_signature=[]
    purpose=operation
    pin.revoke()
    _erase()
    face.english=_english
    face.lift=0.
    face.intro=1. if _reduced else 0.
    face.modulate.a=face.intro
    weave.setup(_reduced)
    face.preview=preview_enabled and weave.quantum
    _screen("cover" if purpose=="lock" else ("current" if pin.protected else "new"))
    show()
    fit(bounds,dp)
    set_process(true)
    _paint(0.)

func _reset_cover()->void:
    _fade=1.
    _tug=Vector2.ZERO
    self_modulate.a=1.
    modulate.a=1.
    face.opening=0.
    face.offset=Vector2.ZERO

func fit(bounds:Rect2,dp:float)->void:
    if not visible or not bounds.has_area():return
    var sig:=[bounds,dp,size]
    if _fit_signature==sig:return
    _fit_signature=sig
    _release()
    face.fit(bounds,dp)
    _stamp_ui=[]

func _erase()->void:
    _digits.fill(0)
    _digits.clear()
    _first.fill(0)
    _first.clear()

func _screen(next:String,msg:="")->void:
    _release()
    phase=next
    _digits.fill(0)
    _digits.clear()
    face.dim=phase!="cover"
    face.error=0.
    face.lift=0.
    _tug=Vector2.ZERO
    _error=msg
    _stamp_ui=[]
    _refresh()

func _tr(zh:String,en:String)->String:return en if _english else zh

func _refresh()->void:
    var remaining:=pin.wait_seconds()
    var key:=[phase,_digits.size(),remaining,pin.busy(),_error,int(Time.get_unix_time_from_system()/60.)]
    if key==_stamp_ui:return
    _stamp_ui=key
    face.title={"cover":"","unlock":_tr("输入 PIN","Enter PIN"),"current":_tr("输入当前 PIN","Enter current PIN"),
        "new":_tr("设置 6 位 PIN","Set a 6-digit PIN"),"repeat":_tr("再次输入 PIN","Confirm PIN")}.get(phase,"")
    face.hint=_error
    if pin.damaged:face.hint=_tr("锁屏资料异常，请修复资料","Lock record needs repair")
    elif not pin.available() and face.dim:face.hint=_tr("PIN 校验程序不可用","PIN verifier unavailable")
    elif remaining>0:face.hint=_tr("%d 秒后可重试","Try again in %d s")%remaining
    elif pin.busy():face.hint=_tr("验证中…","Verifying…")
    elif face.hint=="" and phase=="current" and purpose=="remove":face.hint=_tr("验证后改为滑动解锁","Verify to switch to swipe")
    face.count=_digits.size()
    face.waiting=pin.busy() or remaining>0 or not pin.available()
    face.queue_redraw()

func _fail(message:String)->void:
    _digits.fill(0)
    _digits.clear()
    _error=message
    face.error=.001 if _reduced else 1.
    _refresh()

func _leave(result:String)->void:
    pin.revoke()
    _erase()
    _release()
    _leaving=result
    _fade=1.
    if _reduced:_finish()
    elif result=="unlocked":
        # Only a confirmed swipe or an accepted PIN may expose the view behind
        # this opaque guard. Never use a snapshot of the user's application.
        self_modulate.a=0.
        face.error=0.

func _finish()->void:
    var result:=_leaving
    _leaving=""
    phase=""
    purpose=""
    set_process(false)
    weave.stop(true)
    hide()
    closed.emit(result)

func _verified(operation:String,result:String)->void:
    if not visible or _suspended:return
    if result=="wrong":
        _fail(_tr("PIN 不正确","Incorrect PIN"))
    elif result=="correct" and operation=="change" and purpose=="setup":
        _screen("new")
    elif result=="correct" and operation=="unlock" and purpose=="lock":
        _leave("unlocked")
    elif result in ["saved","removed"] and purpose!="lock":
        _leave(result)
    else:
        _fail(_tr("暂时无法验证，请重试","Could not verify. Try again."))

func _unlock_request()->void:
    if not pin.current() or pin.protected:
        _screen("unlock")
        if not pin.current():_fail(_tr("锁屏资料异常，请重新启动","Lock record changed. Restart Plyra."))
    else:_leave("unlocked")

func relock()->void:
    if _leaving=="unlocked":
        interrupt()
        pause(false)
    else:back()

func back()->void:
    if not visible or _suspended or not _leaving.is_empty():return
    if purpose!="lock":_leave("cancel")
    elif phase!="cover":
        pin.revoke()
        _erase()
        _screen("cover")
    else:_release()

func interrupt()->void:
    if not visible:return
    pin.revoke()
    _erase()
    _release()
    weave.stop(true)
    _leaving=""
    _reset_cover()
    if purpose!="lock" and not pin.protected:
        _leaving="cancel"
        _finish()
        return
    purpose="lock"
    _screen("cover")
    pause(true)

func pause(value:bool)->void:
    if not visible or _suspended==value:return
    _suspended=value
    if value:
        weave.stop(true)
        _release()
    set_process(not value)

func _key(key:String)->void:
    if key=="back":back();return
    if pin.busy() or not pin.available() or pin.wait_seconds()>0:return
    if key=="erase":
        if _digits.size()>0:
            _digits[-1]=0
            _digits.resize(_digits.size()-1)
        _refresh()
        return
    if key.length()!=1 or key not in "0123456789" or _digits.size()>=6:return
    _digits.append(key.unicode_at(0))
    _error=""
    _refresh()
    if _digits.size()!=6:return
    if phase=="new":
        _first=_digits.duplicate()
        _screen("repeat")
        return
    if phase=="repeat":
        var match_pin:=Crypto.new().constant_time_compare(_first,_digits)
        _first.fill(0)
        _first.clear()
        if not match_pin:
            _screen("new",_tr("两次输入不同，请重新设置","PINs differ. Try again."))
            return
    var op:="save" if phase=="repeat" else ("unlock" if phase=="unlock" else ("change" if purpose=="setup" else "remove"))
    var sent:=pin.submit(op,_digits)
    _digits.fill(0)
    _digits.clear()
    if not sent:_fail(_tr("无法使用 PIN 校验","PIN verification unavailable"))
    _refresh()

func _release()->void:
    _touch=-1
    _selected=""
    _sample_at=0
    _consumed=false
    if face!=null:
        face.active=""
        face.queue_redraw()
    if weave!=null:weave.stop()

func handle(event:InputEvent)->void:
    if not visible or _suspended or _leaving!="":return
    if event is InputEventKey:
        if not event.pressed or event.echo:return
        var code:int=event.keycode
        if code in [KEY_ESCAPE,KEY_BACK]:back()
        elif phase=="cover":
            if code in [KEY_UP,KEY_SPACE,KEY_ENTER,KEY_KP_ENTER]:_unlock_request()
        elif code in [KEY_BACKSPACE,KEY_DELETE]:_key("erase")
        elif code>=KEY_0 and code<=KEY_9:_key(str(code-KEY_0))
        elif code>=KEY_KP_0 and code<=KEY_KP_9:_key(str(code-KEY_KP_0))
        return
    var finger:=event is InputEventScreenTouch or event is InputEventScreenDrag
    if not finger and not (event is InputEventMouseButton or event is InputEventMouseMotion):return
    if event is InputEventMouseButton and event.button_index!=MOUSE_BUTTON_LEFT:return
    var id:int=event.index if finger else 100000
    var moving:=event is InputEventScreenDrag or event is InputEventMouseMotion
    var p:Vector2=event.position
    if not moving and event.canceled:
        _release()
        return
    if not moving and event.pressed:
        if _touch!=-1:
            _release()
            return
        _touch=id
        _start=p
        _last=p
        _stamp=Time.get_ticks_msec()
        if phase=="cover":
            if face.preview and p.distance_to(face.center)<minf(80*face.unit,minf(size.x,size.y)*.185):
                _sample_at=_stamp+135
        else:
            _selected=face.key_at(p)
            face.active=_selected
            face.queue_redraw()
        return
    if id!=_touch:return
    _last=p
    var travel:=_start-p
    if phase=="cover":
        if travel.length()>13*face.unit:
            _sample_at=0
            if weave.holding:weave.stop()
        if not _consumed:
            var up:=maxf(0.,travel.y-absf(travel.x)*.26)
            face.lift=clampf(up/(145*face.unit),0.,1.) if absf(travel.x)<maxf(14,travel.y) else 0.
            _tug=Vector2(clampf((p.x-face.center.x)/maxf(size.x,1.),-.5,.5),-1.)
            face.queue_redraw()
        if not moving:
            var confirmed:=not _consumed and travel.y>=minf(face.safe.size.y*.19,78*face.unit) and travel.y>absf(travel.x)*1.2
            _release()
            if confirmed:_unlock_request()
        return
    if face.key_at(p)!=_selected:
        _selected=""
        face.active=""
        face.queue_redraw()
    if not moving:
        var key:=_selected
        _release()
        if key!="":_key(key)

func _paint(delta:float)->void:
    if _sample_at>0 and Time.get_ticks_msec()>=_sample_at:
        _sample_at=0
        _consumed=true
        weave.start(_last,_allow_sound)
    var redraw:=false
    if face.intro<1.:
        face.intro=minf(1.,face.intro+delta*_rate/.28)
        redraw=true
    if _touch<0 and face.lift>0. and _leaving=="":
        face.lift=maxf(0.,face.lift-delta*_rate*5.)
        redraw=true
    if face.error>0.:
        face.error=maxf(0.,face.error-delta*3.7)
        redraw=true
    if _leaving!="":
        if _leaving=="unlocked":
            _fade=maxf(0.,_fade-delta*_rate/RELEASE_SECONDS)
            face.opening=1.-_fade
            redraw=true
        else:
            _fade=maxf(0.,_fade-delta*_rate/.21)
            modulate.a=smoothstep(0.,1.,_fade)
        if _fade<=0.:
            _finish()
            return
    var tension:=0. if _reduced else face.lift
    var offset:=_tug*Vector2(face.safe.size.x*.24,face.safe.size.y*.065)*tension
    if offset!=face.offset:
        face.offset=offset
        redraw=true
    face.modulate.a=(1.-pow(1.-face.intro,3))*(1.-.46*tension)*(1.-smoothstep(.02,.34,face.opening))
    weave.update(delta,face.center+offset,face.preview and not face.dim,tension,face.dim,face.opening)
    if face.preview and (face.wave!=weave.sample or face.progress!=weave.progress):
        face.progress=weave.progress
        face.wave=weave.sample
        redraw=true
    _refresh()
    if redraw:face.queue_redraw()

func _process(delta:float)->void:_paint(delta)

# FVPROV1 12476 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI2NjY3YmI3ZjhlNjFjMDRiYzA4ZjI2OTEwNjI3YzU5ZGIwYzhjYmUyMjkxYzIzMmE4M2UxYzlhZjdiNzU2YWFmIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL2xvY2svc2NyZWVuX2xvY2suZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiJmZTFlYTAxNDQ2ZWY5ODcwMjQ1NTAyNjk0MmY1NTU0NWNmZmExMTIxYzc5Y2NiOWYyNDU4YzJhYzJkNTQwMDU3MjdlN2MwOWE2YzA5MzIyZGJlNDU5YTA5ZWJjMjAzYTdiYTM0NTc1OGYxZmRjOTQzYTcwY2IwZmE1ZGE0YzAwMCJ9XX1d FVPROV1-END
