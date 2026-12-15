# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
## Pure Home motion, no renderer, input router, application host or device.
## All profile values are provisional Plyra policy, not Windows calibration.
## Analytic reference numbers below were calculated separately with 60-digit
## Decimal arithmetic from dx=v0*(1-exp(-7*t))/7 and v=v0*exp(-7*t).
const Motion=preload("res://scripts/home_manipulation.gd")
const OUT:="res://home-manipulation-result.json"
const EPS:=0.000001
const ORACLE:=[
    {"ms":100,"dx":17.259932441437388067,"v":119.18047290993828353},
    {"ms":250,"dx":28.327750510270452800,"v":41.705746428106830403},
    {"ms":500,"dx":33.250375425520508546,"v":7.247372021356440178}]
const END_DISTANCE:=34.142857142857142857
var checks:Array[Dictionary]=[]
var failures:Array[String]=[]
var finished:=false
var packet_receipts:Array[Dictionary]=[]

func _initialize()->void:
    if "--verify" not in OS.get_cmdline_user_args():
        print("MOBILE_HOME_MANIPULATION requires -- --verify")
        quit(2)
        return
    create_timer(30.0).timeout.connect(func()->void:
        if not finished:
            check(false,"bounded 30 second fixture deadline")
            finish())
    run.call_deferred()

func check(ok:bool,label:String,details:Dictionary={})->void:
    checks.append({"name":label,"passed":ok,"details":details})
    if not ok:
        failures.append(label)
        print("FAIL MOBILE_HOME_MANIPULATION ",label," ",JSON.stringify(details))

func near(a:float,b:float,epsilon:float=EPS)->bool:
    return is_finite(a) and is_finite(b) and absf(a-b)<=epsilon

func ticket(sequence:int=1,id:String="finger")->Dictionary:
    return {"touch_id":id,"sequence":sequence}

func make_model(profile:Dictionary={},bounds:Vector2=Vector2(0,5000),offset:float=1000.0)->Variant:
    var model:Variant=Motion.new()
    var result:Dictionary=model.configure(bounds,offset,profile)
    check(result.ok,"valid pure model configuration",{"offset":offset,"profile":profile})
    return model

func rejected_unchanged(model:Variant,operation:Callable,label:String)->void:
    var before:Dictionary=model.snapshot()
    var result:Dictionary=operation.call()
    check(not result.ok and not result.changed and model.snapshot()==before,label,{"reason":result.reason})

func linear_flight(hz:int=60,epoch:int=1000)->Variant:
    var model:Variant=make_model()
    var contact:Dictionary=ticket()
    check(model.begin(contact,0.0,epoch).ok,"linear %d Hz press accepted"%hz)
    for index in range(1,hz+1):
        var elapsed:int=roundi(float(index)*1000.0/float(hz))
        var result:Dictionary=model.update(contact,-240.0*float(elapsed)*.001,epoch+elapsed)
        if not result.ok:
            check(false,"linear %d Hz timestamp accepted"%hz,{"index":index,"reason":result.reason})
    var released:Dictionary=model.release(contact,-240.0,epoch+1000)
    check(released.ok and released.state==Motion.INERTIA and near(released.offset_dp,1240.0) and near(released.velocity_dp_s,240.0),"constant 240 dp/s is independent of %d Hz packetization"%hz,released)
    return model

