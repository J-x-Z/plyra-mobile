# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Vertical-first packing. Small, medium and wide faces use 1×1, 2×2 and 4×2 cells.
## Grid dimensions never grant launch authority; identity remains in Registry.
const MAX_ROWS:=10
const MAX_TILES:=Preferences.MAX_HOME_TILE_POSITIONS
const MIN_CELL_DP:=48.0
const CELL_GAP_DP:=0.0
# Adjacent cube faces touch: one small cube is exactly half of SIDE=1.55.
const PITCH:=0.775
const WORLD_MARGIN:=0.0
const Contract=preload("res://scripts/platform/application_contract.gd")
const Preferences=preload("res://scripts/storage/preferences_codec.gd")
var rows:=10
var slots: Array[Dictionary]=[]
var columns:=0
var total_world_width:=0.0
var world_height:=10.6
var _entries: Array[Dictionary]=[]
var _available:=Rect2()
var _dp_scale:=1.0
var _saved_positions: Dictionary={}
var _configured:=false
var _fallback:=false
var _fallback_reason:=""
var _row_capacity:=10
var _preferred_rows:=0

func configure(entries: Array,available: Rect2,dp_scale: float=1.0,positions: Variant={},allow_fallback: bool=false,preferred_rows: int=0) -> bool:
    if entries.size()>MAX_TILES or not available.has_area() or not available.position.is_finite() or not available.size.is_finite() or not available.end.is_finite() or not is_finite(dp_scale) or dp_scale<=0: return false
    if not Preferences.home_positions(positions): return false
    var row_ratio:=available.size.y/(MIN_CELL_DP+CELL_GAP_DP)/dp_scale
    if not is_finite(row_ratio): return false
    # Bound before conversion; a valid but very large ratio is still ten rows.
    var capacity:=int(floor(clampf(row_ratio,2.0,float(MAX_ROWS))))
    if preferred_rows>0: capacity=mini(capacity,clampi(preferred_rows,2,MAX_ROWS))
    var vertical_demand:=0
    var known: Dictionary={}
    var normalized: Array[Dictionary]=[]
    var keys: Dictionary={}
    var saved_extent:=0
    for entry in entries:
        if not entry is Dictionary or not entry.get("key") is String or entry.key.is_empty() or keys.has(entry.key): return false
        if not Contract.integer(entry.get("span",2),1,4) or entry.get("span",2)==3: return false
        var span:=int(entry.get("span",2))
        keys[entry.key]=true
        normalized.append({"key":entry.key,"span":span})
        vertical_demand+=mini(2,span)
        if positions.has(entry.key):
            var point: Dictionary=positions[entry.key]
            known[entry.key]={"column":int(point.column),"row":int(point.row),"span":span}
            saved_extent=maxi(saved_extent,int(point.row)+mini(2,span))
    # Custom blank rows are real layout demand. Unknown saved identities create
    # neither a tile nor extra display extent and never gain Registry authority.
    var baseline:=capacity if preferred_rows>0 else mini(capacity,maxi(2,vertical_demand))
    var next_rows:=mini(capacity,maxi(baseline,saved_extent))
    var reason:=_anchor_reason(known,next_rows)
    if not reason.is_empty() and not allow_fallback: return false
    var anchors: Dictionary=known if reason.is_empty() else {}
    if not reason.is_empty(): next_rows=baseline
    var result:=_pack(normalized,next_rows,anchors)
    if not result.ok:
        if not allow_fallback: return false
        reason="packing_limit";next_rows=baseline
        result=_pack(normalized,next_rows,{})
        if not result.ok: return false
    var packed: Array[Dictionary]=result.slots
    _contact_masks(packed,next_rows)
    # Commit once. Malformed anchors or a strict incompatible layout leave all
    # prior geometry, saved data and proposal context unchanged.
    rows=next_rows;slots=packed;columns=result.columns
    total_world_width=float(columns)*PITCH+WORLD_MARGIN*2
    world_height=float(rows)*PITCH+WORLD_MARGIN*2
    _entries=normalized;_available=available;_dp_scale=dp_scale
    _saved_positions=positions.duplicate(true)
    _fallback=not reason.is_empty();_fallback_reason=reason
    _row_capacity=capacity;_preferred_rows=preferred_rows;_configured=true
    return true

func _anchor_reason(anchors: Dictionary,next_rows: int) -> String:
    var occupied: Dictionary={}
    for key in anchors:
        var item: Dictionary=anchors[key]
        if item.row+mini(item.span,2)>next_rows: return "outside_rows"
        if not _empty(occupied,item.column,item.row,item.span): return "overlap"
        _occupy(occupied,item.column,item.row,item.span)
    return ""

func _pack(entries: Array[Dictionary],next_rows: int,anchors: Dictionary) -> Dictionary:
    var occupied: Dictionary={}
    var packed: Array[Dictionary]=[]
    var next_columns:=0
    for key in anchors:
        var item: Dictionary=anchors[key]
        _occupy(occupied,item.column,item.row,item.span)
    for entry in entries:
        var span: int=entry.span
        var height:=mini(2,span)
        var col:=0;var row:=0
        if anchors.has(entry.key):
            col=anchors[entry.key].column;row=anchors[entry.key].row
        else:
            var placed:=false
            while col<=Preferences.MAX_HOME_COLUMN and not placed:
                for y in range(next_rows-height+1):
                    if _empty(occupied,col,y,span):
                        row=y;placed=true;break
                if not placed: col+=1
            if not placed: return {"ok":false,"slots":[],"columns":0}
            _occupy(occupied,col,row,span)
        packed.append({"key":entry.key,"column":col,"row":row,"span":span,"height":height,"scale":float(height)*.5,"center":Vector2((col+float(span)*.5)*PITCH,WORLD_MARGIN+(next_rows-row-float(height)*.5)*PITCH)})
        next_columns=maxi(next_columns,col+span)
    return {"ok":true,"slots":packed,"columns":next_columns}

