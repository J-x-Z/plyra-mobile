# SPDX-License-Identifier: GPL-3.0-only
extends Control
## Modal host for the side buttons. The assistant is independently embeddable.
const Assistant=preload("res://scripts/assistantproof/assistant_surface.gd")
const Keys=preload("res://scripts/platform/side_keys.gd")
const Style=preload("res://scripts/mobile_theme.gd")
const Acrylic=preload("res://scripts/ui_acrylic.gd")
signal dismiss_requested
signal back_requested
var assistant:=Assistant.new()
var kind:=""
var scrim:=Button.new()
var power:=Panel.new()
var title:=Label.new()
var hint:=Label.new()
var cancel:=Button.new()
var choices:Array[Button]=[]
var dp:=1.0
var opaque:=false
var _animation:Tween

func _init() -> void:
    name="SideSheet"
    mouse_filter=MOUSE_FILTER_STOP
    hide()
    set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    scrim.focus_mode=FOCUS_NONE
    scrim.accessibility_name="返回"
    scrim.pressed.connect(func():back_requested.emit())
    add_child(scrim)
    scrim.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    add_child(assistant)
    assistant.close_requested.connect(func():dismiss_requested.emit())
    assistant.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    power.name="PowerMenu"
    power.set_meta("phone_graphite",true)
    power.hide()
    add_child(power)
    title.text="电源"
    hint.text="电源控制尚未接入"
    for label:Label in [title,hint]:
        label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        label.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
        label.mouse_filter=MOUSE_FILTER_IGNORE
        label.clip_text=true
        power.add_child(label)
    for i in 2:
        var button:=Button.new()
        button.text=["关机","重新启动"][i]
        button.disabled=true
        button.focus_mode=FOCUS_NONE
        button.vertical_icon_alignment=VERTICAL_ALIGNMENT_TOP
        button.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
        button.expand_icon=true
        var image:=Image.new()
        var path:String=['M12 2v9 M6.9 5.5a9 9 0 1 0 10.2 0','M19 5v5h-5 M19 10a8 8 0 1 0 .6 5'][i]
        image.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><path d="%s" fill="none" stroke="white" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"/></svg>'%path,4)
        image.generate_mipmaps()
        button.icon=ImageTexture.create_from_image(image)
        button.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
        button.add_theme_color_override("icon_disabled_color",Color("faa49d") if i==0 else Color("93e0c7"))
        button.add_theme_color_override("font_disabled_color",Color("e6e9ed"))
        choices.append(button)
        power.add_child(button)
    cancel.text="取消"
    cancel.focus_mode=FOCUS_NONE
    cancel.pressed.connect(func():dismiss_requested.emit())
    power.add_child(cancel)

func present(which:String,bounds:Rect2,scale_factor:float,prefs:Dictionary,rate:float) -> bool:
    if which not in [Keys.ASSISTANT,Keys.POWER_MENU]:return false
    if visible and which==kind:return true
    retire()
    dp=scale_factor
    opaque=prefs.get("reduce_transparency",false)
    var quiet:bool=prefs.get("reduce_motion",false)
    var is_power:=which==Keys.POWER_MENU
    if not is_power and not assistant.present(dp,quiet,opaque,rate):return false
    kind=which
    for state in ["normal","hover","pressed","hover_pressed"]:
        scrim.add_theme_stylebox_override(state,Style.flat(Color("080c15ab") if is_power else Color("07081226"),0,0))
    power.visible=is_power
    show()
    fit(bounds,dp)
    modulate.a=1.0
    power.scale=Vector2.ONE
    if not quiet:
        modulate.a=0.0
        _animation=create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
        _animation.tween_property(self,"modulate:a",1.0,.16/rate)
        if is_power:
            power.scale=Vector2.ONE*.94
            _animation.tween_property(power,"scale",Vector2.ONE,.23/rate)
    return true

func fit(bounds:Rect2,scale_factor:float) -> void:
    if not visible or not bounds.has_area():return
    dp=scale_factor
    if assistant.visible:
        assistant.fit(bounds,dp,opaque)
        return
    var unit:=minf(dp,minf(bounds.size.y/260,bounds.size.x/300))
    var width:=minf(328*unit,bounds.size.x-32*unit)
    var shape:=Vector2(width,238*unit)
    var pos:=(bounds.get_center()-shape*.5).round()
    if shape==power.size and pos==power.position and Acrylic.backdrop(power)!=null:return
    power.size=shape
    power.position=pos
    power.pivot_offset=shape*.5
    var box:=Style.flat(Color("17191e"),roundi(22*unit),0)
    box.set_border_width_all(maxi(1,roundi(.5*unit)))
    box.border_color=Color("ffffff2c")
    power.add_theme_stylebox_override("panel",box)
    Acrylic.configure(power,true,opaque,22,unit)
    title.add_theme_font_size_override("font_size",roundi(19*unit))
    title.add_theme_color_override("font_color",Color("f8fafa"))
    title.position=Vector2(0,10*unit)
    title.size=Vector2(width,32*unit)
    hint.add_theme_font_size_override("font_size",roundi(13*unit))
    hint.add_theme_color_override("font_color",Color("c6cbd2"))
    hint.position=Vector2(0,144*unit)
    hint.size=Vector2(width,28*unit)
    for i in 2:
        var choice:=choices[i]
        choice.add_theme_constant_override("icon_max_width",roundi(32*unit))
        choice.add_theme_constant_override("v_separation",roundi(6*unit))
        choice.add_theme_font_size_override("font_size",roundi(15*unit))
        choice.add_theme_stylebox_override("disabled",Style.flat(Color("ffffff10"),roundi(13*unit),roundi(12*unit)))
        choice.size=Vector2((width-44*unit)*.5,90*unit)
        choice.position=Vector2(16*unit+i*(choice.size.x+12*unit),51*unit)
    cancel.add_theme_font_size_override("font_size",roundi(16*unit))
    cancel.add_theme_color_override("font_color",Color("f6f7f9"))
    for state in ["normal","hover","pressed","hover_pressed"]:
        cancel.add_theme_stylebox_override(state,Style.flat(Color("ffffff18") if state=="normal" else Color("ffffff2c"),roundi(14*unit),0))
    cancel.position=Vector2(16,176)*unit
    cancel.size=Vector2(width-32*unit,48*unit)

func retire() -> void:
    if is_instance_valid(_animation):_animation.kill()
    _animation=null
    kind=""
    assistant.retire()
    power.hide()
    hide()