func test_validation_and_tickets()->void:
    var unconfigured:Variant=Motion.new()
    check(unconfigured is RefCounted and not unconfigured is Node,"motion model is data-only RefCounted")
    rejected_unchanged(unconfigured,func()->Dictionary:return unconfigured.begin(ticket(),0,0),"unconfigured input cannot create contact")
    rejected_unchanged(unconfigured,func()->Dictionary:return unconfigured.advance(0),"unconfigured frame cannot create motion")
    var model:Variant=make_model()
    for bad in [Vector2(10,0),Vector2(NAN,1),Vector2(0,INF),Vector2(-2000000000.0,1),[0,100]]:
        rejected_unchanged(model,func()->Dictionary:return model.configure(bad,1000),"invalid bounds rejected atomically")
    for bad in [NAN,INF,"1000",true,null]:
        rejected_unchanged(model,func()->Dictionary:return model.configure(Vector2(0,5000),bad),"invalid offset rejected atomically")
    for bad in [{"unknown":1},{"decay_per_s":0},{"decay_per_s":NAN},{"min_fling_dp_s":.5},{"stop_dp_s":0},{"max_dp_s":5},{"velocity_window_ms":0},{"velocity_window_ms":120.0},{"idle_release_ms":-1},{"inertia_enabled":1},[]]:
        rejected_unchanged(model,func()->Dictionary:return model.configure(Vector2(0,5000),1000,bad),"invalid profile rejected atomically")
    for bad in [{},{"touch_id":"finger","sequence":0},{"touch_id":"finger","sequence":1.0},{"touch_id":"","sequence":1},{"touch_id":"finger","sequence":1,"other":true},{"touch_id":"finger","sequence":Motion.MAX_COUNTER+1}]:
        rejected_unchanged(model,func()->Dictionary:return model.begin(bad,0,1000),"invalid ticket rejected atomically")
    for bad in [-1,1000.0,true,null,Motion.MAX_COUNTER+1]:
        rejected_unchanged(model,func()->Dictionary:return model.begin(ticket(),0,bad),"invalid integer monotonic time rejected atomically")
    check(model.begin(ticket(),0,1000).ok,"first authorized ticket begins")
    check(model.update(ticket(),-24,1100).ok,"authorized ticket updates")
    rejected_unchanged(model,func()->Dictionary:return model.update(ticket(2,"foreign"),-30,9000),"foreign future update cannot poison active clock")
    rejected_unchanged(model,func()->Dictionary:return model.release(ticket(2,"foreign"),-30,9000),"foreign future Up cannot retire active contact")
    rejected_unchanged(model,func()->Dictionary:return model.begin(ticket(),0,1100),"same sequence cannot replace active contact")
    rejected_unchanged(model,func()->Dictionary:return model.update(ticket(),-30,1099),"backward update rejected atomically")
    rejected_unchanged(model,func()->Dictionary:return model.release(ticket(),-30,1099),"backward release rejected atomically")
    rejected_unchanged(model,func()->Dictionary:return model.advance(1099),"backward frame rejected atomically")
    rejected_unchanged(model,func()->Dictionary:return model.update(ticket(),NAN,1101),"nonfinite pointer rejected atomically")
    check(model.update(ticket(),-30,1101).ok,"valid update still accepted after all rejected input")
    var detached:Dictionary=model.snapshot()
    detached.ticket.touch_id="mutated";detached.profile.decay_per_s=1.0
    check(model.snapshot().ticket==ticket() and model.snapshot().profile.decay_per_s==7.0,"snapshot dictionaries cannot mutate motion authority or profile")
    check(model.cancel("test_cancel").ok and model.snapshot().state==Motion.IDLE,"cancel retires active state")
    rejected_unchanged(model,func()->Dictionary:return model.begin(ticket(),0,1200),"cancel preserves sequence tombstone")
    check(model.begin(ticket(2),0,1200).ok,"new higher sequence can begin after retirement")
    rejected_unchanged(model,func()->Dictionary:return model.cancel(""),"invalid cancellation reason has no side effect")
    rejected_unchanged(model,func()->Dictionary:return model.cancel(1),"non-string cancellation reason has no side effect")
    # This is an actual valid UTF-8 replacement-character scalar, not a NUL
    # factory. Do not construct an invalid String merely to test validation.
    var replacement_id:="touch:�:valid"
    check("�".unicode_at(0)==0xfffd and "�".to_utf8_buffer()==PackedByteArray([239,191,189]),"replacement-character fixture is valid UTF-8 U+FFFD, not NUL")
    var unicode_model:Variant=make_model()
    var unicode_ticket:Dictionary=ticket(1,replacement_id)
    check(unicode_model.begin(unicode_ticket,0,1000).ok and unicode_model.snapshot().ticket==unicode_ticket,"valid replacement-character ID can begin and retain authority")
    check(unicode_model.update(unicode_ticket,-24,1100).ok,"valid replacement-character ID can update")
    rejected_unchanged(unicode_model,func()->Dictionary:return unicode_model.update(ticket(1,"touch:�:other"),-30,1110),"different Unicode ID cannot impersonate active ticket")
    check(unicode_model.release(unicode_ticket,-24,1110).ok,"valid replacement-character ID can release")

