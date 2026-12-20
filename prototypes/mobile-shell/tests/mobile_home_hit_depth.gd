# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
## Read-only product audit: inherit real Shell projection/input methods, override
## construction/lifecycle/actions only. No app deployment or persisted user I/O.
const Tile=preload("res://scripts/glass_tile.gd")
const Router=preload("res://scripts/touch_router.gd")
const Grid=preload("res://scripts/home_grid.gd")
const Resolver=preload("res://scripts/home_hit_resolver.gd")
class ProjectionShell:
    extends "res://scripts/shell.gd"
    var audit_size:=Vector2(432,900)
    var audit_dp:=1.0
    var audit_spans: Array=[]
    var received: Array=[]
    func _ready() -> void:
        set_process(false);scene_owned=true
        display_geometry=Insets.new().update(audit_size,Transform2D.IDENTITY,Rect2(),Rect2(),{"dp_scale":audit_dp})
        session.resize(audit_size,display_geometry.content_rect)
        camera=Camera3D.new();camera.projection=Camera3D.PROJECTION_ORTHOGONAL;camera.current=true;add_child(camera)
        home_contents=Node3D.new();add_child(home_contents)
        # Exercise current input admission and GUI exclusions. Never start the
        # Linux service providers, open a user profile or launch an application.
        screen_power=ScreenPowerController.new();add_child(screen_power)
        _build_interface()
        status_bar.position=display_geometry.status_rect.position
        status_bar.size=display_geometry.status_rect.size
        home_input_history=HomeInputHistory.new();add_child(home_input_history)
        home_input_history.bind_shell(self,session)
        router=load("res://scripts/touch_router.gd").new()
        for index in audit_spans.size():
            var tile: Node3D=load("res://scripts/glass_tile.gd").new();home_contents.add_child(tile)
            var key:="fixture_"+str(index);tile.setup(key,key,index);tile.set_meta("app",key);tile.set_meta("index",index)
            tiles.append(tile);home_tile_spans[key]=audit_spans[index]
        _repack_home(session.display_area())
    func _action(action: Dictionary) -> void:received.append(action.duplicate(true))
    func _exit_tree() -> void:shutting_down=true
    func _notification(_what: int) -> void:pass
var shell: Node3D
var viewport: SubViewport
var report:={"probe":"home_physical_depth_regression_v2","checks":[],"failures":[],"cases":[],"counterexamples":[],"extreme":[],"guards":[],"headless":DisplayServer.get_name()=="headless","production_files_modified":false,"real_apps_launched":false}
var triangles: Dictionary={}
var projection_bounds: Dictionary={}
var tested_points:=0
var touch_id:=0
func _initialize() -> void:call_deferred("_run")
func check(ok: bool,label: String,details: Dictionary={}) -> void:
    var row:={"name":label,"ok":ok,"details":details};report.checks.append(row)
    if not ok:report.failures.append(row)
func _run() -> void:
    if not report.headless:
        # Some platforms deliver the previous process's FocusOut just after
        # window creation. Require stable native focus before injecting Down.
        var focused_since:=-1
        var deadline:=Time.get_ticks_msec()+3000
        while Time.get_ticks_msec()<deadline:
            await process_frame
            if not root.has_focus():focused_since=-1
            elif focused_since<0:focused_since=Time.get_ticks_msec()
            elif Time.get_ticks_msec()-focused_since>=200:break
    var layouts:={"default":[2,2,1,1],"mixed":[2,1,1,2,1,2,2,1,2,1,1,2,2,1,1,2,1,2,2,1,1,2,1,2,2,1,1,2],"small":[1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1],"large":[2,2,2,2,2,2,2,2,2,2,2,2]}
    var configurations: Array=[{"size":Vector2i(320,568),"dp":1.0},{"size":Vector2i(360,640),"dp":1.0},{"size":Vector2i(432,900),"dp":1.0},{"size":Vector2i(844,390),"dp":1.0},{"size":Vector2i(768,1024),"dp":1.0},{"size":Vector2i(320,568),"dp":2.0},{"size":Vector2i(320,568),"dp":4.0}]
    for configuration in configurations:
        for layout in layouts:
            await _create(configuration.size,configuration.dp,layouts[layout])
            var maximum: float=shell.home_grid.max_offset(shell.home_world_width)
            for fraction in [0.0,.5,1.0]:
                shell.home_offset=maximum*fraction;shell._position_tiles();shell._configure_router()
                await physics_frame;await process_frame
                _cache_meshes()
                await _audit(str(configuration.size)+"/"+str(configuration.dp)+"/"+layout+"/"+str(fraction))
            viewport.queue_free();await process_frame
    await _resolver_controls()
    _extreme()
    report["sampled_points"]=tested_points;report["passed"]=report.failures.is_empty()
    print("MOBILE_HOME_HIT_DEPTH "+JSON.stringify(report,"",false,true));quit(0 if report.passed else 1)
