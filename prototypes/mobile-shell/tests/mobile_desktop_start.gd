# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
## Scene-level regression for finger direction and an installed software library.
## Uses offline labels only. Launch authority is exercised by the Wayland probe.
const START=preload("res://scripts/home_tile_defaults.gd")
const KEY="external:linux-desktop:desktop.fixture63"
var shell
var checks: Array=[]
var failures: Array=[]
var serial:=410

func _initialize() -> void:
    call_deferred("run")

func expect(label: String,ok: bool) -> bool:
    checks.append(label)
    if not ok:
        failures.append(label)
        printerr("FAIL ",label)
    return ok

func pause(seconds: float=.05) -> void:
    await create_timer(seconds).timeout

func contact(at: Vector2,down: bool) -> void:
    var event:=InputEventScreenTouch.new()
    event.index=serial
    event.position=at
    event.pressed=down
    root.push_input(event,true)

func tap(control: Control) -> void:
    serial+=1
    var center:=control.get_global_rect().get_center()
    contact(center,true)
    await pause()
    contact(center,false)
    await pause(.18)

func swipe(left: bool) -> void:
    serial+=1
    var from:=Vector2(370 if left else 62,375)
    var distance:=Vector2(-308 if left else 308,0)
    contact(from,true)
    await pause(.02)
    for step in range(1,11):
        var event:=InputEventScreenDrag.new()
        event.position=from+distance*(step*.1)
        event.relative=distance*.1
        event.screen_relative=event.relative
        event.index=serial
        root.push_input(event,true)
        await pause(.019)
    contact(from+distance,false)
    await pause(.67)

