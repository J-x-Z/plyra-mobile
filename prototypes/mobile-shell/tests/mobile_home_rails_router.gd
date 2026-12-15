# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
## Ordinary Home rails are declared Plyra policy, not Windows Start calibration.
## Logical traces are converted once to viewport px; Router actions stay in px.
const Router=preload("res://scripts/touch_router.gd")
const SIZE:=Vector2(800,1200)
const START:=Vector2(300,300)
const OUT:="res://home-rails-router-result.json"
var checks:Array[Dictionary]=[]
var failures:Array[String]=[]
var finished:=false

func _initialize()->void:
    if "--verify" not in OS.get_cmdline_user_args():
        print("MOBILE_HOME_RAILS_ROUTER requires -- --verify")
        quit(2);return
    create_timer(30.0).timeout.connect(func()->void:
        if not finished:check(false,"bounded 30 second deadline");finish())
    run.call_deferred()

func check(ok:bool,label:String,details:Dictionary={})->void:
    checks.append({"name":label,"passed":ok,"details":details})
    if not ok:failures.append(label);print("FAIL MOBILE_HOME_RAILS_ROUTER ",label," ",JSON.stringify(details))

func make_router(scale:float=1.0,mode:String="home",role:String="tile",extra:Dictionary={})->Variant:
    var router:Variant=Router.new()
    var settings:Dictionary={"home_dp_scale":scale}
    settings.merge(extra,true)
    router.configure(mode,SIZE,[{"id":42,"role":role,"rect":Rect2(Vector2.ZERO,SIZE),"z_order":1}],settings)
    return router

func down(router:Variant,point:Vector2=START,now:int=1000,index:int=1)->Dictionary:
    var event:=InputEventScreenTouch.new();event.index=index;event.position=point;event.pressed=true
    return router.feed(event,now)

func move(router:Variant,point:Vector2,now:int=1100,index:int=1)->Dictionary:
    var event:=InputEventScreenDrag.new();event.index=index;event.position=point
    return router.feed(event,now)

func up(router:Variant,point:Vector2=START,now:int=1200,index:int=1,canceled:bool=false)->Dictionary:
    var event:=InputEventScreenTouch.new();event.index=index;event.position=point;event.pressed=false;event.canceled=canceled
    return router.feed(event,now)

func actions(result:Dictionary,kind:String)->Array:
    var found:Array=[]
    for action in result.get("actions",[]):
        if action.get("kind")==kind:found.append(action)
    return found

func contact(router:Variant,index:int=1)->Dictionary:
    return router.contacts.get("touch:0:%d"%index,{})

func state(router:Variant,index:int=1)->String:
    return str(contact(router,index).get("state","absent"))

func no_home(result:Dictionary)->bool:
    for action in result.get("actions",[]):
        if str(action.get("kind","")).begins_with("home_"):return false
    return true

func no_activation(result:Dictionary)->bool:
    return actions(result,"tile_open").is_empty() and actions(result,"home_edit_begin").is_empty() and actions(result,"home_tile_drop").is_empty()

func test_late_horizontal()->void:
    for scale in [1.0,2.0,3.0]:
        for role in ["tile","ground"]:
            var router:Variant=make_router(scale,"home",role)
            var began:Dictionary=down(router)
            var lease:Array=actions(began,"home_contact_begin")
            check(lease.size()==1,"%s dp %s begins ordinary lease"%[scale,role])
            var first:Dictionary=move(router,START+Vector2(-9,8)*scale)
            check(first.actions.is_empty() and state(router)=="pending" and contact(router).home_live,"%s dp %s ambiguous diagonal stays pending without pan/cancel"%[scale,role],first)
            var second:Dictionary=move(router,START+Vector2(-40,9)*scale,1200)
            var pans:Array=actions(second,"home_pan")
            check(pans.size()==1 and state(router)=="home_pan","%s dp %s late horizontal claims once"%[scale,role],second)
            if pans.size()==1 and lease.size()==1:
                check(pans[0].delta.is_equal_approx(Vector2(-40*scale,0)) and pans[0].position.is_equal_approx(START+Vector2(-40,9)*scale) and pans[0].sequence==lease[0].sequence and pans[0].now_ms==1200,"%s dp %s first claim settles full x in original lease"%[scale,role],second)
            var third:Dictionary=move(router,START+Vector2(-45,90)*scale,1300)
            var increment:Array=actions(third,"home_pan")
            check(increment.size()==1 and increment[0].delta.is_equal_approx(Vector2(-5*scale,0)),"%s dp %s subsequent motion is incremental x despite vertical travel"%[scale,role],third)
            var ended:Dictionary=up(router,START+Vector2(-45,90)*scale,1400)
            var ends:Array=actions(ended,"home_contact_end")
            check(ends.size()==1 and ends[0].panned and no_activation(ended) and router.active_count()==0,"%s dp %s locked pan releases without launch/edit"%[scale,role],ended)

