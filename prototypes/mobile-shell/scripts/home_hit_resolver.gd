# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Trusted local Nodes only. No resource paths, packets, physics sync or launch.
## Fixed generated ArrayMesh geometry is cached once; transforms remain live.
const ContactMesh=preload("res://scripts/geometry.gd").ContactMesh
const MAX_TILES:=preload("res://scripts/storage/preferences_codec.gd").MAX_HOME_TILE_POSITIONS
const MAX_MESHES:=16 # All bounded contact-edge variants of the home glass cube.
const MAX_TRIANGLES:=2048
const MAX_VERTICES:=8192
const MAX_SCREEN:=32768.0
const MAX_WORLD:=4096.0
const MAX_MESH_COORDINATE:=16.0
const EPSILON:=0.000001
var _meshes: Dictionary={}

func pick(camera: Camera3D,tiles: Array,point: Vector2,clip: Rect2,fallback_rects: Array=[]) -> Dictionary:
    var refusal:={"index":-1,"depth":0.0,"physical":false}
    if not is_instance_valid(camera) or not camera.is_inside_tree() or not point.is_finite() or not _rect_valid(clip) or not clip.has_point(point):return refusal
    if tiles.is_empty() or tiles.size()>MAX_TILES or (not fallback_rects.is_empty() and fallback_rects.size()!=tiles.size()):return refusal
    if not _transform_valid(camera.global_transform) or not is_finite(camera.near) or not is_finite(camera.far) or camera.near<=0 or camera.far<=camera.near or camera.far>100000:return refusal
    if camera.projection not in [Camera3D.PROJECTION_PERSPECTIVE,Camera3D.PROJECTION_ORTHOGONAL,Camera3D.PROJECTION_FRUSTUM]:return refusal
    if not is_finite(camera.size) or camera.size<.01 or camera.size>MAX_WORLD or not is_finite(camera.fov) or camera.fov<1 or camera.fov>179 or not camera.frustum_offset.is_finite() or camera.frustum_offset.length_squared()>MAX_WORLD*MAX_WORLD:return refusal
    if not is_finite(camera.h_offset) or not is_finite(camera.v_offset) or absf(camera.h_offset)>MAX_WORLD or absf(camera.v_offset)>MAX_WORLD:return refusal
    var camera_transform:=camera.get_camera_transform()
    if not _transform_valid(camera_transform):return refusal
    var viewport_size: Vector2=camera.get_viewport().get_visible_rect().size
    if not viewport_size.is_finite() or viewport_size.x<=0 or viewport_size.y<=0 or viewport_size.x>MAX_SCREEN or viewport_size.y>MAX_SCREEN:return refusal
    var origin:=camera.project_position(point,camera.near)
    var direction:=camera.project_ray_normal(point)
    if not _vector_bounded(origin,MAX_WORLD) or not direction.is_finite() or direction.length_squared()<.0001:return refusal
    direction=direction.normalized()
    var camera_inverse:=camera_transform.affine_inverse()
    var origin_depth: float=-(camera_inverse*origin).z
    var depth_step: float=-(camera_inverse.basis*direction).z
    if not is_finite(depth_step) or depth_step<=.000001:return refusal
    var maximum_distance: float=(camera.far-origin_depth)/depth_step
    if not is_finite(maximum_distance) or maximum_distance<=0:return refusal
    var closest:=INF
    var selected:=-1
    # Validate even non-hit entries atomically: a malformed foreground Node must
    # not silently grant a background Node a click.
    for index in tiles.size():
        var tile: Variant=tiles[index]
        if not tile is Node3D or not is_instance_valid(tile) or not tile.is_inside_tree() or not _transform_valid(tile.global_transform):return refusal
        if not fallback_rects.is_empty() and (not fallback_rects[index] is Rect2 or not _rect_valid(fallback_rects[index],true)):return refusal
        if not tile.is_visible_in_tree():continue
        var body: Variant=tile.get("body")
        if not body is MeshInstance3D or not is_instance_valid(body) or not body.is_inside_tree() or not _transform_valid(body.global_transform) or not body.mesh is ArrayMesh:return refusal
        if not body.is_visible_in_tree() or (camera.cull_mask & body.layers)==0:continue
        var data:=_mesh_data(body.mesh)
        if data.is_empty():return refusal
        var inverse: Transform3D=body.global_transform.affine_inverse()
        var local_origin: Vector3=inverse*origin
        var local_direction: Vector3=inverse.basis*direction
        if not _vector_bounded(local_origin,1e7) or not _vector_bounded(local_direction,1e7):return refusal
        var interval:=_slab(local_origin,local_direction,data.bounds)
        if interval.is_empty() or interval[0]>closest or interval[0]>maximum_distance:continue
        var vertices: PackedVector3Array=data.triangles
        var world: Transform3D=body.global_transform
        for cursor in range(0,vertices.size(),3):
            # Narrow in one world frame: transforming the near-plane ray into
            # several differently scaled locals adds unequal float32 rounding
            # at touching seams. Mesh vertices are still cached only once.
            var distance:=_triangle(origin,direction,world*vertices[cursor],world*vertices[cursor+1],world*vertices[cursor+2])
            if distance<closest and distance<=maximum_distance:
                closest=distance;selected=index
    if selected>=0:return {"index":selected,"depth":origin_depth+closest*depth_step,"physical":true}
    # A halo is only eligible once every physical surface has missed.
    if fallback_rects.is_empty():return refusal
    var nearest_center:=INF
    var nearest_depth:=INF
    for index in tiles.size():
        var tile: Node3D=tiles[index]
        var rect: Rect2=fallback_rects[index]
        if not tile.is_visible_in_tree() or not rect.has_point(point):continue
        var body: MeshInstance3D=tile.get("body")
        if not body.is_visible_in_tree() or (camera.cull_mask & body.layers)==0:continue
        var center: Vector3=tile.to_global(Vector3(0,0,.775))
        var depth: float=-(camera_inverse*center).z
        if not is_finite(depth) or depth<camera.near or depth>camera.far:continue
        var distance:=point.distance_squared_to(rect.get_center())
        if distance<nearest_center-EPSILON or (absf(distance-nearest_center)<=EPSILON and depth<nearest_depth):
            nearest_center=distance;nearest_depth=depth;selected=index
    return {"index":selected,"depth":nearest_depth,"physical":false} if selected>=0 else refusal

