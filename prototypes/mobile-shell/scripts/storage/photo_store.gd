# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Import only explicit local selections. Never scan the system photo library,
## retain a source path in preferences, or remove a file outside the vault.
const Store=preload("res://scripts/storage/mobile_store.gd")
const PREFIX:="user://photos/"
const MAX_COUNT:=32
const MAX_BYTES:=16*1024*1024
const MAX_TOTAL:=128*1024*1024
const MAX_PIXELS:=18000000

static func valid_id(id: Variant) -> bool:
    if not id is String or id.length()!=64: return false
    for c in id:
        if c not in "0123456789abcdef": return false
    return true

static func _folder(create: bool=false) -> DirAccess:
    var base:=DirAccess.open("user://")
    if base==null or base.is_link("photos"): return null
    if not base.dir_exists("photos") and (not create or base.make_dir("photos")!=OK): return null
    return DirAccess.open(PREFIX)

static func list_ids() -> Array[String]:
    var entries: Array[String]=[]
    var directory:=_folder()
    if directory==null: return entries
    for item in directory.get_files():
        if item.ends_with(".image") and valid_id(item.left(-6)) and not directory.is_link(item):
            entries.append(item.left(-6))
            if entries.size()>=MAX_COUNT: break
    entries.sort_custom(func(a,b):return FileAccess.get_modified_time(PREFIX+a+".image")>FileAccess.get_modified_time(PREFIX+b+".image"))
    return entries

static func _be16(data: PackedByteArray,p: int) -> int:
    return int(data[p])*256+int(data[p+1])

static func _dimensions(data: PackedByteArray) -> Vector2i:
    if data.size()<24: return Vector2i.ZERO
    if data.slice(0,8).hex_encode()=="89504e470d0a1a0a" and data.slice(12,16).get_string_from_ascii()=="IHDR":
        return Vector2i(_be16(data,16)*65536+_be16(data,18),_be16(data,20)*65536+_be16(data,22))
    if data[0]==255 and data[1]==216:
        var p:=2
        while p+9<data.size() and data[p]==255:
            p+=1
            if data[p]==255: continue
            var marker:=data[p];p+=1
            var n:=_be16(data,p)
            if n<2 or p+n>data.size(): break
            if marker in [192,193,194] and n>=8: return Vector2i(_be16(data,p+5),_be16(data,p+3))
            if marker in [217,218]: break
            p+=n
    if data.size()>=30 and data.slice(0,4).get_string_from_ascii()=="RIFF" and data.slice(8,12).get_string_from_ascii()=="WEBP":
        var chunk:=data.slice(12,16).get_string_from_ascii()
        if chunk=="VP8 ": return Vector2i(data.decode_u16(26)&0x3fff,data.decode_u16(28)&0x3fff)
        if chunk=="VP8L" and data[20]==47:
            var packed:=data.decode_u32(21)
            return Vector2i(1+(packed&0x3fff),1+((packed>>14)&0x3fff))
        # Animated content is never flattened into a still during import.
        if chunk=="VP8X" and (data[20]&2)==0:
            return Vector2i(1+(data.decode_u32(24)&0xffffff),1+data.decode_u16(27)+65536*data[29])
    return Vector2i.ZERO

static func _decode(data: PackedByteArray) -> Image:
    var dims:=_dimensions(data)
    if dims.x<=0 or dims.y<=0 or dims.x>8192 or dims.y>8192 or dims.x*dims.y>MAX_PIXELS: return null
    var image:=Image.new()
    var error:=ERR_INVALID_DATA
    if data[0]==137: error=image.load_png_from_buffer(data)
    elif data[0]==255: error=image.load_jpg_from_buffer(data)
    else: error=image.load_webp_from_buffer(data)
    if error!=OK or image.get_size()!=dims: return null
    return image

static func _read(path: String) -> PackedByteArray:
    # Size is obtained with stat. Do not open an empty stream such as a FIFO.
    var size:=FileAccess.get_size(path)
    if size<=0 or size>MAX_BYTES:return PackedByteArray()
    var f:=FileAccess.open(path,FileAccess.READ)
    if f==null or f.get_length()!=size:return PackedByteArray()
    var bytes:=f.get_buffer(size)
    return bytes if bytes.size()==size else PackedByteArray()

