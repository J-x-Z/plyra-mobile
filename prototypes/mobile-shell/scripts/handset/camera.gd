# SPDX-License-Identifier: GPL-3.0-only
extends "res://scripts/handset/pane.gd"
## Enumeration and preview require an explicit gesture. There is no standby
## frame capture or automatic restart when a covered view returns.
const Photos=preload("res://scripts/storage/photo_store.gd")
var sensor:CameraFeed
var preview:TextureRect
var texture:CameraTexture
var status:Label
var help:Label
var enable:Button
var shutter:Button
var flip:Button
var album:Button
var idle:VBoxContainer
var grid:Control
var lens:TextureRect
var _stop_button:Button
var _deadline:=0
var _scanning:=false
var _monitor_owned:=false
var _captured:=""
var _seen:=false
var _frame_ms:=0

func _ready()->void:set_process(sensor!=null or _scanning)

func _build()->void:
    set_process(false)
    var frame:=PanelContainer.new()
    frame.clip_contents=true
    frame.size_flags_vertical=SIZE_EXPAND_FILL
    var bg:=StyleBoxFlat.new()
    bg.bg_color=Color("05090b")
    bg.set_corner_radius_all(6)
    Metrics.stylebox(frame,"panel",bg,dp)
    Metrics.minimum(frame,Vector2(0,245),dp)
    sheet.add_child(frame)
    preview=TextureRect.new()
    preview.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    preview.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    frame.add_child(preview)
    grid=Control.new()
    grid.mouse_filter=MOUSE_FILTER_IGNORE
    frame.add_child(grid)
    grid.draw.connect(_overlay)
    idle=stack(frame,16)
    idle.alignment=BoxContainer.ALIGNMENT_CENTER
    lens=TextureRect.new()
    lens.texture=Icons.app("camera",true)
    lens.texture_filter=TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    lens.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    lens.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    Metrics.minimum(lens,Vector2(0,76),dp)
    idle.add_child(lens)
    help=label(idle,"",15,"ink",true)
    help.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    enable=button(idle,"EnableCamera","开启预览",_enable,"camera","primary")
    enable.size_flags_horizontal=SIZE_SHRINK_CENTER
    Metrics.minimum(enable,Vector2(184,50),dp)
    var info:=row(sheet)
    status=label(info,"",14,"muted",true)
    status.size_flags_horizontal=SIZE_EXPAND_FILL
    _stop_button=icon_button(info,"StopCamera","停止预览",_stop,"close")
    var controls:=row(sheet,10)
    album=button(controls,"Gallery","照片",_album,"photos","link",62)
    shutter=button(controls,"Shutter","",_snap,"","link",74)
    shutter.accessibility_name="拍照"
    shutter.draw.connect(_draw_shutter)
    shutter.size_flags_horizontal=SIZE_SHRINK_CENTER
    Metrics.minimum(shutter,Vector2.ONE*74,dp)
    flip=button(controls,"SwapCamera","切换",_switch,"swap","link",62)
    visibility_changed.connect(_visibility)
    _standby("轻点开启相机")

func activate()->void:
    CameraServer.camera_feed_removed.connect(_removed,CONNECT_DEFERRED)

func _refresh()->void:
    help.add_theme_color_override("font_color",Color("ced9df"))
    grid.queue_redraw()

func _draw_shutter()->void:
    var middle:=shutter.size*.5
    var color:=Color(ink,.32) if shutter.disabled else ink
    shutter.draw_circle(middle,32*dp,color,false,2.7*dp,true)
    if not shutter.disabled:
        shutter.draw_circle(middle,(20 if shutter.button_pressed else 26)*dp,ink,true,-1.,true)
    else:
        var side:=24.*dp
        shutter.draw_texture_rect(Icons.symbol("camera",roundi(side)),Rect2(middle-Vector2.ONE*side*.5,Vector2.ONE*side),false,muted)

func _overlay()->void:
    var edge:=14.*dp
    var pad:=12.*dp
    for fx in [0,1]:
        for fy in [0,1]:
            var at:=Vector2(lerpf(pad,grid.size.x-pad,fx),lerpf(pad,grid.size.y-pad,fy))
            grid.draw_polyline(PackedVector2Array([at+Vector2(edge*(1-2*fx),0),at,at+Vector2(0,edge*(1-2*fy))]),Color(1,1,1,.42),dp*1.5,true)
    if _seen:grid.draw_circle(Vector2(grid.size.x-29.*dp,29.*dp),4.*dp,Color("78e6ba"))

func _standby(msg:String)->void:
    idle.show()
    help.text=msg
    enable.disabled=false
    enable.text="开启预览" if msg=="轻点开启相机" else "重新检测"
    flip.disabled=true
    shutter.disabled=true
    _stop_button.hide()
    state(status,"切换应用时自动关闭预览")
    _refresh()

