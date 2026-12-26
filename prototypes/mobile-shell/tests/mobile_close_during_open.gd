# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
## Drive the real host and logical-window driver with delayed surface replies.
const Host=preload("res://scripts/platform/application_host.gd")
const Registry=preload("res://scripts/platform/application_registry.gd")
const Driver=preload("res://scripts/platform/application_window_driver.gd")

class Backend extends "res://scripts/platform/application_backend.gd":
    var sent:Array[Dictionary]=[]
    func capabilities()->Dictionary:
        return {"schema":"plyra.mobile.application-capabilities","version":1,"backend_id":"test.view",
            "revision":1,"available":true,"catalog":true,"launch":true,"focus":true,"show":true,
            "resize":true,"close":true,"surface":true,"touch":true,"text":true}
    func catalogue()->Array:
        return [{"app_ref":"fixture.test","title":"Fixture","kind":"external"}]
    func submit(request:Dictionary)->bool:
        sent.append(request)
        return true
    func reply(r:Dictionary,ok:=true,reason:="")->void:
        var payload:Dictionary=r.payload if ok else {}
        if ok and r.operation=="launch":payload={"size":r.payload.size,"generation":1}
        event_received.emit({"schema":"plyra.mobile.application-event","kind":"result","version":1,
            "backend_id":r.backend_id,"epoch":r.epoch,"capability_revision":r.capability_revision,
            "request_id":r.request_id,"operation":r.operation,"app_ref":r.app_ref,
            "instance_id":"w" if r.operation=="launch" and ok else r.instance_id,
            "instance_generation":r.instance_generation,"ok":ok,"reason":reason,"payload":payload})

var checks:=0
var failures:Array[String]=[]
func expect(label:String,ok:bool)->void:
    checks+=1
    if not ok:failures.append(label)

func exercise(operation:String,outcome:String)->void:
    var test:=operation+" "+outcome
    var backend:=Backend.new()
    var host:=Host.new()
    var driver:=Driver.new()
    var registry:=Registry.new()
    host.inject_backend(backend)
    registry.sync_host(host)
    driver.bind(host,registry)
    driver.prepare(9,Registry.external_key("test.view","fixture.test"),Vector2i(432,820))
    backend.reply(backend.sent.back())
    host.request_show("w")
    if operation!="show":
        backend.reply(backend.sent.back())
        if operation=="resize": host.request_resize("w",Vector2i(440,830))
        else: host.request_focus("w")
    var prior:Dictionary=backend.sent.back()
    var count:=backend.sent.size()
    expect(test+" surface pending",prior.operation==operation and host.pending.has(prior.request_id))
    expect(test+" explicit intent pending",driver.request_close(9,true).status=="pending")
    driver.request_close(9,true)
    expect(test+" no early request",backend.sent.size()==count and driver.lookup(9).instance_id=="w")
    if outcome=="revoke":
        host.set_active(false)
        host.set_active(true)
        backend.reply(prior)
        expect(test+" no stale close",backend.sent.size()==count and driver._requests.is_empty())
    elif outcome=="failure":
        backend.reply(prior,false,"backend_error")
        expect(test+" no close after error",backend.sent.size()==count and not driver.lookup(9).is_empty())
    else:
        backend.reply(prior)
        var closing:Dictionary=backend.sent.back()
        expect(test+" exactly one close",backend.sent.size()==count+1 and closing.operation=="close" and closing.instance_id=="w")
        backend.reply(prior)
        if outcome=="prompt":
            backend.reply(closing,false,"busy")
            host.poll()
            expect(test+" app can keep unsaved work",backend.sent.size()==count+1 and driver.lookup(9).get("state")=="ready" and host.instances.has("w"))
        else:
            backend.reply(closing)
            expect(test+" ack retires once",backend.sent.size()==count+1 and driver.lookup(9).is_empty() and host.instances.is_empty())
    host.set_active(false)

func _initialize()->void:
    for op in ["show","focus","resize"]:
        for outcome in ["close","prompt","revoke","failure"]:
            exercise(op,outcome)
    print("MOBILE_CLOSE_DURING_OPEN ",checks," failed=",failures)
    quit(0 if failures.is_empty() else 1)

# FVPROV1 4213 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI1N2YxZGQ1OTg5MGJlYjgzMGVmZTdlZWFlNTNhYjEwM2MwMmQ4MTY0ZjEwZmMyN2JkMTZmZTAzYjA3MzE1NGY1IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNiIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTI2VDExOjE4OjQzWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yNiIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3Rlc3RzL21vYmlsZV9jbG9zZV9kdXJpbmdfb3Blbi5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6ImNlN2JjZTRhNmM3ZDFlYzhhZDZmMTRiZGFiZDdmYjVkNTZjYjUzOWMwM2I1NGI4ZjYxNjgwZWRhYTQyY2E2ZThhMDA1YTFjMjI2NzBlOTdkMmJhYWMwODg1OWFjYjZjZmNlNjhlYWYxYWY0ZDgwZDc5MGM3OTRlNDE5Y2RiOTBiIn1dfV0= FVPROV1-END