func _create(size: Vector2i,dp: float,spans: Array) -> void:
    viewport=SubViewport.new();viewport.size=size;viewport.own_world_3d=true;viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED;root.add_child(viewport)
    shell=ProjectionShell.new();shell.audit_size=Vector2(size);shell.audit_dp=dp;shell.audit_spans=spans;viewport.add_child(shell)
    # A freshly opened graphical test process can still be behind the
    # previous window while its input history is already ready.
    var deadline:=Time.get_ticks_msec()+2000
    while Time.get_ticks_msec()<deadline:
        await process_frame
        if root.has_focus() and shell._foreground_available() and shell.home_input_history.allows_home_pointer():break
    await physics_frame
    check(root.has_focus() and shell._foreground_available() and shell._window_ui_live() and shell.home_input_history.allows_home_pointer(),"real Home input admitted/"+str(size)+"/"+str(dp))
    check(shell.home_grid.slots.size()==spans.size(),"fixture uses real HomeGrid/"+str(size)+"/"+str(dp),{})
func _cache_meshes() -> void:
    triangles.clear();projection_bounds.clear()
    for index in shell.tiles.size():
        var tile: Node3D=shell.tiles[index];var body: MeshInstance3D=tile.body
        var list: Array=[]
        for surface in body.mesh.get_surface_count():
            var arrays: Array=body.mesh.surface_get_arrays(surface);var vertices: PackedVector3Array=arrays[Mesh.ARRAY_VERTEX];var indices: PackedInt32Array=arrays[Mesh.ARRAY_INDEX]
            var count: int=indices.size() if not indices.is_empty() else vertices.size()
            for i in range(0,count-2,3):
                var a: Vector3=body.global_transform*vertices[indices[i] if not indices.is_empty() else i]
                var b: Vector3=body.global_transform*vertices[indices[i+1] if not indices.is_empty() else i+1]
                var c: Vector3=body.global_transform*vertices[indices[i+2] if not indices.is_empty() else i+2]
                list.append([a,b,c])
        triangles[index]=list;projection_bounds[index]=shell._tile_rect(tile)
func _ray_triangle(origin: Vector3,direction: Vector3,a: Vector3,b: Vector3,c: Vector3) -> float:
    var edge1:=b-a;var edge2:=c-a;var p:=direction.cross(edge2);var determinant:=edge1.dot(p)
    if absf(determinant)<1e-8:return INF
    var inverse:=1.0/determinant;var offset:=origin-a;var u:=offset.dot(p)*inverse
    if u<-.000001 or u>1.000001:return INF
    var q:=offset.cross(edge1);var v:=direction.dot(q)*inverse
    if v<-.000001 or u+v>1.000001:return INF
    var distance:=edge2.dot(q)*inverse
    return distance if distance>=0 else INF
func _physical(at: Vector2) -> Dictionary:
    var origin: Vector3=shell.camera.project_position(at,shell.camera.near)
    var direction: Vector3=shell.camera.project_ray_normal(at)
    var best:={"id":-1,"distance":INF,"point":Vector3.ZERO,"box_id":-1}
    for index in shell.tiles.size():
        if not projection_bounds[index].has_point(at):continue
        for triangle in triangles[index]:
            var distance:=_ray_triangle(origin,direction,triangle[0],triangle[1],triangle[2])
            if distance<best.distance:best.id=index;best.distance=distance;best.point=origin+direction*distance
    var query:=PhysicsRayQueryParameters3D.create(origin,origin+direction*100,1)
    var hit: Dictionary=viewport.find_world_3d().direct_space_state.intersect_ray(query)
    if not hit.is_empty():best.box_id=int(hit.collider.get_parent().get_meta("index",-1))
    return best
func _touch(at: Vector2) -> int:
    shell.received.clear();touch_id+=1
    var event:=InputEventScreenTouch.new();event.index=touch_id;event.position=at;event.pressed=true;viewport.push_input(event,true)
    event=InputEventScreenTouch.new();event.index=touch_id;event.position=at;event.pressed=false;viewport.push_input(event,true)
    var result:=-1
    for action in shell.received:
        if action.kind=="tile_open":result=int(action.id)
    return result
