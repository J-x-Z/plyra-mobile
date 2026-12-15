# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
## Actual Shell/TerminalInput/TerminalView/Session key encoding; only the final
## PTY transport is replaced by a recorder. No helper or shell process starts.
## Tagged events use the existing nested GUI bridge, then raw keyboard touches
## exercise cancellation, focus and background revocation through the router.
const NativeEdit = preload("res://scripts/ime/native_edit_adapter.gd")
const Session = preload("res://scripts/terminal/terminal_session.gd")
class Shell extends "res://scripts/shell.gd":
    func _foreground_available() -> bool: return not backgrounded and not quitting and not shutting_down and not window_input_retiring
    func _platform_session_available() -> bool: return true
class RecordingSession extends "res://scripts/terminal/terminal_session.gd":
    var delivered: Array[Dictionary] = []
    var starts := 0
    func start_session(_cols: int = 80, _rows: int = 24) -> bool:
        starts += 1
        return false
    func _queue_command(command: String) -> bool:
        delivered.append({"kind":"command", "value":command})
        return true
    func _queue_bytes(kind: String, bytes: PackedByteArray) -> bool:
        delivered.append({"kind":kind, "hex":bytes.hex_encode()})
        return true
var shell: Shell
var view: Control
var field: LineEdit
var recorder: RecordingSession
var checks: Array[Dictionary] = []
var failures: Array[String] = []
var serial := 7000
var finished := false

func _initialize() -> void:
    create_timer(30).timeout.connect(func() -> void:
        if not finished: check(false,"bounded deadline"); finish())
    run.call_deferred()

func check(ok: bool, label: String, observation: Dictionary = {}) -> bool:
    checks.append({"case":label, "passed":ok, "observation":observation})
    if not ok: failures.append(label)
    return ok

func settle(frames: int = 4) -> void:
    for _i in range(frames): await process_frame

func tagged(key: int = KEY_ENTER, guard: Variant = null, pressed: bool = true, echo: bool = false) -> InputEventKey:
    var event := InputEventKey.new()
    event.keycode = key; event.physical_keycode = key
    event.pressed = pressed; event.echo = echo
    event.device = InputEvent.DEVICE_ID_KEYBOARD
    event.set_meta(NativeEdit.KEYBOARD_TAG,true)
    if guard != null: event.set_meta(NativeEdit.KEYBOARD_GUARD,guard)
    return event

func gui(event: InputEvent) -> void:
    # This is the same Shell bridge active when a soft Button Up synchronously
    # asks the Broker to push its nested control key. Do not invoke _gui_input.
    shell._push_gui_events([event])

func touch(point: Vector2, pressed: bool, canceled: bool = false) -> void:
    var event := InputEventScreenTouch.new()
    event.position = point; event.index = serial
    event.pressed = pressed; event.canceled = canceled
    root.push_input(event,true)

func refocus() -> void:
    field.grab_focus(); await settle(6)
    recorder.delivered.clear()

func no_delivery(event: InputEvent, label: String) -> void:
    recorder.delivered.clear(); gui(event); await settle()
    check(recorder.delivered.is_empty(),label,{"delivered":recorder.delivered.duplicate(true)})

func enter_down() -> Vector2:
    serial += 1
    var point: Vector2 = shell.touch_keyboard.key_buttons()["enter"].get_global_rect().get_center()
    touch(point,true)
    return point