func test_strict_boundaries()->void:
    var cases:Array=[
        {"delta":Vector2(8,0),"state":"pending","pan":false,"cancel":false,"label":"exact radial slop"},
        {"delta":Vector2(8.01,0),"state":"home_pan","pan":true,"cancel":false,"label":"above radial slop"},
        {"delta":Vector2(6,6),"state":"pending","pan":false,"cancel":false,"label":"diagonal beyond radial slop"},
        {"delta":Vector2(12,8),"state":"pending","pan":false,"cancel":false,"label":"horizontal ratio equality"},
        {"delta":Vector2(8,12),"state":"pending","pan":false,"cancel":false,"label":"vertical ratio equality"},
        {"delta":Vector2(11.99,8),"state":"pending","pan":false,"cancel":false,"label":"inside horizontal ratio"},
        {"delta":Vector2(8,11.99),"state":"pending","pan":false,"cancel":false,"label":"inside vertical ratio"},
        {"delta":Vector2(12.01,8),"state":"home_pan","pan":true,"cancel":false,"label":"above horizontal ratio"},
        {"delta":Vector2(8,12.01),"state":"canceled","pan":false,"cancel":true,"label":"above vertical ratio"},
    ]
    for scale in [1.0,2.0,3.0]:
        for sample in cases:
            for direction in [-1.0,1.0]:
                var router:Variant=make_router(scale)
                down(router)
                var result:Dictionary=move(router,START+sample.delta*scale*direction)
                check(state(router)==sample.state and (not actions(result,"home_pan").is_empty())==sample.pan and (not actions(result,"home_contact_cancel").is_empty())==sample.cancel,"%s dp sign %s %s"%[scale,direction,sample.label],{"actions":result.actions,"state":state(router)})
                if sample.cancel:
                    check(not contact(router).home_live and contact(router).home_retired,"vertical rejection retires one live lease")

func test_ambiguity_cannot_become_tap_or_hold()->void:
    for scale in [1.0,2.0,3.0]:
        for elapsed in [499,500,700]:
            var terminal:Variant=make_router(scale)
            down(terminal);move(terminal,START+Vector2(6,6)*scale,1100)
            var ended:Dictionary=up(terminal,START+Vector2(6,6)*scale,1000+elapsed)
            var ends:Array=actions(ended,"home_contact_end")
            check(ends.size()==1 and not ends[0].panned and no_activation(ended) and terminal.active_count()==0,"%s dp ambiguous Up %s ms ends unpanned without tap/hold"%[scale,elapsed],ended)
        var held:Variant=make_router(scale)
        down(held);move(held,START+Vector2(6,6)*scale,1100)
        var advance_result:Dictionary=held.advance(1500)
        check(advance_result.actions.is_empty() and state(held)=="pending" and contact(held).max_distance>8*scale,"%s dp ambiguous historical excursion prevents advance hold"%scale,advance_result)
        var returned:Dictionary=move(held,START,1550)
        check(returned.actions.is_empty() and state(held)=="pending" and contact(held).max_distance>8*scale,"%s dp returning inside cannot erase ambiguous max distance"%scale,returned)
        var released:Dictionary=up(held,START,1600)
        check(no_activation(released) and actions(released,"home_contact_end").size()==1 and held.active_count()==0,"%s dp historical ambiguity cannot launch or edit at origin"%scale,released)
        down(held,START,1700)
        check(actions(up(held,START,1800),"tile_open").size()==1,"%s dp a fresh ordinary tap still opens after ambiguous retirement"%scale)
        var terminal_only:Variant=make_router(scale)
        down(terminal_only)
        var only_up:Dictionary=up(terminal_only,START+Vector2(-40,0)*scale,1100)
        var only_ends:Array=actions(only_up,"home_contact_end")
        check(only_ends.size()==1 and not only_ends[0].panned and actions(only_up,"home_pan").is_empty() and no_activation(only_up),"%s dp terminal-only displacement does not invent a pan"%scale,only_up)