func run() -> void:
    if not expect("isolated verification", "--verify" in OS.get_cmdline_user_args() and OS.get_user_data_dir().get_file().begins_with("PlyraDesktopQA-")):
        finish()
        return
    root.size=Vector2i(432,900)
    root.content_scale_size=root.size
    shell=load("res://main.tscn").instantiate()
    root.add_child(shell)
    current_scene=shell
    if DisplayServer.get_name()!="headless": DisplayServer.window_move_to_foreground()
    await pause(.42)
    var nav: Control=shell.home_navigation
    expect("sixteen default lenses",shell.tiles.size()==16 and shell._home_end()>0.)
    await swipe(false)
    expect("right swipe clamped on first page",not shell.library_open and absf(shell.home_offset)<.01)
    await swipe(true)
    expect("new tools reachable before library",not shell.library_open and shell.home_offset>0.)
    if shell.home_offset<shell._home_end()-.01:await swipe(true)
    if not shell.library_open:await swipe(true)
    expect("left swipe enters library",shell._library_active() and shell.home_offset>0)
    await swipe(false)
    if shell.home_offset>.01:await swipe(false)
    expect("reverse returns to start",not shell.library_open and absf(shell.home_offset)<.01)
    var id:int=shell.session.launch("settings")
    if not expect("open settings before catalogue arrives",shell.session.finish_launch(id)):
        finish()
        return
    var settings:Control=shell.views[id]
    # Handset settings builds the size pickers only when their page opens.
    if settings.phone_settings:
        settings.settings_nav.navigate("tiles")
        await pause(.32)
    if not expect("size controls visible",settings.setting_size_controls.has("builtin:notes")):
        finish()
        return
    var stable:Button=settings.setting_size_controls["builtin:notes"]
    shell.session.return_home()
    var labels: Array=[]
    for n in range(64):
        labels.append({"app_ref":"desktop.fixture%d"%n,"title":"Fixture %02d"%n,"kind":"external"})
    expect("import labels only",shell.registry.import_offline_catalogue("linux-desktop",labels))
    await pause(.35)
    if not expect("available through bounded library pages",nav._entries.size()==80 and nav._rows.size()==32 and nav._page_count==3):
        finish()
        return
    expect("bounded default projection",shell.tiles.size()==16+START.INITIAL_DESKTOP_APPS and not shell._pin_keys().has(KEY))
    expect("open settings reflects new catalogue",settings.setting_size_controls.size()==shell.tiles.size() and not settings.setting_size_controls.has(KEY))
    var before: float=shell.tiles[0].position.x
    await swipe(true)
    expect("left exposes right-hand tiles before library",not shell.library_open and shell.home_offset>0 and shell.tiles[0].position.x<before)
    for i in 4:
        if shell.home_offset<shell._home_end()-.01:await swipe(true)
    if not shell.library_open: await swipe(true)
    if not expect("library reachable after overflow",shell._library_active()):
        finish()
        return
    await tap(nav.next_page)
    expect("next page",nav._page==1 and nav._rows.size()==32)
    await tap(nav.next_page)
    expect("last page",nav._page==2 and nav._rows.size()==16 and nav._rows.has(KEY) and not nav.pinned[KEY])
    await tap(nav.previous_page)
    expect("previous page",nav._page==1 and not nav._rows.has(KEY))
    nav.search.text="fixture 63"
    nav.search.text_changed.emit(nav.search.text)
    await pause(.15)
    expect("filter across pages",nav._rows.size()==1 and nav._rows.has(KEY) and nav._page==0 and not nav.page_bar.visible)
    expect("offline label cannot start process",nav._rows[KEY].open.disabled)
    await tap(nav._rows[KEY].pin)
    if not expect("pin from filtered results",nav.pinned[KEY] and shell.preferences.get("home_tile_positions",{}).has(KEY)):
        finish()
        return
    expect("new pin in retained settings",settings.setting_size_controls.has(KEY) and settings.setting_size_controls.size()==shell.tiles.size())
    expect("scan does not become saved exclusions",shell.preferences.get("home_unpinned",[]).is_empty())
    expect("bind anchors only to explicitly selected software",START.hidden(shell.registry.entries(),shell.preferences).size()==57)
    await swipe(false)
    var tile: Node3D=shell.tiles.back()
    expect("pinned lens visible on return",not shell.library_open and tile.get_meta("app")==KEY and shell._tile_hit_rect(tile).intersects(Rect2(Vector2.ZERO,root.size)))
    await swipe(true)
    if not shell.library_open: await swipe(true)
    nav.search.text="fixture 63"
    nav.search.text_changed.emit(nav.search.text)
    await pause(.15)
    await tap(nav._rows[KEY].pin)
    expect("explicit unpin durable",not nav.pinned[KEY] and shell.preferences.get("home_unpinned",[])==[KEY] and not shell.preferences.home_tile_positions.has(KEY))
    expect("unpin retires only matching row",not settings.setting_size_controls.has(KEY) and settings.setting_size_controls["builtin:notes"]==stable)
    shell._close_window(id)
    expect("no phantom running windows",shell.session.windows.is_empty() and shell.deployment.is_empty())
    finish()

func finish() -> void:
    print("MOBILE_DESKTOP_START ",JSON.stringify({"checks":checks.size(),"failures":failures,"passed":failures.is_empty()}))
    quit(0 if failures.is_empty() else 1)

# FVPROV1 6945 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJlNmJiMDcyOTkyNWQyM2U2YThiZWY0NjM5M2M1ZmZiZTRiZTJhNjNhMDU1Y2I3Y2NmNGZiOTE4NjEzZjg3MDAyIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC90ZXN0cy9tb2JpbGVfZGVza3RvcF9zdGFydC5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6IjkwZmQwYjZhN2Y0MzlmNmYyMDhiNmMyZDg4MTZlMTJhZjQ1YmJmNjE3ZGYxZDE4NGM5YTI0NGE0MDcwZTI1N2Y4MzQ2MGQ2MWY5YjE1YjBlYzlmZjZmNjBmYTE5YTNhN2E0ODQ4M2ZiNmU0ZGM5NzllNzRhNmFkMmQwNzJkMDBhIn1dfV0= FVPROV1-END