func _audit(label: String) -> void:
    var overlaps:=0;var wrong:=0;var actual_touches:=0;var first: Dictionary={}
    for left in shell.tiles.size():
        var a: Rect2=shell._tile_hit_rect(shell.tiles[left])
        check(a.position.is_finite() and a.size.is_finite(),"finite front hit/"+label+"/"+str(left))
        for right in range(left+1,shell.tiles.size()):
            var overlap:=a.intersection(shell._tile_hit_rect(shell.tiles[right]))
            if overlap.size.x<.5 or overlap.size.y<.5:continue
            overlaps+=1
            for px in [.25,.5,.75]:
                for py in [.25,.5,.75]:
                    var at:=overlap.position+overlap.size*Vector2(px,py);tested_points+=1
                    var physical:=_physical(at)
                    if physical.id<0:continue
                    shell._configure_router(at)
                    var routed: Dictionary=shell.router._hit(at)
                    var selected: int=int(routed.get("id",-1)) if routed.get("role")=="tile" else -1
                    var point: Vector3=physical.point
                    var depth: float=-(shell.camera.global_transform.affine_inverse()*point).z
                    var projected: Vector3=shell.camera.project_position(at,depth)
                    check(point.is_finite() and projected.is_finite() and projected.distance_to(point)<.0001,"actual Camera3D project_position roundtrip/"+label+"/"+str(tested_points),{})
                    check(selected==physical.id,"router matches independent world mesh oracle/"+label+"/"+str(tested_points),{"expected":physical.id,"selected":selected})
                    var picked: Dictionary=shell.home_hit_resolver.pick(shell.camera,shell.tiles,at,shell.home_display_rect)
                    check(picked.physical and picked.index==physical.id and absf(picked.depth-depth)<.0002,"cached mesh helper matches world oracle depth/"+label+"/"+str(tested_points),{"picked":picked,"expected_depth":depth,"expected_id":physical.id})
                    if actual_touches==0:
                        var touch:=_touch(at);actual_touches+=1
                        check(touch==physical.id,"actual viewport ScreenTouch chooses physical cube/"+label,{"expected":physical.id,"selected":touch,"box":physical.box_id})
                    if selected!=physical.id:
                        wrong+=1
                        if first.is_empty():
                            var touch:=_touch(at);actual_touches+=1
                            first={"case":label,"point":[at.x,at.y],"overlap":[overlap.position.x,overlap.position.y,overlap.size.x,overlap.size.y],"pair":[left,right],"physical_mesh_id":physical.id,"physical_box_id":physical.box_id,"router_id":selected,"actual_viewport_touch_id":touch,"camera_depth":depth,"physical_point":[point.x,point.y,point.z],"scales":[shell.tiles[left].scale.x,shell.tiles[right].scale.x],"offset":shell.home_offset}
                            report.counterexamples.append(first)
                            check(touch==physical.id,"actual touch chooses foremost visible cube/"+label,first)
    report.cases.append({"name":label,"overlapping_pairs":overlaps,"wrong_samples":wrong,"actual_touches":actual_touches,"first":first,"rows":shell.home_grid.rows,"offset":shell.home_offset})
