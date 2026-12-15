# SPDX-License-Identifier: GPL-3.0-only
extends Control
## Mobile keyboard UI only. Shell owns GUI routing; Broker/controller own edits.
## Controller: changed, view(), capture_action(operation), action_valid(ticket),
## perform(ticket, operation), cancel_action(ticket), set_language("zh"/"en").
## No editor nodes, surrounding text, engine paths or network APIs enter this UI.
signal dismiss_requested
signal layout_changed(snapshot: Dictionary)
signal action_activated(result: Dictionary)
signal language_changed(language: String)
signal key_layer_changed(layer: String)
signal fallback_changed(snapshot: Dictionary)

const Contract := preload("res://scripts/ime/local_composition_contract.gd")
const TouchRouter := preload("res://scripts/touch_router.gd")
const FunctionKeyIcon := preload("res://scripts/ime/function_key_icon.gd")
const Acrylic := preload("res://scripts/ui_acrylic.gd")
const PANEL_RADIUS := 8.0
const KEY_RADIUS := 4.0
const TARGET_HEIGHT := 48.0
const CANDIDATE_WIDTH := 48.0
const PAD := 8.0
const GAP := 4.0
## Plyra touch-layout policy, not a measurement of a particular panel radius.
const SAFE_EDGE_DP := 12.0
const SAFE_BOTTOM_DP := 12.0
const KEY_FONT_DP := 20.0
const MAX_PORTRAIT_ROW_DP := 76.0
const MIN_KEY_WIDTH := 24.0
const MAX_CONTACTS := 16
const MAX_GEOMETRY := 8192.0
const LETTER_ROWS := ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
const NUMBER_ROWS := ["1234567890", "@#$%&-+()/", ".,?!'\":"]
const SYMBOL_ROWS := ["[]{}<>^*=_", "\\|~`:;@$%", "+-/!?\"'"]

var _broker: RefCounted
var _controller: RefCounted
var _broker_listener: Callable
var _controller_listener: Callable
var _background: Panel
var _keys: Control
# Per-render key descriptions never contain editor text or authorization.
var _inserts: Dictionary = {}
var _faces: Dictionary = {}
var _face_signature: Array = []
var _preedit: Label
var _scroll: ScrollContainer
var _candidate_row: HBoxContainer
var _buttons: Dictionary = {}
var _candidate_buttons: Array[Button] = []
var _active := false
var _language := "zh"
var _layer := "letters"
var _shift := false
var _page := 0
var _usable := Rect2()
var _protected: Array = []
var _dp := 1.0
var _editing_reserve := 0.0
var _last_field_epoch := -1
var _sensitive := false
var _state: Dictionary = {}
# Row callbacks survive a candidate update. Each press still captures the
# current render token, and old candidates never acquire a successor token.
var _row_binding: RefCounted
var _strip_signature: Array = []
var _render_token: RefCounted
var _invalidation: RefCounted = RefCounted.new()
var _signature: Array = []
var _held: Dictionary = {}
## Ordinary character touches share one revocable edit-chain lease. Their Up
## order is the typing order; candidates and local function keys stay exclusive.
var _ordinary: Dictionary = {}
var _ordinary_owned: Dictionary = {}
var _ordinary_anchor: Dictionary = {}
var _ordinary_performing := false
var _ordinary_validating := false
var _ordinary_released: Array[Dictionary] = []
var _ordinary_flush: RefCounted
var _ordinary_retry_count := 0
const MAX_ORDINARY_RETRIES := 2
var _contacts: Dictionary = {}
var _primary := ""
var _blocked := false
var _candidate_drag := false
var _pointer_position := Vector2.ZERO
var _pointer_down := Vector2.ZERO
var _refreshing := false
var _refresh_again := false
var _refresh_queued := false
var _layout: Dictionary = {"valid": false, "visible": false, "reason": "inactive", "rect": Rect2(), "reserved_height": 0.0}
var _fallback: Dictionary = {"active": false, "reason": "inactive", "epoch": 0}
var _fallback_epoch := 0
var _publication: RefCounted = RefCounted.new()
var _material_dark := false
var _material_reduced := false

func _init() -> void:
	name = "MobileKeyboard"
	focus_mode = Control.FOCUS_NONE
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	_background = Panel.new()
	_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_background)
	Acrylic.install(_background, _material_dark, _material_reduced, PANEL_RADIUS, _dp)
	_keys = Control.new()
	_keys.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_keys)
	_preedit = Label.new()
	_preedit.name = "PinyinPreedit"
	_preedit.focus_mode = Control.FOCUS_NONE
	_preedit.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preedit.clip_text = true
	_preedit.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(_preedit)
	_scroll = ScrollContainer.new()
	_scroll.name = "Candidates"
	_scroll.focus_mode = Control.FOCUS_NONE
	_scroll.follow_focus = false
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	_scroll.get_h_scroll_bar().focus_mode = Control.FOCUS_NONE
	_scroll.get_v_scroll_bar().focus_mode = Control.FOCUS_NONE
	_candidate_row = HBoxContainer.new()
	_candidate_row.mouse_filter = Control.MOUSE_FILTER_PASS
	_candidate_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_candidate_row)
	visible = false

func configure_material(dark: bool, reduced: bool) -> void:
	# Appearance only: keep active contacts, composition and render tickets intact.
	if not _main_thread(): return
	_material_dark = dark
	_material_reduced = reduced
	_background.add_theme_stylebox_override("panel", _panel_style())
	Acrylic.configure(_background, dark, reduced, PANEL_RADIUS, _dp)
	_preedit.add_theme_color_override("font_color", _material_ink())
	for button: Button in _buttons.values():
		if is_instance_valid(button): _apply_key_material(button)
	for button: Button in _candidate_buttons:
		if is_instance_valid(button): _apply_key_material(button)

func _enter_tree() -> void:
	_connect_sources()
	_queue_refresh()

func _exit_tree() -> void:
	cancel_pressed("exit_tree")
	_clear_fallback("exit_tree")
	_disconnect_sources()
	_clear_display()

func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and is_instance_valid(_keys): _invalidate()
	if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree(): cancel_pressed("hidden")
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		cancel_pressed("background")

func _input(event: InputEvent) -> void:
	# Observation is idempotent when Shell also calls it before its own router.
	# This UI never synthesizes or reinjects mouse/touch events.
	observe_pointer(event)

func _process(_delta: float) -> void:
	if not _active: return
	refresh()
	if (not _ordinary.is_empty() or not _ordinary_released.is_empty()) and not _ordinary_anchor_valid(): _cancel_ordinary()
	if not _held.is_empty():
		var captured: Dictionary = _held
		if not _held_valid(captured) and _held == captured: cancel_pressed("target_changed")

func bind_broker(value: RefCounted) -> void:
	if not _main_thread() or value == _broker: return
	cancel_pressed("broker_replaced")
	_disconnect_sources()
	_broker = value
	_last_field_epoch = -1
	_page = 0
	_connect_sources()
	_invalidate()

func bind_controller(value: RefCounted) -> bool:
	if not _main_thread(): return false
	if value != null:
		for method in ["view", "capture_action", "action_valid", "perform", "cancel_action", "set_language"]:
			if not value.has_method(method): return false
		if not value.has_signal("changed"): return false
	if value == _controller: return true
	cancel_pressed("controller_replaced")
	_disconnect_sources()
	_controller = value
	_page = 0
	_connect_sources()
	_invalidate()
	return true

func set_active(value: bool) -> void:
	if not _main_thread(): return
	if _active == value: return
	cancel_pressed("active_changed")
	_active = value
	if not value:
		_clear_contacts()
		_shift = false
		_layer = "letters"
		_page = 0
	_invalidate()
	if not value:
		_clear_display()
		_publish(_hidden("inactive"))

func set_layout(usable_rect: Rect2, protected_rects: Array = [], dp_scale: float = 1.0) -> void:
	if not _main_thread(): return
	if _usable == usable_rect and _protected == protected_rects and _dp == dp_scale: return
	cancel_pressed("layout_changed")
	_usable = usable_rect
	_protected = protected_rects.duplicate()
	_dp = dp_scale
	_shift = false
	_page = 0
	_invalidate()

func set_editing_reserve(height: float) -> void:
	# Logical viewport units. Host supplies the native editor's measured budget.
	if not _main_thread() or height == _editing_reserve: return
	cancel_pressed("editing_reserve_changed")
	_editing_reserve = height
	_page = 0
	_invalidate()

