# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Tracks native editor focus and composition without duplicating its text.
## No text, preedit, selected text or key values appear in debug_snapshot().
var epoch := 0
var field_id := ""
var focused := false
var sensitive := false
var multiline := false
var composing := false
var keyboard_visible := false
var keyboard_rect := Rect2()
var editor: Control = null
var editor_bound := false

func begin(id: String, control: Control = null, is_sensitive: bool = false, is_multiline: bool = false) -> int:
    if focused and field_id == id and editor == control and sensitive == is_sensitive and multiline == is_multiline:
        return epoch
    end("field_changed")
    epoch += 1
    field_id = id
    focused = not id.is_empty()
    sensitive = is_sensitive
    multiline = is_multiline
    editor = control
    editor_bound = control != null
    if is_instance_valid(editor) and focused:
        if not editor.has_focus(): editor.grab_focus()
        if editor is LineEdit:
            editor.secret = sensitive
    return epoch

func sync_from_editor() -> void:
    if editor_bound and not is_instance_valid(editor):
        end("editor_removed")
        return
    if not is_instance_valid(editor):
        return
    composing = bool(editor.has_ime_text()) if editor.has_method("has_ime_text") else false

func set_composing(active: bool, expected_epoch: int = -1) -> bool:
    if not focused or (expected_epoch >= 0 and expected_epoch != epoch):
        return false
    composing = active
    return true

func set_keyboard(visible: bool, occlusion: Rect2 = Rect2()) -> void:
    keyboard_visible = visible
    keyboard_rect = occlusion if visible else Rect2()

func can_submit(expected_epoch: int = -1) -> bool:
    # The caller snapshots composition before native GUI event handling.
    # Resyncing inside text_submitted would mistake the same Enter that just
    # committed an IME candidate for a second, intentional submission.
    return focused and not composing and (not editor_bound or is_instance_valid(editor)) and (expected_epoch < 0 or expected_epoch == epoch)

func consume_back() -> String:
    sync_from_editor()
    if composing:
        cancel_composition()
        return "composition_canceled"
    if keyboard_visible:
        if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD): DisplayServer.virtual_keyboard_hide()
        set_keyboard(false)
        return "keyboard_hidden"
    if focused:
        end("editing_finished")
        return "editing_finished"
    return "unhandled"

func cancel_composition() -> void:
    if is_instance_valid(editor) and editor.has_method("cancel_ime"):
        editor.cancel_ime()
    composing = false

func end(_reason: String = "ended") -> void:
    cancel_composition()
    if keyboard_visible:
        if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD): DisplayServer.virtual_keyboard_hide()
    if is_instance_valid(editor) and editor.has_focus():
        editor.release_focus()
    editor = null
    editor_bound = false
    focused = false
    field_id = ""
    sensitive = false
    multiline = false
    keyboard_visible = false
    keyboard_rect = Rect2()
    # Invalidates callbacks even when the next field has the same identifier.
    epoch += 1

func accepts(expected_epoch: int) -> bool:
    return focused and expected_epoch == epoch

func blocks_world_input() -> bool:
    return focused

func debug_snapshot() -> Dictionary:
    return {
        "epoch": epoch, "focused": focused, "sensitive": sensitive,
        "multiline": multiline, "composing": composing,
        "keyboard_visible": keyboard_visible,
    }