func test_direct_and_terminal()->void:
    var model:Variant=make_model()
    model.begin(ticket(),100,1000)
    var moved:Dictionary=model.update(ticket(),124,1100)
    check(near(moved.offset_dp,976.0) and near(moved.velocity_dp_s,-240.0),"pointer right moves content offset left with dp/s velocity")
    var held:Dictionary=model.advance(1150)
    check(held.state==Motion.DIRECT and near(held.offset_dp,976.0),"held Direct never integrates candidate velocity")
    check(not held.changed,"held frame advances time without reporting a visual change")
    model.cancel("held_test")
    model.begin(ticket(2),100,1200)
    var pressed:Dictionary=model.release(ticket(2),101,1210)
    check(pressed.state==Motion.IDLE and near(pressed.offset_dp,976.0),"unclaimed Pressed Up jitter never becomes scrolling")

    var single:Variant=make_model()
    var split:Variant=make_model()
    for current in [single,split]:current.begin(ticket(),0,1000)
    single.update(ticket(),-30,1100)
    split.update(ticket(),-24,1100);split.update(ticket(),-26,1100);split.update(ticket(),-30,1100)
    var one:Dictionary=single.release(ticket(),-30,1100)
    var many:Dictionary=split.release(ticket(),-30,1100)
    check(near(one.offset_dp,many.offset_dp) and near(one.velocity_dp_s,300.0) and near(many.velocity_dp_s,300.0),"same-ms packet replacement preserves endpoint and distinct-time estimate")
    var zero_time:Variant=make_model()
    zero_time.begin(ticket(),0,1000);zero_time.update(ticket(),-30,1000)
    var zero:Dictionary=zero_time.release(ticket(),-30,1000)
    check(zero.state==Motion.IDLE and near(zero.offset_dp,1030.0) and zero.velocity_dp_s==0.0,"same-ms-only motion settles position without inventing elapsed velocity")

    for pause in [99,100]:
        var paused:Variant=make_model()
        paused.begin(ticket(),0,1000);paused.update(ticket(),-24,1100)
        var released:Dictionary=paused.release(ticket(),-24,1100+pause)
        check(released.state==(Motion.INERTIA if pause==99 else Motion.IDLE) and near(released.velocity_dp_s,240.0 if pause==99 else 0.0),"same-position Up pause %d ms applies explicit idle boundary"%pause,released)
    var endpoint:Variant=make_model()
    endpoint.begin(ticket(),0,1000);endpoint.update(ticket(),-24,1100)
    var end:Dictionary=endpoint.release(ticket(),-30,1110)
    check(end.state==Motion.INERTIA and near(end.offset_dp,1030) and near(end.velocity_dp_s,240),"Up endpoint moves once while remaining excluded from velocity fit")
    var later:Dictionary=endpoint.advance(1210)
    check(near(later.offset_dp,1030+ORACLE[0].dx) and near(later.velocity_dp_s,ORACLE[0].v),"first inertia sample starts at settled Up endpoint")
    var opposite:Variant=make_model()
    opposite.begin(ticket(),0,1000);opposite.update(ticket(),-24,1100)
    var opposed:Dictionary=opposite.release(ticket(),-20,1110)
    check(opposed.state==Motion.IDLE and near(opposed.offset_dp,1020) and opposed.velocity_dp_s==0.0,"opposing Up endpoint suppresses stale-direction fling")
    var paused_endpoint:Variant=make_model()
    paused_endpoint.begin(ticket(),0,1000);paused_endpoint.update(ticket(),-24,1100)
    var late:Dictionary=paused_endpoint.release(ticket(),-30,1500)
    check(late.state==Motion.IDLE and near(late.offset_dp,1030) and late.velocity_dp_s==0.0,"paused Up still settles final displacement but does not infer a fresh speed")
    var reversal:Variant=make_model()
    reversal.begin(ticket(),0,1000)
    reversal.update(ticket(),-100,1100);reversal.update(ticket(),-99,1110)
    var reversed:Dictionary=reversal.release(ticket(),-99,1110)
    check(reversed.state==Motion.IDLE and near(reversed.offset_dp,1099) and reversed.velocity_dp_s==0.0,"release cannot fling against most recent nonzero Direct direction",reversed)
    # This deliberately conservative policy also suppresses a fast swipe after
    # a 1 dp final twitch. It does not identify Windows' original touch feel.
    var strong_reversal:Variant=make_model()
    strong_reversal.begin(ticket(),0,1000)
    strong_reversal.update(ticket(),-100,1100);strong_reversal.update(ticket(),-50,1110)
    var strong:Dictionary=strong_reversal.release(ticket(),-50,1110)
    check(strong.state==Motion.IDLE and near(strong.offset_dp,1050) and strong.velocity_dp_s==0.0,"obvious 50 dp reversal suppresses lagging positive regression velocity",strong)
    var same_direction:Variant=make_model()
    same_direction.begin(ticket(),0,1000)
    same_direction.update(ticket(),-100,1100);same_direction.update(ticket(),-101,1110)
    var continued:Dictionary=same_direction.release(ticket(),-101,1110)
    check(continued.state==Motion.INERTIA and continued.velocity_dp_s>0.0,"small continued motion preserves same-direction fling")
    var stationary:Variant=make_model()
    stationary.begin(ticket(),0,1000)
    stationary.update(ticket(),-24,1100);stationary.update(ticket(),-24,1110)
    var still:Dictionary=stationary.release(ticket(),-24,1110)
    check(still.state==Motion.INERTIA and still.velocity_dp_s>0.0,"zero Direct delta does not invent a reversal direction")

