# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## The tile and the full keypad observe one arithmetic session. Never
## transfer a window texture or a keyboard focus token to the Start grid.
signal changed
const VALUES=["AC","±","%","÷","7","8","9","×","4","5","6","−","1","2","3","+","0",".","erase","="]
var entry:="0"
var accumulator:=0.0
var operation:=""
var previous:=""
var previous_arg:=0.0
var replace:=true
var failed:=false
var expression:=""

static func _number(value: float) -> String:
    if not is_finite(value) or absf(value)>=1.0e14: return ""
    if absf(value)<.00000000000005: return "0"
    var digits:=clampi(13-floori(log(absf(value))/log(10.0)),0,14)
    var result:=String.num(value,digits)
    if "." in result:
        while result.ends_with("0"): result=result.left(-1)
        result=result.trim_suffix(".")
    return result

func _error() -> void:
    entry="0";operation="";previous="";expression="";accumulator=0
    failed=true;replace=true

func _apply(op: String,b: float) -> void:
    match op:
        "+": accumulator+=b
        "−": accumulator-=b
        "×": accumulator*=b
        "÷":
            if b==0.0: _error();return
            accumulator/=b
    var formatted:=_number(accumulator)
    if formatted.is_empty(): _error();return
    entry=formatted
    replace=true

func press(key: String) -> void:
    if not VALUES.has(key): return
    if key=="AC" or failed:
        entry="0";accumulator=0;operation="";expression="";previous="";replace=true;failed=false
        if key=="AC" or (not key.is_valid_int() and key!="."): changed.emit();return
    if key.is_valid_int() or key==".":
        if replace: entry="0";replace=false
        if operation.is_empty(): expression="";previous=""
        if key==".":
            if "." not in entry: entry+="."
        elif entry.replace(".","").replace("-","").length()<14:
            if entry in ["0","-0"]: entry=entry.trim_suffix("0")
            entry+=key
    elif key=="erase":
        if not replace:
            entry=entry.left(-1)
            if entry in ["","-"]: entry="0"
    elif key=="±":
        entry=entry.trim_prefix("-") if entry.begins_with("-") else "-"+entry
        replace=false
    elif key=="%":
        var ratio:=entry.to_float()*.01
        entry=_number(accumulator*ratio if operation in ["+","−"] else ratio)
        if entry.is_empty(): _error()
        replace=false
    elif key=="=":
        var op:=operation if not operation.is_empty() else previous
        if not op.is_empty():
            var rhs:=entry.to_float() if not operation.is_empty() else previous_arg
            if operation.is_empty(): accumulator=entry.to_float()
            expression="%s %s %s ="%[_number(accumulator),op,_number(rhs)]
            previous=op;previous_arg=rhs;operation=""
            _apply(op,rhs)
    else:
        if not operation.is_empty() and not replace: _apply(operation,entry.to_float())
        elif operation.is_empty(): accumulator=entry.to_float()
        if not failed:
            operation=key;previous="";expression="%s %s"%[_number(accumulator),key];replace=true
    changed.emit()