func prepare_contact(mesh:Mesh) -> void:
    # Only pre-index our immutable contact variants. Imported or modified
    # geometry is still validated on demand by the ordinary picker.
    if mesh is ContactMesh and not mesh.source.is_empty() and not _meshes.has(mesh.get_instance_id()):
        _mesh_data(mesh)


func clear_cache() -> void:_meshes.clear()
func debug_snapshot() -> Dictionary:return {"mesh_cache_entries":_meshes.size(),"maximum_meshes":MAX_MESHES,"geometry_mutation_requires_clear_cache":true}

func _mesh_data(mesh: ArrayMesh) -> Dictionary:
    var identity:=mesh.get_instance_id()
    if _meshes.has(identity):
        var cached: Dictionary=_meshes[identity]
        if cached.reference.get_ref()==mesh and mesh.get_surface_count()==cached.surfaces:return cached
        _meshes.erase(identity)
    # New-resource cleanup only; no per-press vertex allocation for fixed cubes.
    for key in _meshes.keys():
        if _meshes[key].reference.get_ref()==null:_meshes.erase(key)
    if _meshes.size()>=MAX_MESHES or mesh.get_surface_count()<1 or mesh.get_surface_count()>4:return {}
    var triangles:=PackedVector3Array()
    var vertex_count:=0
    for surface in mesh.get_surface_count():
        if mesh.surface_get_primitive_type(surface)!=Mesh.PRIMITIVE_TRIANGLES:return {}
        var arrays:Array=mesh.source if mesh is ContactMesh and surface==0 and not mesh.source.is_empty() else mesh.surface_get_arrays(surface)
        if arrays.size()!=Mesh.ARRAY_MAX or not arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array:return {}
        var vertices: PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
        vertex_count+=vertices.size()
        if vertex_count>MAX_VERTICES:return {}
        for vertex in vertices:
            if not _vector_bounded(vertex,MAX_MESH_COORDINATE):return {}
        if arrays[Mesh.ARRAY_INDEX]!=null and not arrays[Mesh.ARRAY_INDEX] is PackedInt32Array:return {}
        var indices: PackedInt32Array=arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX]!=null else PackedInt32Array()
        var count:=indices.size() if not indices.is_empty() else vertices.size()
        if count%3!=0 or triangles.size()+count>MAX_TRIANGLES*3:return {}
        for cursor in count:
            var index:=indices[cursor] if not indices.is_empty() else cursor
            if index<0 or index>=vertices.size():return {}
            triangles.append(vertices[index])
    if triangles.is_empty():return {}
    var bounds:=AABB(triangles[0],Vector3.ZERO)
    for vertex in triangles:bounds=bounds.expand(vertex)
    var result:={"reference":weakref(mesh),"surfaces":mesh.get_surface_count(),"triangles":triangles,"bounds":bounds}
    _meshes[identity]=result;return result

