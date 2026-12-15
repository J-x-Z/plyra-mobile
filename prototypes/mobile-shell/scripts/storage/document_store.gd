# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Private, bounded plain-text documents. The user-facing title never becomes
## a path. Renaming and archiving are single-record compare-and-swap writes.
const Store=preload("res://scripts/storage/mobile_store.gd")
const Text=preload("res://scripts/shared/chat_contract.gd")
const ROOT:="user://documents/"
const LIMIT:=256*1024
const HEADER:=1024
const COUNT:=128
const TYPES:=["txt","md","csv","log","json","ini","yaml","yml","toml","rst"]
const MAX_TITLE:=64

static func _directory(create:bool) -> DirAccess:
    var owner:=DirAccess.open("user://")
    if owner==null or owner.is_link("documents"):return null
    if not owner.dir_exists("documents") and create:
        if owner.make_dir("documents")!=OK:return null
        if OS.get_name() in ["Linux","macOS"] and FileAccess.set_unix_permissions(ROOT,448)!=OK:return null
    return DirAccess.open(ROOT)

static func title_valid(title:String) -> bool:
    if title.strip_edges().is_empty() or title.length()>MAX_TITLE:return false
    for ch in title:
        var n:=ch.unicode_at(0)
        if n<32 or (n>=127 and n<=159) or (n>=0x202a and n<=0x202e) or (n>=0x2066 and n<=0x2069):return false
    return true

static func owned(name:String) -> bool:
    return name.length()==37 and name.ends_with(".pdoc") and name.left(32).is_valid_hex_number(false) and name.to_lower()==name and Store.safe_path(ROOT+name)

static func record(name:String,display:String,body:String,archived:bool,expected:String) -> Dictionary:
    if _directory(true)==null:return {}
    if name.is_empty():name=Crypto.new().generate_random_bytes(16).hex_encode()+".pdoc"
    if not owned(name) or not title_valid(display) or expected.is_empty():return {}
    var header:=JSON.stringify({"v":1,"title":display,"archive":archived})
    if header.to_utf8_buffer().size()>=HEADER or body.to_utf8_buffer().size()>LIMIT:return {}
    return {"kind":"file","path":ROOT+name,"text":header+"\n"+body,"maximum":LIMIT+HEADER,"fingerprint":expected,"recovery_fingerprint":expected,"load_failed":false}

static func _header(line:String) -> Dictionary:
    if line.is_empty() or line.length()>=HEADER:return {}
    var meta:Variant=JSON.parse_string(line)
    if not meta is Dictionary or meta.get("v")!=1 or not meta.get("title") is String or not title_valid(meta.title) or not meta.get("archive") is bool:return {}
    return meta

static func entries() -> Array[Dictionary]:
    var result:Array[Dictionary]=[]
    var folder:=_directory(false)
    if folder==null or folder.list_dir_begin()!=OK:return result
    for i in 512:
        var name:=folder.get_next()
        if name.is_empty():break
        if folder.current_is_dir() or not owned(name):continue
        var f:=FileAccess.open(ROOT+name,FileAccess.READ)
        if f==null or f.get_length()>HEADER+LIMIT:continue
        # List only the short first line. Body text never enters search, icons
        # or the metadata list and is read only on an explicit open.
        var head:=f.get_buffer(mini(HEADER,f.get_length()))
        var end:=head.find(10)
        if end<=0:continue
        var line:=head.slice(0,end)
        if line.has(0) or not Text._valid_utf8(line):continue
        var item:=_header(line.get_string_from_utf8())
        if item.is_empty():continue
        result.append({"name":name,"title":item.title,"archived":item.archive,"time":FileAccess.get_modified_time(ROOT+name)})
        if result.size()>=COUNT:break
    folder.list_dir_end()
    result.sort_custom(func(a,b):return a.time>b.time if a.time!=b.time else a.name<b.name)
    return result

static func read(name:String) -> Dictionary:
    if not owned(name):return {}
    var data:=Store.read_text(ROOT+name,LIMIT+HEADER)
    if not data.ok or not data.exists:return {}
    var split:int=data.text.find("\n")
    if split<=0:return {}
    var header:=_header(data.text.left(split))
    if header.is_empty():return {}
    var body:String=data.text.substr(split+1)
    if body.to_utf8_buffer().size()>LIMIT:return {}
    return {"name":name,"title":header.title,"body":body,"archived":header.archive,"fingerprint":data.fingerprint}

static func save(snapshot:Dictionary) -> Dictionary:
    if snapshot.is_empty() or snapshot.path!=ROOT+str(snapshot.path).get_file() or not owned(snapshot.path.get_file()):return {"error":ERR_INVALID_PARAMETER}
    if snapshot.fingerprint==Store.MISSING and entries().size()>=COUNT:return {"error":ERR_OUT_OF_MEMORY}
    return Store.write_text(snapshot.path,snapshot.text,snapshot.maximum,snapshot.fingerprint)

static func _local_selection(path:String) -> bool:
    if not path.is_absolute_path() or not path.begins_with("/") or path.simplify_path()!=path or path.get_file().begins_with("."):return false
    if path.get_extension().to_lower() not in TYPES:return false
    for root in ["/dev/","/proc/","/sys/"]:
        if path.begins_with(root):return false
    var parent:=DirAccess.open(path.get_base_dir())
    return parent!=null and not parent.is_link(path.get_file()) and not parent.dir_exists(path.get_file())

static func import_text(path:String) -> Dictionary:
    if not _local_selection(path):return {}
    var size:=FileAccess.get_size(path)
    if size<0 or size>LIMIT:return {}
    # Empty regular documents are valid. A named pipe also has zero stat size
    # but can block forever if opened from the UI without a writer.
    if size==0 and OS.get_name() in ["Linux","macOS"]:
        if OS.execute("/bin/test",PackedStringArray(["-f",path]))!=0:return {}
    var f:=FileAccess.open(path,FileAccess.READ)
    if f==null or f.get_length()!=size:return {}
    var bytes:=f.get_buffer(size)
    if bytes.size()!=size or bytes.has(0) or not Text._valid_utf8(bytes):return {}
    var text:=bytes.get_string_from_utf8()
    if text.to_utf8_buffer()!=bytes:return {}
    var title:=path.get_file().left(MAX_TITLE)
    if not title_valid(title):return {}
    return {"title":title,"body":text}

static func export_copy(path:String,body:String) -> Error:
    # Never replace a target selected in the native dialog, even if the dialog
    # offers its own overwrite prompt. Do not expose internal application files.
    if not _local_selection(path) or path.begins_with(ProjectSettings.globalize_path("user://").trim_suffix("/")+"/"):return ERR_INVALID_PARAMETER
    if FileAccess.file_exists(path):return ERR_ALREADY_EXISTS
    var bytes:=body.to_utf8_buffer()
    if bytes.size()>LIMIT:return ERR_OUT_OF_MEMORY
    var f:=FileAccess.open(path,FileAccess.WRITE)
    if f==null:return FileAccess.get_open_error()
    if OS.get_name() in ["macOS","Linux"] and FileAccess.set_unix_permissions(path,384)!=OK:
        f.close()
        return ERR_FILE_CANT_WRITE
    if not bytes.is_empty():f.store_buffer(bytes)
    f.flush()
    var result:=f.get_error()
    f.close()
    if result!=OK:return result
    return OK if FileAccess.get_sha256(path)==body.sha256_text() else ERR_FILE_CANT_WRITE
