# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Read-only system counters. No process lists, IPC, external commands or
## write capabilities. File accesses run off the UI thread. Keep missing
## measurements distinct from a legitimate zero.
const ROOT:="/sys/class/thermal/"

static func _read(file:String) -> String:
    if not FileAccess.file_exists(file):return ""
    var source:=FileAccess.open(file,FileAccess.READ)
    if source==null:return ""
    # procfs advertises length zero. Read the prefix rather than get_as_text.
    return source.get_buffer(4096).get_string_from_ascii()

static func cpu_ticks(line:String) -> Array[int]:
    var parts:=line.get_slice("\n",0).split(" ",false)
    if parts.size()<5 or parts[0]!="cpu":return []
    var counters:Array[int]=[]
    for i in range(1,9):
        if i>=parts.size():counters.append(0)
        elif parts[i].is_valid_int() and parts[i].to_int()>=0:counters.append(parts[i].to_int())
        else:return []
    return counters

static func busy(prev:Array,current:Array) -> float:
    if prev.size()!=8 or current.size()!=8:return -1.
    var sum:=0
    var work:=0
    for i in 8:
        var delta:int=current[i]-prev[i]
        # Reset, hotplug, or a backwards iowait counter: take a new baseline.
        if delta<0:return -1.
        sum+=delta
        if i!=3 and i!=4:work+=delta
    return float(work)/sum if sum>0 else -1.

static func memory(raw:String) -> Dictionary:
    var values:={}
    for line in raw.split("\n"):
        var key:=line.get_slice(":",0)
        if key not in ["MemTotal","MemAvailable"]:continue
        var pair:=line.get_slice(":",1).strip_edges().split(" ",false)
        if pair.size()==2 and pair[1]=="kB" and pair[0].is_valid_int():values[key]=pair[0].to_int()
    if not values.has("MemTotal") or not values.has("MemAvailable"):return {}
    if values.MemTotal<=0 or values.MemAvailable<0 or values.MemAvailable>values.MemTotal:return {}
    var used:int=values.MemTotal-values.MemAvailable
    return {"used":used*1024,"total":values.MemTotal*1024,"load":float(used)/values.MemTotal}

static func _thermal_source() -> String:
    if not DirAccess.dir_exists_absolute(ROOT):return ""
    var secondary:=""
    for folder in DirAccess.get_directories_at(ROOT):
        if not folder.begins_with("thermal_zone") or not folder.trim_prefix("thermal_zone").is_valid_int():continue
        var kind:=_read(ROOT+folder+"/type").strip_edges().to_lower()
        if kind.begins_with("cpu") or kind in ["x86_pkg_temp","mtktscpu","tsens_tz_cpu"]:return folder
        if kind.begins_with("soc"):secondary=folder
    return secondary

static func celsius(raw:String) -> float:
    var text:=raw.strip_edges()
    if not text.is_valid_int():return NAN
    var value:=text.to_int()
    return value*.001 if value>=-40000 and value<=150000 else NAN

static func snapshot(zone:String) -> Dictionary:
    var data:={}
    if OS.get_name()=="Linux":
        data.ticks=cpu_ticks(_read("/proc/stat"))
        data.memory=memory(_read("/proc/meminfo"))
        if zone=="?":zone=_thermal_source()
        data.zone=zone
        if not zone.is_empty():
            var value:=celsius(_read(ROOT+zone+"/temp"))
            if is_finite(value):
                data.temp=value
                data.sensor=_read(ROOT+zone+"/type").strip_edges().left(26)
    return data
