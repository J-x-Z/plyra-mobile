# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
const Pin=preload("res://scripts/lock/pin_store.gd")
var gate:Pin
var failed:=0
var checks:=0
var path:=""

func check(value:bool,description:String)->void:
    checks+=1
    if not value:
        push_error(description)
        failed+=1

func _initialize()->void:call_deferred("exercise")

func fresh()->void:
    if is_instance_valid(gate):gate.queue_free()
    gate=Pin.new()
    root.add_child(gate)
    gate.configure(path)

func attempt(op:String,digits:String)->String:
    if not gate.submit(op,digits.to_ascii_buffer()):return "rejected"
    var reply:Array=await gate.finished
    return reply[1]

func exercise()->void:
    if "--verify" not in OS.get_cmdline_user_args():
        quit(2)
        return
    path="user://pin-fixture-"+Crypto.new().generate_random_bytes(12).hex_encode()
    fresh()
    check(not gate.protected and not gate.damaged,"missing is swipe")
    check(not gate.submit("unlock","000000".to_ascii_buffer()),"no implicit PIN")
    if not gate.available():
        push_error("Provide the bundled --plyra-pack and --plyra-pin arguments")
        quit(3)
        return
    check(await attempt("save","12345x")=="rejected","reject non-digit")
    check(await attempt("save","002398")=="saved","set PIN with leading zeroes")
    var text:=FileAccess.get_file_as_string(path)
    check(text.begins_with(Pin.KDF+":") and text.split(":")[2].length()==64,"salted record")
    check((FileAccess.get_unix_permissions(path)&63)==0,"private permissions")
    fresh()
    check(gate.protected and not gate.damaged,"protected on restart")
    check(await attempt("save","489012")=="rejected","reject unauthenticated replacement")
    check(await attempt("unlock","112398")=="wrong","incorrect")
    check(await attempt("unlock","002398")=="correct" and gate.failures==0,"correct clears debt")
    check(await attempt("change","002398")=="correct","old validated")
    gate.revoke()
    check(await attempt("save","456789")=="rejected","lost permission")
    check(await attempt("change","002398")=="correct","revalidate")
    check(await attempt("save","435012")=="saved","change")
    check(FileAccess.get_file_as_string(path).split(":")[1]!=text.split(":")[1],"new random salt")
    check(await attempt("remove","002398")=="wrong" and gate.protected,"old PIN cannot remove")
    check(await attempt("remove","435012")=="removed","remove")
    fresh()
    check(not gate.protected,"swipe restored")
    check(await attempt("save","010183")=="saved","repeat setup")
    check(gate.submit("unlock","010183".to_ascii_buffer()),"in-flight request")
    gate.revoke()
    var leaked:=[]
    gate.finished.connect(func(_op,_value):leaked.append(1),CONNECT_ONE_SHOT)
    while gate.busy():await process_frame
    check(leaked.is_empty(),"stale success discarded")
    for step in 5:
        check(await attempt("unlock","000000")=="wrong","attempt")
    fresh()
    check(gate.wait_seconds()>0 and gate.wait_seconds()<=30 and gate.failures==5,"persistent cooldown")
    check(await attempt("unlock","010183")=="rejected","no bypass")
    var bad:=FileAccess.open(path,FileAccess.WRITE)
    bad.store_string("{broken")
    bad.close()
    check(not gate.current(),"stale state detected")
    fresh()
    check(gate.protected and gate.damaged and not gate.available(),"corruption fails closed")
    DirAccess.remove_absolute(path)
    print("PIN_STORE ",checks," failures ",failed)
    quit(int(failed!=0))