func _enable()->void:
    if not live() or _scanning or sensor!=null:return
    _scanning=true
    _deadline=Time.get_ticks_msec()+1800
    if not CameraServer.monitoring_feeds:
        _monitor_owned=true
        CameraServer.monitoring_feeds=true
    help.text="正在查找相机"
    enable.disabled=true
    _stop_button.show()
    set_process(true)

static func _format(entries:Array)->int:
    var best:=-1
    var score:=INF
    for i in entries.size():
        var f:Variant=entries[i]
        if not f is Dictionary:continue
        var w:=int(f.get("width",0))
        var h:=int(f.get("height",0))
        if w<1 or h<1 or w>4096 or h>4096 or w*h>8294400:continue
        var delta:=absf(log(float(w*h)/(1280.*720.)))
        var fmt:=str(f.get("format","")).to_upper()
        if fmt.contains("YUYV") or fmt.contains("MJPG") or fmt.contains("RGB"):delta-=.5
        if delta<score:
            score=delta
            best=i
    return best

func _start(feed:CameraFeed)->void:
    if not live():_stop();return
    if feed==null or feed.feed_is_active:_stop("相机正被占用");return
    var formats:=feed.formats
    if not formats.is_empty():
        var best:=_format(formats)
        if best<0 or not feed.set_format(best,{}):
            _stop("相机格式暂不支持");return
    _scanning=false
    sensor=feed
    texture=CameraTexture.new()
    texture.camera_feed_id=feed.get_id()
    texture.which_feed=CameraServer.FEED_RGBA_IMAGE
    _deadline=Time.get_ticks_msec()+4500
    _frame_ms=0
    feed.frame_changed.connect(_frame.bind(feed.get_id()),CONNECT_DEFERRED)
    feed.feed_is_active=true
    if not feed.feed_is_active:
        _stop("无法开启相机，请检查权限");return
    _stop_button.show()
    enable.disabled=true
    help.text="等待画面"
    set_process(true)

func _frame(id:int)->void:
    if sensor!=null and sensor.get_id()==id:_frame_ms=Time.get_ticks_msec()

func _process(_delta:float)->void:
    if not live():_stop("预览已关闭");return
    var now:=Time.get_ticks_msec()
    if _scanning:
        var feeds:=CameraServer.feeds()
        if not feeds.is_empty():
            var target:CameraFeed=feeds.front()
            for f in feeds:
                if f.get_position()==CameraFeed.FEED_BACK:target=f;break
            _start(target)
        elif now>=_deadline:_stop("未检测到相机")
        return
    if sensor==null or not sensor.feed_is_active:_stop("相机已断开");return
    if _seen:
        if _frame_ms>0 and now-_frame_ms>4000:_stop("相机已断开")
        return
    if now>=_deadline:_stop("未能取得画面");return
    # A restarted feed can retain a texture from the previous preview.
    if _frame_ms==0 or texture.get_width()<1 or texture.get_height()<1:return
    if sensor.get_datatype()!=CameraFeed.FEED_RGB:
        _stop("相机格式暂不支持");return
    idle.hide()
    preview.texture=texture
    shutter.disabled=false
    flip.disabled=CameraServer.get_feed_count()<2
    _seen=true
    grid.queue_redraw()
    state(status,Local.text("预览中  %d × %d")%[texture.get_width(),texture.get_height()],"accent")

func _removed(id:int)->void:
    if sensor!=null and sensor.get_id()==id:_stop("相机已断开")

func _release()->void:
    set_process(false)
    _scanning=false
    _seen=false
    if is_instance_valid(preview):preview.texture=null
    texture=null
    if is_instance_valid(sensor):
        if sensor.frame_changed.is_connected(_frame):sensor.frame_changed.disconnect(_frame)
        sensor.feed_is_active=false
        sensor=null

func _stop(msg:="预览已关闭")->void:
    _release()
    if _monitor_owned:
        _monitor_owned=false
        CameraServer.monitoring_feeds=false
    _standby(msg)

func _visibility()->void:
    if not is_visible_in_tree() and (sensor!=null or _scanning):_stop()

func _switch()->void:
    if not _seen or not live():return
    var feeds:=CameraServer.feeds()
    var idx:=feeds.find(sensor)
    if idx<0 or feeds.size()<2:return
    _release()
    _standby("等待画面")
    _start(feeds[(idx+1)%feeds.size()])

func _snap()->void:
    if not _seen or not live() or texture==null or sensor==null or not sensor.feed_is_active:return
    var result:=Photos.capture(texture.get_image())
    if not result.has("id"):
        state(status,result.error,"warning");return
    _captured=result.id
    state(status,"已保存到照片","accent")
    if not quiet:
        preview.modulate=Color(.55,.55,.55)
        create_tween().tween_property(preview,"modulate",Color.WHITE,.15)

func _album()->void:
    _stop()
    go("photos",_captured,album)

func navigate_back()->bool:
    if sensor==null and not _scanning:return false
    _stop()
    return true

func _exit_tree()->void:
    _release()
    if _monitor_owned:CameraServer.monitoring_feeds=false