func test_sticky_owner_and_retirement()->void:
    for scale in [1.0,2.0,3.0]:
        var horizontal:Variant=make_router(scale)
        down(horizontal);move(horizontal,START+Vector2(13,8)*scale,1100)
        var vertical_after:Dictionary=move(horizontal,START+Vector2(13,80)*scale,1200)
        var zero_pan:Array=actions(vertical_after,"home_pan")
        check(state(horizontal)=="home_pan" and zero_pan.size()==1 and zero_pan[0].delta==Vector2.ZERO,"%s dp vertical motion after horizontal lock neither changes axis nor cancels"%scale,vertical_after)
        var next:Dictionary=move(horizontal,START+Vector2(20,80)*scale,1300)
        var next_pan:Array=actions(next,"home_pan")
        check(next_pan.size()==1 and next_pan[0].delta.is_equal_approx(Vector2(7*scale,0)),"%s dp locked axis resumes incremental x"%scale,next)
        var rejected:Variant=make_router(scale)
        down(rejected)
        var refusal:Dictionary=move(rejected,START+Vector2(8,13)*scale,1100)
        check(actions(refusal,"home_contact_cancel").size()==1 and state(rejected)=="canceled","%s dp clear vertical cancels exactly once"%scale,refusal)
        check(move(rejected,START+Vector2(80,13)*scale,1200).actions.is_empty() and rejected.advance(1500).actions.is_empty(),"%s dp rejected vertical cannot revive as horizontal or hold"%scale)
        check(up(rejected,START,1600).actions.is_empty() and rejected.active_count()==0,"%s dp rejected vertical Up never activates"%scale)
        var context:Variant=make_router(scale)
        down(context);move(context,START+Vector2(6,6)*scale,1100)
        var canceled:Array=context.cancel_all("focus_out")
        check(actions({"actions":canceled},"home_contact_cancel").size()==1 and context.active_count()==0 and move(context,START+Vector2(80,0)*scale,1200).actions.is_empty() and up(context,START,1300).actions.is_empty(),"%s dp context cancellation retires ambiguous lease"%scale)
        var density:Variant=make_router(scale)
        down(density);move(density,START+Vector2(6,6)*scale,1100)
        var next_scale:float=2.0 if scale==1.0 else 1.0
        var density_cancels:Array=density.configure("home",SIZE,[{"id":42,"role":"tile","rect":Rect2(Vector2.ZERO,SIZE)}],{"home_dp_scale":next_scale})
        check(actions({"actions":density_cancels},"home_contact_cancel").size()==1 and density.active_count()==0 and up(density,START,1200).actions.is_empty(),"%s dp density context change retires pending ambiguity"%scale)
        var clock:Variant=make_router(scale)
        down(clock);move(clock,START+Vector2(6,6)*scale,1100);clock.advance(1200)
        var invalid:Dictionary=move(clock,START+Vector2(40,0)*scale,1199)
        check(actions(invalid,"home_contact_cancel").size()==1 and state(clock)=="canceled" and actions(invalid,"home_pan").is_empty(),"%s dp reversed clock rejects late horizontal without claim"%scale,invalid)
        var multi:Variant=make_router(scale)
        down(multi);move(multi,START+Vector2(6,6)*scale,1100)
        var second:Dictionary=down(multi,START,1200,2)
        check(actions(second,"home_contact_cancel").size()==1 and state(multi)=="multi_blocked" and state(multi,2)=="multi_blocked","%s dp second finger blocks ambiguous ownership"%scale,second)
        check(up(multi,START,1300).actions.is_empty() and up(multi,START,1301,2).actions.is_empty() and multi.active_count()==0,"%s dp both multi-blocked contacts retire without activation"%scale)

