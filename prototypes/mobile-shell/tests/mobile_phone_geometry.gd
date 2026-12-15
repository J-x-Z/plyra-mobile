# SPDX-License-Identifier: GPL-3.0-only
extends "res://tests/mobile_phone_shade.gd"
## Verify the controls that anchor a settings page, including under resize.
## Vertical content can scroll. A hidden horizontal overflow cannot.

var label:=""
var nav:Control
var measurements:Array=[]

func inside(item:Control,parent:Rect2,axis_x:=false) -> bool:
    if not is_instance_valid(item):return false
    var area:=item.get_global_rect()
    var box:=parent.grow(2.0)
    return area.has_area() and (box.encloses(area) or (axis_x and area.position.x>=box.position.x and area.end.x<=box.end.x))

func audit(size_px:Vector2i,percent:int,locale:String,detail:=false) -> void:
    label="%dx%d-%d-%s"%[size_px.x,size_px.y,percent,locale]
    root.size=size_px
    root.content_scale_size=root.size
    if shell.preferences.display_size!=percent:shell._preference_changed("display_size",percent)
    if shell.preferences.get("locale","zh_CN")!=locale:shell._preference_changed("locale",locale)
    await pause(.37)
    var viewport:=root.get_visible_rect()
    var page:Rect2=nav.scroll.get_global_rect()
    measurements.append([label,str(viewport),str(page),nav._dp])
    expect(label+" active profile",root.size==size_px and shell.preferences.display_size==percent and shell.preferences.locale==locale)
    expect(label+" search within display",inside(nav._toolbar,viewport) and nav._toolbar.is_visible_in_tree())
    await frame(label+"-menu")
    for key in ["apps","input","power","tiles","storage","appearance","glass","scale","wallpaper"]:
        nav.navigate(key)
        await pause(.38)
        var body:Control=nav.pages[key]
        var overflow:Array=[]
        for c:Control in body.find_children("*","Control",true,false):
            if not c.is_visible_in_tree() or not (c is Button or c is Label or c is HSlider):continue
            if c.get_viewport()!=root or c.size.x<1 or c.size.y<1:continue
            if not inside(c,page,true):overflow.append(str(c.name)+" "+str(c.get_global_rect()))
        if not expect(label+" "+key+" fits X",overflow.is_empty() and inside(body,page,true)):
            print("overflow ",page," ",body.get_global_rect()," ",overflow.slice(0,4))
        if detail:await frame(label+"-"+key)
    nav.back()
    await pause(.2)
    if DisplayServer.get_name()!="headless":
        DisplayServer.window_move_to_foreground()
        await pause(.28)
    shell._open_system_chrome("controls")
    await pause(.5)
    var sheet:Control=shell.system_chrome
    if not sheet.visible:
        print("Cannot present ",label, " ",shell.chrome_panel," focus=",shell._foreground_available()," pending=",shell.deployment)
        expect(label+" sheet open",false)
        return
    expect(label+" controls reachable",inside(sheet.settings_button,viewport) and inside(sheet._edit,viewport) and sheet.visible)
    expect(label+" quick layout fits",inside(sheet.control_list,viewport,true) and inside(sheet._grid,viewport,true))
    await frame(label+"-quick")
    sheet._begin_edit()
    await pause(.38)
    var edit:Control=sheet._editor
    expect(label+" save reachable",edit.visible and inside(edit.find_child("ApplyLayout",true,false),viewport))
    await frame(label+"-edit")
    sheet.cancel_edit()
    shell._close_system_chrome()
    await pause(.24)
    shell._open_overview()
    await pause(.45)
    var deck:Control=shell.overview
    expect(label+" deck",deck.visible and inside(deck.more,viewport) and inside(deck.close_all,viewport) and inside(deck.name_button,viewport) and not deck.close_all.get_rect().intersects(deck._base) and not deck.name_button.get_rect().intersects(deck.more.get_rect()))
    await frame(label+"-deck")
    shell._overview_open(deck.selected,false)
    await pause(.32)

func run() -> void:
    if not expect("isolated profile","--verify" in OS.get_cmdline_user_args() and OS.get_user_data_dir().get_file().begins_with("PlyraDesktopQA-")):
        finish()
        return
    root.size=Vector2i(432,900)
    root.content_scale_size=root.size
    shell=load("res://main.tscn").instantiate()
    shell.handheld_ui=true
    root.add_child(shell)
    current_scene=shell
    if DisplayServer.get_name()!="headless":DisplayServer.window_move_to_foreground()
    await pause(.38)
    await open("calculator")
    var id:=await open("settings")
    nav=shell.views[id].settings_nav
    await audit(Vector2i(432,900),100,"zh_CN",true)
    await audit(Vector2i(320,568),120,"en",true)
    await audit(Vector2i(521,1280),100,"zh_CN")
    await audit(Vector2i(896,414),100,"en")
    await audit(Vector2i(1280,2772),90,"zh_CN")
    finish()

func finish() -> void:
    print("MOBILE_PHONE_GEOMETRY ",JSON.stringify({"checks":checks.size(),"failures":failures,"passed":failures.is_empty(),"sizes":measurements}))
    quit(0 if failures.is_empty() else 1)
