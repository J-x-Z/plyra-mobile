# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Shared bevelled cube and instanced materials; no imported demo code/assets.
# Keep the two immutable CPU arrays used to build each contact variant.
# Fetching the same data from a live mesh during the first tap can force a
# synchronous readback on the rendering thread. A changed mesh falls back to
# the normal ArrayMesh path, as do all other shapes.
class ContactMesh extends ArrayMesh:
    var source:Array=[]

    func build(arrays:Array) -> void:
        add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
        source.resize(Mesh.ARRAY_MAX)
        source[Mesh.ARRAY_VERTEX]=arrays[Mesh.ARRAY_VERTEX]
        source[Mesh.ARRAY_INDEX]=arrays[Mesh.ARRAY_INDEX]
        changed.connect(source.clear,CONNECT_ONE_SHOT)

static func bevelled_cube(contact_mask: int = 0) -> ArrayMesh:
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    # A wide tile stretches this physical bevel along X. Keep it at or
    # below the 8 dp optical corner of a typical 4×2 glass tile.
    var edge := 0.0195
    var steps := [-0.5, -0.5 + edge, 0.5 - edge, 0.5]
    # A shared edge is a physical contact seam, not two inset rounded rims.
    # Bits: left/right/bottom/top. Free exterior edges keep the optical bevel.
    var low := Vector3.ONE * (-0.5 + edge)
    var high := Vector3.ONE * (0.5 - edge)
    if contact_mask & 1: low.x = -0.5
    if contact_mask & 2: high.x = 0.5
    if contact_mask & 4: low.y = -0.5
    if contact_mask & 8: high.y = 0.5
    for axis in range(3):
        for side in [-1.0, 1.0]:
            var n := Vector3.ZERO
            n[axis] = side
            var u := Vector3.ZERO
            u[(axis + 1) % 3] = 1.0
            var v := n.cross(u)
            for i in range(3):
                for j in range(3):
                    var points := [Vector2(steps[i],steps[j]), Vector2(steps[i+1],steps[j]), Vector2(steps[i+1],steps[j+1]), Vector2(steps[i],steps[j+1])]
                    for k in [0,2,1,0,3,2]:
                        var uv: Vector2 = points[k]
                        var p := n * 0.5 + u * uv.x + v * uv.y
                        var inner := p.clamp(low, high)
                        var offset := p - inner
                        var rounded := offset.normalized() if offset.length_squared() > 0 else Vector3.ZERO
                        var shared_face: bool = (axis == 0 and (contact_mask & (1 if side < 0 else 2)) != 0) or (axis == 1 and (contact_mask & (4 if side < 0 else 8)) != 0)
                        var normal := n if shared_face or offset.length_squared() == 0 else rounded
                        st.set_normal(normal)
                        st.set_uv(uv + Vector2.ONE * 0.5)
                        st.add_vertex(inner + rounded * edge)
    st.index()
    var mesh:=ContactMesh.new()
    mesh.build(st.commit_to_arrays())
    return mesh

static func solid(color: Color, glow: float = 0.0, metal: float = 0.0) -> StandardMaterial3D:
    var m := StandardMaterial3D.new()
    m.albedo_color = color
    m.roughness = 0.72 if metal == 0.0 else 0.28
    m.metallic = metal
    if glow > 0.0:
        m.emission_enabled = true
        m.emission = color
        m.emission_energy_multiplier = glow
    return m
