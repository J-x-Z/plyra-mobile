# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
## --headless --fixed-fps 60 --script res://tests/desktop_start_wave.gd -- --verify --plyra-desktop
var shell
var count := 0
var failures := []

func check(ok: bool, label: String) -> void:
    count += 1
    if not ok: failures.append(label)

func meta(down: bool) -> void:
    var key := InputEventKey.new()
    key.physical_keycode = KEY_META
    key.pressed = down
    key.meta_pressed = down
    shell._route_input(key)

func clean() -> bool:
    if shell.start_wave.active(): return false
    for b in shell.home_semantic_buttons:
        if b.modulate.a != 1.: return false
    for tile in shell.tiles:
        var mat: ShaderMaterial = tile.body.material_override
        if mat.get_shader_parameter("page_alpha") != 1.: return false
        if mat.get_shader_parameter("pointer_light") not in [null, Vector4.ZERO]: return false
    return true

func _initialize() -> void: call_deferred("run")

func run() -> void:
    if not "--verify" in OS.get_cmdline_user_args() or DisplayServer.get_name() != "headless":
        quit(2)
        return
    root.size = Vector2i(1280, 720)
    var hub = load("res://desktop/desktop.tscn").instantiate()
    root.add_child(hub)
    shell = hub.front()
    for i in 8: await process_frame
    var catalogue := []
    for i in 32:
        var tex := PlaceholderTexture2D.new()
        tex.size = Vector2(48,48)
        tex.set_meta("artwork_id", maxi(i,2))
        shell.linux_views.icons["external:linux-desktop:sample"+str(i)] = tex
        catalogue.append({"kind":"external","app_ref":"sample"+str(i),"title":"Test "+str(i)})
    check(shell.registry.replace_offline_catalogue("linux-desktop", catalogue), "fixture registry")
    shell._refresh_catalogue()
    for i in 5: await process_frame
    shell.preferences.reduce_motion = false
    var sizes: Dictionary = shell.HomeTileDefaults.sizes_for_layout_save(shell.preferences,shell.home_tile_spans)
    var positions := {}
    var compact := 0
    var wide := 0
    var shared_labels := true
    var packed := true
    for cell in shell.home_grid.slots:
        positions[cell.key] = {"column":cell.column,"row":cell.row}
        if sizes.get(cell.key,2) != cell.span: packed = false
        if not cell.key.begins_with("external:"): continue
        if cell.span == 1:
            compact += 1
            if shell.linux_views.icons[cell.key].get_meta("artwork_id") == 2: shared_labels = false
        if cell.span == 4: wide += 1
    check(compact >= 4 and compact % 4 == 0 and wide > 0, "compact groups and wide apps")
    check(shared_labels, "repeated artwork keeps labels")
    check(not shell.preferences.has("home_tile_positions") and not shell.preferences.has("home_tile_sizes"), "no automatic preference write")
    var stored = shell.PreferencesCodec.update_known(shell.preference_document,{"home_tile_positions":positions,"home_tile_sizes":sizes})
    check(packed and stored.ok, "first explicit save preserves compact and wide footprints")
    check(shell.empty_desk and shell._home_end() > 0., "boot in tiling with a scrollable catalogue")
    meta(true)
    check(shell.empty_desk and not shell.start_wave.active(), "no premature Start on modifier down")
    meta(false)
    var wave = shell.start_wave
    check(not shell.empty_desk and wave.active(), "Win release starts unfolding")
    if wave.active():
        var first = wave._cards[0]
        var last = first
        for card in wave._cards:
            if card.delay < first.delay: first = card
            if card.delay > last.delay: last = card
        var rect: Rect2 = first.button.get_global_rect()
        var pose: Transform3D = first.body.global_transform
        check(first.delay == 0. and last.delay > .15, "diagonal delay across visible cells")
        shell._queue_catalogue_refresh()
        for i in 4: await process_frame
        check(wave.active() and first.button.modulate.a > .9 and last.button.modulate.a == 0., "stagger survives initial layout")
        check(shell.catalogue_waiting, "asynchronous icon refresh waits for landing")
        check(first.button.get_global_rect() == rect and first.body.global_transform == pose, "interaction and accessibility stay at rest")
        meta(true)
        meta(false)
        check(shell.empty_desk and clean(), "rapid second Win retires poses and ink")
        for i in 3: await process_frame
        check(not shell.catalogue_waiting, "deferred catalogue resumes")
    shell.home_offset = shell._home_end()
    shell._position_tiles()
    shell.strip._buttons.start.pressed.emit()
    var visible := 0
    var right_order := true
    var earliest := INF
    for b in shell.home_semantic_buttons:
        var part: Rect2 = b.get_global_rect().intersection(shell.home_display_rect)
        if not part.has_area(): continue
        visible += 1
        earliest = minf(earliest, part.position.x + 1.2 * part.position.y)
    for card in wave._cards:
        var p: Vector2 = card.button.get_global_rect().intersection(shell.home_display_rect).position
        if card.delay == 0. and not is_equal_approx(p.x + 1.2*p.y, earliest): right_order = false
    check(right_order and visible == wave._cards.size() and visible < shell.tiles.size(), "button uses visible origin after scrolling")
    var wheel := InputEventMouseButton.new()
    wheel.position = shell.home_display_rect.get_center()
    wheel.button_index = MOUSE_BUTTON_WHEEL_UP
    wheel.shift_pressed = true
    wheel.pressed = true
    shell._route_input(wheel)
    check(clean() and not shell.page_motion.is_empty(), "first wheel event still scrolls")
    shell.hover.leave()
    shell.desktop_command("start")
    var durations := []
    for speed in [75, 200]:
        shell.preferences.animation_speed = speed
        shell.desktop_command("start")
        var frames := 0
        while wave.active() and frames < 65:
            await process_frame
            frames += 1
        durations.append(frames)
        check(frames > 0 and clean(), "land cleanly at "+str(speed)+" percent")
        shell.desktop_command("start")
    check(durations[0] > 2 * durations[1], "animation speed is respected")
    shell.desktop_command("start")
    shell.desktop_command("search")
    check(shell.library_open and clean(), "search interrupts without hiding ink")
    shell._show_library(false, false, 0., true)
    shell._start(false)
    shell.preferences.reduce_motion = true
    shell.desktop_command("start")
    check(clean() and shell.home_contents.visible and not shell.empty_desk, "reduced motion is immediate")
    shell._start(false)
    shell.preferences.reduce_motion = false
    shell.home_offset = 0.
    shell._position_tiles()
    shell.desktop_command("start")
    shell._launch(-1, false, "builtin:notes", Rect2(20,260,140,140))
    check(not wave.active(), "app launches during reveal")
    for i in 40: await process_frame
    var id: int = shell.desk.focused
    check(shell.desk.windows.has(id) and shell.desk.mode == "tiling", "notes opened on desk")
    var offset: Vector2 = shell.desk.camera_offset
    meta(true)
    meta(false)
    await process_frame
    check(wave.active() and shell.home_contents.visible, "Win from active workspace animates")
    shell.dismiss_sibling_start()
    check(clean() and shell.desk.focused == id and shell.desk.mode == "tiling" and shell.desk.camera_offset == offset, "monitor transfer restores focused canvas")
    shell.desktop_command("settings")
    for i in 36: await process_frame
    var view = shell.views.get(shell.desk.focused)
    check(view != null and view.app_id == "settings", "settings opened")
    if view != null and view.app_id == "settings":
        view.settings_nav.navigate("tiles")
        for i in 5: await process_frame
        var matches: bool = view.setting_size_controls.size() == shell.tiles.size()
        for cell in shell.home_grid.slots:
            var control: OptionButton = view.setting_size_controls.get(cell.key)
            if control == null or control.get_selected_id() != cell.span: matches = false
        check(matches, "picker reflects projected sizes before first edit")
        var note: OptionButton = view.setting_size_controls["builtin:notes"]
        note.item_selected.emit(note.get_item_index(1))
        for i in 4: await process_frame
        var stable: bool = shell.preferences.has("home_tile_positions") and note.get_selected_id() == 1
        for cell in shell.home_grid.slots:
            if not positions.has(cell.key) or positions[cell.key] != {"column":cell.column,"row":cell.row}: stable = false
            if cell.key != "builtin:notes" and sizes.get(cell.key,2) != cell.span: stable = false
        check(stable, "first resize preserves the rest of the mosaic")
    print("START_WAVE checks=", count, " 75/200 frames=", durations, " failures=", failures)
    quit(0 if failures.is_empty() else 1)

# FVPROV1 8876 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJiNWY0NDA5YTIwMzg4Nzc2YTE2NDY1MWU3MjJiMjdlNThiOTBhMDM1NWI1ZTMyMTNmZDI4Y2Y2NTFkZjY1NDA5IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC90ZXN0cy9kZXNrdG9wX3N0YXJ0X3dhdmUuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiJhZjBlNTRhNmZlNTM1YzY1MTlhMjMxNjQ4ZTE2ZDUyMzM0Y2RmOTU1MTg4N2UwNGJkNTM2OGQxZGIzYWFmOGQwMjRkY2ZhODE3YjA3NDk3OGE5MDZkNjc1ZTEzMTZkM2ZhYzRlOTMzNWQ2MDQ4NDAxOGRhNWE3ODkwNTQwMGIwNSJ9XX1d FVPROV1-END
