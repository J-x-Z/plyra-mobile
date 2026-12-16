# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Small fixed vector meshes. No font glyph, bitmap import or payload resource.
const WIDTH:=0.055
static var _cache: Dictionary={}

static func mesh(id: String) -> ArrayMesh:
    var key:=id if id in ["notes","chat","settings","files","terminal","browser"] else "external"
    if _cache.has(key): return _cache[key]
    var paths: Array=[]
    match key:
        "notes":
            paths=[[[.30,.46],[-.32,.46],[-.32,-.46],[.32,-.46],[.32,.22],[.30,.46]],[[.30,.46],[.30,.22],[.07,.22]],[[ -.17,.07],[.17,.07]],[[-.17,-.12],[.17,-.12]],[[-.17,-.31],[.04,-.31]]]
        "chat":
            paths=[[[-.42,.34],[.42,.34],[.42,-.22],[-.07,-.22],[-.30,-.42],[-.30,-.22],[-.42,-.22],[-.42,.34]],[[-.23,.05],[-.22,.05]],[[-.01,.05],[.01,.05]],[[.22,.05],[.23,.05]]]
        "settings":
            paths=[_gear(),_circle(Vector2.ZERO,.16)]
        "files":
            paths=[[[-.43,-.34],[.43,-.34],[.43,.23],[.03,.23],[-.10,.40],[-.43,.40],[-.43,-.34]],[[-.43,.12],[.43,.12]]]
        "terminal":
            paths=[[[-.37,.26],[-.13,.03],[-.37,-.20]],[[.02,-.23],[.35,-.23]]]
        "browser":
            paths=[_circle(Vector2.ZERO,.43),[[-.42,0],[.42,0]],_ellipse(.20,.43)]
        _:
            paths=[[[-.15,.40],[-.40,.40],[-.40,.15]],[[.15,.40],[.40,.40],[.40,.15]],[[-.15,-.40],[-.40,-.40],[-.40,-.15]],[[.15,-.40],[.40,-.40],[.40,-.15]],[[-.14,0],[.14,0]],[[0,-.14],[0,.14]]]
    var st:=SurfaceTool.new();st.begin(Mesh.PRIMITIVE_TRIANGLES)
    for path in paths:
        for index in range(path.size()-1):
            var a:=Vector2(float(path[index][0]),float(path[index][1]))
            var b:=Vector2(float(path[index+1][0]),float(path[index+1][1]))
            _segment(st,a,b)
    var result:=st.commit();_cache[key]=result
    return result

static func _circle(center: Vector2,radius: float) -> Array:
    var result: Array=[]
    for index in range(25):
        var point:=center+Vector2(cos(TAU*index/24.0),sin(TAU*index/24.0))*radius
        result.append([point.x,point.y])
    return result
static func _gear() -> Array:
    var result: Array=[]
    for index in range(33):
        var angle: float=TAU*index/32.0+PI/32.0
        var radius: float=.43 if index%4 in [1,2] else .34
        result.append([cos(angle)*radius,sin(angle)*radius])
    return result
static func _ellipse(x: float,y: float) -> Array:
    var result: Array=[]
    for index in range(25): result.append([cos(TAU*index/24.0)*x,sin(TAU*index/24.0)*y])
    return result
static func _vertex(st: SurfaceTool,point: Vector2) -> void:
    st.set_normal(Vector3.BACK);st.add_vertex(Vector3(point.x,point.y,0))
static func _segment(st: SurfaceTool,a: Vector2,b: Vector2) -> void:
    var normal: Vector2=(b-a).normalized().orthogonal()*WIDTH*.5
    for point in [a-normal,b-normal,b+normal,a-normal,b+normal,a+normal]: _vertex(st,point)
    for center in [a,b]:
        for index in range(8):
            _vertex(st,center)
            _vertex(st,center+Vector2(cos(TAU*index/8.0),sin(TAU*index/8.0))*WIDTH*.5)
            _vertex(st,center+Vector2(cos(TAU*(index+1)/8.0),sin(TAU*(index+1)/8.0))*WIDTH*.5)

# FVPROV1 3156 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIxNjUwZGUwODA1NmJhMmJiYzM0N2U1YzEzYjlkM2ZjMzhmZjMxZDc2ZTk2YWZmYzZiMzE1OGRkMWYzNzU0MTM0IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3RpbGVfaWNvbi5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6ImYwZjU0ZTZiZDRmMzQyOWNhMDRmYjU1MTU0NzllMDljMjEwOTlhOWJiZjk2YmMyNGY3YzE5YjAwNTcyZjA2ZGRjYjEwMTI3NDFkZTYxOGNhOTMzZjhhMmUyODZlZWFkMGYwYTAzODUyNDVjYWJhZDUzNDViZWY5ODUyODQzYjAwIn1dfV0= FVPROV1-END