func test_packet_and_frame_oracles()->void:
    for hz in [30,60,120]:
        var model:Variant=linear_flight(hz)
        var receipt:Dictionary={"packet_hz":hz,"release":model.snapshot(),"samples":[]}
        for expected in ORACLE:
            var state:Dictionary=model.advance(2000+int(expected.ms))
            check(state.state==Motion.INERTIA and near(state.offset_dp,1240+expected.dx) and near(state.velocity_dp_s,expected.v),"%d Hz packets match independent analytic oracle at %d ms"%[hz,expected.ms],state)
            receipt.samples.append(state)
        var stopped:Dictionary=model.advance(4000)
        check(stopped.state==Motion.IDLE and stopped.velocity_dp_s==0.0 and near(stopped.offset_dp,1240+END_DISTANCE),"%d Hz packets stop at precomputed analytic terminal position"%hz,stopped)
        packet_receipts.append(receipt)
    for frame_hz in [30,60,120]:
        var dense:Variant=linear_flight()
        for frame in range(1,frame_hz*2+1):dense.advance(2000+roundi(float(frame)*2000.0/float(frame_hz*2)))
        var terminal:Dictionary=dense.snapshot()
        check(terminal.state==Motion.IDLE and near(terminal.offset_dp,1240+END_DISTANCE),"%d Hz render partition has identical terminal position"%frame_hz,terminal)
    var sparse:Variant=linear_flight()
    var jumped:Dictionary=sparse.advance(4000)
    check(jumped.state==Motion.IDLE and near(jumped.offset_dp,1240+END_DISTANCE),"single late frame reaches the same terminal position without Euler drift")
    var epoch:int=9000000000000
    var late_epoch:Variant=linear_flight(120,epoch)
    var epoch_sample:Dictionary=late_epoch.advance(epoch+1100)
    check(near(epoch_sample.offset_dp,1240+ORACLE[0].dx) and near(epoch_sample.velocity_dp_s,ORACLE[0].v),"large monotonic epoch does not enter velocity regression sums")
    var fast_packets:Variant=linear_flight(1000)
    check(fast_packets.snapshot().state==Motion.INERTIA and near(fast_packets.snapshot().velocity_dp_s,240.0),"bounded sample history retains exact linear slope at 1000 Hz")