func run() -> void:
    if not check("--verify" in OS.get_cmdline_user_args() and OS.get_user_data_dir().get_file().begins_with("PlyraTerminalSoft-") and Session._safe_absolute(OS.get_user_data_dir()),"explicit verify and private non-symlink profile"):
        finish(); return
    Engine.max_fps = 120; root.size = Vector2i(432,900); root.content_scale_size = Vector2i(432,900)
    shell = Shell.new(); root.add_child(shell)
    shell.keyboard_controller.set_language("en"); await settle(8)
    var id: int = shell.session.launch("terminal")
    shell.session.finish_launch(id); await settle(8)
    view = shell.views[id].terminal_view; field = view.input_field
    var inert: Node = view.terminal
    if not check(not inert.running and inert.helper_pid == -1,"restored actual Terminal has not started a PTY"):
        finish(); return
    recorder = RecordingSession.new(); recorder.name = "RecordingTransport"
    view.add_child(recorder); view.terminal = recorder; view.canvas.screen = recorder.screen
    inert.queue_free(); await settle()
    recorder.running = true; recorder.status = "running"
    await refocus()
    if not check(shell.touch_keyboard.visible and shell.text_session.editor == field and shell.input_method.debug_snapshot().authorized,"actual focused Terminal native field and keyboard lease"):
        finish(); return
    # A recording-only positive control prevents vacuous negative results. The
    # separate Root probe covers the real helper/PTY; this fixture does not.
    var point := enter_down(); await settle(1); touch(point,false); await settle()
    check(recorder.delivered == [{"kind":"command", "value":"key Enter 0"}],"raw soft Enter reaches recording transport exactly once",{"delivered":recorder.delivered.duplicate(true)})
    await no_delivery(tagged(),"absent guard cannot send a terminal key")
    await no_delivery(tagged(KEY_ENTER,"invalid"),"non-callable guard cannot send a terminal key")
    await no_delivery(tagged(KEY_ENTER,Callable()),"invalid Callable guard cannot send a terminal key")
    await no_delivery(tagged(KEY_ENTER,func() -> bool: return false),"false guard cannot send a terminal key")
    var revocable := [true]
    var revoked := tagged(KEY_ENTER,func() -> bool: return revocable[0])
    revocable[0] = false
    await no_delivery(revoked,"guard revoked before GUI dispatch cannot send a terminal key")
    var always := func() -> bool: return true
    await no_delivery(tagged(KEY_ENTER,always,false),"KeyUp never sends a second terminal key")
    await no_delivery(tagged(KEY_ENTER,always,true,true),"tagged echo never sends a terminal key")
    await no_delivery(tagged(KEY_F1,always),"unlisted soft control key cannot send to the PTY transport")
    var untagged := tagged(KEY_ENTER,always); untagged.remove_meta(NativeEdit.KEYBOARD_TAG)
    await no_delivery(untagged,"untagged nested GUI key does not gain soft-key authority")
    await refocus()
    var ticket: RefCounted = shell.input_method.capture_keyboard_target()
    check(ticket != null,"cancellation fixture captures a real Broker ticket")
    var canceled := tagged(KEY_ENTER,func() -> bool: return shell.input_method.keyboard_target_valid(ticket))
    shell.input_method.cancel_keyboard_target()
    await no_delivery(canceled,"real Broker ticket cancellation revokes tagged control-key dispatch")
    # The real availability guard is rechecked immediately before the custom
    # sink, even when native_key's earlier admission check already succeeded.
    await refocus()
    var gate_calls := [0]
    var late_guard := func() -> bool:
        gate_calls[0] += 1
        return gate_calls[0] == 1
    recorder.delivered.clear(); shell.gui_dispatch = true
    var late: Dictionary = NativeEdit.native_key(field,KEY_ENTER,late_guard)
    shell.gui_dispatch = false; await settle()
    check(not late.accepted and recorder.delivered.is_empty() and gate_calls[0] > 1,"guard revoked during adapter dispatch never reaches transport",{"result":late,"guard_calls":gate_calls[0],"delivered":recorder.delivered.duplicate(true)})
    await refocus()
    var composition_guard: Callable = view.composition_busy
    view.composition_busy = func() -> bool: return true
    await no_delivery(tagged(KEY_ENTER,always),"busy composition cannot emit a terminal Enter")
    view.composition_busy = composition_guard
    await refocus(); point = enter_down(); await settle(1); touch(point,false,true); await settle()
    check(recorder.delivered.is_empty(),"backend touch Cancel cannot execute a pending soft Enter")
    await refocus(); point = enter_down(); await settle(1)
    shell._cancel_input("terminal_soft_key_fixture"); touch(point,false); await settle()
    check(recorder.delivered.is_empty(),"Shell cancellation retires Down before late Up")
    await refocus(); point = enter_down(); await settle(1)
    var other := LineEdit.new(); other.position = Vector2(20,90); other.size = Vector2(250,50)
    shell.views[id].add_child(other); other.grab_focus(); await settle(4)
    touch(point,false); await settle()
    check(recorder.delivered.is_empty() and other.text.is_empty(),"focus change cannot send a held soft Enter to old Terminal or new editor")
    await no_delivery(tagged(KEY_ENTER,always),"tagged event delivered to a foreign native control cannot write old Terminal")
    other.queue_free(); await settle(); await refocus()
    point = enter_down(); await settle(1); shell._apply_backgrounded(true)
    touch(point,false); await settle()
    check(recorder.delivered.is_empty(),"background retires held Enter before late Up")
    shell._apply_backgrounded(false); await refocus(); touch(point,false); await settle()
    check(recorder.delivered.is_empty(),"foreground recovery cannot replay the retired Enter Up")
    check(recorder.starts == 0 and recorder.helper_pid == -1 and recorder.shell_pid == -1,"fixture never started a helper or shell process")
    finish()

func finish() -> void:
    if finished: return
    finished = true
    var sources: Dictionary = {}
    for path: String in ["scripts/ime/native_edit_adapter.gd", "scripts/ime/input_method_broker.gd", "scripts/ime/mobile_keyboard.gd", "scripts/terminal/terminal_input.gd", "scripts/terminal/terminal_view.gd", "scripts/terminal/terminal_session.gd", "scripts/shell.gd", "scripts/touch_router.gd", "tests/mobile_terminal_soft_keys.gd"]:
        sources[path] = FileAccess.get_sha256("res://" + path)
    var report := {"checks":checks.size(), "failures":failures, "cases":checks, "sources":sources,
        "profile":OS.get_user_data_dir(), "scope":"Controlled-admission actual headless Shell/native Terminal field and GUI/raw touch. Production key encoding with recording-only final transport, no real PTY/helper, Chinese engine, GPU, phone or native OS-touch acceptance."}
    var args := OS.get_cmdline_user_args()
    for i in range(args.size() - 1):
        if args[i] == "--terminal-soft-result":
            var file := FileAccess.open(args[i + 1],FileAccess.WRITE)
            if file != null: file.store_string(JSON.stringify(report,"  ")); file.close()
    print("MOBILE_TERMINAL_SOFT_KEYS " + JSON.stringify(report))
    if is_instance_valid(shell): shell.queue_free(); await settle(4)
    quit(0 if failures.is_empty() else 1)
