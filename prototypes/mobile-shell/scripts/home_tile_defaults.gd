# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Preserve the former small Settings footprint in position-only old layouts.
const SPANS={"builtin:notes":2,"builtin:chat":2,"builtin:settings":1,"builtin:files":2,"builtin:terminal":1,"builtin:clock":4,"builtin:photos":1,"builtin:calculator":1,"builtin:calendar":2,"builtin:converter":2,"builtin:performance":4,
    "builtin:weather":2,"builtin:phone":1,"builtin:messages":1,"builtin:contacts":1,"builtin:camera":1}
const NEW_UTILITIES:=["builtin:calendar","builtin:converter","builtin:performance","builtin:weather","builtin:phone","builtin:messages","builtin:contacts","builtin:camera"]
const START={
    "builtin:clock":{"column":0,"row":0},
    "builtin:notes":{"column":0,"row":2},"builtin:chat":{"column":2,"row":2},
    "builtin:files":{"column":0,"row":4},
    "builtin:photos":{"column":2,"row":4},"builtin:calculator":{"column":3,"row":4},
    "builtin:terminal":{"column":2,"row":5},"builtin:settings":{"column":3,"row":5},
}
const HANDSET={
    "builtin:weather":{"column":0,"row":6},
    "builtin:phone":{"column":2,"row":6},"builtin:messages":{"column":3,"row":6},
    "builtin:contacts":{"column":2,"row":7},"builtin:camera":{"column":3,"row":7},
}
# A folded orientation changes the default projection only. Never write
# this layout into a saved portrait map during resize or first render.
const LANDSCAPE={
    "builtin:clock":{"column":0,"row":0},
    "builtin:notes":{"column":4,"row":0},"builtin:chat":{"column":6,"row":0},
    "builtin:files":{"column":8,"row":0},
    "builtin:photos":{"column":10,"row":0},"builtin:calculator":{"column":11,"row":0},
    "builtin:terminal":{"column":10,"row":1},"builtin:settings":{"column":11,"row":1},
}
# One extra 4 × 6 group on a fresh portrait Home. The library is independent
# of this budget. As soon as the user saves a layout, anchors are authoritative
# and an installation cannot push their tiles around. Never persist exclusions
# inferred from a particular scan or manufacture positions for missing apps.
const INITIAL_DESKTOP_APPS:=6

static func hidden(entries: Array,preferences: Dictionary,initial_limit:int=INITIAL_DESKTOP_APPS) -> Array:
    var excluded: Array=preferences.get("home_unpinned",[]).duplicate()
    var saved: Dictionary=preferences.get("home_tile_positions",{})
    var sizes: Dictionary=preferences.get("home_tile_sizes",{})
    # An explicit map from an older build is the user's arrangement. Keep
    # additions in its app library until pinned, including on the next save.
    if preferences.has("home_tile_positions"):
        for key in NEW_UTILITIES:
            if not saved.has(key) and not excluded.has(key):excluded.append(key)
    var grouped:Dictionary={}
    for group in preferences.get("home_folders",{}).get("groups",[]):
        for member in group.members:grouped[member]=true
    for member in preferences.get("home_folders",{}).get("separate",[]):grouped[member]=true
    for member in grouped:
        if not preferences.get("home_unpinned",[]).has(member):excluded.erase(member)
    var remaining:=0 if preferences.has("home_tile_positions") else clampi(initial_limit,0,64)
    if initial_limit>INITIAL_DESKTOP_APPS and remaining>0:
        for entry in entries:
            if entry.get("backend_id","")!="linux-desktop" or excluded.has(entry.key):continue
            if grouped.has(entry.key) or sizes.has(entry.key):remaining=maxi(0,remaining-1)
    for entry in entries:
        if entry.get("backend_id","")!="linux-desktop": continue
        var key: String=entry.key
        if saved.has(key) or sizes.has(key) or excluded.has(key) or grouped.has(key):continue
        if remaining>0: remaining-=1
        else: excluded.append(key)
    return excluded


static func positions(preferences: Dictionary,landscape: bool=false,rows:int=8) -> Dictionary:
    var saved: Dictionary=preferences.get("home_tile_positions",{})
    if not saved.is_empty() or not preferences.get("home_tile_sizes",{}).is_empty(): return saved.duplicate(true)
    var result:=LANDSCAPE.duplicate(true) if landscape else START.duplicate(true)
    # A short screen starts a new column group. Never shrink six rows of
    # already-spaced targets just to accommodate another pair.
    for key in HANDSET:
        var point:Dictionary=HANDSET[key].duplicate()
        if landscape or rows<8:
            point.column+=12 if landscape else 4
            point.row-=6
        result[key]=point
    for key in preferences.get("home_unpinned",[]): result.erase(key)
    return result

static func spans(preferences: Dictionary) -> Dictionary:
    var result: Dictionary=SPANS.duplicate(true)
    var sizes: Variant=preferences.get("home_tile_sizes",{})
    var positions: Variant=preferences.get("home_tile_positions",{})
    # Settings, Files and Terminal were present before the wider Start layout.
    # Keep the implicit footprint of positions saved by earlier packages.
    if positions is Dictionary and positions.has("builtin:files"): result["builtin:files"]=1
    if sizes is Dictionary: result.merge(sizes,true)
    if positions is Dictionary and positions.has("builtin:settings") and sizes is Dictionary and not sizes.has("builtin:settings"):
        result["builtin:settings"]=1
    return result
static func sizes_for_layout_save(preferences: Dictionary,current_spans: Dictionary) -> Dictionary:
    var result: Dictionary=preferences.get("home_tile_sizes",{}).duplicate(true)
    for identity in SPANS:
        result[identity]=int(current_spans.get(identity,SPANS[identity]))
    # On the first explicit move, freeze automatic compact and wide footprints
    # alongside their anchors. Otherwise a restored 2x2 would cover its peers.
    for key in current_spans:
        if key.begins_with("external:") and current_spans[key]!=2:
            result[key]=int(current_spans[key])
    return result

# FVPROV1 5861 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJiMjA3YzFjZmFhYzVkOGI4ODA3YWU0ZDQ0NmVmMDUzNTBmOGZkODJiMjJkZjg4MzM2YWJlYWJkMDgzZTBlYTU2IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL2hvbWVfdGlsZV9kZWZhdWx0cy5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6ImM2ODRjNGZlZTEwYmFhOTI2MTgyYjliNTY5NmRlNDgxNTc1YjNmMGMzMTU4NTNhYWRmM2FhMWFjODZhYmRjNmI5MzMxZjk0NDMyNTQ0MTkzNWNjMzA4NjM4NzJiMmUyMjgzMGM5MWM4MDQyNTkwZGJmN2RhMmMyNGY5ODUzYzAxIn1dfV0= FVPROV1-END