func test_bounds_and_profiles()->void:
    var model:Variant=make_model({},Vector2(0,100),50)
    model.begin(ticket(),0,1000)
    check(near(model.update(ticket(),-100,1100).offset_dp,100),"direct motion clamps at upper bound")
    check(near(model.update(ticket(),-99,1101).offset_dp,99),"reversing immediately leaves bound without hidden overscroll debt")
    check(near(model.update(ticket(),1000,1200).offset_dp,0),"direct motion clamps at lower bound")
    check(near(model.update(ticket(),999,1201).offset_dp,1),"lower-bound reversal has no hidden overscroll debt")
    var zero:Variant=make_model({},Vector2(4,4),1000)
    zero.begin(ticket(),0,1000);zero.update(ticket(),-100,1100)
    var immobile:Dictionary=zero.release(ticket(),-101,1101)
    check(immobile.state==Motion.IDLE and near(immobile.offset_dp,4) and immobile.velocity_dp_s==0.0,"zero-width interval never produces fling")
    for direction in [-1,1]:
        var bound:Variant=make_model({},Vector2(0,100),50)
        bound.begin(ticket(),0,1000);bound.update(ticket(),-24*direction,1100)
        var launch:Dictionary=bound.release(ticket(),-24*direction,1100)
        check(launch.state==Motion.INERTIA and near(launch.velocity_dp_s,240*direction),"bounded %d direction flight begins"%direction)
        var bounded:Dictionary=bound.advance(2100)
        check(bounded.state==Motion.IDLE and near(bounded.offset_dp,100 if direction==1 else 0),"analytic flight stops exactly on %d direction hard boundary"%direction,bounded)
    var reduced:Variant=make_model({"inertia_enabled":false})
    reduced.begin(ticket(),0,1000);reduced.update(ticket(),-24,1100)
    var reduced_up:Dictionary=reduced.release(ticket(),-30,1110)
    check(reduced_up.state==Motion.IDLE and near(reduced_up.offset_dp,1030) and near(reduced.advance(9000).offset_dp,1030),"reduced motion keeps direct and terminal position but has no inertia")
    var slow:Variant=make_model()
    slow.begin(ticket(),0,1000);slow.update(ticket(),-.5,1100)
    check(slow.release(ticket(),-.5,1100).state==Motion.IDLE,"sub-minimum fling speed retires without tail")
    var capped:Variant=make_model()
    capped.begin(ticket(),0,1000);capped.update(ticket(),-100,1001)
    check(near(capped.release(ticket(),-100,1001).velocity_dp_s,4000),"maximum speed is bounded independently of small sample interval")
    var equal_stop:Variant=make_model({"min_fling_dp_s":10.0,"stop_dp_s":10.0})
    equal_stop.begin(ticket(),0,1000);equal_stop.update(ticket(),-1,1100)
    check(equal_stop.release(ticket(),-1,1100).state==Motion.IDLE,"speed already at configured stop threshold has no phantom flight")
    var large_origin:Variant=make_model({"decay_per_s":1000000.0,"max_dp_s":1000000.0,"stop_dp_s":.000001},Vector2(0,1000000000),999998999.0)
    large_origin.begin(ticket(),0,1000);large_origin.update(ticket(),-1000,1001)
    var large_release:Dictionary=large_origin.release(ticket(),-1000,1001)
    var large_stop:Dictionary=large_origin.advance(1002)
    check(large_release.state==Motion.INERTIA and large_stop.state==Motion.IDLE and large_stop.velocity_dp_s==0.0 and near(large_stop.offset_dp,1000000000.0),"large coordinate rounding cannot create log-zero immortal inertia",large_stop)

