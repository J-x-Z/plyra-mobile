# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Standalone Shell-only ownership of Godot's dirty-gated drawing mode.
## Processing, timers, services and input keep running. This is not a Host FPS
## acknowledgment, a display suppression API, or a measured power saving.
const LEASE := &"plyra_idle_render_scheduler"
var _shell: WeakRef
var _root: WeakRef
var _owned := false
var _previous := false
var _applied := false
var _contested := false

func bind(shell: Node) -> void:
    release()
    _shell = weakref(shell)
    _contested = false

func _eligible() -> bool:
    if _shell == null or Engine.is_editor_hint(): return false
    var shell: Node = _shell.get_ref()
    if not is_instance_valid(shell) or not shell.is_inside_tree() or shell.is_queued_for_deletion(): return false
    var tree := shell.get_tree()
    # Embedded previews and other windows must retain their owner's scheduling.
    return shell.get_viewport() == tree.root and tree.get_nodes_in_group("plyra_mobile_shells").size() == 1 and DisplayServer.get_window_list().size() <= 1

func update(budget: Dictionary) -> void:
    if _contested: return
    var lease_ours := true
    if _owned:
        var window: Window = _root.get_ref() if _root != null else null
        var lease: Variant = window.get_meta(LEASE) if is_instance_valid(window) and window.has_meta(LEASE) else null
        lease_ours = lease is WeakRef and lease.get_ref() == self
    if _owned and (not lease_ours or OS.low_processor_usage_mode != _applied):
        # Another owner has changed the process-global switch. Do not overwrite
        # its value or silently acquire it again on the next process frame.
        _contested = true
        _release_lease()
        return
    if not _eligible():
        _release_lease()
        return
    if not _owned:
        var shell: Node = _shell.get_ref()
        var window := shell.get_tree().root
        var existing: Variant = window.get_meta(LEASE) if window.has_meta(LEASE) else null
        if existing is WeakRef and existing.get_ref() != null and existing.get_ref() != self: return
        if existing != null and not existing is WeakRef: return
        _root = weakref(window)
        window.set_meta(LEASE, weakref(self))
        _previous = OS.low_processor_usage_mode
        _applied = _previous
        _owned = true
    # Preserve an existing user/embedding policy. Never alter max_fps, VSync or
    # the engine's idle sleep interval. Shell applies activity before drawing,
    # outside the native event handler on Wayland (see Shell._ready).
    var idle: bool = budget.get("state", "foreground_active") in ["foreground_idle", "background", "display_off"]
    var desired := _previous or idle
    if desired != _applied:
        OS.low_processor_usage_mode = desired
        _applied = desired

func _release_lease() -> void:
    if not _owned: return
    var window: Window = _root.get_ref() if _root != null else null
    if is_instance_valid(window):
        var existing: Variant = window.get_meta(LEASE) if window.has_meta(LEASE) else null
        if existing is WeakRef and existing.get_ref() == self:
            if OS.low_processor_usage_mode == _applied:
                OS.low_processor_usage_mode = _previous
            window.remove_meta(LEASE)
    _owned = false
    _root = null

func release() -> void:
    _release_lease()
    _shell = null
