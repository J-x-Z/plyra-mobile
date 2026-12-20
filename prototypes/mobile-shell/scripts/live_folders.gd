# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## A folder is a projection of already admitted pins. The drop target stays
## anchored when the preview order changes. No virtual application IDs or commands.
const DEFAULT_NAME:="文件夹"
const OTHER:="其他应用"
var visible:Dictionary={}
var records:Dictionary={}
var _config:Dictionary={}
var _reserved:Dictionary={}

func project(items:Array,preferences:Dictionary,icons:Dictionary,artwork_ready:bool,collect:bool) -> Array:
    _config=preferences.get("home_folders",{"groups":[],"separate":[]}).duplicate(true)
    visible.clear()
    records.clear()
    _reserved.clear()
    for e in items:records[e.key]=e
    var hidden:Dictionary={}
    for group in _config.groups:
        var present:Array=[]
        for member in group.members:
            _reserved[member]=true
            if records.has(member):present.append(member)
        if present.size()>=2 or (present.size()==1 and group.members.size()==1):
            _group(group.title,present,hidden,false,group.members,group.get("anchor",group.members.front()))
    if collect and artwork_ready:
        var others:Array=[]
        for e in items:
            if e.get("backend_id")!="linux-desktop" or e.kind!="external" or icons.has(e.key):continue
            if _reserved.has(e.key) or _config.separate.has(e.key):continue
            if preferences.get("home_tile_positions",{}).has(e.key) or preferences.get("home_tile_sizes",{}).has(e.key):continue
            others.append(e.key)
        if not others.is_empty():_group(OTHER,others,hidden,true,others)
    var result:Array=[]
    for e in items:
        if hidden.has(e.key):continue
        if visible.has(e.key):
            var entry:Dictionary=e.duplicate()
            entry.kind="folder"
            entry.app_id="folder"
            entry.title=visible[e.key].title
            entry.available=true
            result.append(entry)
        else:result.append(e)
    return result

func _group(label:String,members:Array,hidden:Dictionary,automatic:bool,all:Array,anchor:="") -> void:
    if not members.has(anchor):anchor=members.front()
    visible[anchor]={"title":label,"members":members,"auto":automatic,"all":all}
    for k in members:
        if k!=anchor:hidden[k]=true

# Once a user explicitly places or resizes a tile, the normal layout
# becomes authoritative. Preserve a visible automatic folder at the same
# time so its non-anchor members aren't lost on the next discovery pass.
func include_in_layout(change:Dictionary) -> Dictionary:
    for anchor in visible:
        var folder:Dictionary=visible[anchor]
        if not folder.auto:continue
        var config:Dictionary=_config.duplicate(true)
        config.groups.append({"title":folder.title,"members":folder.all.duplicate(),"anchor":anchor})
        # Dotted assignment inserts a StringName on a new Dictionary key.
        # The strict JSON codec deliberately accepts String keys only.
        change["home_folders"]=config
    return change

static func preferred_apps(prefs:Dictionary) -> Dictionary:
    var preferred:Dictionary=prefs.get("home_tile_positions",{}).duplicate()
    var saved:Dictionary=prefs.get("home_folders",{})
    for group in saved.get("groups",[]):
        for member in group.members:
            if not prefs.get("home_unpinned",[]).has(member):preferred[member]=true
    for member in saved.get("separate",[]):
        if not prefs.get("home_unpinned",[]).has(member):preferred[member]=true
    return preferred

func _contents(anchor:String) -> Array:
    if visible.has(anchor):return visible[anchor].all.duplicate()
    # Preserve dormant members even if only one is installed right now.
    for group in _config.groups:
        if group.members.has(anchor):return group.members.duplicate()
    return [anchor]

func _rewrite(members:Array,label:String,removed:Array,anchor:String) -> Dictionary:
    var retained:Array=[]
    var separate:Array=_config.separate.duplicate()
    for group in _config.groups:
        var involved:=false
        for k in group.members:
            if members.has(k) or removed.has(k):involved=true
        if not involved:retained.append(group.duplicate(true))
    for key in members:separate.erase(key)
    if members.size()>=2 or (members.size()==1 and removed.is_empty()):
        retained.append({"members":members,"title":label,"anchor":anchor if members.has(anchor) else members.front()})
    else:removed.append_array(members)
    for key in removed:
        if not separate.has(key):separate.append(key)
    return {"groups":retained,"separate":separate}

func join(source:String,dest:String) -> Dictionary:
    if source==dest or not records.has(source) or not records.has(dest):return {}
    var members:=_contents(dest)
    for key in _contents(source):
        if members.has(key):return {}
        members.append(key)
    var label:String=visible[dest].title if visible.has(dest) else DEFAULT_NAME
    return _rewrite(members,label,[],dest)

func change(anchor:String,op:String,item:String="") -> Dictionary:
    if not visible.has(anchor):return {}
    var label:String=visible[anchor].title
    var members:=_contents(anchor)
    match op:
        "rename":
            label=item.strip_edges()
            if label.is_empty() or label.length()>36 or label!=label.strip_escapes() or label==visible[anchor].title:return {}
        "extract":
            if not members.has(item):return {}
            members.erase(item)
            return _rewrite(members,label,[item],anchor)
        "dissolve":return _rewrite([],label,members,anchor)
        "earlier","later":
            var at:=members.find(item)
            if at<0:return {}
            var dest:=at+(-1 if op=="earlier" else 1)
            if dest<0 or dest>=members.size():return {}
            members.remove_at(at)
            members.insert(dest,item)
        _:return {}
    return _rewrite(members,label,[],anchor)

# FVPROV1 5929 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI4MDk4N2YxMWRlYjdkYjk2ZTE5YzI0NzA2ZDdjY2RhYTIzYWY3YWE1NzI3MGIxZjc0N2QyYjk4YjUyMzQ1OWUyIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL2xpdmVfZm9sZGVycy5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6ImI0ZTE3NTBhOTA5ZmIyMDE5MmRhMjAzMGVkMTBiNjdkOGY4ZWU1NDg1MjI2OTE5OTUyNTFiOTE1ODMwODZjMTk0ZGJkYjQyNDc3OGMyMWQ4NTMyYTc0M2MwY2MxNmRlNDhmYzRkYzJlYjE4NzRjNTgxOTU4NWQ4MTRiMTQ2MjA0In1dfV0= FVPROV1-END
