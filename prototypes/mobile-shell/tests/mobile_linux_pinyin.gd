# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
## Run the packed Linux keyboard against a pinned local Rime sidecar.
## Requires --verify, a disposable XDG_DATA_HOME and the launcher's user arguments.
const Rime=preload("res://scripts/ime/rime_local_engine.gd")
const Controller=preload("res://scripts/ime/mobile_keyboard_controller.gd")
const Broker=preload("res://scripts/ime/input_method_broker.gd")
const Session=preload("res://scripts/text_input_session.gd")
var engine:=Rime.new()
var controller:=Controller.new()
var broker:=Broker.new()
var session:=Session.new()
var checks:=0
var failures:Array[String]=[]

func _initialize()->void:
    var args:=OS.get_cmdline_user_args()
    if OS.get_name()!="Linux" or not "--verify" in args or not "--plyra-linux-ime-sha256" in args or OS.get_environment("XDG_DATA_HOME").is_empty():
        quit(2)
        return
    call_deferred("run")

func expect(label:String,ok:bool)->bool:
    checks+=1
    if not ok: failures.append(label)
    return ok

func press(operation:Dictionary)->bool:
    var ticket:=controller.capture_action(operation)
    return ticket!=null and controller.perform(ticket,operation).get("accepted",false)

func run()->void:
    var field:=TextEdit.new()
    field.size=Vector2(420,300)
    root.add_child(field)
    await process_frame
    field.grab_focus()
    session.begin(str(field.get_instance_id()),field,false,true)
    broker.begin(field,session.epoch)
    controller.bind_context(broker,session)
    controller.set_active(true)
    controller.set_engine_loading(true)
    var reply:=engine.request_initialize()
    var deadline:=Time.get_ticks_msec()+30000
    while reply.get("pending",false) and Time.get_ticks_msec()<deadline:
        await process_frame
        reply=engine.poll_initialize()
    controller.set_engine_loading(false)
    if expect("native ready: "+str(reply.get("reason","timeout")),reply.get("accepted",false) and not reply.get("pending",false)):
        expect("engine ownership",engine.status().owned and controller.bind_engine(engine))
        var state:=controller.view()
        expect("focused target",field.has_focus() and state.authorized and state.engine_available)
        for letter in "nihao":
            expect("compose "+letter,press({"kind":"character","text":letter}))
        expect("no premature write",field.text.is_empty() and controller.has_composition())
        var selected:=false
        for candidate:Dictionary in controller.view().get("candidates",[]):
            if candidate.label=="你好":
                selected=press({"kind":"choose_candidate","id":candidate.id})
                break
        expect("commit exact candidate",selected and field.text=="你好" and not controller.has_composition())
        expect("English",controller.set_language("en") and press({"kind":"character","text":"a"}) and field.text=="你好a")
        expect("Enter",press({"kind":"confirm"}) and field.text=="你好a\n")
        expect("backspace",press({"kind":"backspace"}) and field.text=="你好a")
    controller.shutdown()
    broker.revoke()
    expect("release engine",engine.shutdown().accepted)
    field.queue_free()
    await process_frame
    print("MOBILE_LINUX_PINYIN ",JSON.stringify({"checks":checks,"failures":failures}))
    quit(0 if failures.is_empty() else 1)

# FVPROV1 3316 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI4YTI5N2E5Y2JmMzVhNDk3ZDA2ZjIzZWI1MjA0OGIyZDI5NDQ2ODRhMTkzMmRlMTI3YjNlNWNhOWNjMTQwOWQ4IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNiIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTI2VDExOjE4OjQzWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yNiIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3Rlc3RzL21vYmlsZV9saW51eF9waW55aW4uZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiI4MGQwMjI4MDQ4OGY3MDQzZWI0Mzg4MzlhNGViZWRmNzA0NjVhNzNmOGFlOGM2MTAwMGY5NTlhNTE4ODE5NWQ3YTFiMzY4MjExNDBiNzU2MDRhZjNkOWE0NGMxZjIwOGUzMTNlYTUzMWY2NGJmNzA0NzVjOGZkNTIxOTM2ZTQwZiJ9XX1d FVPROV1-END