static func _sha(bytes: PackedByteArray) -> String:
    var h:=HashingContext.new()
    h.start(HashingContext.HASH_SHA256);h.update(bytes);return h.finish().hex_encode()

static func load_image(id: String) -> Image:
    if not valid_id(id) or _folder()==null: return null
    var path:=PREFIX+id+".image"
    if not Store.safe_path(path): return null
    var bytes:=_read(path)
    if bytes.is_empty() or _sha(bytes)!=id: return null
    return _decode(bytes)

static func import_file(path: String) -> Dictionary:
    if not path.begins_with("/") or path.simplify_path()!=path:return {"error":"无效位置"}
    for root in ["/proc/","/sys/","/dev/"]:
        if path.begins_with(root):return {"error":"无效位置"}
    var parent:=DirAccess.open(path.get_base_dir())
    if parent==null or parent.is_link(path.get_file()) or parent.dir_exists(path.get_file()):return {"error":"无效位置"}
    var bytes:=_read(path)
    if bytes.is_empty(): return {"error":"请选择不超过 16 MB 的图片"}
    var image:=_decode(bytes)
    if image==null: return {"error":"请选择不超过 1800 万像素的 PNG、JPEG 或静态 WebP"}
    return _admit(bytes,image)

static func capture(frame:Image)->Dictionary:
    if frame==null or frame.is_empty() or frame.get_width()>8192 or frame.get_height()>8192 or frame.get_width()*frame.get_height()>MAX_PIXELS:
        return {"error":"无法读取相机画面"}
    var copy:=frame.duplicate() as Image
    if copy.get_format()!=Image.FORMAT_RGB8:copy.convert(Image.FORMAT_RGB8)
    var bytes:=copy.save_jpg_to_buffer(.92)
    if bytes.is_empty() or bytes.size()>MAX_BYTES:return {"error":"照片写入失败"}
    return _admit(bytes,copy)

static func _admit(bytes:PackedByteArray,image:Image)->Dictionary:
    var id:=_sha(bytes)
    var dir:=_folder(true)
    var target:=PREFIX+id+".image"
    if dir==null or not Store.safe_path(target): return {"error":"无法写入照片"}
    if FileAccess.file_exists(target):
        if FileAccess.get_sha256(target)==id: return {"id":id,"image":image}
        return {"error":"同名文件已改变，原文件保留"}
    var ids:=list_ids()
    if ids.size()>=MAX_COUNT: return {"error":"最多保留 32 张图片"}
    var total:=bytes.size()
    for name in ids:
        var prior:=FileAccess.open(PREFIX+name+".image",FileAccess.READ)
        if prior!=null: total+=prior.get_length()
    if total>MAX_TOTAL: return {"error":"照片占用已达到 128 MB 上限"}
    var temp:=PREFIX+"new-%d-%d.tmp"%[OS.get_process_id(),Time.get_ticks_usec()]
    if not Store.safe_path(temp) or FileAccess.file_exists(temp): return {"error":"照片写入失败"}
    var f:=FileAccess.open(temp,FileAccess.WRITE)
    if f==null: return {"error":"照片写入失败"}
    var mode:=FileAccess.set_unix_permissions(temp,FileAccess.UNIX_READ_OWNER|FileAccess.UNIX_WRITE_OWNER)
    if mode!=OK and OS.get_name() in ["macOS","Linux","iOS"]:
        f.close();DirAccess.remove_absolute(temp)
        return {"error":"照片写入失败"}
    f.store_buffer(bytes);f.flush();f.close()
    if FileAccess.get_sha256(temp)!=id or FileAccess.file_exists(target) or DirAccess.rename_absolute(temp,target)!=OK:
        DirAccess.remove_absolute(temp)
        return {"error":"照片写入失败"}
    return {"id":id,"image":image}

static func forget(id: String) -> bool:
    if not valid_id(id) or _folder()==null: return false
    var target:=PREFIX+id+".image"
    return Store.safe_path(target) and FileAccess.get_sha256(target)==id and DirAccess.remove_absolute(target)==OK
