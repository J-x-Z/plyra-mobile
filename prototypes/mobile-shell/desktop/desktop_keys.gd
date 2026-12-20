# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## A bare left/right Super is a release gesture. A chord, including one we
## don't implement, permanently disarms that press. F12 is opt-in for nested use.
const NORMAL := {
    KEY_T:"terminal", KEY_D:"search", KEY_SPACE:"search", KEY_Q:"close",
    KEY_TAB:"overview", KEY_O:"overview", KEY_LEFT:"left", KEY_RIGHT:"right",
    KEY_UP:"up", KEY_DOWN:"down", KEY_R:"preset", KEY_F:"maximize",
    KEY_MINUS:"narrow", KEY_EQUAL:"widen", KEY_V:"float",
}
const SHIFT := {
    KEY_E:"quit", KEY_F:"fullscreen", KEY_LEFT:"move_left", KEY_RIGHT:"move_right",
    KEY_UP:"move_up", KEY_DOWN:"move_down",
}
const REPEAT := [KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN,KEY_MINUS,KEY_EQUAL]
const HANDLED := "consumed"
var fallback := false
var _modifiers := {}
var _delivered := {}
var _held := {}
var _candidate := false

func reset() -> void:
    _candidate = false
    _modifiers.clear()
    _held.clear()
    _delivered.clear()

func used() -> void:
    _candidate = false

func active() -> bool:
    return not _modifiers.is_empty()

func feed(event:InputEvent) -> String:
    if event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventPanGesture or event is InputEventMagnifyGesture:
        used()
        return ""
    if not event is InputEventKey: return ""
    var code:int = event.physical_keycode if event.physical_keycode else event.keycode
    var token := Vector3i(event.device, code, event.location)
    var other:bool = event.ctrl_pressed or event.alt_pressed
    if code == KEY_META or (fallback and code == KEY_F12):
        if event.pressed:
            if not event.echo and not _modifiers.has(token):
                _candidate = not active() and _held.is_empty() and not other and not event.shift_pressed
                _modifiers[token] = true
            return HANDLED
        var alone:bool = _modifiers.erase(token) and _candidate and not active() and not other and not event.shift_pressed
        used()
        return "start" if alone else HANDLED
    if not event.pressed:
        _held.erase(token)
        return HANDLED if _delivered.erase(token) else ""
    used()
    if event.echo or _held.has(token):
        if not _delivered.has(token): return ""
        if not active() or other or code not in REPEAT: return HANDLED
        return _delivered[token] if _delivered[token] == (SHIFT if event.shift_pressed else NORMAL).get(code) else HANDLED
    _held[token] = true
    if not (active() or event.meta_pressed) or other: return ""
    var action:String = (SHIFT if event.shift_pressed else NORMAL).get(code,"")
    if not action.is_empty(): _delivered[token] = action
    return action

# FVPROV1 2700 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI4ODQzOWFlZmI1MmFlYzM0ZDhmNTJhY2ZkNzM2NGMyZDhhNjg2MTEzZjNlMTAzYmRkN2QxZWIyNmQ0YjAxOTFhIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9kZXNrdG9wL2Rlc2t0b3Bfa2V5cy5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6ImY5ZjZiZmUxNjRiMmRhYjVhMWJlNjA1YWIyODFiMTlmNWI1MGM4Y2VjOTRkZWQ4Y2YwZGVmZjE4MDFiZDRkMzkwOGZmYTA1NThiOGQxZTg0NzcwYTNkYzhhN2ZiZmM3YzI1N2NlZWYwYjNmYzQ1MmY0OTAxODBjNmJmYTBjMzBlIn1dfV0= FVPROV1-END
