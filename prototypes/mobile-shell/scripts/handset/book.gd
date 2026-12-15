# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Separate, owner-only local documents. No contact or SMS content enters
## session/layout snapshots, application launch arguments or Home previews.
const Store=preload("res://scripts/storage/mobile_store.gd")
const Json=preload("res://scripts/shared/strict_json.gd")
const LIMIT=Json.MAX_JSON_BYTES
const MAX_CONTACTS:=128
const MAX_DRAFTS:=16
const BOOK:="user://handset-contacts-v1.json"
const LETTERS:="user://handset-drafts-v1.json"
const WEATHER:="user://handset-weather-v1.json"
var path:String
var revision:=""
var data:Dictionary={}
var ready:=false
var _validate:Callable

func _init(file:String,check:Callable)->void:
    if file not in [BOOK,LETTERS,WEATHER]:return
    path=file
    _validate=check
    reload()

func reload()->bool:
    ready=false
    var f:=Store.read_text(path,LIMIT)
    if not f.ok:return false
    var next:Dictionary={}
    if f.exists:
        var obj:Variant=Json.decode_json(f.text.to_utf8_buffer(),LIMIT).get("value")
        if not obj is Dictionary or obj.size()!=2 or obj.get("v")!=1 or not obj.get("items") is Dictionary:return false
        if not _validate.call(obj.items):return false
        next=obj.items
    data=next
    revision=f.fingerprint
    ready=true
    return true

func save(items:Dictionary)->bool:
    if not ready or not _validate.call(items):return false
    var text:=JSON.stringify({"v":1,"items":items})
    if text.to_utf8_buffer().size()>LIMIT:return false
    var result:=Store.write_text(path,text,LIMIT,revision)
    if result.error!=OK:return false
    data=items.duplicate(true)
    revision=result.fingerprint
    return true

static func safe_line(value:Variant,limit:int)->bool:
    if not value is String or value.is_empty() or value.length()>limit or value.strip_edges()!=value:return false
    return preload("res://scripts/platform/tile_activity.gd")._text(value,limit)

# Keep the original region's number. Never infer a country code, drop
# unexpected dial characters or accept USSD, pauses or control sequences.
static func number(raw:String)->String:
    if raw.length()>40:return ""
    var result:=""
    for c in raw:
        if c in " -().":continue
        if c in "0123456789" or (c=="+" and result.is_empty()):result+=c
        else:return ""
    var digits:=result.trim_prefix("+")
    if digits.length()<3 or digits.length()>15:return ""
    return result

static func contacts_valid(items:Dictionary)->bool:
    if items.size()>MAX_CONTACTS:return false
    for k in items:
        if not k is String or k.is_empty() or number(k)!=k:return false
        var contact:Variant=items[k]
        if not contact is Dictionary or contact.size()!=2 or not safe_line(contact.get("name"),48) or not contact.get("star") is bool:return false
    return true

static func contacts():
    return new(BOOK,contacts_valid)

static func drafts_valid(items:Dictionary)->bool:
    if items.size()>MAX_DRAFTS:return false
    for k in items:
        if not k is String or (k!="compose" and (k.is_empty() or number(k)!=k)):return false
        var item:Variant=items[k]
        if not item is Dictionary or item.size()!=2 or not item.get("body") is String or not item.get("to") is String:return false
        if item.body.length()>640 or item.to.length()>40:return false
        if k!="compose" and number(item.to)!=k:return false
    return true

static func drafts():
    return new(LETTERS,drafts_valid)

func lookup(raw:String)->String:
    if path!=BOOK or not ready:return ""
    return data.get(number(raw),{}).get("name","")
