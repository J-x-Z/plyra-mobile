# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
const Lock=preload("res://scripts/lock/screen_lock.gd")
const Feedback=preload("res://scripts/tap_feedback.gd")
var checks:=0
var errors:=[]
var gate:Lock
func _initialize()->void:call_deferred("run")
func expect(label:String,ok:bool)->void:
    checks+=1
    if not ok:errors.append(label)
func finger(p:Vector2,pressed:bool,cancel:=false,id:=1)->InputEventScreenTouch:
    var e:=InputEventScreenTouch.new()
    e.position=p
    e.pressed=pressed
    e.index=id
    e.canceled=cancel
    return e
func run()->void:
    if "--verify" not in OS.get_cmdline_user_args():
        quit(2)
        return
    var feedback:=Feedback.new()
    root.add_child(feedback)
    var p:=Vector2(70,500)
    var q:=p-Vector2(0,170)
    expect("press silent",not feedback.observe(finger(p,true),1,0))
    expect("one per tap",feedback.observe(finger(p,false),1,78) and not feedback.observe(finger(p,false),1,81))
    feedback.observe(finger(p,true),1,200)
    expect("cancel silent",not feedback.observe(finger(p,false,true),1,260))
    feedback.observe(finger(p,true),1,400)
    var drag:=InputEventScreenDrag.new()
    drag.position=q
    drag.index=1
    feedback.observe(drag,1,420)
    expect("returning drag is not tap",not feedback.observe(finger(p,false),1,500))
    feedback.observe(finger(p,true),1,600)
    expect("hold silent",not feedback.observe(finger(p,false),1,1200))
    feedback.observe(finger(p,true),1,1300)
    feedback.observe(finger(q,true,false,2),1,1330)
    expect("multitouch silent",not feedback.observe(finger(q,false,false,2),1,1380) and not feedback.observe(finger(p,false),1,1410))
    expect("approved lengths",is_equal_approx(feedback.stream.get_length(),.076) and is_equal_approx(Feedback.cue(Feedback.CRYSTAL).get_length(),.5))
    gate=Lock.new()
    root.add_child(gate)
    gate.configure(true)
    var bounds:=Rect2(0,28,360,666)
    root.size=Vector2i(360,720)
    gate.present("lock",bounds,1.,{"reduce_motion":true})
    expect("standalone default preview off",not gate.face.preview)
    expect("public swipe only",not gate.pin.protected)
    gate.handle(finger(p,true))
    gate.handle(finger(q,false,true))
    expect("canceled swipe",gate.visible)
    gate.handle(finger(p,true))
    gate.handle(finger(q,true,false,2))
    gate.handle(finger(q,false))
    expect("second touch",gate.visible)
    gate.back()
    expect("no back escape",gate.visible)
    gate.handle(finger(p,true))
    gate.handle(finger(q,false))
    expect("swipe",not gate.visible)
    for fps in [30,60,120]:
        gate.present("lock",bounds,1.,{"animation_speed":125})
        gate.set_process(false)
        gate.handle(finger(p,true))
        drag.position=p-Vector2(18,66)
        gate.handle(drag)
        gate._paint(.016)
        expect("pull in both axes",gate.face.offset.y<0 and gate.face.offset.x<0 and gate.self_modulate.a==1.)
        gate.handle(finger(drag.position,false))
        gate._paint(.2)
        expect("under threshold recoils",gate.visible and gate.face.offset==Vector2.ZERO and gate.face.opening==0.)
        gate.handle(finger(p,true))
        gate.handle(finger(q,false))
        var frames:=0
        while gate.visible and frames<fps:
            gate._paint(1./fps)
            frames+=1
        expect("unravel time %d"%fps,not gate.visible and absf(frames/float(fps)-Lock.RELEASE_SECONDS/1.25)<1./fps+.0001)
    gate.present("lock",bounds,1.,{})
    gate.handle(finger(p,true))
    gate.handle(finger(q,false))
    gate._paint(.14)
    expect("in flight",gate.visible and gate.face.opening>0. and gate.self_modulate.a==0.)
    gate.relock()
    gate._paint(.6)
    expect("interrupted reveal reseals",gate.visible and gate.self_modulate.a==1. and gate.phase=="cover" and gate.face.opening==0.)
    var fp:=gate.pin._path
    var file:=FileAccess.open(fp,FileAccess.WRITE)
    file.store_string("bad")
    file.close()
    gate.pin.configure(fp)
    gate.present("lock",bounds,1.,{"reduce_motion":true})
    gate.handle(finger(p,true))
    gate.handle(finger(q,false))
    expect("record unreadable",gate.visible and gate.phase=="unlock" and gate.pin.damaged and gate.face.opening==0. and gate.self_modulate.a==1.)
    for screen:Vector2i in [Vector2i(320,568),Vector2i(432,900),Vector2i(1280,2772),Vector2i(900,432)]:
        var safe:=Rect2(Vector2(4,16),Vector2(screen)-Vector2(8,30))
        gate.fit(safe,3. if screen.x==1280 else 1.)
        var valid:=true
        for k in gate.face.keys:
            var r:Rect2=gate.face.keys[k]
            if not safe.encloses(r) or gate.face.key_at(r.get_center())!=k:valid=false
            gate.handle(finger(r.get_center(),true))
            gate.handle(finger(r.get_center(),false))
        expect("bounded keypad %s"%screen,valid and gate.visible)
    DirAccess.remove_absolute(fp)
    print("MOBILE_LOCK ",checks," errors ",errors)
    quit(int(not errors.is_empty()))