func _empty(occupied: Dictionary,column: int,row: int,span: int) -> bool:
    for x in range(column,column+span):
        for y in range(row,row+mini(span,2)):
            if occupied.has(Vector2i(x,y)): return false
    return true

func _occupy(occupied: Dictionary,column: int,row: int,span: int) -> void:
    for x in range(column,column+span):
        for y in range(row,row+mini(span,2)): occupied[Vector2i(x,y)]=true

func _contact_masks(packed: Array[Dictionary],next_rows: int) -> void:
    # The floor is also a support surface. A partially shared side is flattened
    # over its whole edge; this keeps sixteen reusable glass meshes bounded.
    for item in packed: item["contact_mask"]=4 if item.row+item.height==next_rows else 0
    for index in range(packed.size()):
        var a: Dictionary=packed[index]
        for other in range(index+1,packed.size()):
            var b: Dictionary=packed[other]
            var overlap_x: bool=maxi(a.column,b.column)<mini(a.column+a.span,b.column+b.span)
            var overlap_y: bool=maxi(a.row,b.row)<mini(a.row+a.height,b.row+b.height)
            if overlap_x and a.row+a.height==b.row: a.contact_mask|=4;b.contact_mask|=8
            if overlap_x and b.row+b.height==a.row: a.contact_mask|=8;b.contact_mask|=4
            if overlap_y and a.column+a.span==b.column: a.contact_mask|=2;b.contact_mask|=1
            if overlap_y and b.column+b.span==a.column: a.contact_mask|=1;b.contact_mask|=2

func propose_move(key: Variant,column: Variant,row: Variant,displace: bool=false) -> Dictionary:
    if not _configured: return _proposal_failure("unconfigured")
    if not key is String or not Preferences.canonical_application_key(key): return _proposal_failure("invalid_key")
    if not Preferences._home_coordinate(column,Preferences.MAX_HOME_COLUMN) or not Preferences._home_coordinate(row,Preferences.MAX_HOME_ROW): return _proposal_failure("invalid_coordinate")
    var found:=false
    var next: Dictionary=_saved_positions.duplicate(true)
    # Freeze every displayed anchor so a real empty cell stays empty after save.
    # Preserve unavailable identities as inert data rather than deleting them.
    for item in slots:
        if item.key==key: found=true
        next[item.key]={"column":item.column,"row":item.row}
    if not found: return _proposal_failure("unknown_key")
    next[key]={"column":int(column),"row":int(row)}
    if not Preferences.home_positions(next): return _proposal_failure("position_limit_or_key")
    var preview: RefCounted=get_script().new()
    if displace:
        # Occupied cells move as a group when possible. For mixed spans, freeze
        # the unaffected tiles, then repack only the displaced entries.
        var dragged: Dictionary={}
        for item in slots:
            if item.key==key: dragged=item;break
        var target:=Rect2i(int(column),int(row),dragged.span,dragged.height)
        var origin:=Rect2i(dragged.column,dragged.row,dragged.span,dragged.height)
        for item in slots:
            if item.key==key: continue
            var footprint:=Rect2i(item.column,item.row,item.span,item.height)
            if target.intersects(footprint):
                if target.encloses(footprint) and not target.intersects(origin):
                    var dest:=origin.position+footprint.position-target.position
                    next[item.key]={"column":dest.x,"row":dest.y}
                else: next.erase(item.key)
    if not preview.configure(_entries,_available,_dp_scale,next,false,_preferred_rows):
        var anchors: Dictionary={}
        for entry in _entries:
            if not next.has(entry.key):continue
            anchors[entry.key]={"column":next[entry.key].column,"row":next[entry.key].row,"span":entry.span}
        var reason:=_anchor_reason(anchors,_row_capacity)
        return _proposal_failure(reason if not reason.is_empty() else "packing_limit")
    if displace:
        for item in preview.slots: next[item.key]={"column":item.column,"row":item.row}
        if not Preferences.home_positions(next): return _proposal_failure("position_limit_or_key")
    return {"ok":true,"positions":next.duplicate(true),"snapshot":preview.snapshot(),"reason":""}

func _proposal_failure(reason: String) -> Dictionary:
    return {"ok":false,"positions":{},"snapshot":{},"reason":reason}
func max_offset(visible_world_width: float) -> float:
    if not is_finite(visible_world_width) or visible_world_width<=0: return 0.0
    return maxf(0,total_world_width-visible_world_width)
func snapshot() -> Dictionary:
    return {"rows":rows,"columns":columns,"slots":slots.duplicate(true),"world_height":world_height,"world_width":total_world_width,"saved_positions":_saved_positions.duplicate(true),"positions_fallback":_fallback,"fallback_reason":_fallback_reason,"row_capacity":_row_capacity}

# FVPROV1 10474 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJhYWE1MjRlN2FlNzZlNjdmNDhjYjU2YjdjNzBkYzVmZDkzOGMzMDE3M2U4NDEwYzExODdmOTI5ZDdlMWVjYjQzIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL2hvbWVfZ3JpZC5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6ImY1NjFlNTk1ZGVjOTI0NjQxNTJlYTMwZTEwMDZhMTkyMjNjYTBjYzY4MGYwNzE0MDVlMzBjY2UzMGI0YzRlNTZhNGQwOTYwZmQyY2M4YWNmOTZkMTQwNGMwZGE4ZmM4MDZmZWExMTMwMTAzYjI3NGQ0NTcwZjJjYmI1MTU5OTA4In1dfV0= FVPROV1-END
