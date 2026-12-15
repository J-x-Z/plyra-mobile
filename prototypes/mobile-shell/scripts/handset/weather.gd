# SPDX-License-Identifier: GPL-3.0-only
extends "res://scripts/handset/pane.gd"
const Forecast=preload("res://scripts/handset/forecast.gd")
const SkyArt=preload("res://scripts/handset/weather_scene.gd")
var cache:Books
var sky:SkyArt
var city:Label
var temp:Label
var condition:Label
var update:Button
var query:LineEdit
var find:Button
var chooser:VBoxContainer
var results:VBoxContainer
var summary:VBoxContainer
var status:Label
var outlook:VBoxContainer
var switch_city:Button
var _http:HTTPRequest
var _pending:Dictionary={}
var _current:Dictionary={}
var _seq:=0
var _cached:=false

func _build()->void:
    var top:=row(sheet)
    city=label(top,"选择城市",22)
    city.size_flags_horizontal=SIZE_EXPAND_FILL
    switch_city=icon_button(top,"Cities","选择城市",_choose,"search")
    update=icon_button(top,"RefreshWeather","刷新",_update,"refresh")
    var frame:=Control.new()
    Metrics.minimum(frame,Vector2(0,174),dp)
    sheet.add_child(frame)
    frame.clip_contents=true
    sky=SkyArt.new()
    frame.add_child(sky)
    sky.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    var overlay:=MarginContainer.new()
    frame.add_child(overlay)
    overlay.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    Metrics.constant(overlay,"margin_left",19,dp)
    Metrics.constant(overlay,"margin_right",16,dp)
    var copy:=stack(overlay,0)
    copy.alignment=BoxContainer.ALIGNMENT_CENTER
    temp=label(copy,"",63)
    condition=label(copy,"",17)
    status=label(sheet,"",14,"muted",true)
    chooser=stack(sheet,9)
    var search:=row(chooser)
    query=edit(search,"CityQuery","输入城市名",48)
    query.text_submitted.connect(func(_s):_find())
    find=icon_button(search,"FindCity","搜索城市",_find,"search","primary")
    results=stack(chooser,7)
    label(chooser,"常用城市",14,"muted")
    var picks:=GridContainer.new()
    picks.columns=2
    Metrics.constant(picks,"h_separation",8,dp)
    Metrics.constant(picks,"v_separation",8,dp)
    chooser.add_child(picks)
    for i in Forecast.CITIES.size():
        var c:Dictionary=Forecast.CITIES[i]
        button(picks,"City%d"%i,c.name,_fetch.bind(c))
    label(chooser,"手动选择城市。查询时只向 Open-Meteo 提交搜索词或城市坐标。",13,"muted",true)
    summary=stack(sheet,10)
    outlook=stack(summary,8)
    var source:=label(sheet,"Open-Meteo  ·  GeoNames  ·  CC BY 4.0",12,"muted",true)
    source.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    visibility_changed.connect(_visibility)
    _refresh()

func activate()->void:
    cache=Books.new(Books.WEATHER,Forecast.valid)
    _current=cache.data
    _cached=not _current.is_empty()
    if _cached or not cache.ready:
        chooser.visible=not _cached
        _refresh()
    _publish.call_deferred()

func _visibility()->void:
    if not is_visible_in_tree() and is_instance_valid(_http):
        _cancel()
        _refresh()

func _refresh()->void:
    var loaded:=not _current.is_empty()
    var busy:=is_instance_valid(_http)
    var picking:=chooser.visible
    update.visible=loaded and not picking
    update.disabled=busy
    find.disabled=busy
    summary.visible=loaded and not picking
    switch_city.visible=loaded
    switch_city.set_meta("symbol","back" if picking else "search")
    _style(switch_city)
    temp.add_theme_color_override("font_color",Color.WHITE)
    condition.add_theme_color_override("font_color",Color("deebf0"))
    city.text=Local.text("选择城市") if picking else Local.text(_current.city.name)
    if picking:
        sky.show_sky(-1,true,quiet,live)
        Metrics.font_size(temp,"font_size",30,dp)
        temp.text="你的天气"
        condition.text="五日预报"
        if not busy:state(status,"")
    else:
        sky.show_sky(int(_current.code),_current.day,quiet,live)
        Metrics.font_size(temp,"font_size",62,dp)
        temp.text="%d°"%roundi(_current.temp)
        condition.text=Forecast.condition(int(_current.code),_current.day)
        _draw_days()
        if not busy:
            var stamp:String=_current.time.replace("T"," ")
            state(status,Local.text("上次预报  %s" if _cached else "当地时间  %s")%stamp)
    if cache!=null and not cache.ready:state(status,"缓存暂不可读，本次预报不会覆盖原件","warning")

