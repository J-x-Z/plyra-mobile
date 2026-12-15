# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Discovery is local and read-only. Search results never bypass the 64-entry
## launch catalogue, the desktop digest or the checked GIO launch path.
const Contract=preload("res://scripts/platform/application_contract.gd")
const PREFIX:="external:linux-desktop:"
const LIMIT:=512 # linux_desktop_catalog.Limits.records
var records:Dictionary={}
var hashes:Dictionary={}
var total:=-1
var complete:=false

func accept(packet:Dictionary) -> bool:
    if complete:return false
    if total<0:
        if not Contract.exact(packet,["version","items","total"]) or packet.version!=1 or not Contract.integer(packet.total,0,LIMIT):return false
        total=int(packet.total)
    elif not Contract.exact(packet,["event","items","offset"]) or packet.event!="index" or packet.offset!=records.size():return false
    if not packet.items is Array or packet.items.size()!=mini(Contract.MAX_CATALOG,total-records.size()):return false
    var batch:Array=[]
    for raw in packet.items:
        if not Contract.exact(raw,["app_ref","title","sha256"]):return false
        var ref:Variant=raw.app_ref
        if not ref is String or ref.length()!=40 or not ref.begins_with("desktop.") or not ref.substr(8).is_valid_hex_number(false) or ref.to_lower()!=ref:return false
        if records.has(ref) or not raw.sha256 is String or raw.sha256.length()!=64 or not raw.sha256.is_valid_hex_number(false):return false
        batch.append({"kind":"external","app_ref":ref,"title":raw.title})
    if not Contract.catalogue(batch):return false
    for i in batch.size():
        var ref:String=batch[i].app_ref
        records[ref]=batch[i]
        hashes[ref]=packet.items[i].sha256
    complete=records.size()==total
    return true

func library() -> Array:
    var entries:Array=[]
    for ref in records:
        entries.append({"kind":"external","app_id":"","app_ref":ref,"backend_id":"linux-desktop","key":PREFIX+ref,
                        "title":records[ref].title,"available":true,"launchable":true})
    return entries

func select(previous:Array,owners:Array,preferred:Array,wanted:String="") -> Dictionary:
    if not complete or (not wanted.is_empty() and not records.has(wanted)):return {}
    var keep:Dictionary={}
    # A disappearing .desktop file cannot terminate or orphan an already open
    # client. Its old label can stay in the private host table for routing,
    # but it has no digest, library result or fresh launch authority.
    for item in previous:
        if item.app_ref in owners:keep[item.app_ref]=records.get(item.app_ref,item)
    for ref in preferred:
        if records.has(ref):keep[ref]=records[ref]
    if not wanted.is_empty():keep[wanted]=records[wanted]
    if keep.size()>Contract.MAX_CATALOG:return {}
    for ref in records:
        if keep.size()>=Contract.MAX_CATALOG:break
        keep[ref]=records[ref]
    var items:Array=[]
    for ref in records:
        if keep.has(ref):items.append(keep[ref])
    for ref in keep:
        if not records.has(ref):items.append(keep[ref])
    return {"items":items}
