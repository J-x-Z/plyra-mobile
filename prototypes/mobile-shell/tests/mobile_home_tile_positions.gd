# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
const Grid=preload("res://scripts/home_grid.gd")
const Codec=preload("res://scripts/storage/preferences_codec.gd")
var checks:=0
var failures:Array[String]=[]
const AREA:=Rect2(0,0,432,480)

func _initialize()->void:run.call_deferred()
func check(ok:bool,label:String)->void:
    checks+=1
    if not ok:failures.append(label)
func pair(span:int=1)->Array:
    return [{"key":"builtin:notes","span":span},{"key":"builtin:chat","span":span}]
func slot(snapshot:Dictionary,key:String)->Dictionary:
    for item:Dictionary in snapshot.slots:
        if item.key==key:return item
    return {}
func safe(snapshot:Dictionary)->bool:
    var cells:Dictionary={}
    for item:Dictionary in snapshot.slots:
        if item.column<0 or item.column>Codec.MAX_HOME_COLUMN or item.row<0 or item.row+item.span>snapshot.rows or not item.center.is_finite():return false
        for x in range(item.column,item.column+item.span):
            for y in range(item.row,item.row+item.span):
                var cell:=Vector2i(x,y)
                if cells.has(cell):return false
                cells[cell]=true
    return true
func refused(result:Dictionary)->bool:
    return not result.ok and result.document.is_empty() and result.text.is_empty() and result.preferences==Codec.defaults()