func test_context_and_interruptions()->void:
    var direct:Variant=make_model({},Vector2(0,5000),1000.00001)
    direct.begin(ticket(),0,1000);direct.update(ticket(),-24,1100)
    var before:Dictionary=direct.snapshot()
    var same:Dictionary=direct.configure(before.bounds_dp,before.offset_dp,{"inertia_enabled":true})
    check(same.ok and not same.changed and same.state==Motion.DIRECT and same.ticket==ticket(),"same partial-profile configuration preserves live Direct contact")
    var float_roundtrip:float=float(Vector2(before.offset_dp+.00001,0).x)
    var tiny:Dictionary=direct.configure(before.bounds_dp,float_roundtrip)
    check(tiny.ok and not tiny.changed and tiny.state==Motion.DIRECT and near(tiny.offset_dp,before.offset_dp),"float32 presentation roundtrip is numeric equivalence without replacing authoritative offset")
    var context:Dictionary=direct.configure(Vector2(0,5001),before.offset_dp)
    check(context.state==Motion.IDLE and context.ticket.is_empty() and context.last_sequence==1,"real bounds change retires contact and preserves sequence tombstone")
    rejected_unchanged(direct,func()->Dictionary:return direct.update(ticket(),-30,1200),"old contact cannot move new bounds context")
    rejected_unchanged(direct,func()->Dictionary:return direct.begin(ticket(),0,1200),"old sequence cannot resurrect after context change")
    direct.begin(ticket(2),0,1200);direct.update(ticket(2),-24,1300)
    var profile_changed:Dictionary=direct.configure(Vector2(0,5001),direct.snapshot().offset_dp,{"inertia_enabled":false})
    check(profile_changed.state==Motion.IDLE and profile_changed.last_sequence==2,"actual policy change retires previous contact")

    var flight:Variant=linear_flight()
    flight.advance(2100)
    var flying:Dictionary=flight.snapshot()
    var same_flight:Dictionary=flight.configure(flying.bounds_dp,flying.offset_dp)
    check(same_flight.state==Motion.INERTIA and not same_flight.changed,"same configuration cannot interrupt released inertia")
    var press:Dictionary=flight.begin(ticket(2),300,2250)
    check(press.state==Motion.PRESSED and press.velocity_dp_s==0.0 and near(press.offset_dp,1240+ORACLE[1].dx),"new press samples old trajectory at absolute press time then stops it")
    check(near(flight.advance(2300).offset_dp,press.offset_dp),"press during inertia never inherits old candidate speed")
    rejected_unchanged(flight,func()->Dictionary:return flight.release(ticket(),-240,3000),"old flight Up cannot retire replacement press or poison time")
    check(flight.release(ticket(2),300,2300).state==Motion.IDLE,"replacement press releases normally")

    var canceled:Variant=linear_flight()
    canceled.advance(2100)
    var cancel_position:float=canceled.snapshot().offset_dp
    var retired:Dictionary=canceled.cancel("background")
    check(retired.state==Motion.IDLE and retired.velocity_dp_s==0.0 and retired.ticket.is_empty() and near(retired.offset_dp,cancel_position),"background cancellation freezes current position without jumping to terminal")
    check(near(canceled.advance(9000).offset_dp,cancel_position),"later frame cannot resurrect canceled trajectory")

    var jumped:Variant=linear_flight()
    var jump:Dictionary=jumped.jump_to(9000,2100)
    check(jump.state==Motion.IDLE and near(jump.offset_dp,5000) and jump.last_sequence==1 and jump.last_time_ms==2100,"explicit jump clamps target and retires authority without resetting tombstones")
    rejected_unchanged(jumped,func()->Dictionary:return jumped.jump_to(10,2099),"backward jump time rejected atomically")
    rejected_unchanged(jumped,func()->Dictionary:return jumped.jump_to(10,-1.0),"float optional-time sentinel rejected atomically")
    rejected_unchanged(jumped,func()->Dictionary:return jumped.jump_to(10,-2),"negative non-sentinel jump time rejected atomically")
    rejected_unchanged(jumped,func()->Dictionary:return jumped.begin(ticket(),0,2200),"jump does not revive old input sequence")
    check(jumped.jump_to(50).ok and near(jumped.snapshot().offset_dp,50) and jumped.snapshot().last_time_ms==2100,"timeless explicit jump preserves monotonic clock tombstone")
    var displaced:Variant=make_model()
    displaced.begin(ticket(),0,1000);displaced.update(ticket(),-24,1100)
    var moved_context:Dictionary=displaced.configure(Vector2(0,5000),1024.01)
    check(moved_context.state==Motion.IDLE and near(moved_context.offset_dp,1024.01),"real external offset change is an explicit context retirement")

func run()->void:
    test_validation_and_tickets()
    test_direct_and_terminal()
    test_packet_and_frame_oracles()
    test_bounds_and_profiles()
    test_context_and_interruptions()
    finish()

func finish()->void:
    if finished:return
    finished=true
    var report:Dictionary={"suite":"mobile_home_manipulation","passed":failures.is_empty(),"checks":checks,"failures":failures,"packet_receipts":packet_receipts,"pure_model":true,"oracle":"independent decimal exponential and linear derivative","source_classification":"PLYRA_CUSTOM_NOT_WINDOWS_CALIBRATED","physical_device_acceptance":false,"renderer_or_router_acceptance":false}
    var file:=FileAccess.open(OUT,FileAccess.WRITE)
    if file==null:
        report.passed=false;report.failures.append("unable to write fixture result")
    else:
        file.store_string(JSON.stringify(report,"  ")+"\n");file.close()
    print("MOBILE_HOME_MANIPULATION "+JSON.stringify(report))
    quit(0 if report.passed else 1)
