# SPDX-License-Identifier: GPL-3.0-only
extends PanelContainer
## Application candidate surface, hidden unless a trusted broker supplies data.
## Geometry is injected in viewport units; this node never resizes other UI.
signal candidates_changed
signal candidate_activated(result: Dictionary)
const Acrylic := preload("res://scripts/ui_acrylic.gd")
const MIN_TARGET_DP := 48.0
var _broker: RefCounted
var _scroll: ScrollContainer
var _row: HBoxContainer
var _ticket: Dictionary = {}
var _ids: Dictionary = {}
var _dp_scale := 1.0
var _usable := Rect2()
var _keyboard := Rect2()
var _protected: Array = []
var _refreshing := false
var _refresh_again := false
var _layout_queued := false
var _has_candidates := false
var _layout: Dictionary = {"valid":false,"reason":"no_geometry","rect":Rect2()}
var _material_dark := false
var _material_reduced := false

func _init() -> void:
    name = "CandidateStrip"
    mouse_filter = Control.MOUSE_FILTER_STOP
    clip_contents = true
    _scroll = ScrollContainer.new()
    _scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
    _scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    _scroll.follow_focus = false
    add_child(_scroll)
    _row = HBoxContainer.new()
    _row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _scroll.add_child(_row)
    visible = false
    minimum_size_changed.connect(_queue_layout)
    Acrylic.install(self, _material_dark, _material_reduced, 12.0, _dp_scale)

func configure_material(dark: bool, reduced: bool) -> void:
    # Appearance only: do not refresh the broker, tickets or placement.
    if OS.get_thread_caller_id() != OS.get_main_thread_id(): return
    _material_dark = dark
    _material_reduced = reduced
    Acrylic.configure(self, dark, reduced, 12.0, _dp_scale)
    for button: Button in candidate_buttons(): _apply_candidate_material(button)

func _apply_candidate_material(button: Button) -> void:
    var ink := Color("f7f7f7") if _material_dark else Color("202020")
    for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color", "font_disabled_color",
        "icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_hover_pressed_color", "icon_focus_color", "icon_disabled_color"]:
        button.add_theme_color_override(color_name, ink)
    for state in ["normal", "hover", "pressed", "disabled", "focus"]:
        var style: StyleBox = button.get_theme_stylebox(state).duplicate()
        if style is StyleBoxFlat:
            var color := Acrylic.base_color(_material_dark, _material_reduced)
            if state == "hover": color = Color("303030" if _material_dark else "ffffff")
            elif state == "pressed": color = Color("414141" if _material_dark else "dedede")
            # Root acrylic owns transmission; candidate faces remain clear.
            color.a = 0.0 if state == "focus" else (1.0 if _material_reduced else (.08 if state == "hover" else (.12 if state == "pressed" else 0.0)))
            style.bg_color = color
            style.border_color = ink if state == "focus" else Color(.62,.62,.62,.45)
            button.add_theme_stylebox_override(state, style)

func _enter_tree() -> void:
    _connect_broker()
func _exit_tree() -> void:
    _disconnect_broker()
func _process(_delta: float) -> void:
    if _broker != null: _broker.refresh()
func _notification(what: int) -> void:
    if what == NOTIFICATION_THEME_CHANGED and is_instance_valid(_scroll): _queue_layout()

func bind_broker(broker: RefCounted) -> void:
    _disconnect_broker()
    _broker = broker
    _connect_broker()
    refresh()
func set_layout(usable_rect: Rect2, keyboard_rect: Rect2 = Rect2(), protected_rects: Array = [], dp_scale: float = 1.0) -> void:
    _usable = usable_rect; _keyboard = keyboard_rect
    _protected = protected_rects.duplicate()
    _dp_scale = dp_scale
    refresh()
func layout_snapshot() -> Dictionary:
    return _layout.duplicate(true)
func candidate_buttons() -> Array[Button]:
    var result: Array[Button] = []
    for child in _row.get_children():
        if child is Button: result.append(child)
    return result

