# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Portable draw program compiled from the original Android assistant. The data
## has no transport, permissions, embedded code, wall clock or captured pixels.
const SHADER:=preload("res://shaders/assistantproof.gdshader")
const PROGRAM:="res://assets/assistantproof/program.json"
const MARK:="res://assets/assistantproof/assistant_fallenstar_mark.jpg"
var layout:Dictionary
var motion:Dictionary
var paints:ImageTexture
var artwork:ImageTexture
var icons:Dictionary={}
var screen:ColorRect
var mark:ColorRect
var rim:ColorRect
var next_time:=-1.0

func load_program() -> bool:
    var data:Variant=JSON.parse_string(FileAccess.get_file_as_string(PROGRAM))
    if not data is Dictionary or data.get("format")!=1 or data.get("program")!="org.example.assistantproof":return false
    layout=data.layout
    motion=data.motion
    var image:=Image.new()
    if image.load_jpg_from_buffer(FileAccess.get_file_as_bytes(MARK))!=OK:return false
    image.generate_mipmaps()
    artwork=ImageTexture.create_from_image(image)
    var lut:=Image.create(256,8,false,Image.FORMAT_RGBA8)
    for row in 8:
        var colors:=PackedColorArray()
        for rgb in data.gradients[row][0]:colors.append(Color(rgb))
        var gradient:=Gradient.new()
        gradient.offsets=PackedFloat32Array(data.gradients[row][1])
        gradient.colors=colors
        for i in 256:lut.set_pixel(i,row,gradient.sample(i/255.0))
    paints=ImageTexture.create_from_image(lut)
    for key in data.icons:
        var svg:='<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><path fill="white" d="%s"/></svg>'%data.icons[key]
        var icon:=Image.new()
        if icon.load_svg_from_string(svg,4.0)!=OK:return false
        icon.generate_mipmaps()
        icons[key]=ImageTexture.create_from_image(icon)
    return true

func layer(parent:Control,kind:int) -> ColorRect:
    var node:=ColorRect.new()
    node.name=["ScreenLight","FallenStar","DockRim"][kind]
    node.mouse_filter=Control.MOUSE_FILTER_IGNORE
    var material:=ShaderMaterial.new()
    material.shader=SHADER
    material.set_shader_parameter("surface",kind)
    material.set_shader_parameter("paints",paints)
    material.set_shader_parameter("artwork",artwork)
    material.set_shader_parameter("corner",float(layout.corner))
    node.material=material
    parent.add_child(node)
    match kind:
        0:screen=node
        1:mark=node
        2:rim=node
    return node

func resize(display:Vector2,usable:Rect2,dock:Vector2,dp:float) -> void:
    screen.size=display
    rim.size=dock
    var w:=minf(layout.mark_width*dp,minf(usable.size.x,usable.size.y)/3)
    mark.visible=w>=60*dp
    mark.size=Vector2(w,w*artwork.get_height()/artwork.get_width())
    mark.position=Vector2(usable.get_center().x-w*.5,usable.position.y+layout.mark_top*dp)
    for node:ColorRect in [screen,mark,rim]:
        node.material.set_shader_parameter("extent",node.size)
        node.material.set_shader_parameter("density",dp)

func advance(elapsed:float,quiet:bool) -> void:
    if elapsed<next_time and elapsed>0:return
    var timing:Array=motion.seconds
    var intro:bool=elapsed<timing[0]
    # Interpolate the Java canvas operations. The startup clock is uninterrupted
    # and drift is capped at the original program's ambient cadence.
    var frames:Array=motion.startup if intro else motion.drift
    var t:float=elapsed/timing[0] if intro else fposmod(elapsed-timing[0],timing[1])/timing[1]
    var index:=clampf(t,0,1)*(frames.size()-1)
    var i:=mini(int(index),frames.size()-2)
    var a:Array=frames[i]
    var b:Array=frames[i+1]
    var f:=index-i
    var v:=PackedFloat32Array()
    for n in a.size():v.append(lerpf(a[n],b[n],f))
    var light:=Vector3(.27,.5,0) if quiet else Vector3(v[4],v[5],v[6])
    screen.material.set_shader_parameter("bands",Vector4(1,0,1,0) if quiet else Vector4(v[0],v[1],v[2],v[3]))
    screen.material.set_shader_parameter("light",light)
    rim.material.set_shader_parameter("light",light)
    if not quiet and intro:
        mark.material.set_shader_parameter("ellipse",Vector4(v[7],v[8],v[9],v[10]))
        mark.material.set_shader_parameter("occlusion",Vector3(v[11],v[12],v[13]))
    else:
        mark.material.set_shader_parameter("occlusion",Vector3.ZERO)
    next_time=0.0 if intro else (floorf(elapsed/timing[2])+1)*timing[2]-.0005