func _resolver_controls() -> void:
    await _create(Vector2i(320,568),4.0,[1,1,1,1,1,1,1,1])
    _cache_meshes()
    await _audit("dense full grid/320x568/4.0")
    viewport.queue_free()
    await process_frame
    # The full 4 x 2 grid above can cover every pixel of the clip. Leave
    # space beside a real face for the independent 48dp halo-only control.
    await _create(Vector2i(320,568),4.0,[1,1,1])
    _cache_meshes()
    var resolver:=Resolver.new();var rectangles: Array=[]
    for tile in shell.tiles:rectangles.append(shell._tile_hit_rect(tile))
    var physical_point:=Vector2.ZERO;var fallback_point:=Vector2.ZERO;var expected:=-1;var fallback_found:=false
    var clip: Rect2=shell.home_display_rect
    for y in range(int(clip.position.y)+1,int(clip.end.y)-1,3):
        for x in range(int(clip.position.x)+1,int(clip.end.x)-1,3):
            var point:=Vector2(x,y);var oracle:=_physical(point)
            if oracle.id>=0 and expected<0:physical_point=point;expected=oracle.id
            if oracle.id<0 and not fallback_found:
                var picked: Dictionary=resolver.pick(shell.camera,shell.tiles,point,clip,rectangles)
                if picked.index>=0 and not picked.physical:fallback_point=point;fallback_found=true
            if expected>=0 and fallback_found:break
        if expected>=0 and fallback_found:break
    check(expected>=0 and fallback_found,"controls include physical surface and halo-only point")
    if expected>=0:
        check(resolver.pick(shell.camera,shell.tiles,physical_point,clip,rectangles).index==expected,"physical surface wins overlapping 48dp halo")
        var shapes:Dictionary={}
        for tile in shell.tiles:shapes[tile.body.mesh.get_instance_id()]=true
        check(resolver.debug_snapshot().mesh_cache_entries==shapes.size(),"one cache entry per actual contact mesh")
        for i in 120:resolver.pick(shell.camera,shell.tiles,physical_point,clip,rectangles)
        check(resolver.debug_snapshot().mesh_cache_entries==shapes.size(),"120 picks reuse the same contact mesh set")
    if fallback_found:
        var picked: Dictionary=resolver.pick(shell.camera,shell.tiles,fallback_point,clip,rectangles)
        check(picked.index>=0 and not picked.physical,"fallback requires independent mesh miss")
        shell._configure_router(fallback_point)
        check(int(shell.router._hit(fallback_point).get("id",-1))==picked.index,"Root routes halo-only resolver selection")
        check(_touch(fallback_point)==picked.index,"actual ScreenTouch uses halo fallback")
    for point in [Vector2(NAN,0),Vector2(INF,1),Vector2(1e38,1e38),clip.position-Vector2.ONE]:
        var picked: Dictionary=resolver.pick(shell.camera,shell.tiles,point,clip,rectangles)
        check(picked.index==-1 and is_finite(picked.depth),"bounded point quietly refused/"+str(point))
    check(resolver.pick(shell.camera,[],physical_point,clip).index==-1,"empty tiles refused")
    check(resolver.pick(shell.camera,[42],physical_point,clip).index==-1,"non Node tile quietly refused")
    check(resolver.pick(shell.camera,shell.tiles,physical_point,clip,[Rect2()]).index==-1,"mismatched fallback count refused")
    check(resolver.pick(shell.camera,shell.tiles,physical_point,Rect2(Vector2.ZERO,Vector2(1e38,1e38))).index==-1,"finite excessive clip quietly refused")
    var hidden_tile: Node3D=shell.tiles[expected]
    hidden_tile.body.hide()
    check(resolver.pick(shell.camera,[hidden_tile],physical_point,clip,[clip]).index==-1,"hidden mesh cannot obtain physical or halo picking")
    hidden_tile.body.show()
    var mask: int=shell.camera.cull_mask;shell.camera.cull_mask=0
    check(resolver.pick(shell.camera,[hidden_tile],physical_point,clip,[clip]).index==-1,"camera-excluded mesh cannot obtain physical or halo picking")
    shell.camera.cull_mask=mask
    var transform: Transform3D=shell.tiles[0].transform;shell.tiles[0].transform=Transform3D(Basis(Vector3.ZERO,Vector3.ZERO,Vector3.ZERO),transform.origin)
    check(resolver.pick(shell.camera,shell.tiles,physical_point,clip,rectangles).index==-1,"singular foreground transform atomically refused")
    shell.tiles[0].transform=transform
    var size: float=shell.camera.size;shell.camera.size=1e38
    check(resolver.pick(shell.camera,shell.tiles,physical_point,clip,rectangles).index==-1,"finite excessive camera projection quietly refused")
    var refused_touch:=_touch(clip.get_center())
    check(refused_touch==-1,"Root refuses actual ScreenTouch when finite camera guard refuses geometry",{"selected":refused_touch,"point":[clip.get_center().x,clip.get_center().y],"camera_size":shell.camera.size})
    shell.camera.size=size
    check(_touch(shell.status_bar.get_global_rect().get_center())==-1,"system/status GUI remains above physical HOME picking")
    var excessive: Array=[]
    for i in Resolver.MAX_TILES:excessive.append(shell.tiles[0])
    check(resolver.pick(shell.camera,excessive,physical_point,clip).index==0,"maximum tile count accepted")
    excessive.append(shell.tiles[0])
    check(resolver.pick(shell.camera,excessive,physical_point,clip).index==-1,"bounded tile count refused")
    resolver.clear_cache();check(resolver.debug_snapshot().mesh_cache_entries==0,"explicit fixed geometry cache reset")
    # No frame yield here: independent world vertices immediately observe the
    # same transform change; collision server is deliberately not the oracle.
    for tile in shell.tiles:tile.position.x+=.42
    _cache_meshes()
    var immediate:=0
    for tile in shell.tiles:
        var point: Vector2=shell.camera.unproject_position(tile.to_global(Vector3(0,0,.775)))
        if not clip.has_point(point):continue
        var oracle:=_physical_mesh_only(point)
        if oracle.id<0:continue
        var picked: Dictionary=resolver.pick(shell.camera,shell.tiles,point,clip)
        check(picked.physical and picked.index==oracle.id,"immediate transform uses current mesh before physics sync/"+str(immediate));immediate+=1
    check(immediate>0,"immediate transform oracle exercised")
    # Same independent geometry with an actual perspective camera.
    shell.camera.projection=Camera3D.PROJECTION_PERSPECTIVE
    _cache_meshes();var perspective:=0
    for tile in shell.tiles:
        var point: Vector2=shell.camera.unproject_position(tile.to_global(Vector3(0,0,.775)))
        if not clip.has_point(point):continue
        var oracle:=_physical_mesh_only(point)
        if oracle.id<0:continue
        var depth: float=-(shell.camera.global_transform.affine_inverse()*oracle.point).z
        var picked: Dictionary=resolver.pick(shell.camera,shell.tiles,point,clip)
        check(picked.physical and picked.index==oracle.id and absf(picked.depth-depth)<.0002,"perspective physical depth matches world oracle/"+str(perspective));perspective+=1
    check(perspective>0,"perspective camera oracle exercised")
    report.guards.append({"cache":resolver.debug_snapshot(),"immediate_points":immediate,"perspective_points":perspective,"fallback_point":[fallback_point.x,fallback_point.y]})
    viewport.queue_free();await process_frame