func _slab(origin: Vector3,direction: Vector3,bounds: AABB) -> PackedFloat64Array:
    var near_distance:=0.0
    var far_distance:=INF
    # A broad-phase tolerance must not exclude an edge that the mesh accepts.
    bounds=bounds.grow(EPSILON*2)
    for axis in 3:
        if absf(direction[axis])<1e-10:
            if origin[axis]<bounds.position[axis] or origin[axis]>bounds.end[axis]:return PackedFloat64Array()
            continue
        var a: float=(bounds.position[axis]-origin[axis])/direction[axis]
        var b: float=(bounds.end[axis]-origin[axis])/direction[axis]
        near_distance=maxf(near_distance,minf(a,b));far_distance=minf(far_distance,maxf(a,b))
        if near_distance>far_distance:return PackedFloat64Array()
    return PackedFloat64Array([near_distance,far_distance])

func _triangle(origin: Vector3,direction: Vector3,a: Vector3,b: Vector3,c: Vector3) -> float:
    var edge1:=b-a;var edge2:=c-a;var cross:=direction.cross(edge2);var determinant:=edge1.dot(cross)
    if absf(determinant)<1e-9:return INF
    var inverse:=1.0/determinant;var offset:=origin-a;var u:=offset.dot(cross)*inverse
    if u<-EPSILON or u>1.0+EPSILON:return INF
    var second:=offset.cross(edge1);var v:=direction.dot(second)*inverse
    if v<-EPSILON or u+v>1.0+EPSILON:return INF
    var distance:=edge2.dot(second)*inverse
    return distance if is_finite(distance) and distance>=0 else INF

func _vector_bounded(value: Vector3,limit: float) -> bool:
    return value.is_finite() and absf(value.x)<=limit and absf(value.y)<=limit and absf(value.z)<=limit
func _transform_valid(value: Transform3D) -> bool:
    if not value.is_finite() or not _vector_bounded(value.origin,MAX_WORLD):return false
    var determinant:=value.basis.determinant()
    if not is_finite(determinant) or absf(determinant)<1e-8:return false
    for axis in [value.basis.x,value.basis.y,value.basis.z]:
        var length: float=axis.length()
        if not is_finite(length) or length<.01 or length>16:return false
    return true
func _rect_valid(value: Rect2,allow_empty:=false) -> bool:
    return value.position.is_finite() and value.size.is_finite() and value.end.is_finite() and value.position.x>=0 and value.position.y>=0 and value.end.x<=MAX_SCREEN and value.end.y<=MAX_SCREEN and value.size.x>=0 and value.size.y>=0 and (allow_empty or value.has_area())
