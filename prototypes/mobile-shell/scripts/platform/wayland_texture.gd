# SPDX-License-Identifier: GPL-3.0-only
extends Texture2DRD
## One retained RGBA target per visible Linux app. RenderingServer's normal
## ImageTexture is not copyable *to* on mobile. Make our own copy destination
## and reuse a single scratch texture for small changes (typing, caret, etc.).
## No waits, GPU readbacks or cross-thread access on the presentation path.
const FORMAT:=RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
const USAGE:=RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
var _stripe:RID
var _capacity:=0

static func supported() -> bool:
    if not RenderingServer.is_on_render_thread(): return false
    var rd:=RenderingServer.get_rendering_device()
    return rd!=null and rd.texture_is_format_supported_for_usage(FORMAT,USAGE)

static func _allocate(rd:RenderingDevice,width:int,height:int,bytes:PackedByteArray) -> RID:
    var spec:=RDTextureFormat.new()
    spec.width=width
    spec.height=height
    spec.format=FORMAT
    spec.usage_bits=USAGE
    return rd.texture_create(spec,RDTextureView.new(),[bytes])

func prepare(width:int,height:int,rgba:PackedByteArray) -> bool:
    if texture_rd_rid.is_valid() or not supported() or width<1 or height<1 or rgba.size()!=width*height*4:return false
    var rd:=RenderingServer.get_rendering_device()
    var target:=_allocate(rd,width,height,rgba)
    if not target.is_valid():return false
    texture_rd_rid=target
    if texture_rd_rid!=target:
        rd.free_rid(target)
        return false
    return get_width()==width and get_height()==height

# Half-open row range. The producer retains the *entire* memfd so rounding
# the span out to a power of two never needs padding, slicing or a second read.
static func band(rows:Variant,height:int) -> Vector2i:
    var full:=Vector2i(0,height)
    if not rows is Array or rows.size()!=2:return full
    for value in rows:
        if typeof(value) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(value) or value<0 or value>height or int(value)!=value:return full
    var first:=int(rows[0])
    var end:=int(rows[1])
    if first>=end:return full
    var count:=nearest_po2(end-first)
    if count<=0 or count*4>height:return full
    return Vector2i(mini(first,height-count),count)

func write(first:int,count:int,rgba:PackedByteArray) -> bool:
    if not RenderingServer.is_on_render_thread() or not texture_rd_rid.is_valid():return false
    if first<0 or count<1 or first+count>get_height() or rgba.size()!=get_width()*count*4:return false
    var rd:=RenderingServer.get_rendering_device()
    if count==get_height():return rd.texture_update(texture_rd_rid,0,rgba)==OK
    if _capacity!=count:
        if _stripe.is_valid():rd.free_rid(_stripe)
        _capacity=0
        _stripe=_allocate(rd,get_width(),count,rgba)
        if not _stripe.is_valid():return false
        _capacity=count
    elif rd.texture_update(_stripe,0,rgba)!=OK:return false
    return rd.texture_copy(_stripe,texture_rd_rid,Vector3.ZERO,Vector3(0,first,0),Vector3(get_width(),count,1),0,0,0,0)==OK

func _notification(what:int) -> void:
    if what!=NOTIFICATION_PREDELETE:return
    # Texture2DRD owns its RenderingServer wrapper only. The underlying
    # RenderingDevice allocations belong to us for the texture's full lifetime.
    var target:=texture_rd_rid
    if target.is_valid():texture_rd_rid=RID()
    if not target.is_valid() and not _stripe.is_valid():return
    RenderingServer.call_on_render_thread(_release.bind(target,_stripe))

static func _release(target:RID,scratch:RID) -> void:
    var rd:=RenderingServer.get_rendering_device()
    if rd==null:return
    if scratch.is_valid() and rd.texture_is_valid(scratch):rd.free_rid(scratch)
    if target.is_valid() and rd.texture_is_valid(target):rd.free_rid(target)