func set_language(value: Variant) -> bool:
	if not _main_thread() or not value is String or value not in ["zh", "en"]: return false
	var source: RefCounted = _controller
	if source != null:
		var changed: Variant = source.set_language(value)
		if typeof(changed) != TYPE_BOOL or not changed or source != _controller: return false
	elif value == "zh":
		# An unavailable Chinese mode must not silently insert raw Pinyin.
		return false
	cancel_pressed("language_changed")
	var different: bool = _language != value
	_language = value
	_shift = false
	_layer = "letters"
	_page = 0
	_invalidate()
	if different: language_changed.emit(_language)
	return true

func language() -> String:
	return _language

func key_layer() -> String:
	return _layer

func set_key_layer(value: Variant) -> bool:
	if not _main_thread() or not value is String or value not in ["letters", "numbers", "symbols"]: return false
	if value == _layer: return true
	var source: RefCounted = _broker
	var invalidation: RefCounted = _invalidation
	if not _active or source == null or not source.keyboard_available(): return false
	if not _active or source != _broker or invalidation != _invalidation: return false
	cancel_pressed("layer_changed")
	_layer = value
	_shift = false
	_page = 0
	_invalidate()
	key_layer_changed.emit(_layer)
	return true

func layout_snapshot() -> Dictionary:
	return _layout.duplicate(true)

func fallback_snapshot() -> Dictionary:
	# Host renders this outside the keyboard when even compact geometry cannot fit.
	# It is a UI state, never permission to switch OS keyboards or write an editor.
	return _fallback.duplicate(true)

func fallback_is_current(epoch: Variant) -> bool:
	if not _main_thread() or typeof(epoch) != TYPE_INT or not _active or not _live(self): return false
	if not _fallback.get("active", false) or epoch != _fallback.get("epoch") or _broker == null: return false
	var source: RefCounted = _broker
	var invalidation: RefCounted = _invalidation
	var available: bool = source.keyboard_available()
	var metadata: Dictionary = source.debug_snapshot()
	return available and source == _broker and invalidation == _invalidation and _active \
		and _fallback.get("active", false) and epoch == _fallback.get("epoch") \
		and typeof(metadata.get("epoch")) == TYPE_INT and metadata.epoch == _last_field_epoch

func set_page(value: Variant) -> bool:
	if not _main_thread() or typeof(value) != TYPE_INT or not _active or not _layout.get("paged", false): return false
	if value < 0 or value >= int(_layout.get("page_count", 1)) or _broker == null: return false
	var source: RefCounted = _broker
	var invalidation: RefCounted = _invalidation
	if not source.keyboard_available() or source != _broker or invalidation != _invalidation or not _active: return false
	if value == _page: return true
	cancel_pressed("page_changed")
	_page = value
	_shift = false
	_invalidate()
	return true

func occupied_rect() -> Rect2:
	return _layout.get("rect", Rect2()) if visible else Rect2()

func key_area_end() -> float:
	# The visual panel includes a lower cushion. Edge navigation may share that
	# cushion, never any part of the last row (including a compact layout).
	return _keys.get_global_rect().end.y if visible and _keys.visible else occupied_rect().end.y

func reserved_height() -> float:
	return float(_layout.get("reserved_height", 0.0)) if visible else 0.0

func key_buttons() -> Dictionary:
	return _buttons.duplicate()

func candidate_buttons() -> Array[Button]:
	return _candidate_buttons.duplicate()

func preedit_label() -> Label:
	return _preedit

func cancel_pressed(_reason: String = "canceled") -> void:
	if not _main_thread(): return
	_cancel_ordinary()
	_cancel_single_pressed()

func activation_held() -> bool:
	return not _held.is_empty() and _held_valid(_held)

func dismiss_held() -> bool:
	return _held.get("action", "") == "hide" and activation_held()

func _cancel_single_pressed() -> void:
	var captured: Dictionary = _held
	_held = {}
	if captured.is_empty(): return
	var source: Variant = captured.get("source")
	var ticket: Variant = captured.get("ticket")
	if not is_instance_valid(source) or not ticket is RefCounted: return
	if captured.get("route") == "controller":
		source.cancel_action(ticket)
	elif source.keyboard_target_valid(ticket):
		# Broker has a single current target; never clear a successor's ticket.
		source.cancel_keyboard_target()

func observe_pointer(event: InputEvent) -> void:
	if not _main_thread() or not _active or not visible or event == null: return
	if event.device == TouchRouter.GUI_TOUCH_DEVICE: return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		if not event.position.is_finite() or (event is InputEventScreenDrag and not event.relative.is_finite()):
			cancel_pressed("invalid_pointer")
			_blocked = true
			return
		_pointer_position = event.position
		var identity: String = "touch:%d:%d" % [event.device, event.index]
		if event is InputEventScreenTouch:
			if event.index < 0:
				_blocked = true
				cancel_pressed("invalid_contact")
				return
			if event.pressed and not event.canceled:
				_begin_contact(identity, event.position)
			else:
				_end_contact(identity, event.position, event.canceled)
		elif _ordinary_owned.has(identity):
			if _ordinary.has(identity) and not _ordinary[identity].rect.has_point(event.position):
				_ordinary.erase(identity)
				_ordinary_visuals()
		elif identity == _primary:
			_drag_contact(event.position, event.relative)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if not event.position.is_finite(): cancel_pressed("invalid_pointer"); return
		_pointer_position = event.position
		var identity: String = "mouse:%d:%d" % [event.device, event.window_id]
		if event.pressed: _begin_contact(identity, event.position)
		else: _end_contact(identity, event.position, false)
	elif event is InputEventMouseMotion and _primary.begins_with("mouse:"):
		if not event.position.is_finite() or not event.relative.is_finite(): cancel_pressed("invalid_pointer"); return
		_pointer_position = event.position
		_drag_contact(event.position, event.relative)

func refresh() -> void:
	if not _main_thread() or not _live(self): return
	_refresh_queued = false
	if _refreshing: _refresh_again = true; return
	_refreshing = true
	var source_broker: RefCounted = _broker
	var source_controller: RefCounted = _controller
	var invalidation: RefCounted = _invalidation
	var metadata: Dictionary = source_broker.debug_snapshot() if source_broker != null else {}
	var native_available: bool = source_broker.keyboard_available() if source_broker != null else false
	var sensitive: bool = typeof(metadata.get("sensitive")) == TYPE_BOOL and metadata.sensitive
	# Sensitive fields use native direct keys only. Do not request/display engine text.
	var state: Dictionary = _controller_view(source_controller) if source_controller != null and not sensitive else {}
	if source_broker != _broker or source_controller != _controller or invalidation != _invalidation or not _live(self):
		_refreshing = false
		_queue_refresh()
		return
	var epoch: int = metadata.get("epoch", -1) if typeof(metadata.get("epoch")) == TYPE_INT else -1
	if epoch != _last_field_epoch:
		cancel_pressed("field_changed")
		_last_field_epoch = epoch
		_shift = false
		_layer = "letters"
		_page = 0
		_signature.clear()
	_sensitivity_update(sensitive)
	var unchanged := _state == state and _render_token != null and not _signature.is_empty()
	_state = state
	if typeof(state.get("language")) == TYPE_STRING and state.language in ["zh", "en"]: _language = state.language
	if source_broker != _broker or source_controller != _controller or invalidation != _invalidation or not _live(self):
		_refreshing = false
		_queue_refresh()
		return
	if not _active or not native_available:
		_clear_display()
		_publish(_hidden("inactive" if not _active else "no_native_field"))
	elif not _geometry_valid():
		_clear_display()
		_publish(_hidden("invalid_geometry"))
	elif unchanged and visible and _layout.get("valid", false):
		# The field, engine publication, geometry and theme still match.
		# Held thumbs must still pass live clipping and ticket checks.
		if not _ordinary.is_empty() or not _ordinary_released.is_empty(): _validate_ordinary_geometry()
	else:
		_place(state, invalidation, source_broker, source_controller)
	_refreshing = false
	if _refresh_again:
		_refresh_again = false
		_queue_refresh()

func _controller_view(source: RefCounted) -> Dictionary:
	if source == null: return {}
	var raw: Variant = source.view()
	if typeof(raw) != TYPE_DICTIONARY: return {}
	if typeof(raw.get("authorized")) != TYPE_BOOL or typeof(raw.get("engine_available")) != TYPE_BOOL: return {}
	if typeof(raw.get("language")) != TYPE_STRING or raw.language not in ["zh", "en"]: return {}
	var projected := {"authorized": raw.authorized, "engine_available": raw.engine_available, "language": raw.language, "engine_loading": raw.get("engine_loading", false) == true}
	if not raw.authorized: return projected
	for key in ["field_epoch", "generation", "revision"]:
		if not Contract.counter(raw.get(key)): return {}
	var checked: Dictionary = Contract.result({"schema": 1, "field_epoch": raw.field_epoch,
		"generation": raw.generation, "request": 0, "seq": 1, "composition": raw.get("composition"),
		"preedit": raw.get("preedit"), "candidates": raw.get("candidates"), "commit": null})
	if not checked.accepted: return {}
	projected.merge({"field_epoch": raw.field_epoch, "generation": raw.generation, "revision": raw.revision,
		"composition": checked.value.composition, "preedit": checked.value.preedit, "candidates": checked.value.candidates})
	return projected

