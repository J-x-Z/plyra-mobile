# SPDX-License-Identifier: GPL-3.0-only
extends Node
## Tree-owned retirement outlives a removed Shell. No frame waits for a live Thread.
const Owner = preload("res://scripts/shared/envelope_worker_owner.gd")
const MAX_QUIT_FRAMES := 240
const MAX_QUIT_MS := 3000
signal quit_refused()
var owners: Array[RefCounted] = []
var quitting := false
var quit_started_ms := 0
var quit_frames := 0
var last_refusal := ""
var previous_auto_accept := true

func _ready() -> void:
    process_mode = Node.PROCESS_MODE_ALWAYS
    previous_auto_accept = get_tree().auto_accept_quit
    get_tree().auto_accept_quit = false
    get_tree().root.close_requested.connect(request_quit)

func adopt(owner: RefCounted) -> bool:
    if owner == null or owner.get_script() != Owner: return false
    if not owners.has(owner): owners.append(owner)
    return true

func poll_retirement() -> void:
    for owner in owners.duplicate():
        owner.poll(32)
        if owner.drained(): owners.erase(owner)

func has_live_owners() -> bool:
    for owner in owners:
        if not owner.drained(): return true
    return false

func request_quit() -> bool:
    if quitting: return false
    quitting = true; quit_frames = 0; quit_started_ms = Time.get_ticks_msec(); last_refusal = ""
    # A close request also arrives through the host window manager. Leave
    # all owners and input leases intact while another application needs to
    # save. A forced engine shutdown is outside this cooperative path.
    for shell in get_tree().get_nodes_in_group("plyra_mobile_shells"):
        if shell.has_method("can_end_desktop") and not shell.can_end_desktop():
            quitting=false; last_refusal="apps_running"
            quit_refused.emit()
            return false
    var prepared := true
    for shell in get_tree().get_nodes_in_group("plyra_mobile_shells"):
        if shell.has_method("prepare_chat_quit"):
            var saved: Variant = shell.prepare_chat_quit()
            if not saved is bool or not saved: prepared = false
    for owner in owners: owner.stop("quit")
    if not prepared:
        quitting = false; last_refusal = "save_failed"
        quit_refused.emit(); return false
    # Completion happens on a later frame after retirement has been drained.
    return true

func _process(_delta: float) -> void:
    poll_retirement()
    if not quitting: return
    quit_frames += 1
    if not has_live_owners():
        get_tree().quit(); return
    if quit_frames >= MAX_QUIT_FRAMES or Time.get_ticks_msec() - quit_started_ms >= MAX_QUIT_MS:
        quitting = false; last_refusal = "worker_live"
        quit_refused.emit()

func snapshot() -> Dictionary:
    return {"owners":owners.size(),"live":has_live_owners(),"quitting":quitting,"frames":quit_frames,"last_refusal":last_refusal}

func _exit_tree() -> void:
    for owner in owners: owner.stop("engine_shutdown")
    # A forced engine teardown is outside cooperative retirement; never block
    # it with wait_to_finish on a still-live thread.
    if get_tree() != null: get_tree().auto_accept_quit = previous_auto_accept
