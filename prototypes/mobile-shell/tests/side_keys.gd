# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
const Keys=preload("res://scripts/platform/side_keys.gd")
var failures:=0
var checks:=0

func check(test:bool,description:String)->void:
    checks+=1
    if not test:
        failures+=1
        push_error(description)

func _initialize()->void:
    var k:=Keys.new()
    var p:=KEY_STANDBY
    var v:=KEY_VOLUMEDOWN
    for pair in [[p,v],[v,p]]:
        for release in [[p,v],[v,p]]:
            check(k.update(pair[0],true,false,5)=="","down")
            check(k.update(pair[1],true,false,116)==Keys.POWER_MENU,"both orders")
            check(k.advance(1000)=="","no assistant through chord")
            check(k.update(release[0],false,false,1001)=="","first up")
            check(k.update(release[1],false,false,1002)=="","second up")
    for cadence in [8,17,33,250]:
        k.update(p,true,false,50)
        var seen:=[]
        for t in range(50,1250,cadence):
            var a:=k.advance(t)
            if not a.is_empty():seen.append([a,t])
        check(seen.size()==1 and seen[0][0]==Keys.ASSISTANT and seen[0][1]>=650 and seen[0][1]<650+cadence,"single hold")
        check(k.update(p,true,true,1300)=="","echo")
        check(k.update(v,true,false,1500)==Keys.POWER_MENU,"late chord priority")
        k.cancel()
    k.update(p,true,false,10)
    check(k.update(p,false,false,609)==Keys.SHORT,"short press locks only on release")
    k.update(p,true,false,10)
    check(k.update(p,false,false,611)==Keys.ASSISTANT,"slow frame")
    k.update(p,true,false,20)
    k.cancel()
    check(k.advance(650)=="" and k.update(p,false,false,700)=="","focus loss")
    k.update(p,true,false,5)
    check(k.advance(4)=="" and not k.waiting(),"clock jump")
    check(k.update(v,true,false,3)=="" and k.advance(4000)=="" and k.update(v,false,false,5000)=="","volume alone")
    print("SIDE_KEYS ",checks," failures ",failures)
    quit(int(failures!=0))