func _sensitivity_update(value: bool) -> void:
	if _sensitive == value: return
	cancel_pressed("sensitivity_changed")
	_sensitive = value
	_shift = false
	_layer = "letters"
	_page = 0
	_signature.clear()

func _place(state: Dictionary, invalidation: RefCounted, source_broker: RefCounted, source_controller: RefCounted) -> void:
	var chinese: bool = _language == "zh" and not _sensitive
	var authorized: bool = state.get("authorized", false) == true
	var engine_available: bool = state.get("engine_available", false) == true
	var engine_loading: bool = state.get("engine_loading", false) == true
	var preedit: String = state.get("preedit", "") if authorized and chinese else ""
	var candidates: Array = state.get("candidates", []) if authorized and chinese else []
	var font: Font = get_theme_default_font()
	var font_size: int = _key_font_size()
	var minimum_height: float = maxf(TARGET_HEIGHT * _dp, font.get_height(font_size) + 14.0 * _dp)
	var portrait: bool = _usable.size.y >= _usable.size.x
	var preferred_height: float = maxf(minimum_height, clampf(_usable.size.x / _dp / 9.0, TARGET_HEIGHT, MAX_PORTRAIT_ROW_DP) * _dp) if portrait else minimum_height
	var heights: Array[float] = [preferred_height]
	if preferred_height > minimum_height + 0.01: heights.append(minimum_height)
	var cell_height: float = minimum_height
	var gap: float = (2.0 if _usable.size.x < 380.0 * _dp else GAP) * _dp
	var pad: float = maxf(PAD, SAFE_EDGE_DP) * _dp
	var bottom_safe: float = SAFE_BOTTOM_DP * _dp
	var preedit_height: float = font.get_height(font_size) + 6.0 * _dp if chinese else 0.0
	var candidate_height: float = 0.0
	var prefix: float = 0.0
	var rows: Array = _row_definitions()
	var latin_digits := false
	var split: bool = false
	var inline_strip := false
	var top_pad: float = pad
	var compact: Dictionary = {}
	var placed := Rect2()
	for proposed_height: float in heights:
		cell_height = proposed_height
		# Reserve the live Chinese candidate strip before its first character.
		# Composition updates must not resize the keyboard under held thumbs.
		candidate_height = cell_height + _scroll.get_h_scroll_bar().get_combined_minimum_size().y if chinese and (engine_available or engine_loading) else 0.0
		prefix = preedit_height + (gap if preedit_height > 0 else 0.0) + candidate_height + (gap if candidate_height > 0 else 0.0)
		var normal_height: float = pad * 2.0 + bottom_safe + prefix + cell_height * 4.0 + gap * 3.0
		var split_height: float = pad * 2.0 + bottom_safe + prefix + cell_height * 2.0 + gap
		for space: Rect2 in _free_vertical_spaces():
			# On wide, short displays prefer two thumb groups when four
			# rows would cover more than half of the free height.
			var half_width: float = (_usable.size.x - 4.0 * pad) * 0.5
			var prefer_split := not portrait and normal_height > space.size.y * .5
			var split_fits := split_height <= space.size.y - _editing_reserve and _row_width_fits(rows, half_width, gap, font, font_size)
			if not (prefer_split and split_fits) and normal_height <= space.size.y - _editing_reserve and _row_width_fits(rows, _usable.size.x - pad * 2.0, gap, font, font_size):
				# Offer the same direct digit targets in roomy Latin layouts.
				# Keep all four rows anchored at the bottom, never take the
				# editor's reserve or force compact paging for an extra row.
				if not chinese and portrait and _layer == "letters":
					var extra := cell_height + gap
					var digit_width := (_usable.size.x - pad * 2.0 - gap * 9.0) / 10.0
					var min_width := maxf(MIN_KEY_WIDTH * _dp, font.get_string_size("0", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 8.0 * _dp)
					if digit_width >= min_width and normal_height + extra <= minf(space.size.y - _editing_reserve, space.size.y * .5):
						latin_digits = true
						normal_height += extra
						prefix += extra
				placed = Rect2(Vector2(_usable.position.x, space.end.y - normal_height), Vector2(_usable.size.x, normal_height))
				break
			if split_fits:
				split = true
				placed = Rect2(Vector2(_usable.position.x, space.end.y - split_height), Vector2(_usable.size.x, split_height))
				break
		if placed.has_area(): break
	# Short landscape viewports can keep both thumbs on the full alphabet.
	# Share one horizontal strip between preedit and candidates. Work inside
	# the safe viewport, which already excludes the bottom navigation band.
	if not placed.has_area() and not portrait and chinese and candidate_height > 0.0:
		var side: float = (_usable.size.x - 4.0 * pad) * .5
		var tight_gap: float = minf(gap, 2.0 * _dp)
		if _row_width_fits(rows, side, tight_gap, font, font_size):
			for space: Rect2 in _free_vertical_spaces():
				var extra: float = space.size.y - _editing_reserve - 3.0 * cell_height - 2.0 * tight_gap
				if extra < 4.0 * _dp: continue
				top_pad = minf(pad, extra * .5)
				bottom_safe = minf(bottom_safe, maxf(0.0, extra - 2.0 * top_pad))
				gap = tight_gap
				inline_strip = true
				split = true
				candidate_height = cell_height
				preedit_height = cell_height
				prefix = candidate_height + gap
				var needed: float = top_pad * 2.0 + bottom_safe + prefix + cell_height * 2.0 + gap
				placed = Rect2(Vector2(_usable.position.x, space.end.y - needed), Vector2(_usable.size.x, needed))
				break
	if not placed.has_area():
		compact = _compact_layout(rows, prefix, cell_height, gap, pad, font, font_size, bottom_safe)
		placed = compact.get("rect", Rect2())
		top_pad = compact.get("top_pad", pad)
	if not placed.has_area():
		_clear_display()
		var unavailable := _hidden("no_room")
		unavailable["fallback"] = {"active": true, "reason": "no_room", "message": "屏幕空间不足，请收起键盘或切换系统键盘。",
			"suggested_actions": ["dismiss", "use_system_keyboard"], "field_epoch": _last_field_epoch,
			"usable_rect": _usable, "editing_reserve": _editing_reserve, "target_height": cell_height}
		_publish(unavailable)
		return
	var paged: bool = not compact.is_empty()
	if paged: _page = int(compact.page)
	else: _page = 0
	var signature: Array = [placed, _dp, font_size, cell_height, gap, prefix, preedit_height, candidate_height, split, inline_strip, top_pad,
		_layer, _shift, _language, _sensitive, _last_field_epoch, latin_digits, compact]
	# Keep the rows in place when the dictionary becomes ready. Renew
	# the render token for each controller lease and candidate revision.
	var strip: Array = [state.get("field_epoch", -1), authorized, engine_available, engine_loading,
		state.get("generation", -1), state.get("revision", -1), preedit, candidates, state.get("composition", "").is_empty()]
	var rebuild := signature != _signature or _row_binding == null
	if rebuild or strip != _strip_signature or _render_token == null:
		_cancel_single_pressed()
		if invalidation != _invalidation or source_broker != _broker or source_controller != _controller or not _active or not _live(self):
			_queue_refresh()
			return
		if rebuild:
			_clear_buttons()
			_signature = signature.duplicate(true)
			_row_binding = RefCounted.new()
			global_position = placed.position
			size = placed.size
			_background.position = Vector2.ZERO
			_background.size = size
			_background.add_theme_stylebox_override("panel", _panel_style())
			Acrylic.configure(_background, _material_dark, _material_reduced, PANEL_RADIUS, _dp)
		else:
			_clear_candidates()
			if chinese and engine_loading != _layout.get("engine_loading", false):
				for id: String in _inserts:
					_buttons[id].disabled = engine_loading
		_strip_signature = strip.duplicate(true)
		_render_token = RefCounted.new()
		var inline_width: float = minf(size.x * .26, 196.0 * _dp) if inline_strip else 0.0
		_preedit.position = Vector2(pad, top_pad)
		_preedit.size = Vector2(inline_width - gap if inline_strip else size.x - pad * 2.0, preedit_height)
		_preedit.text = preedit if not preedit.is_empty() else ("拼音" if engine_available else ("中文输入法加载中…" if engine_loading else "中文引擎未就绪"))
		var idle_hint: bool = preedit.is_empty() and engine_available
		_preedit.add_theme_font_size_override("font_size", maxi(12, roundi(15.0 * _dp)) if idle_hint else font_size)
		_preedit.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if idle_hint else HORIZONTAL_ALIGNMENT_LEFT
		_preedit.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_preedit.self_modulate.a = .76 if idle_hint else 1.0
		_preedit.visible = chinese
		_preedit.add_theme_color_override("font_color", _material_ink())
		_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER if inline_strip else ScrollContainer.SCROLL_MODE_AUTO
		_scroll.position = Vector2(pad + inline_width, top_pad if inline_strip else top_pad + preedit_height + (gap if preedit_height > 0 else 0.0))
		_scroll.size = Vector2(size.x - pad * 2.0 - inline_width, candidate_height)
		_scroll.visible = not candidates.is_empty()
		_candidate_row.add_theme_constant_override("separation", int(round(gap)))
		var slots: int = clampi(candidates.size(), 3, 5)
		var candidate_width: float = maxf(CANDIDATE_WIDTH * _dp, (_scroll.size.x - gap * (slots - 1)) / slots)
		for item: Dictionary in candidates:
			var operation := {"kind": "choose_candidate", "id": item.id}
			operation.make_read_only()
			var button: Button = _new_button("candidate-" + item.id, item.label, "candidate", "", operation, true, _render_token)
			button.custom_minimum_size = Vector2(maxf(candidate_width, font.get_string_size(item.label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 20.0 * _dp), cell_height)
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_candidate_buttons.append(button)
			_candidate_row.add_child(button)
			if invalidation != _invalidation:
				_queue_refresh()
				return
			button.text = item.label
		_keys.position = Vector2(pad, top_pad + prefix)
		_keys.size = Vector2(size.x - pad * 2.0, size.y - top_pad * 2.0 - bottom_safe - prefix)
		# Fill the reserved strip without moving a single letter key. Retire
		# these contacts as soon as a composition or candidate appears.
		var chinese_digits: bool = chinese and authorized and engine_available and not engine_loading and _layer == "letters" and not paged and candidates.is_empty() and preedit.is_empty() and state.get("composition", "").is_empty()
		var want_digits := latin_digits or chinese_digits
		if not want_digits and _buttons.has("quick-1"):
			for n in "1234567890":
				var id := "quick-" + n
				var old: Button = _buttons[id]
				_buttons.erase(id)
				_inserts.erase(id)
				_keys.remove_child(old)
				old.queue_free()
		if want_digits and not _buttons.has("quick-1"):
			var digit_width: float = (_scroll.size.x - gap * 9.0) / 10.0
			var min_digit: float = maxf(MIN_KEY_WIDTH * _dp, font.get_string_size("0", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 8.0 * _dp)
			if digit_width >= min_digit and (latin_digits or candidate_height >= cell_height):
				var digits: Array = []
				for n in "1234567890":
					digits.append({"id": "quick-" + n, "label": n, "action": "insert", "payload": n, "weight": 1.0})
				_build_row(digits, Rect2(inline_width, -gap - cell_height, _scroll.size.x, cell_height), gap, _row_binding)
		if rebuild:
			if paged:
				var compact_rows: Array = compact.rows
				for index in range(compact_rows.size()):
					_build_row(compact_rows[index], Rect2(0.0, index * (cell_height + gap), _keys.size.x, cell_height), gap, _row_binding, true)
			elif split:
				var width: float = (_keys.size.x - pad * 2.0) * 0.5
				_build_row(rows[0], Rect2(0.0, 0.0, width, cell_height), gap, _row_binding)
				_build_row(rows[2], Rect2(0.0, cell_height + gap, width, cell_height), gap, _row_binding)
				_build_row(rows[1], Rect2(width + pad * 2.0, 0.0, width, cell_height), gap, _row_binding)
				_build_row(rows[3], Rect2(width + pad * 2.0, cell_height + gap, width, cell_height), gap, _row_binding)
			else:
				for index in range(4):
					_build_row(rows[index], Rect2(0.0, index * (cell_height + gap), _keys.size.x, cell_height), gap, _row_binding)
	visible = true
	_validate_ordinary_geometry()
	_publish({"valid": true, "visible": true, "reason": "", "rect": placed, "reserved_height": placed.size.y,
		"language": _language, "effective_language": "en" if _sensitive else _language, "key_layer": _layer,
		"rows": compact.rows.size() if paged else (2 if split else 4), "split": split, "inline_strip": inline_strip, "paged": paged,
		"page": _page, "page_count": compact.get("page_count", 1), "columns": compact.get("columns", 0),
		"characters_per_page": compact.get("characters_per_page", 26), "fallback": {"active": false, "reason": ""},
		"target_height": cell_height, "target_dp": TARGET_HEIGHT, "preedit_height": preedit_height,
		"key_font_px": font_size, "safe_edge_dp": SAFE_EDGE_DP, "safe_bottom_dp": SAFE_BOTTOM_DP,
		"candidate_height": candidate_height, "candidate_count": candidates.size(), "editing_reserve": _editing_reserve, "quick_digits": _buttons.has("quick-1"),
		"engine_available": engine_available and not _sensitive, "engine_loading": engine_loading and not _sensitive})

func _row_definitions() -> Array:
	var character_rows: Array = LETTER_ROWS if _layer == "letters" else (NUMBER_ROWS if _layer == "numbers" else SYMBOL_ROWS)
	var rows: Array = [[], [], [], []]
	for index in range(3):
		for character in character_rows[index]:
			var id: String = "letter-" + character if _layer == "letters" else ("number-" + character if character >= "0" and character <= "9" else "symbol-" + str(character.unicode_at(0)))
			var text: String = character.to_upper() if _shift and _layer == "letters" else character
			rows[index].append({"id": id, "label": text, "action": "insert", "payload": text, "weight": 1.0})
	rows[2].push_front({"id": "shift", "label": "" if _layer == "letters" else ("#+=" if _layer == "numbers" else "123"), "action": "shift", "payload": "", "weight": 1.3})
	rows[2].append({"id": "backspace", "label": "", "action": "delete_backward", "payload": "", "weight": 1.3})
	rows[3] = [
		{"id": "layer", "label": "123" if _layer == "letters" else "ABC", "action": "layer", "payload": "numbers" if _layer == "letters" else "letters", "weight": 1.3},
		{"id": "language", "label": "中英", "action": "language", "payload": "en" if _language == "zh" else "zh", "weight": 1.4},
		{"id": "space", "label": "中文" if _language == "zh" and not _sensitive else "English", "action": "insert", "payload": " ", "weight": 2.9},
		{"id": "punctuation", "label": "，" if _language == "zh" and not _sensitive else ",", "action": "insert", "payload": ",", "weight": 1.0},
		{"id": "hide", "label": "", "action": "hide", "payload": "", "weight": 1.0},
		{"id": "enter", "label": "回车" if _language == "zh" and not _sensitive else "Enter", "action": "confirm", "payload": "", "weight": 1.6}]
	return rows

func _compact_layout(rows: Array, prefix: float, height: float, gap: float, pad: float, font: Font, font_size: int, bottom_safe: float = 0.0) -> Dictionary:
	# Only the previous no_room path pages. Normal QWERTY/split geometry is unchanged.
	var characters: Array = []
	for row: Array in rows.slice(0, 3):
		for item: Dictionary in row:
			if item.action == "insert": characters.append(item.duplicate(true))
	var controls: Array = [rows[2][0].duplicate(true), rows[2].back().duplicate(true), rows[3][0].duplicate(true), rows[3][1].duplicate(true),
		{"id": "page", "label": "1/99", "action": "page", "payload": "", "weight": 1.0}]
	var bottom: Array = rows[3].slice(2).duplicate(true)
	bottom[0].label = "空格" if _language == "zh" and not _sensitive else "Spc"
	var width: float = _usable.size.x - pad * 2.0
	if not _compact_row_fits(controls, width, gap, font, font_size) or not _compact_row_fits(bottom, width, gap, font, font_size): return {}
	var minimum := MIN_KEY_WIDTH * _dp
	for item: Dictionary in characters: minimum = maxf(minimum, font.get_string_size(item.label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 8.0 * _dp)
	var columns := int(floor(clampf((width + gap) / (minimum + gap), 0.0, 10.0)))
	if columns < 2: return {}
	for space: Rect2 in _free_vertical_spaces():
		var budget := space.size.y - _editing_reserve - bottom_safe - prefix
		var vertical_pad := pad
		# At 320×360 there can be room for the editor, a candidate strip and
		# three full-height rows as long as we give up decorative padding first.
		# Keep the side and bottom safe zones and 48 dp key targets intact.
		if budget < height * 3.0 + gap * 2.0 + 2.0 * pad:
			vertical_pad = minf(pad, 4.0 * _dp)
		var room := budget - 2.0 * vertical_pad
		var row_budget := int(floor(clampf((room + gap) / (height + gap), 0.0, 5.0)))
		if row_budget < 3: continue
		if row_budget == 3: vertical_pad = minf(vertical_pad, 4.0 * _dp)
		var letter_rows := row_budget - 2
		var per_page := columns * letter_rows
		var pages := int(ceil(float(characters.size()) / float(per_page)))
		var page := clampi(_page, 0, pages - 1)
		var visible_characters: Array = characters.slice(page * per_page, mini((page + 1) * per_page, characters.size()))
		var arranged: Array = []
		for index in range(letter_rows):
			var row: Array = visible_characters.slice(index * columns, mini((index + 1) * columns, visible_characters.size()))
			if not row.is_empty(): arranged.append(row)
		controls.back().label = "%d/%d" % [page + 1, pages]
		controls.back().payload = str((page + 1) % pages)
		if pages == 1: controls.pop_back()
		arranged.append(controls); arranged.append(bottom)
		var needed: float = vertical_pad * 2.0 + bottom_safe + prefix + height * arranged.size() + gap * (arranged.size() - 1)
		return {"rect": Rect2(Vector2(_usable.position.x, space.end.y - needed), Vector2(_usable.size.x, needed)),
			"rows": arranged, "top_pad": vertical_pad, "page": page, "page_count": pages, "columns": columns, "characters_per_page": per_page}
	return {}

func _compact_row_fits(row: Array, width: float, gap: float, font: Font, font_size: int) -> bool:
	var minimum: float = gap * (row.size() - 1)
	for item: Dictionary in row: minimum += maxf(MIN_KEY_WIDTH * _dp, font.get_string_size(item.label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 8.0 * _dp)
	return minimum <= width

func _row_width_fits(rows: Array, width: float, gap: float, font: Font, font_size: int) -> bool:
	if not is_finite(width) or width <= 0: return false
	for index in range(rows.size()):
		var row: Array = rows[index]
		# Variable-width return and language keys must share the spare width
		# of Space before falling back to a paged alphabet.
		if index == 3:
			if not _compact_row_fits(row, width, gap, font, font_size): return false
			continue
		var units := 0.0
		for item: Dictionary in row: units += item.weight
		# Second QWERTY row has half-key gutters on each side.
		var gutters: float = 1.0 if index == 1 else 0.0
		var unit: float = (width - gap * (row.size() - 1)) / (units + gutters)
		for item: Dictionary in row:
			if unit * item.weight < maxf(MIN_KEY_WIDTH * _dp, font.get_string_size(item.label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 8.0 * _dp): return false
	return true

func _build_row(definitions: Array, rect: Rect2, gap: float, token: RefCounted, compact: bool = false) -> void:
	if not definitions.is_empty() and definitions[0].id == "layer": compact = true
	var units := 0.0
	for item: Dictionary in definitions: units += item.weight
	var gutter: bool = not compact and definitions.size() == 9 and definitions[0].id != "shift"
	var unit: float = (rect.size.x - gap * (definitions.size() - 1)) / (units + (1.0 if gutter else 0.0))
	var minima: Array[float] = []
	var spare: float = rect.size.x - gap * (definitions.size() - 1)
	if compact:
		for item: Dictionary in definitions:
			var minimum: float = maxf(MIN_KEY_WIDTH * _dp, get_theme_default_font().get_string_size(item.label, HORIZONTAL_ALIGNMENT_LEFT, -1, _key_font_size()).x + 8.0 * _dp)
			minima.append(minimum); spare -= minimum
	var x: float = rect.position.x + (unit * 0.5 if gutter else 0.0)
	var index := 0
	for item: Dictionary in definitions:
		var operation: Dictionary = _composition_operation(item.action, item.payload)
		operation.make_read_only()
		var button: Button = _new_button(item.id, item.label, item.action, item.payload, operation, false, token)
		button.position = Vector2(x, rect.position.y)
		button.size = Vector2(minima[index] + maxf(0.0, spare) * item.weight / units if compact else unit * item.weight, rect.size.y)
		button.custom_minimum_size = Vector2(MIN_KEY_WIDTH * _dp, rect.size.y)
		_keys.add_child(button)
		button.text = item.label
		_buttons[item.id] = button
		if item.action == "insert": _inserts[item.id] = {"payload": item.payload, "operation": operation}
		x += button.size.x + gap
		index += 1

func _new_button(id: String, label: String, action: String, payload: String, operation: Dictionary, candidate: bool, token: RefCounted) -> Button:
	var button := Button.new()
	button.name = "Key_" + id
	# Set the literal after mounting so text is shaped with the keyboard's
	# actual font once, without resolving the fallback theme on entry.
	if candidate: button.auto_translate_mode = AUTO_TRANSLATE_MODE_DISABLED
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_filter = Control.MOUSE_FILTER_PASS if candidate else Control.MOUSE_FILTER_STOP
	button.action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE
	button.disabled = _language == "zh" and not _sensitive and _state.get("engine_loading", false) == true and (candidate or action == "insert")
	button.clip_text = true
	button.tooltip_text = {"shift": "切换大小写 / Shift" if _layer == "letters" else "切换符号 / Switch symbols",
		"backspace": "退格 / Backspace", "layer": "字母、数字与符号 / Letters, numbers and symbols",
		"language": "切换中文与英文 / Switch Chinese and English", "space": "空格 / Space",
		"enter": "确认或换行 / Confirm or Return", "hide": "收起键盘 / Dismiss keyboard"}.get(id, "")
	button.accessibility_name = button.tooltip_text if not button.tooltip_text.is_empty() else label
	button.add_theme_font_size_override("font_size", _key_font_size())
	_apply_key_material(button)
	var icon_kind: String = {"backspace": "backspace", "hide": "hide"}.get(id, "")
	if id == "shift" and _layer == "letters": icon_kind = "shift"
	if not icon_kind.is_empty(): FunctionKeyIcon.install(button, icon_kind)
	var holder: WeakRef = weakref(button)
	button.gui_input.connect(_button_input.bind(holder, id, action, payload, operation, candidate, token))
	button.pressed.connect(_activate.bind(holder, id, token))
	button.mouse_exited.connect(_button_exit.bind(holder, token))
	return button

func _key_font_size() -> int:
	return maxi(get_theme_default_font_size(), roundi(KEY_FONT_DP * _dp))

func _button_input(event: InputEvent, holder: WeakRef, id: String, action: String, payload: String, operation: Dictionary, candidate: bool, binding: RefCounted) -> void:
	var token := _render_token if binding == _row_binding else binding
	var button: Variant = holder.get_ref()
	if not _allowed_button(button, token, candidate): return
	# Raw ordinary touches are committed once at their own Up, never again by
	# the primary-only mouse compatibility Button path.
	if event.device == TouchRouter.GUI_TOUCH_DEVICE and _ordinary_owned.has(_primary): return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			cancel_pressed("new_down")
			if _blocked or _contacts.size() != 1 or _primary.is_empty(): return
			# A local Shift/layer press must also preserve the controller's native
			# composition anchor. Capturing a separate Broker ticket would replace
			# that anchor and spuriously retire otherwise unchanged Pinyin.
			var chinese: bool = _language == "zh" and not _sensitive
			var composition_key: bool = action in ["insert", "delete_backward", "confirm"]
			var controller_ui: bool = _state.get("authorized", false) == true
			var route: String = "controller" if candidate or (chinese and (composition_key or controller_ui)) else "broker"
			var source: RefCounted = _controller if route == "controller" else _broker
			if source == null: return
			var ticket: Variant = source.capture_action(operation) if route == "controller" else source.capture_keyboard_target()
			# Capturing can synchronously change field/controller/render. Recheck.
			if not ticket is RefCounted or not _allowed_button(button, token, candidate) or source != (_controller if route == "controller" else _broker):
				_cancel_ticket(source, route, ticket)
				return
			var valid: bool = source.action_valid(ticket) if route == "controller" else source.keyboard_target_valid(ticket)
			if not valid or not _allowed_button(button, token, candidate): _cancel_ticket(source, route, ticket); return
			_held = {"id": id, "press": RefCounted.new(), "button": holder, "token": token, "source": source, "route": route,
				"ticket": ticket, "action": action, "payload": payload, "operation": operation,
				"candidate": candidate, "ready": false, "pointer": _primary, "gui_device": event.device,
				"field_epoch": _last_field_epoch, "language": _language,
				"down": button.get_global_rect().position + event.position}
		elif not _held.is_empty() and _held.id == id and _held.gui_device == event.device:
			if Rect2(Vector2.ZERO, button.size).has_point(event.position) and not _blocked:
				_held.ready = true
			else: cancel_pressed("release_outside")
	elif event is InputEventMouseMotion and not _held.is_empty() and _held.id == id:
		if not Rect2(Vector2.ZERO, button.size).has_point(event.position): cancel_pressed("drag_out")

func _button_exit(holder: WeakRef, binding: RefCounted) -> void:
	var token := _render_token if binding == _row_binding else binding
	if not _held.is_empty() and _held.token == token and _held.button.get_ref() == holder.get_ref(): cancel_pressed("pointer_exit")

func _activate(holder: WeakRef, id: String, binding: RefCounted) -> void:
	var token := _render_token if binding == _row_binding else binding
	if _held.is_empty() or _held.id != id or _held.token != token or not _held.ready: return
	var captured: Dictionary = _held
	var button: Variant = holder.get_ref()
	if captured.button.get_ref() != button or not _held_valid(captured): cancel_pressed("stale_activation"); return
	# action_valid()/Broker refresh may reenter and replace this press.
	if _held.get("press") != captured.press or not _allowed_button(button, token, captured.candidate): return
	_held = {}
	var source: RefCounted = captured.source
	var result: Variant
	if captured.action in ["shift", "layer", "language", "hide", "page"]:
		_cancel_ticket(source, captured.route, captured.ticket)
		if source != (_controller if captured.route == "controller" else _broker) or not _held.is_empty() or not _allowed_button(button, token, captured.candidate): return
		if captured.action == "shift":
			if _layer == "letters": _shift = not _shift; _invalidate()
			else: set_key_layer("symbols" if _layer == "numbers" else "numbers")
		elif captured.action == "layer": set_key_layer(captured.payload)
		elif captured.action == "language": set_language(captured.payload)
		elif captured.action == "page": set_page(int(captured.payload))
		elif captured.action == "hide":
			set_active(false)
			dismiss_requested.emit()
		return
	if captured.route == "controller": result = source.perform(captured.ticket, captured.operation)
	else: result = source.apply_keyboard_action(captured.ticket, captured.action, captured.payload)
	# Never expose live successor tickets, payloads or engine text to observers.
	_emit_action(result)
	if typeof(result) == TYPE_DICTIONARY and typeof(result.get("accepted")) == TYPE_BOOL and result.accepted and id.begins_with("letter-") and _shift and captured.field_epoch == _last_field_epoch and captured.language == _language and source == (_controller if captured.route == "controller" else _broker):
		_shift = false
		_invalidate()

func _held_valid(captured: Dictionary) -> bool:
	var button: Variant = captured.button.get_ref()
	if not _allowed_button(button, captured.token, captured.candidate): return false
	var source: RefCounted = captured.source
	if captured.route == "controller":
		return source == _controller and source.action_valid(captured.ticket)
	return source == _broker and source.keyboard_target_valid(captured.ticket)

func _cancel_ticket(source: Variant, route: String, ticket: Variant) -> void:
	if not is_instance_valid(source) or not ticket is RefCounted: return
	if route == "controller": source.cancel_action(ticket)
	elif source.keyboard_target_valid(ticket): source.cancel_keyboard_target()

func _composition_operation(action: String, payload: String) -> Dictionary:
	if action == "insert": return {"kind": "character", "text": payload}
	if action == "delete_backward": return {"kind": "backspace"}
	if action == "confirm": return {"kind": "confirm"}
	# UI-only changes never perform this marker; native target protects them.
	return {"kind": "cancel"}

func _allowed_button(button: Variant, token: RefCounted, candidate: bool) -> bool:
	if token == null or token != _render_token or not _active or not _live(self) or not is_visible_in_tree(): return false
	if not button is Button or not _live(button) or button.disabled or not button.is_visible_in_tree() or not is_ancestor_of(button): return false
	if candidate and (_sensitive or _language != "zh" or _controller == null): return false
	var hit: Rect2 = _effective_hit(button)
	var minimum_width: float = CANDIDATE_WIDTH * _dp if candidate else MIN_KEY_WIDTH * _dp
	return hit.size.x >= minimum_width - 0.01 and hit.size.y >= TARGET_HEIGHT * _dp - 0.01

func _effective_hit(button: Button) -> Rect2:
	var hit: Rect2 = button.get_global_rect().intersection(get_viewport().get_visible_rect())
	var ancestor: Node = button.get_parent()
	while ancestor != null:
		if ancestor is Control and ancestor.clip_contents: hit = hit.intersection(ancestor.get_global_rect())
		ancestor = ancestor.get_parent()
	if _scroll.is_ancestor_of(button): hit = hit.intersection(_scroll.get_global_rect())
	return hit

func _ordinary_at(point: Vector2) -> Dictionary:
	for id: String in _inserts:
		var button: Button = _buttons[id]
		if not is_instance_valid(button) or not button.get_global_rect().has_point(point): continue
		if not _allowed_button(button, _render_token, false): continue
		var hit := _effective_hit(button)
		if hit.has_point(point):
			return {"id": id, "payload": _inserts[id].payload, "operation": _inserts[id].operation, "rect": hit}
	return {}

func _capture_ordinary_anchor(followup: bool = false) -> bool:
	var route: String = "controller" if _language == "zh" and not _sensitive else "broker"
	var source: RefCounted = _controller if route == "controller" else _broker
	if source == null: return false
	var epoch: int = _last_field_epoch
	var ticket: Variant
	if route == "controller":
		ticket = source.capture_followup_action() if followup and source.has_method("capture_followup_action") else (null if followup else source.capture_action({}))
	else: ticket = source.capture_keyboard_target()
	if not ticket is RefCounted or source != (_controller if route == "controller" else _broker) or epoch != _last_field_epoch:
		_cancel_ticket(source,route,ticket)
		return false
	_ordinary_anchor = {"source":source,"route":route,"ticket":ticket,"epoch":epoch,"language":_language,"sensitive":_sensitive}
	return _ordinary_anchor_valid()

func _ordinary_anchor_valid() -> bool:
	if _ordinary_anchor.is_empty() or _ordinary_validating: return false
	var captured: Dictionary = _ordinary_anchor
	if not _active or not _live(self) or not is_visible_in_tree() or captured.epoch != _last_field_epoch or captured.language != _language or captured.sensitive != _sensitive: return false
	var source: RefCounted = captured.source
	if source != (_controller if captured.route == "controller" else _broker): return false
	_ordinary_validating = true
	var valid: bool = source.action_valid(captured.ticket) if captured.route == "controller" else source.keyboard_target_valid(captured.ticket)
	_ordinary_validating = false
	return valid and _ordinary_anchor == captured

func _cancel_ordinary() -> void:
	var captured: Dictionary = _ordinary_anchor
	_ordinary_anchor = {}
	_ordinary.clear()
	_ordinary_released.clear()
	_ordinary_flush = null
	_ordinary_retry_count = 0
	_ordinary_visuals()
	if not captured.is_empty(): _cancel_ticket(captured.source,captured.route,captured.ticket)

func _ordinary_visuals() -> void:
	for id: String in _buttons:
		var button: Button = _buttons[id]
		if not _live(button): continue
		var pressed := false
		for captured: Dictionary in _ordinary.values():
			if captured.id == id: pressed = true; break
		button.set_pressed_no_signal(pressed)

func _validate_ordinary_geometry() -> void:
	for captured: Dictionary in _ordinary.values() + _ordinary_released:
		var button: Variant = _buttons.get(captured.id)
		if captured.epoch != _last_field_epoch or captured.language != _language or captured.layer != _layer or captured.shift != _shift \
			or not _allowed_button(button,_render_token,false) or _effective_hit(button) != captured.rect:
			_cancel_ordinary()
			return
	_ordinary_visuals()

func _finish_ordinary(identity: String, point: Vector2, canceled: bool) -> void:
	if not _ordinary.has(identity): return
	var pressed: Dictionary = _ordinary[identity]
	if canceled or not pressed.rect.has_point(point) or not _ordinary_anchor_valid():
		_ordinary.erase(identity)
		if _ordinary.is_empty() and _ordinary_released.is_empty(): _cancel_ordinary()
		else: _ordinary_visuals()
		return
	_ordinary.erase(identity)
	_ordinary_visuals()
	if not _ordinary_released.is_empty():
		if _ordinary_released.size() >= MAX_CONTACTS: _cancel_ordinary(); return
		_ordinary_released.append(pressed)
		return
	_perform_ordinary(pressed)

func _queue_ordinary_retry() -> void:
	if _ordinary_flush != null: return
	_ordinary_flush = RefCounted.new()
	_flush_ordinary_release.call_deferred(_ordinary_flush)

func _flush_ordinary_release(token: RefCounted) -> void:
	if token != _ordinary_flush: return
	_ordinary_flush = null
	if _ordinary_released.is_empty(): return
	# Native own-write callbacks were queued before this retry. Refresh the
	# actual geometry/field now; no revoked contact gains a new target here.
	refresh()
	if _ordinary_released.is_empty() or not _ordinary_anchor_valid(): _cancel_ordinary(); return
	var pressed: Dictionary = _ordinary_released.pop_front()
	_perform_ordinary(pressed)
	if not _ordinary_released.is_empty(): _queue_ordinary_retry()

func _perform_ordinary(pressed: Dictionary) -> void:
	var captured: Dictionary = _ordinary_anchor
	_ordinary_anchor = {}
	_ordinary_performing = true
	var source: RefCounted = captured.source
	var result: Variant = source.perform(captured.ticket,pressed.operation) if captured.route == "controller" else source.apply_keyboard_action(captured.ticket,"insert",pressed.payload)
	# TextEdit acknowledges its own write asynchronously. Two Up events in
	# one frame must keep their order instead of dropping the second letter.
	# Only this explicit temporary refusal may retry, with the exact ticket.
	if captured.route == "broker" and result is Dictionary and result.get("reason", "") == "native_change_pending" \
		and result.get("next_ticket") == captured.ticket and _ordinary_retry_count < MAX_ORDINARY_RETRIES:
		_ordinary_anchor = captured
		if _ordinary_anchor_valid() and _ordinary_released.size() < MAX_CONTACTS:
			_ordinary_released.push_front(pressed)
			_ordinary_retry_count += 1
			_ordinary_performing = false
			_queue_ordinary_retry()
			return
	# Only this accepted same-field edit may renew the held ordinary keys. An
	# external edit, focus/selection change or rejected lease clears the chain.
	var metadata: Dictionary = _broker.debug_snapshot() if _broker != null else {}
	var current: bool = result is Dictionary and result.get("accepted",false) == true and metadata.get("authorized",false) == true \
		and metadata.get("epoch",-1) == captured.epoch and captured.epoch == _last_field_epoch and captured.language == _language \
		and captured.sensitive == _sensitive and source == (_controller if captured.route == "controller" else _broker)
	if current and (not _ordinary.is_empty() or not _ordinary_released.is_empty()):
		if captured.route == "broker":
			var successor: Variant = result.get("next_ticket")
			if successor is RefCounted:
				_ordinary_anchor = captured.duplicate()
				_ordinary_anchor.ticket = successor
				current = _ordinary_anchor_valid()
			else: current = false
		else: current = _capture_ordinary_anchor(true)
	_ordinary_performing = false
	if not current: _cancel_ordinary()
	else: _ordinary_retry_count = 0
	if current and str(pressed.id).begins_with("letter-") and _shift:
		_shift = false
		# One-shot Shift belongs to the first accepted character. Other thumbs
		# already holding ordinary keys keep their same-field edit chain and
		# exact geometry, but now type the lowercase labels shown on the keys.
		for remaining: Dictionary in _ordinary.values() + _ordinary_released:
			remaining.shift = false
			if str(remaining.id).begins_with("letter-"):
				remaining.payload = str(remaining.payload).to_lower()
				remaining.operation = _composition_operation("insert", remaining.payload)
		_invalidate(true)
	_emit_action(result)

func _begin_contact(identity: String, point: Vector2) -> void:
	if _contacts.has(identity): return
	if _contacts.size() >= MAX_CONTACTS:
		_blocked = true
		cancel_pressed("contact_budget")
		return
	_contacts[identity] = true
	var ordinary: Dictionary = _ordinary_at(point) if identity.begins_with("touch:") else {}
	if not ordinary.is_empty() and not _blocked and _held.is_empty() and _contacts.size() == _ordinary.size() + 1:
		_ordinary_owned[identity] = true
		if _primary.is_empty(): _primary = identity
		if _ordinary.is_empty() and _ordinary_released.is_empty() and not _capture_ordinary_anchor():
			_blocked = true
			return
		ordinary["epoch"] = _last_field_epoch
		ordinary["language"] = _language
		ordinary["layer"] = _layer
		ordinary["shift"] = _shift
		_ordinary[identity] = ordinary
		_ordinary_visuals()
		return
	if _primary.is_empty() and not _blocked:
		_primary = identity
		_pointer_down = point
		_candidate_drag = _scroll.visible and _scroll.get_global_rect().has_point(point)
	elif identity != _primary:
		_blocked = true
		cancel_pressed("secondary_contact")

func _end_contact(identity: String, point: Vector2, canceled: bool) -> void:
	if not _contacts.has(identity): return
	if _ordinary_owned.has(identity):
		_finish_ordinary(identity, point, canceled or _blocked)
		_ordinary_owned.erase(identity)
	elif canceled or _blocked:
		cancel_pressed("touch_canceled" if canceled else "secondary_contact")
	elif not _held.is_empty() and _held.pointer == identity:
		var button: Variant = _held.button.get_ref()
		if is_instance_valid(button) and _effective_hit(button).has_point(point): _held.ready = true
		else: cancel_pressed("release_outside")
	_contacts.erase(identity)
	if identity == _primary: _primary = ""
	if _contacts.is_empty():
		_primary = ""
		_blocked = false
		_candidate_drag = false

func _drag_contact(point: Vector2, relative: Vector2) -> void:
	if not _held.is_empty():
		var button: Variant = _held.button.get_ref()
		if not is_instance_valid(button) or not _effective_hit(button).has_point(point): cancel_pressed("drag_out")
		elif _candidate_drag and point.distance_to(_pointer_down) > 8.0 * _dp: cancel_pressed("candidate_scroll")
	if _candidate_drag and _held.is_empty():
		var bar: HScrollBar = _scroll.get_h_scroll_bar()
		_scroll.scroll_horizontal = int(clampf(_scroll.scroll_horizontal - relative.x, 0.0, maxf(0.0, bar.max_value - bar.page)))

func _free_vertical_spaces() -> Array[Rect2]:
	var blocked: Array[Vector2] = []
	for reserved: Rect2 in _protected:
		if reserved.has_area() and _usable.intersects(reserved):
			blocked.append(Vector2(maxf(_usable.position.y, reserved.position.y), minf(_usable.end.y, reserved.end.y)))
	blocked.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var spaces: Array[Rect2] = []
	var cursor: float = _usable.position.y
	for interval: Vector2 in blocked:
		if interval.x > cursor: spaces.append(Rect2(_usable.position.x, cursor, _usable.size.x, interval.x - cursor))
		cursor = maxf(cursor, interval.y)
	if cursor < _usable.end.y: spaces.append(Rect2(_usable.position.x, cursor, _usable.size.x, _usable.end.y - cursor))
	spaces.reverse()
	return spaces

func _geometry_valid() -> bool:
	if not is_finite(_dp) or _dp < 0.5 or _dp > 4.0 or not _finite_rect(_usable) or not _usable.has_area(): return false
	if not get_viewport().get_visible_rect().encloses(_usable): return false
	if not is_finite(_editing_reserve) or _editing_reserve < 0 or _editing_reserve > MAX_GEOMETRY: return false
	if _protected.size() > 128: return false
	for item: Variant in _protected:
		if not item is Rect2 or not _finite_rect(item): return false
	return true

func _finite_rect(rect: Rect2) -> bool:
	return rect.position.is_finite() and rect.size.is_finite() and rect.end.is_finite() and absf(rect.position.x) <= MAX_GEOMETRY and absf(rect.position.y) <= MAX_GEOMETRY and rect.size.x >= 0 and rect.size.y >= 0 and rect.size.x <= MAX_GEOMETRY and rect.size.y <= MAX_GEOMETRY

func _clear_candidates() -> void:
	_strip_signature.clear()
	_candidate_buttons.clear()
	_scroll.scroll_horizontal = 0
	for child: Node in _candidate_row.get_children():
		if child is Button:
			child.text = ""
			child.accessibility_name = ""
		_candidate_row.remove_child(child)
		child.queue_free()

func _clear_buttons() -> void:
	_row_binding = null
	_render_token = null
	# Ordinary contacts bind to key id + exact geometry and a separate native
	# lease, so replacing same-position visuals need not erase a held thumb.
	_cancel_single_pressed()
	_buttons.clear()
	_inserts.clear()
	_clear_candidates()
	for child: Node in _keys.get_children():
		if child is Button: child.text = ""
		_keys.remove_child(child)
		child.queue_free()

func _clear_display() -> void:
	cancel_pressed("display_cleared")
	_clear_buttons()
	_preedit.text = ""
	_preedit.visible = false
	_scroll.visible = false
	_signature.clear()

func _clear_contacts() -> void:
	_cancel_ordinary()
	_ordinary_owned.clear()
	_contacts.clear()
	_primary = ""
	_blocked = false
	_candidate_drag = false

func _invalidate(preserve_ordinary: bool = false, keep_rows: bool = false) -> void:
	if not _main_thread(): return
	if not keep_rows: _signature.clear()
	_strip_signature.clear()
	_invalidation = RefCounted.new()
	_render_token = null
	_clear_fallback("invalidated")
	if preserve_ordinary: _cancel_single_pressed()
	else: cancel_pressed("source_changed")
	# Clear literal composition immediately, before a deferred authorized render.
	if is_instance_valid(_preedit): _preedit.text = ""; _preedit.visible = false
	for button: Button in _candidate_buttons:
		if is_instance_valid(button):
			button.text = ""
			button.accessibility_name = ""
			button.disabled = true
	_queue_refresh()

func _queue_refresh() -> void:
	if _refresh_queued or not is_inside_tree(): return
	_refresh_queued = true
	refresh.call_deferred()

func _publish(snapshot: Dictionary) -> void:
	var publication := RefCounted.new()
	_publication = publication
	var invalidation: RefCounted = _invalidation
	var source: RefCounted = _broker
	var changed: bool = snapshot != _layout
	_layout = snapshot
	visible = snapshot.visible
	if not visible: _clear_contacts()
	if changed: layout_changed.emit(layout_snapshot())
	if _publication != publication or _invalidation != invalidation or _broker != source: return
	var next: Dictionary = snapshot.get("fallback", {"active": false, "reason": snapshot.get("reason", "")}).duplicate(true)
	_update_fallback(next)

func _clear_fallback(reason: String) -> void:
	if _fallback.get("active", false): _update_fallback({"active": false, "reason": reason})

func _update_fallback(next: Dictionary) -> void:
	if _fallback_epoch >= Contract.MAX_COUNTER: next = {"active": false, "reason": "fallback_epoch_exhausted"}
	var comparison: Dictionary = _fallback.duplicate(true)
	comparison.erase("epoch")
	if comparison == next: return
	if _fallback_epoch < Contract.MAX_COUNTER: _fallback_epoch += 1
	next["epoch"] = _fallback_epoch
	_fallback = next
	fallback_changed.emit(fallback_snapshot())

func _hidden(reason: String) -> Dictionary:
	return {"valid": false, "visible": false, "reason": reason, "rect": Rect2(), "reserved_height": 0.0}

func _emit_action(result: Variant) -> void:
	if typeof(result) != TYPE_DICTIONARY: return
	var accepted: bool = typeof(result.get("accepted")) == TYPE_BOOL and result.accepted
	var committed: bool = typeof(result.get("committed")) == TYPE_BOOL and result.committed
	var reason: String = result.get("reason", "") if typeof(result.get("reason")) == TYPE_STRING else "invalid_result"
	action_activated.emit({"accepted": accepted, "committed": committed, "reason": reason})

func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Acrylic.base_color(_material_dark, _material_reduced)
	style.border_color = Color(1, 1, 1, .18 if _material_dark else .55)
	style.border_width_top = maxi(1, roundi(_dp))
	style.set_corner_radius_all(roundi(PANEL_RADIUS * _dp))
	style.corner_detail = 12
	return style

func _material_ink() -> Color:
	return Color("f5f6fc") if _material_dark else Color("171821")

func _apply_key_material(button: Button) -> void:
	# Keys share one acrylic region and a handful of lenses. They never read
	# the screen independently or allocate a new StyleBox per frame/letter.
	var signature := [_material_dark, _material_reduced, _dp]
	if _face_signature != signature:
		_faces.clear()
		_face_signature = signature
	var id: String = String(button.name).trim_prefix("Key_")
	var category := "letter"
	if id == "enter" or (id == "shift" and _shift): category = "primary"
	elif id.begins_with("candidate-"): category = "candidate"
	elif id.begins_with("quick-"): category = "digit"
	elif id in ["shift", "hide", "backspace", "language", "layer", "page"]: category = "modifier"
	var ink: Color = Color.WHITE if category == "primary" else _material_ink()
	if not _faces.has(category): _faces[category] = _key_faces(category)
	button.begin_bulk_theme_override()
	for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color", "font_disabled_color",
		"icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_hover_pressed_color", "icon_focus_color", "icon_disabled_color"]:
		button.add_theme_color_override(color_name, Color(ink, .58) if "disabled" in color_name else ink)
	for state: String in _faces[category]:
		button.add_theme_stylebox_override(state, _faces[category][state])
	button.end_bulk_theme_override()

func _key_faces(category: String) -> Dictionary:
	var dark := _material_dark
	var base := Color(1, 1, 1, .143 if dark else .72)
	var pushed := Color(1, 1, 1, .38) if dark else Color(.57,.71,.96,.71)
	match category:
		"modifier": base = Color(.025,.03,.09,.25) if dark else Color(.12,.16,.27,.13)
		"primary":
			base = Color("1260d9")
			pushed = Color("0847aa")
		"digit": base = Color(1, 1, 1, .076 if dark else .39)
		"candidate": base = Color(1, 1, 1, .08 if dark else .54)
	var result: Dictionary = {}
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var down: bool = state in ["pressed", "hover_pressed"]
		var color := pushed if down else (base.lerp(pushed, .15) if state == "hover" else base)
		if _material_reduced: color = Acrylic.base_color(dark, true).blend(color)
		if state == "disabled": color = color.darkened(.09)
		var style := StyleBoxFlat.new()
		style.bg_color = Color.TRANSPARENT if state == "focus" else color
		style.border_color = Color(1, 1, 1, .12 if dark else .58)
		style.border_width_top = 0 if down or category == "primary" else maxi(1, roundi(_dp * .5))
		if state == "focus":
			style.border_color = _material_ink()
			style.set_border_width_all(maxi(1,roundi(_dp)))
		elif not down and category not in ["digit", "candidate"]:
			style.shadow_color = Color(.025,.037,.12,.26 if dark else .15)
			style.shadow_size = maxi(1,roundi(1.2 * _dp))
			style.shadow_offset = Vector2(0, 1.35 * _dp)
		style.set_corner_radius_all(roundi(KEY_RADIUS * _dp))
		style.corner_detail = 8
		for side in [SIDE_LEFT, SIDE_RIGHT]: style.set_content_margin(side, 4.0 * _dp)
		for side in [SIDE_TOP, SIDE_BOTTOM]: style.set_content_margin(side, 6.0 * _dp)
		result[state] = style
	return result

func _connect_sources() -> void:
	if _broker != null and _broker.has_signal("composition_changed"):
		_broker_listener = _source_changed
		if not _broker.is_connected("composition_changed", _broker_listener): _broker.connect("composition_changed", _broker_listener)
	if _controller != null:
		_controller_listener = _source_changed
		if not _controller.is_connected("changed", _controller_listener): _controller.connect("changed", _controller_listener)

func _disconnect_sources() -> void:
	if _broker != null and _broker_listener.is_valid() and _broker.is_connected("composition_changed", _broker_listener): _broker.disconnect("composition_changed", _broker_listener)
	if _controller != null and _controller_listener.is_valid() and _controller.is_connected("changed", _controller_listener): _controller.disconnect("changed", _controller_listener)

func _source_changed() -> void:
	var preserve: bool = _ordinary_performing or (not _ordinary_validating and (not _ordinary.is_empty() or not _ordinary_released.is_empty()) and _ordinary_anchor_valid())
	_invalidate(preserve, true)

func _live(node: Node) -> bool:
	if not is_instance_valid(node) or not node.is_inside_tree(): return false
	var current: Node = node
	while current != null:
		if current.is_queued_for_deletion(): return false
		current = current.get_parent()
	return true

func _main_thread() -> bool:
	return OS.get_thread_caller_id() == OS.get_main_thread_id()