func _physical_mesh_only(at: Vector2) -> Dictionary:
    var origin: Vector3=shell.camera.project_position(at,shell.camera.near)
    var direction: Vector3=shell.camera.project_ray_normal(at)
    var best:={"id":-1,"distance":INF,"point":Vector3.ZERO}
    for index in shell.tiles.size():
        for triangle in triangles[index]:
            var distance:=_ray_triangle(origin,direction,triangle[0],triangle[1],triangle[2])
            if distance<best.distance:best.id=index;best.distance=distance;best.point=origin+direction*distance
    return best
func _extreme() -> void:
    var entries: Array=[{"key":"a","span":2},{"key":"b","span":1}]
    for data in [{"size":Vector2(320,568),"dp":1.0},{"size":Vector2(1e38,1e38),"dp":1e-300},{"size":Vector2(320,568),"dp":1e-300},{"size":Vector2(320,568),"dp":1e300}]:
        var grid:=Grid.new();grid.configure(entries,Rect2(0,0,320,568),1);var previous:=grid.snapshot()
        var ratio: float=data.size.y/48.0/float(data.dp);var accepted:=grid.configure(entries,Rect2(Vector2.ZERO,data.size),data.dp)
        var row:={"size":[data.size.x,data.size.y],"dp":data.dp,"intermediate_ratio_finite":is_finite(ratio),"accepted":accepted,"rows":grid.rows,"world_height":grid.world_height,"world_width":grid.total_world_width}
        report.extreme.append(row)
        check(not accepted or (is_finite(ratio) and is_finite(grid.world_height) and is_finite(grid.total_world_width)),"extreme finite input never overflows Grid intermediate/"+str(report.extreme.size()),row)
        if not accepted:check(grid.snapshot()==previous,"rejected extreme geometry preserves previous grid atomically/"+str(report.extreme.size()))

# FVPROV1 20671 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJiMTgzNGQyNGU2M2JhZTkyMjFhNTMxMDk5MGI4MzY0MjJjZDI1ODNjOTk0NTdlOTVkYjE3MDc0YzA1ZDJjZTEyIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC90ZXN0cy9tb2JpbGVfaG9tZV9oaXRfZGVwdGguZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiIwNmEzZjYzNjVkMWJkOTkxZGUzMjJhMmY5NzY5ZTI1Yjg1OGM0MGQzNDA0OTMxMTQ2Mzk3NDFmOGVhNjgzNGY0YTcyYzkzNTQ2NGE1MGQ0ZjVmYmRhMWYyOWM0ZWU4NzJlY2RjNGVhNmMwZDdhMzUzZDc3NTNkMWQ4N2IwYmEwNyJ9XX1d FVPROV1-END
