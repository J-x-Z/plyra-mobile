# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## A single clock for the visible portion of Start. Keep layout, hit bodies and
## accessibility bounds at rest. Only the submitted mesh and its ink move.
const SWEEP := .215
const SETTLE := .122
var _clock := 0.0
var _cards: Array[Card] = []

class Card:
    var tile: Node3D
    var button: Button
    var body: MeshInstance3D
    var delay: float
    var fall: float
    var rest: Transform3D
    var ink_origin: Vector2
    var waiting := true

    func _init(t: Node3D, b: Button, d: float) -> void:
        tile = t
        button = b
        body = t.body
        rest = body.global_transform
        ink_origin = b.global_position - b.position
        delay = d
        # The big clock has a little more travel than a quarter tile.
        fall = .121 + .009 * clampf(float(t.get_meta("home_span", 2)) - 2., -1., 2.)
        tile.set_page_alpha(0.)
        button.modulate.a = 0.

    func finish() -> void:
        if is_instance_valid(body) and body.is_inside_tree():
            RenderingServer.instance_set_transform(body.get_instance(), body.global_transform)
            tile.set_page_alpha(1.)
            tile.reflect_pointer(Vector4.ZERO)
        if is_instance_valid(button) and button.is_inside_tree():
            RenderingServer.canvas_item_set_transform(button.get_canvas_item(), button.get_transform())
            button.modulate.a = 1.

    func sample(camera: Camera3D, time: float) -> bool:
        var t := time - delay
        if t < 0.: return false
        if t >= fall + SETTLE or not is_instance_valid(body) or not is_instance_valid(button):
            finish()
            return true
        if not body.is_inside_tree() or not button.is_inside_tree():
            finish()
            return true
        var u := minf(1., t / fall)
        # Accelerate into the plane. Match the arrival velocity with a damped
        # response, then extinguish the tail exactly at the end of the beat.
        var lift := 1. - u * (.56 + .44 * u)
        var after := maxf(0., t - fall)
        var pulse := exp(-35. * after) * sin(58. * after) * (1. - smoothstep(.066, SETTLE, after))
        var height := lift - (1.44 / (58. * fall)) * pulse
        var stretch := Vector3(1. - .43 * lift + .012 * pulse, 1. - .52 * lift - .073 * pulse, 1. - .19 * lift)
        var tilt := Basis(Vector3.UP, -.30 * height) * Basis(Vector3.RIGHT, -.45 * height)
        var axes := tilt * rest.basis * Basis.from_scale(stretch)
        # Pivot on the *front* of the actual glass so wide and square tiles
        # arrive on their own seams. A positive local Y is up in the scene.
        var center := rest * Vector3(-.18 * lift, .235 * height, .5 + .34 * height)
        var pose := Transform3D(axes, center - axes.z * .5)
        RenderingServer.instance_set_transform(body.get_instance(), pose)
        # Orthographic projection of the three front corners is an exact 2D
        # transform. One parent carries the icon, caption and live back face.
        var tl := center + (axes.y - axes.x) * .5
        var at := camera.unproject_position(tl)
        var dx := (camera.unproject_position(tl + axes.x) - at) / button.size.x
        var dy := (camera.unproject_position(tl - axes.y) - at) / button.size.y
        RenderingServer.canvas_item_set_transform(button.get_canvas_item(), Transform2D(dx, dy, at - ink_origin))
        if waiting:
            var opacity := smoothstep(-.07, .49, u)
            tile.set_page_alpha(opacity)
            button.modulate.a = opacity
            waiting = opacity < 1.
        # Move the existing soft reflection with the advancing bevel. Zero W
        # leaves the geometry entirely under the physical pose above.
        var glint := .47 * sin(PI * u) + .24 * maxf(0., pulse)
        tile.reflect_pointer(Vector4(-.98 + 1.64 * u, -.90 + 1.81 * u, glint, 0.))
        return false

func active() -> bool:
    return not _cards.is_empty()

func begin(tiles: Array, buttons: Array, area: Rect2, camera: Camera3D) -> void:
    finish()
    if not area.has_area(): return
    var first := INF
    var last := -INF
    for i in mini(tiles.size(), buttons.size()):
        var b: Button = buttons[i]
        if not b.visible or not tiles[i].visible: continue
        var part := b.get_global_rect().intersection(area)
        if not part.has_area(): continue
        var d := (part.position - area.position).dot(Vector2(1., 1.2))
        first = minf(first, d)
        last = maxf(last, d)
        _cards.append(Card.new(tiles[i], b, d))
    # Ignore hidden columns, including when reopening a scrolled strip.
    var sweep := SWEEP / maxf(last - first, area.size.x * .54)
    for card in _cards:
        card.delay = (card.delay - first) * sweep
    _clock = 0.
    advance(camera, 0.)

func advance(camera: Camera3D, delta: float) -> void:
    _clock += maxf(delta, 0.)
    for i in range(_cards.size() - 1, -1, -1):
        if _cards[i].sample(camera, _clock): _cards.remove_at(i)

func finish() -> void:
    for card in _cards: card.finish()
    _cards.clear()

# FVPROV1 5072 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIwZmQ0NDdjYjFiOWI1YmJiNDE2YTk5Nzc1MTBjMGRjNzc3ZTEwMGJmYmZkMzVhNGIzYmJiMzJmZjA3Y2I4NjkwIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9kZXNrdG9wL3N0YXJ0X3dhdmUuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiI3OTZjMjg0ZGMxMzVhOWJhZjc0NTdiYzA4MjFmNTM2ZTQ2NzQ5OGJiNDYzOGVmOWY1ZWQ2OWM4YzhjOGU1ZDczM2NjNGJlMmI2YjhjZDBiNjI0YTg1NzA0MTEyOTExNDI3MDcyODRjNzNhYTQ1MjFhMjg2MGI3NTM4ZWMyMjIwMiJ9XX1d FVPROV1-END
