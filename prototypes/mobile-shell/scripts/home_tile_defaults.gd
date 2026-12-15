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

static func hidden(entries: Array,preferences: Dictionary) -> Array:
    var excluded: Array=preferences.get("home_unpinned",[]).duplicate()
    var saved: Dictionary=preferences.get("home_tile_positions",{})
    var sizes: Dictionary=preferences.get("home_tile_sizes",{})
    # An explicit map from an older build is the user's arrangement. Keep
    # additions in its app library until pinned, including on the next save.
    if preferences.has("home_tile_positions"):
        for key in NEW_UTILITIES:
            if not saved.has(key) and not excluded.has(key):excluded.append(key)
    var remaining:=0 if preferences.has("home_tile_positions") else INITIAL_DESKTOP_APPS
    for entry in entries:
        if entry.get("backend_id","")!="linux-desktop": continue
        var key: String=entry.key
        if saved.has(key) or sizes.has(key) or excluded.has(key): continue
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
    return result