func refresh() -> void:
    if _refreshing:
        _refresh_again = true
        return
    _refreshing = true
    var surface: Dictionary = _broker.view() if _broker != null else {}
    var next_ticket: Dictionary = surface.get("ticket",{}).duplicate(true)
    var candidates: Array = surface.get("candidates",[])
    var wanted := not next_ticket.is_empty() and not candidates.is_empty()
    var rebuild := next_ticket != _ticket or wanted != _has_candidates
    if rebuild:
        for button in candidate_buttons():
            # Secret/background transitions detach and clear labels immediately.
            button.text = ""; _row.remove_child(button); button.queue_free()
        _ids.clear()
        _ticket = next_ticket
        _ticket.make_read_only()
        _has_candidates = wanted
        if wanted:
            for index in range(candidates.size()):
                var id := "candidate-%d" % index
                var button := Button.new()
                button.name = "Candidate%d" % index
                button.text = candidates[index]
                button.focus_mode = Control.FOCUS_NONE
                # The parent must receive down/motion to cancel a held button
                # when native horizontal scrolling crosses its deadzone.
                button.mouse_filter = Control.MOUSE_FILTER_PASS
                button.custom_minimum_size = Vector2(MIN_TARGET_DP,MIN_TARGET_DP) * _dp_scale
                _apply_candidate_material(button)
                var captured: Dictionary = _ticket.duplicate(true)
                captured.make_read_only()
                button.set_meta("candidate_id",id)
                button.set_meta("ticket",captured)
                button.pressed.connect(_activate.bind(id,captured))
                _ids[id] = index
                _row.add_child(button)
    else:
        for button in candidate_buttons(): button.custom_minimum_size = Vector2(MIN_TARGET_DP,MIN_TARGET_DP) * _dp_scale
    _place()
    _refreshing = false
    if rebuild: candidates_changed.emit()
    if _refresh_again:
        _refresh_again = false
        call_deferred("refresh")
    _queue_layout()

func _activate(id: String, captured: Dictionary) -> void:
    var result := {"committed":false,"reason":"stale_ui_ticket"}
    if _broker != null and captured == _ticket and _ids.has(id):
        result = _broker.choose(int(_ids[id]),captured)
    candidate_activated.emit(result)

func _connect_broker() -> void:
    if _broker != null and not _broker.composition_changed.is_connected(refresh): _broker.composition_changed.connect(refresh)
func _disconnect_broker() -> void:
    if _broker != null and _broker.composition_changed.is_connected(refresh): _broker.composition_changed.disconnect(refresh)
func _queue_layout() -> void:
    if _layout_queued: return
    _layout_queued = true
    call_deferred("_settle_layout")
func _settle_layout() -> void:
    _layout_queued = false
    _place()
func _finite_rect(rect: Rect2) -> bool:
    return rect.position.is_finite() and rect.size.is_finite() and rect.end.is_finite() and rect.size.x >= 0 and rect.size.y >= 0
func _place() -> void:
    if not is_finite(_dp_scale) or _dp_scale <= 0 or not _finite_rect(_usable) or not _finite_rect(_keyboard):
        visible = false
        _layout = {"valid":false,"reason":"invalid_geometry","rect":Rect2()}
        return
    for rect in _protected:
        if not rect is Rect2 or not _finite_rect(rect):
            visible = false
            _layout = {"valid":false,"reason":"invalid_protected_geometry","rect":Rect2()}
            return
    var height := maxf(MIN_TARGET_DP*_dp_scale,get_combined_minimum_size().y)
    if _usable.size.x < MIN_TARGET_DP*_dp_scale or _usable.size.y < height:
        visible = false
        _layout = {"valid":false,"reason":"no_room","rect":Rect2()}
        return
    var y_positions: Array[float] = [_usable.end.y-height]
    if _keyboard.has_area(): y_positions.append(_keyboard.position.y-height)
    for rect in _protected: y_positions.append(rect.position.y-height)
    y_positions.sort(); y_positions.reverse()
    for y in y_positions:
        var rect := Rect2(Vector2(_usable.position.x,y),Vector2(_usable.size.x,height))
        if rect.position.y < _usable.position.y or rect.end.y > _usable.end.y: continue
        if _keyboard.has_area() and rect.intersects(_keyboard): continue
        var blocked := false
        for reserved in _protected:
            if reserved.has_area() and rect.intersects(reserved): blocked = true; break
        if blocked: continue
        position = rect.position; size = rect.size
        _layout = {"valid":true,"reason":"","rect":rect,"height_dp":height/_dp_scale}
        visible = _has_candidates
        return
    visible = false
    _layout = {"valid":false,"reason":"occluded","rect":Rect2()}