func run()->void:
    var fresh:=Codec.default_document()
    check(fresh.preferences.size()==12 and fresh.preferences.display_size==100 and not fresh.preferences.has("home_tile_positions"),"positions remain optional and do not change defaults")
    var points:Dictionary={"builtin:notes":{"column":4,"row":8},"external:b:absent":{"column":287,"row":9}}
    var saved:=Codec.update_known(fresh,{"home_tile_positions":points})
    check(saved.ok and saved.preferences.home_tile_positions==points and not fresh.preferences.has("home_tile_positions"),"canonical bounded position update is independent")
    check(saved.ok and Codec.update_known(saved.document,saved.preferences).ok,"returned complete known snapshot supports optional positions")
    var json_points:=Codec.decode('{"version":1,"preferences":{"home_tile_positions":{"builtin:notes":{"column":4.0,"row":8.0}}}}')
    check(json_points.ok and json_points.preferences.home_tile_positions["builtin:notes"].column==4 and json_points.preferences.home_tile_positions["builtin:notes"].row==8,"integral JSON floats accepted as grid coordinates")
    var all_known:=Codec.defaults();all_known["home_tile_sizes"]={"builtin:notes":1};all_known["home_tile_positions"]={"builtin:notes":{"column":4,"row":8}}
    check(Codec.update_known(fresh,all_known).ok,"twelve defaults plus both optional home maps fit known-update count")
    for bad:Variant in [null,[],true,{"notes":{"column":0,"row":0}},{"builtin:unknown":{"column":0,"row":0}},{3:{"column":0,"row":0}},{"builtin:notes":{}},{"builtin:notes":{"column":0,"row":0,"span":1}},{"builtin:notes":{"col":0,"row":0}},{"builtin:notes":true},{"builtin:notes":{StringName("column"):0,"row":0}}]:
        check(refused(Codec.update_known(fresh,{"home_tile_positions":bad})),"position shape/key invalid update atomic "+str(checks))
    for bad:Variant in [true,false,"0",-1,Codec.MAX_HOME_COLUMN+1,.5,INF,NAN,null,{},[]]:
        check(refused(Codec.update_known(fresh,{"home_tile_positions":{"builtin:notes":{"column":bad,"row":0}}})),"column type/range rejects "+str(checks))
    for bad:Variant in [true,"0",-1,10,.5,INF,NAN]:
        check(refused(Codec.update_known(fresh,{"home_tile_positions":{"builtin:notes":{"column":0,"row":bad}}})),"row type/range rejects "+str(checks))
    var many:Dictionary={}
    for index in range(Codec.MAX_HOME_TILE_POSITIONS):many["external:b:a%d"%index]={"column":index,"row":0}
    check(Codec.update_known(fresh,{"home_tile_positions":many}).ok,"80 short canonical anchors fit unchanged wire and node budgets")
    many["external:b:overflow"]={"column":0,"row":0}
    check(refused(Codec.update_known(fresh,{"home_tile_positions":many})),"81 anchors refuse entire update")
    var prior:=Codec.decode('{"version":1,"preferences":{"future":{"label":"fixture","decimal":0.12345678901234567}},"extension":{"enabled":false}}')
    var changed:=Codec.update_known(prior.document,{"home_tile_positions":points})
    check(changed.ok and changed.document.preferences.future==prior.document.preferences.future and changed.document.extension==prior.document.extension and not prior.document.preferences.has("home_tile_positions"),"positions preserve unknown extensions and input document")
    if changed.ok:
        var again:=Codec.decode(changed.text)
        check(again.ok and PackedFloat64Array([again.document.preferences.future.decimal]).to_byte_array()==PackedFloat64Array([prior.document.preferences.future.decimal]).to_byte_array(),"position save retains fractional metadata bits")

    var grid:=Grid.new()
    var large:Array=[]
    for index in range(12):large.append({"key":"external:b:a%d"%index,"span":2})
    check(grid.configure(large,AREA) and grid.rows==10 and grid.slots[0].column==0 and grid.slots[4].row==8 and grid.slots[5].column==2 and grid.slots[5].row==0,"default vertical-first packing remains unchanged")
    var small:Array=[]
    for index in range(6):small.append({"key":"external:b:a%d"%index,"span":1})
    check(grid.configure(small,AREA) and grid.rows==6 and grid.slots[5].column==0 and grid.slots[5].row==5,"default small tiles fill column zero without extra rows")
    check(grid.configure(pair(),AREA,1.0,points) and grid.rows==9 and grid.columns==5 and slot(grid.snapshot(),"builtin:notes").row==8 and safe(grid.snapshot()),"known custom extent expands rows within capacity and preserves empty cells")
    check(grid.slots.size()==2 and grid.snapshot().saved_positions==points and not grid.snapshot().positions_fallback,"unavailable saved identity stays inert and creates no ghost tile")
    var frozen:=grid.snapshot()
    var overlap:Dictionary={"builtin:notes":{"column":0,"row":0},"builtin:chat":{"column":0,"row":0}}
    check(not grid.configure(pair(),AREA,1.0,overlap) and grid.snapshot()==frozen,"strict overlap configure atomically preserves previous state")
    check(not grid.configure(pair(),AREA,1.0,{"builtin:notes":{"column":true,"row":0}},true) and grid.snapshot()==frozen,"fallback cannot repair malformed position input")
    check(not grid.configure(pair(),Rect2(),1.0,points,true) and grid.snapshot()==frozen,"invalid area atomically preserves proposal context")
    check(not grid.configure(pair(),AREA,NAN,points,true) and grid.snapshot()==frozen,"invalid density remains atomic")
    check(not grid.configure(pair(),Rect2(0,0,844,144),1.0,points) and grid.snapshot()==frozen,"short viewport strict refusal does not overwrite saved positions")
    check(grid.configure(pair(),Rect2(0,0,844,144),1.0,points,true) and grid.rows==2 and grid.snapshot().positions_fallback and grid.snapshot().fallback_reason=="outside_rows" and grid.snapshot().saved_positions==points and safe(grid.snapshot()),"explicit short-screen fallback preserves saved anchors")
    check(grid.configure(pair(),AREA,1.0,points,true) and grid.rows==9 and not grid.snapshot().positions_fallback and slot(grid.snapshot(),"builtin:notes").row==8,"portrait restoration reapplies original saved position")
    var adjacent:Dictionary={"builtin:notes":{"column":0,"row":0},"builtin:chat":{"column":1,"row":0}}
    check(grid.configure(pair(),AREA,1.0,adjacent) and slot(grid.snapshot(),"builtin:notes").contact_mask==2 and slot(grid.snapshot(),"builtin:chat").contact_mask==1,"logical shared X edges retain contact mask semantics before renderer mirror")
    frozen=grid.snapshot()
    var larger:Array=[{"key":"builtin:notes","span":2},{"key":"builtin:chat","span":1}]
    check(not grid.configure(larger,AREA,1.0,adjacent) and grid.snapshot()==frozen,"span change causing overlap strictly refuses")
    check(grid.configure(larger,AREA,1.0,adjacent,true) and grid.snapshot().positions_fallback and grid.snapshot().fallback_reason=="overlap" and grid.snapshot().saved_positions==adjacent and safe(grid.snapshot()),"span-change fallback safely repacks without changing saved metadata")
    check(grid.configure(pair(2),AREA,1.0,{"builtin:notes":{"column":287,"row":8}}) and grid.columns==289 and safe(grid.snapshot()),"large last start column may extend to bounded column139")
    frozen=grid.snapshot()
    check(not grid.configure(pair(2),AREA,1.0,{"builtin:notes":{"column":287,"row":9}}) and grid.snapshot()==frozen,"span cannot extend beyond ten rows")
    check(grid.configure(pair(),AREA),"proposal begins with actual configured slots")
    frozen=grid.snapshot()
    var proposal:=grid.propose_move("builtin:notes",4,6)
    check(proposal.ok and proposal.reason=="" and proposal.positions.size()==2 and proposal.snapshot.rows==7 and proposal.snapshot.slots.size()==2 and safe(proposal.snapshot) and grid.snapshot()==frozen,"valid move is a nonmutating complete-anchor proposal")
    if proposal.ok:
        var accepted:=Codec.update_known(fresh,{"home_tile_positions":proposal.positions})
        check(accepted.ok and grid.snapshot()==frozen,"data save preparation leaves display state unchanged")
        check(grid.configure(pair(),AREA,1.0,proposal.positions) and grid.snapshot()==proposal.snapshot,"apply after hypothetical CAS uses exact proposed snapshot")
    var detached:=grid.snapshot()
    detached.saved_positions["builtin:notes"].column=99
    detached.slots[0].column=99
    check(slot(grid.snapshot(),"builtin:notes").column==4 and grid.snapshot().saved_positions["builtin:notes"].column==4,"snapshot nested dictionaries do not alias model")
    frozen=grid.snapshot()
    var occupied:=grid.propose_move("builtin:notes",0,1)
    check(not occupied.ok and occupied.reason=="overlap" and occupied.positions.is_empty() and occupied.snapshot.is_empty() and grid.snapshot()==frozen,"occupied drop refusal cannot move either tile")
    for bad:Variant in [true,"2",-1,Codec.MAX_HOME_COLUMN+1,.5,INF,NAN]:
        check(not grid.propose_move("builtin:notes",bad,0).ok and grid.snapshot()==frozen,"move coordinate invalid without side effect "+str(checks))
    check(not grid.propose_move("external:b:not_registered",0,0).ok and grid.snapshot()==frozen,"move cannot target an unregistered saved identity")
    check(not Grid.new().propose_move("builtin:notes",0,0).ok,"unconfigured model cannot produce a move")
    var missing:Dictionary={"external:b:absent":{"column":0,"row":0}}
    check(grid.configure(pair(),AREA,1.0,missing) and grid.propose_move("builtin:notes",4,0).positions.has("external:b:absent"),"proposal preserves unavailable saved identity data")
    var full:Array=[]
    for index in range(Codec.MAX_HOME_TILE_POSITIONS):full.append({"key":"external:b:a%d"%index,"span":1})
    check(grid.configure(full,AREA,1.0,missing),"bounded grid accepts 80 actual entries and an inert saved record")
    frozen=grid.snapshot()
    var limited:=grid.propose_move("external:b:a0",100,0)
    check(not limited.ok and limited.reason=="position_limit_or_key" and grid.snapshot()==frozen,"union anchor limit refuses instead of deleting unavailable metadata")
    print("MOBILE_HOME_TILE_POSITIONS "+JSON.stringify({"checks":checks,"failures":failures,"store_cas_executed":false,"renderer_accessed":false,"defaults_count":Codec.defaults().size()}))
    quit(0 if failures.is_empty() else 1)
