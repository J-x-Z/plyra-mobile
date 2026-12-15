# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
## Pure records and transport tests. No profile, modem, camera or HTTP access.
const Books=preload("res://scripts/handset/book.gd")
const Radio=preload("res://scripts/handset/radio.gd")
const Forecast=preload("res://scripts/handset/forecast.gd")
const Lens=preload("res://scripts/handset/camera.gd")
var checks:=0
var failures:Array[String]=[]

func expect(name:String,ok:bool)->void:
    checks+=1
    if not ok:failures.append(name)

func wire(op:String,response:String)->Dictionary:
    return Radio.parse(op,response.to_utf8_buffer())

func _initialize()->void:
    var n:="+12025550139"
    expect("preserve international number",Books.number("+1 (202) 555-0139")==n)
    for invalid in ["+","00","01+23","0012345678901234","*123#","123\n","1e6","123;4","12,3456"]:
        expect("reject "+invalid,Books.number(invalid)=="")
    var contacts:={n:{"name":"测试","star":true}}
    expect("contact",Books.contacts_valid(contacts))
    contacts[n].name="A\nB"
    expect("single line",not Books.contacts_valid(contacts))
    var drafts:={n:{"to":n,"body":"第一行\nTwo"}}
    expect("multiline draft",Books.drafts_valid(drafts))
    drafts[n].to="2025550109"
    expect("recipient binding",not Books.drafts_valid(drafts))
    expect("unspecified recipient",Books.drafts_valid({"compose":{"to":"","body":"A"}}))
    expect("draft length",not Books.drafts_valid({"compose":{"to":"","body":"x".repeat(641)}}))
    var r:=wire("probe","READY\t:1.0@6@8\t1\t1\t8\n")
    expect("service",r.code=="READY" and r.voice and r.sms and r.registered)
    expect("searching",not wire("probe","READY\t:1.3@0@1\t0\t1\t7\n").get("registered",true))
    expect("incomplete ticket",wire("probe","READY\t:1.3@0\t1\t1\t8\n").code=="UNAVAILABLE")
    expect("no blind retry",wire("send","ACCEPTED").code=="UNCERTAIN" and wire("dial","").code=="UNCERTAIN")
    expect("loss of SIM",wire("answer","STALE\n").code=="STALE")
    var hex:=n.to_utf8_buffer().hex_encode()
    var body:="中文\n"+"test".repeat(100)
    var inbox:=wire("inbox","S\t7\t%s\t%s\t\nLIMIT\nDONE\n"%[hex,body.to_utf8_buffer().hex_encode()])
    expect("bounded inbox",inbox.code=="DONE" and inbox.more and inbox.items==[{"number":n,"id":"7","body":body,"at":""}])
    expect("bad utf8",wire("inbox","S\t7\t%s\tc0af\t\nDONE\n"%hex).code=="UNAVAILABLE")
    expect("no partial list",wire("inbox","S\t7\t%s\t61\t\n"%hex).code=="UNAVAILABLE")
    expect("bad id",wire("calls","C\t-2\t3\t\nDONE\n").code=="UNAVAILABLE")
    expect("private caller",wire("calls","C\t13\t3\t\nDONE\n").get("items",[])==[{"number":"","id":"13","state":3}])
    expect("unsupported capture size",Lens._format([{"width":8000,"height":6000}])==-1)
    expect("prefer HD",Lens._format([{"width":320,"height":240},{"width":1280,"height":720,"format":"YUYV"}])==1)
    var city:Dictionary=Forecast.CITIES[2]
    var sample:={"current":{"time":"2026-12-15T23:00","temperature_2m":-1,"apparent_temperature":-4,"wind_speed_10m":11,"relative_humidity_2m":89,"weather_code":0,"is_day":0},
        "daily":{"time":["2026-12-15","2026-12-16","2026-12-17","2026-12-18","2026-12-19"],"weather_code":[0,71,75,3,1],"temperature_2m_max":[0,1,0,-1,0],"temperature_2m_min":[-3,-2,-3,-2,-3]}}
    var parsed:=Forecast.parse(city,JSON.parse_string(JSON.stringify(sample)))
    expect("night from web JSON",not parsed.is_empty() and not parsed.day and Forecast.condition(int(parsed.code),parsed.day)=="晴夜")
    sample.current.is_day=.5
    expect("invalid flag",Forecast.parse(city,sample).is_empty())
    sample.current.is_day=1
    sample.daily.time[3]="2026-12-17"
    expect("duplicate date",Forecast.parse(city,sample).is_empty())
    expect("invalid latitude",Forecast.forecast_url({"name":"M","lat":-100,"lon":0})=="")
    expect("user query escaped",Forecast.search_url("a&count=9").contains("a%26count%3D9"))
    print("MOBILE_HANDSET ",JSON.stringify({"checks":checks,"failures":failures}))
    quit(0 if failures.is_empty() else 1)