func test_navigation_and_legacy_scope()->void:
    var back_options:Dictionary={"back_enabled":true,"back_home":true,"back_rect":Rect2(Vector2.ZERO,SIZE),"back_edge":20.0,"back_threshold":64.0}
    var edge:=Vector2(4,300)
    var back:Variant=make_router(3,"home","ground",back_options)
    check(no_home(down(back,edge)),"Back candidate remains prior owner without Home lease")
    var locked:Dictionary=move(back,edge+Vector2(9,0))
    check(actions(locked,"navigation_back_progress").size()==1 and no_home(locked),"Back still locks at original viewport threshold")
    var diagonal:Dictionary=move(back,edge+Vector2(10,40),1200)
    check(actions(diagonal,"navigation_back_progress").size()==1 and no_home(diagonal) and state(back)=="edge_back","Back's prior lock survives later ambiguous/vertical geometry")
    var yielded:Variant=make_router(3,"home","ground",back_options)
    down(yielded,edge)
    var yield_result:Dictionary=move(yielded,edge+Vector2(18,18),1100)
    var starts:Array=actions(yield_result,"home_contact_begin")
    check(starts.size()==1 and starts[0].now_ms==1100 and starts[0].position==edge and actions(yield_result,"home_pan").is_empty() and state(yielded)=="pending","Back's explicit diagonal yield begins Home pending at current time",yield_result)
    var late:Dictionary=move(yielded,edge+Vector2(40,18),1200)
    var late_pan:Array=actions(late,"home_pan")
    check(late_pan.size()==1 and late_pan[0].delta.is_equal_approx(Vector2(40,0)),"navigation-yielded ambiguity may resolve horizontally once",late)
    var chrome_options:Dictionary={"chrome_enabled":true,"chrome_rect":Rect2(0,0,800,44),"chrome_split":400.0,"chrome_panel_rect":Rect2(Vector2.ZERO,SIZE),"chrome_threshold":64.0}
    var top:=Vector2(300,20)
    var chrome:Variant=make_router(3,"home","gui",chrome_options)
    check(no_home(down(chrome,top)),"Chrome candidate never receives Home lease")
    var pull:Dictionary=move(chrome,top+Vector2(0,9))
    check(actions(pull,"chrome_open_progress").size()==1 and no_home(pull),"Chrome still locks at original viewport threshold")
    var gui:Variant=make_router(3,"home","gui",chrome_options)
    down(gui,top)
    var gui_yield:Dictionary=move(gui,top+Vector2(9,8))
    check(gui_yield.owner=="gui" and no_home(gui_yield) and gui_yield.gui_event is InputEventMouseMotion,"Chrome yield to GUI cannot acquire pending Home")
    for role in ["legacy_decoration","mote"]:
        var legacy:Variant=make_router(3,"home",role)
        check(no_home(down(legacy)),"legacy %s has no ordinary Home lease"%role)
        var equality:Dictionary=move(legacy,START+Vector2(12,8))
        check(state(legacy)=="canceled" and no_home(equality),"legacy %s keeps original immediate non-horizontal rejection"%role,equality)
        check(move(legacy,START+Vector2(40,8),1200).actions.is_empty(),"legacy %s cannot revive after prior rejection"%role)
        var legacy_x:Variant=make_router(3,"home",role)
        down(legacy_x)
        var old_pan:Array=actions(move(legacy_x,START+Vector2(9,0)),"home_pan")
        check(old_pan.size()==1 and old_pan[0].source=="legacy_home" and old_pan[0].legacy,"legacy %s preserves viewport slop and unticketed pan"%role)
    var canvas:Variant=make_router(3,"tiling","ground")
    down(canvas)
    var free_pan:Array=actions(move(canvas,START+Vector2(12,8)),"canvas_pan")
    check(free_pan.size()==1 and free_pan[0].delta==Vector2(12,8),"tiling ground still pans both axes immediately")
    var bar:Variant=make_router(3,"tiling","window_bar")
    down(bar)
    check(actions(move(bar,START+Vector2(9,8)),"window_move").size()==1,"window drag keeps original viewport slop and direction independence")

func run()->void:
    test_late_horizontal()
    test_strict_boundaries()
    test_ambiguity_cannot_become_tap_or_hold()
    test_sticky_owner_and_retirement()
    test_navigation_and_legacy_scope()
    finish()

func finish()->void:
    if finished:return
    finished=true
    var report:Dictionary={"suite":"mobile_home_rails_router","passed":failures.is_empty(),"checks":checks,"failures":failures,"pure_router":true,"home_slop_dp":8.0,"axis_ratio":1.5,"ambiguous_policy":"pending","source_classification":"PLYRA_CUSTOM_NOT_WINDOWS_CALIBRATED","physical_device_acceptance":false,"native_touch":false}
    var file:=FileAccess.open(OUT,FileAccess.WRITE)
    if file==null:report.passed=false;report.failures.append("unable to write result")
    else:file.store_string(JSON.stringify(report,"  ")+"\n");file.close()
    print("MOBILE_HOME_RAILS_ROUTER "+JSON.stringify(report))
    quit(0 if report.passed else 1)
