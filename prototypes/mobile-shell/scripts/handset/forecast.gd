# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Open-Meteo WMO weather codes. Only configured public places and five
## daily ranges are retained. The shell never asks for device location.
const Books=preload("res://scripts/handset/book.gd")
const CITIES:=[
    {"name":"北京","lat":39.904,"lon":116.407},
    {"name":"上海","lat":31.230,"lon":121.474},
    {"name":"明斯克","lat":53.90,"lon":27.57},
    {"name":"莫斯科","lat":55.755,"lon":37.617},
    {"name":"香港","lat":22.320,"lon":114.169},
    {"name":"伦敦","lat":51.507,"lon":-.128}]
const API:="https://api.open-meteo.com/v1/forecast"
const FIND:="https://geocoding-api.open-meteo.com/v1/search"

static func number(v:Variant,lo:float,hi:float)->bool:
    return (v is int or v is float) and is_finite(v) and v>=lo and v<=hi

static func city_valid(city:Variant)->bool:
    return city is Dictionary and city.size()==3 and Books.safe_line(city.get("name"),48) and number(city.get("lat"),-90,90) and number(city.get("lon"),-180,180)

static func search_url(query:String)->String:
    if not Books.safe_line(query,48):return ""
    var language:="zh" if TranslationServer.get_locale().begins_with("zh") else "en"
    return FIND+"?name="+query.uri_encode()+"&count=6&language="+language+"&format=json"

static func forecast_url(city:Dictionary)->String:
    if not city_valid(city):return ""
    return API+"?latitude=%.5f&longitude=%.5f"%[city.lat,city.lon]+"&current=temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code,is_day&daily=weather_code,temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=5"

static func cities(obj:Variant)->Array:
    var found:=[]
    if not obj is Dictionary or not obj.get("results") is Array:return found
    for entry in obj.results:
        if not entry is Dictionary:continue
        var pick:={"name":entry.get("name"),"lat":entry.get("latitude"),"lon":entry.get("longitude")}
        if not city_valid(pick):continue
        var place:String=pick.name
        for part in ["admin1","country"]:
            if Books.safe_line(entry.get(part),48) and not place.contains(entry[part]):place+="  ·  "+entry[part]
        found.append({"city":pick,"place":place})
        if found.size()==6:break
    return found

static func condition(code:int,day:=true)->String:
    match code:
        0:return "晴" if day else "晴夜"
        1,2:return "少云" if code==1 else "多云"
        3:return "阴"
        45,48:return "雾"
        51,53,55:return "毛毛雨"
        56,57,66,67:return "冻雨"
        61,63,65:return "雨"
        71,73,75,77:return "雪"
        80,81,82:return "阵雨"
        85,86:return "阵雪"
        95,96,99:return "雷暴"
    return ""

static func _code(v:Variant)->bool:
    return number(v,0,99) and int(v)==v and condition(int(v))!=""

static func _date(text:Variant,clock:bool)->bool:
    if not text is String or text.length()!=(16 if clock else 10):return false
    var pattern:="0000-00-00T00:00" if clock else "0000-00-00"
    for i in pattern.length():
        if pattern[i]=="0":
            if text[i] not in "0123456789":return false
        elif text[i]!=pattern[i]:return false
    var y:=int(text.left(4))
    var m:=int(text.substr(5,2))
    var d:=int(text.substr(8,2))
    if y<1970 or y>2200 or m<1 or m>12 or d<1:return false
    var lengths:=[31,29 if y%4==0 and (y%100!=0 or y%400==0) else 28,31,30,31,30,31,31,30,31,30,31]
    if d>lengths[m-1]:return false
    return not clock or (int(text.substr(11,2))<24 and int(text.right(2))<60)

static func valid(data:Dictionary)->bool:
    if data.is_empty():return true
    if data.size()!=9 or not city_valid(data.get("city")) or not _date(data.get("time"),true):return false
    if not number(data.get("temp"),-110,85) or not number(data.get("feel"),-140,110):return false
    if not number(data.get("humidity"),0,100) or not number(data.get("wind"),0,500):return false
    if not data.get("day") is bool or not _code(data.get("code")):return false
    if not data.get("days") is Array or data.days.size()!=5:return false
    var today:String=data.time.left(10)
    var prev:=""
    for d in data.days:
        if not d is Dictionary or d.size()!=4 or not _date(d.get("date"),false) or not _code(d.get("code")):return false
        if not number(d.get("lo"),-110,85) or not number(d.get("hi"),-110,85) or d.lo>d.hi:return false
        if (prev=="" and d.date!=today) or d.date<=prev:return false
        prev=d.date
    return true

static func parse(city:Dictionary,obj:Variant)->Dictionary:
    if not obj is Dictionary or not obj.get("current") is Dictionary or not obj.get("daily") is Dictionary:return {}
    var sample:Dictionary=obj.current
    var daily:Dictionary=obj.daily
    if not number(sample.get("is_day"),0,1) or sample.is_day!=floor(sample.is_day):return {}
    var data:={"city":city,"time":sample.get("time"),"temp":sample.get("temperature_2m"),"feel":sample.get("apparent_temperature"),
        "wind":sample.get("wind_speed_10m"),"humidity":sample.get("relative_humidity_2m"),"day":sample.is_day==1,"code":sample.get("weather_code"),"days":[]}
    for field in ["time","weather_code","temperature_2m_max","temperature_2m_min"]:
        if not daily.get(field) is Array or daily[field].size()!=5:return {}
    for i in 5:
        data.days.append({"date":daily.time[i],"lo":daily.temperature_2m_min[i],"hi":daily.temperature_2m_max[i],"code":daily.weather_code[i]})
    return data if valid(data) else {}
