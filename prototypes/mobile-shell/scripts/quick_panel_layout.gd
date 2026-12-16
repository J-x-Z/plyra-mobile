# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## The layout stores local identifiers only, never the current service's
## permissions, network name, route IDs, callbacks or application commands.
const GROUPS:={
    "links":["网络与音频输出","controls"],
    "performance":["状态概览","performance"],
    "display":["显示调节","sun"],
    "sound":["声音与材质","volume"],
    "shortcuts":["快捷按钮","library"],
    "notices":["通知","bell"]
}
const BUTTONS:={
    "tasks":["后台概览","workspace"],
    "search":["搜索应用","search"],
    "reduce_motion":["减少动效","motion"],
    "reduce_transparency":["减少透明","contrast"],
    "clock":["时钟","time"],
    "calculator":["计算器","calculator"],
    "notes":["笔记","document"],
    "photos":["照片","photo"],
    "tiles":["桌面与磁贴","library"],
    "quality":["轻量模式","feather"],
    "files":["文件","folder"],
    "chat":["聊天","chat"],
    "wallpaper":["壁纸","wall"],
    "apps":["应用与连接","link"],
    "power":["屏幕与电源","battery"],
    "storage":["本机资料","archive"],
    "input":["语言与键盘","keyboard"],
    "appearance":["显示与动效","sun"],
    "terminal":["终端","terminal"]
}
const FACTORY:={
    "groups":["performance","links","display","sound","shortcuts","notices"],
    "buttons":["tasks","search","reduce_motion","reduce_transparency","clock","calculator","notes","photos","tiles","quality","files","chat"]
}

static func valid(value:Variant) -> bool:
    if not value is Dictionary or value.size()!=2:return false
    for key in ["groups","buttons"]:
        var items:Variant=value.get(key)
        var allowed:=GROUPS if key=="groups" else BUTTONS
        if not items is Array or items.is_empty() or items.size()>allowed.size():return false
        if key=="groups" and items.size()!=allowed.size():
            if items.size()!=allowed.size()-1 or "performance" in items:return false
        var seen:={}
        for token in items:
            if not token is String or not allowed.has(token) or seen.has(token):return false
            seen[token]=true
    return true

static func from_preferences(preferences:Dictionary) -> Dictionary:
    var stored:Variant=preferences.get("quick_panel")
    if not valid(stored):return FACTORY.duplicate(true)
    var result:Dictionary=stored.duplicate(true)
    if not "performance" in result.groups:
        result.groups.insert(result.groups.find("links")+1,"performance")
    return result

# FVPROV1 2530 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI5ZDAyOWIyY2Y5Y2RlZjMxOGI3MWY0OTFiZTgxYjcwMjU4MWZlMWU2YzI1NjZjZjEwMGMyYjZjYjViNWNkM2UzIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3F1aWNrX3BhbmVsX2xheW91dC5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6ImU0ZmMxZmMxYjYyMTAwY2U4MDNhMWQwN2NjYzcwZTMyZjgzZTAxODViZTdiOGY4ZDA2M2QxYTBhNWM0NDc3MzFiMzMxZjQ2MzJhOTY0NDlhMGRmOTcwY2JmYzA3ZjVkMGU2ZGEyMTMxMzIwOWVhZDRjMGNlMzMwMjUyMTMxMTBiIn1dfV0= FVPROV1-END