func _draw_days()->void:
    clear_list(outlook)
    var figures:=row(outlook)
    for pair in [["体感","%d °C"%roundi(_current.feel)],["湿度","%d%%"%roundi(_current.humidity)],["风速","%d km/h"%roundi(_current.wind)]]:
        var column:=stack(figures,2)
        label(column,pair[0],13,"muted")
        label(column,pair[1],18)
    var title:=label(outlook,"五日预报",17)
    Metrics.minimum(title,Vector2(0,45),dp)
    var a:=120.
    var b:=-120.
    for d in _current.days:
        a=minf(a,d.lo)
        b=maxf(b,d.hi)
    for d in _current.days:
        var line:=row(outlook,5)
        Metrics.minimum(line,Vector2(0,43),dp)
        Metrics.minimum(label(line,d.date.right(5).replace("-","/"),14,"muted"),Vector2(49,0),dp)
        var name_text:=label(line,Forecast.condition(int(d.code)),15)
        name_text.size_flags_horizontal=SIZE_EXPAND_FILL
        Metrics.minimum(name_text,Vector2(55,0),dp)
        var lo:=label(line,"%d°"%roundi(d.lo),14,"muted")
        lo.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        Metrics.minimum(lo,Vector2(39,0),dp)
        var bar:=Control.new()
        bar.size_flags_horizontal=SIZE_EXPAND_FILL
        bar.size_flags_stretch_ratio=1.85
        bar.mouse_filter=MOUSE_FILTER_IGNORE
        line.add_child(bar)
        var span:float=maxf(.5,b-a)
        bar.draw.connect(_range_line.bind(bar,(d.lo-a)/span,(d.hi-a)/span))
        var hi:=label(line,"%d°"%roundi(d.hi),15)
        hi.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        Metrics.minimum(hi,Vector2(43,0),dp)

func _range_line(bar:Control,lo:float,hi:float)->void:
    var w:=maxf(3.,bar.size.x)
    var line:=Vector2(0,bar.size.y*.5)
    bar.draw_line(line,line+Vector2(w,0),Color(ink,.16),dp*3)
    var start:=line+Vector2((w-3.)*lo,0)
    var end:=line+Vector2((w-3.)*hi+3.,0)
    bar.draw_line(start,end,accent,dp*4)
    bar.draw_circle(end,dp*2.6,Color("ecb77c") if dark else Color("9d5c18"))

func _publish()->void:
    if _current.is_empty() or _cached or not is_inside_tree():return
    _seq+=1
    var city_name:=Local.text(_current.city.name)
    var now_text:="%d°  %s"%[roundi(_current.temp),Local.text(Forecast.condition(int(_current.code),_current.day))]
    tile_requested.emit({"version":1,"sequence":_seq,"lifetime_ms":3600000,"title":now_text,"detail":city_name.left(30)+"  "+_current.time.right(5)})

func _choose()->void:
    if _current.is_empty():return
    _cancel()
    chooser.visible=not chooser.visible
    _refresh()
    enter_page()

func _find()->void:
    var url:=Forecast.search_url(query.text.strip_edges())
    if url=="":
        state(status,"请输入城市名","warning");return
    clear_list(results)
    _start(url,{})

func _update()->void:
    if not _current.is_empty():_fetch(_current.city)

func _fetch(where:Dictionary)->void:
    _start(Forecast.forecast_url(where),where)

func _cancel()->void:
    if is_instance_valid(_http):
        _http.cancel_request()
        _http.queue_free()
        _http=null
    _pending={}

func _start(url:String,where:Dictionary)->void:
    if not live() or url=="" or is_instance_valid(_http):return
    _pending=where.duplicate()
    _http=HTTPRequest.new()
    _http.timeout=9.
    _http.max_redirects=0
    _http.body_size_limit=Books.LIMIT
    _http.use_threads=true
    add_child(_http)
    _http.request_completed.connect(_complete.bind(_http),CONNECT_ONE_SHOT)
    _refresh()
    state(status,"正在查询","accent")
    if _http.request(url)!=OK:_failed()

func _failed(invalid_data:=false)->void:
    _cancel()
    _refresh()
    if chooser.visible:state(status,"预报数据不完整，请稍后重试" if invalid_data else "无法获取天气，请检查网络连接","warning")
    else:state(status,Local.text("刷新失败，保留 %s 的预报")%_current.time.replace("T"," "),"warning")

func _complete(result:int,response:int,_headers:PackedStringArray,raw:PackedByteArray,source:HTTPRequest)->void:
    if source!=_http:return
    if result!=HTTPRequest.RESULT_SUCCESS or response!=200:_failed();return
    var decoded:Variant=Books.Json.decode_json(raw,Books.LIMIT).get("value")
    if not decoded is Dictionary:_failed(true);return
    var where:=_pending
    _cancel()
    if where.is_empty():
        _refresh()
        clear_list(results)
        for hit in Forecast.cities(decoded):
            var b:=button(results,"Result%d"%results.get_child_count(),hit.place,_fetch.bind(hit.city))
            b.alignment=HORIZONTAL_ALIGNMENT_LEFT
            b.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
        state(status,"没有找到城市" if results.get_child_count()==0 else "选择查询结果")
        return
    var parsed:=Forecast.parse(where,decoded)
    if parsed.is_empty():_failed(true);return
    _current=parsed
    _cached=false
    chooser.hide()
    var saved:=cache.save(_current)
    _refresh()
    if not saved:state(status,"缓存暂不可读，本次预报不会覆盖原件","warning")
    _publish()
    enter_page()

func navigate_back()->bool:
    if is_instance_valid(_http):
        _cancel()
        _refresh()
    elif chooser.visible and not _current.is_empty():_choose()
    elif results.get_child_count()>0:
        clear_list(results)
        state(status,"")
    else:return false
    return true
