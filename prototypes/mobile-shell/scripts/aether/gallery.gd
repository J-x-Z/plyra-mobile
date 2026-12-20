# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Stable Plyra names are separate from the upstream shader/ABI keys.
## In particular, "eclipse" has always been the original black hole.
const API=preload("res://scripts/aether/veil.gd")
const TITLES:={
    "silk":"流光","tide":"潮汐","eclipse":"星环","polar":"极夜","veil":"岚光","ink":"墨潮",
    "av_roses":"花信","av_pelagia":"浮灯","av_eclipse":"隐曜",
    "av_hopf":"连理","av_surge":"弧光","av_dunes":"金汐",
    "av_moth":"镜蝶","av_crown":"星冕","av_bloom":"夜蔷",
    "av_prism":"分光","av_ray":"夜航","av_poles":"极弦",
    "av_taiji":"两仪","av_sigil":"星枢","av_selene":"月汐",
    "av_strata":"千岫","av_aurora":"极绸","av_porcelain":"瓷息",
    "av_aria":"弦金","av_shoal":"浅屿",
}
# Point budget, initial phase in seconds, portrait fit and exposure.
const SPATIAL:={
    "av_roses":[380000, 6.0, 1.0, 1.03],
    "av_pelagia":[250000, 15.0, 1.15, 1.41],
    "av_eclipse":[320000, 4.0, 0.88, 1.09],
    "av_hopf":[260000, 81, 0.91, 1.98],
    "av_surge":[245000, 4.0, 1.0, 2.44],
    "av_dunes":[390000, 3.0, 1.38, 1.79],
    "av_moth":[275000, 10.0, 0.87, 1.57],
    "av_crown":[270000, 16.0, 0.96, 1.78],
    "av_bloom":[340000, 3.0, 0.99, 1.12],
    "av_prism":[288000, 4.0, 1.06, 1.2],
    "av_ray":[295000, 9.0, 0.83, 1.48],
    "av_poles":[305000, 17.0, 0.92, 1.98],
    "av_taiji":[395000, 0.0, 0.96, 1.42],
    "av_sigil":[21800, 0.0, 1.0, 1.18],
}
const CLASSIC:={
    "av_selene":12.25,
    "av_strata":32.5,
    "av_aurora":23.75,
    "av_porcelain":4.5,
    "av_aria":14.625,
    "av_shoal":7.75,
}
const LIGHT:=["av_shoal","av_porcelain"]
static var _checked:=false
static var _enabled:=false
static var _covers:={}
static var _programs:={}

static func has(key:Variant)->bool:
    return key is String and (SPATIAL.has(key) or CLASSIC.has(key))

static func available()->bool:
    if _checked:return _enabled
    _checked=true
    var args:=OS.get_cmdline_user_args()
    if not ProjectSettings.get_setting("application/plyra/resource_pack",false) and "--verify" not in args:return false
    if args.count("--plyra-pack")!=1:return false
    for arg in args:
        if arg.begins_with("--plyra-pack") and arg!="--plyra-pack":return false
    var at:=args.find("--plyra-pack")+1
    _enabled=at<args.size() and API.load_for_plyra(args[at])
    return _enabled

static func keys()->Array:
    if not available():return []
    return SPATIAL.keys()+CLASSIC.keys()

static func shader(key:String)->Shader:
    if not has(key) or not available():return null
    if not _programs.has(key):
        _programs[key]=load("res://shaders/aether/"+key.trim_prefix("av_")+".gdshader")
    return _programs[key]

static func cover(key:String)->Texture2D:
    if not has(key):return null
    if not _covers.has(key):
        var raw:=FileAccess.get_file_as_bytes("res://assets/backgrounds/aether/"+key.trim_prefix("av_")+".jpg")
        var image:=Image.new()
        if image.load_jpg_from_buffer(raw)!=OK:return null
        # Keep the twenty-card grid below 10 MiB including mipmaps in RGBA8.
        # The live preview and Home render from the field at their own size.
        if image.get_width()>336:image.resize(336,256,Image.INTERPOLATE_BILINEAR)
        image.generate_mipmaps()
        _covers[key]=ImageTexture.create_from_image(image)
    return _covers[key]

# FVPROV1 3399 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIwY2JjNjU1NDcxMTBkMzA5YmE0MmE4ZTViMGMzNjQ5NTRkODNhNGE2ODU4NzRhZjUxM2U4ZmUwMzhhYjViMTA3IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMCIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTIwVDE1OjQ1OjAwWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yMCIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NjcmlwdHMvYWV0aGVyL2dhbGxlcnkuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiI5MDNjNWM3Y2IyYmU1MjE1MzE2NjlkM2Q2NmRhNGRjNTA0ZWZjYjM2MGQxY2QwYjRhZjA3NGI2NzBiMzJiNzEyOTVkNTAwODliMjE1YmQ3YWUyZDNmNWRjZjA3ZjE4YjA3YzQ3Yjc2NTY0YzE1ODQyZWQ0Yjg2Mjk3MDc0ZDkwNyJ9XX1d FVPROV1-END
