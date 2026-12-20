# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Projection only. Changing output, density or window size never saves a
## derived layout over a user's pins. Budget on a medium (2x2) footprint.
const Grid=preload("res://scripts/home_grid.gd")
const DefaultTiles=preload("res://scripts/home_tile_defaults.gd")
const Contract=preload("res://scripts/platform/application_contract.gd")

static func rows(height:float) -> int:
    return clampi(roundi(height/196.)*2,2,Grid.MAX_ROWS)

static func plan(area:Vector2,dp:float) -> Dictionary:
    var usable:=(area/maxf(.5,dp)-Vector2(20,16)).max(Vector2.ONE)
    var lines:=rows(usable.y)
    var pitch:=minf(118.,usable.y/lines)
    var columns:=maxi(4,2*floori(usable.x/(2.*pitch)))
    var builtin:=0
    for w:int in DefaultTiles.SPANS.values():builtin+=w*mini(w,2)
    # Keep a full strip ahead for Shift+wheel. Do not promote the rest
    # of the searchable index or change any user-pinned layouts.
    var budget:=clampi(floori((2*lines*columns-builtin)/4.),DefaultTiles.INITIAL_DESKTOP_APPS,Contract.MAX_CATALOG)
    return {"rows":lines,"columns":columns,"pitch":pitch,"apps":budget}

# Read down the columns. A 1 reserves a four-icon square, 2 a medium tile
# and 4 a wide face. Stagger the wide rows and the small squares between
# adjacent groups on six-, eight- and ten-row displays.
const PATTERNS := [
    [2, 4, 2, 4, 2, 1],
    [2, 2, 4, 2, 4, 2, 1, 2],
    [1, 4, 2, 4, 2, 2, 2],
]

# Arrange nearby shortcuts together. A long name is more useful on a wide
# tile. Only distinct artwork can lose its caption in a 2x2 cluster.
static func compose(tiles:Array, icons:Dictionary) -> Dictionary:
    var apps: Array = []
    var counts: Dictionary = {}
    for tile in tiles:
        if tile.app_id != "external": continue
        var key: String = tile.get_meta("app")
        var icon: Texture2D = icons.get(key)
        if icon == null: continue
        var art: int = icon.get_meta("artwork_id", icon.get_instance_id())
        counts[art] = int(counts.get(art, 0)) + 1
        # Approximate Latin vs full-width labels without shaping the catalogue
        # or blocking the first frame while fonts are warming up.
        var title: String = tile.title
        var width := title.length()
        for i in title.length():
            if title.unicode_at(i) >= 0x2e80: width += 1
        apps.append({"key":key, "art":art, "width":width, "order":apps.size()})
    var sizes := {}
    var groups := {}
    var order := []
    var offset := 0
    var band := 0
    while offset < apps.size():
        var pattern: Array = PATTERNS[band % PATTERNS.size()]
        var run := apps.slice(offset, offset + pattern.size() + 3)
        if run.size() < 4: break
        var nearby := run.duplicate()
        run.sort_custom(func(a,b): return a.width > b.width if a.width != b.width else a.order < b.order)
        var wide := 2 if run.size() >= 9 else 1
        for i in wide: sizes[run[i].key] = 4
        if run.size() >= 7:
            var small: Array = []
            for i in range(run.size()-1, wide-1, -1):
                var app: Dictionary = run[i]
                if counts[app.art] != 1 or app.order == 0: continue
                small.append(app)
                if small.size() == 4: break
            if small.size() == 4:
                small.sort_custom(func(a,b): return a.order < b.order)
                groups[small[0].key] = small.map(func(a):return a.key)
                for app in small: sizes[app.key] = 1
        # Reorder only this local group. Leave any extra labelled apps in
        # catalogue order when shared artwork precludes a complete quartet.
        var queue := {1:[], 2:[], 4:[]}
        for app in nearby:
            var span: int = sizes.get(app.key, 2)
            if span == 1 and not groups.has(app.key): continue
            queue[span].append({"key":app.key, "span":maxi(2,span)})
        for shape in pattern:
            if not queue[shape].is_empty(): order.append(queue[shape].pop_front())
        order.append_array(queue[2])
        offset += run.size()
        band += 1
    return {"sizes":sizes, "groups":groups, "order":order}

# Pack each quartet as a single medium footprint. Then give all four keys
# their own cells in the normal grid, with unmodified order and hit targets.
static func arrange(entries:Array, layout:Dictionary, usable:Rect2, dp:float, anchors:Dictionary, preferred:int) -> Dictionary:
    var blocks := []
    var index := 0
    var ordered := {}
    for item in layout.order: ordered[item.key] = true
    for entry in entries:
        if ordered.has(entry.key):
            blocks.append(layout.order[index])
            index += 1
        elif layout.sizes.get(entry.key) != 1:
            blocks.append(entry)
    var draft := Grid.new()
    if not draft.configure(blocks, usable, dp, anchors, true, preferred): return {}
    var placed := {}
    for block in draft.slots:
        if layout.groups.has(block.key):
            var group: Array = layout.groups[block.key]
            for i in 4:
                placed[group[i]] = {"column":block.column + i % 2, "row":block.row + (i >> 1)}
        else:
            placed[block.key] = {"column":block.column, "row":block.row}
    return placed

# FVPROV1 5248 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJlOGIxYTQwODllN2FhMjY0NDNmNWE5MDYyOGY3MmUzOGNkZmI2MzkwNGY0OTJiZjlmNjMyZmE2MmM4MjBkZjNkIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9kZXNrdG9wL2Rlc2t0b3BfZ3JpZC5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6IjQwYzY2MzAyZGFkMDc2NDI1ZGYxZTlkYmExYTc5NDhlNTdmOGI1ZTc5YWUxMWQ3ZmI1MjIwOTJiZjUxMTRmMDdmNTA2ZGUyZGM5YThiZWVlMmFmYTg4MmU2MThmMTczOTNiNjdlMjlkNzA2ZTcyZjI0OGQyMmE2OGQ5M2IyZDAzIn1dfV0= FVPROV1-END
