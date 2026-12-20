# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
## Headless. Supply the launcher's pack arguments and --require-aether-veil
## for the full collection. Omit the latter to check a missing/invalid module.
const Wallpaper=preload("res://scripts/dynamic_wallpaper.gd")
const Gallery=Wallpaper.Gallery
const API=Gallery.API
const Codec=preload("res://scripts/storage/preferences_codec.gd")
var checks:=0
var failures:Array[String]=[]

func expect(label:String,ok:bool)->void:
    checks+=1
    if not ok:failures.append(label)

func _initialize()->void:
    var enabled:=Gallery.available()
    var choices:=Wallpaper.choices()
    expect("runtime",enabled==("--require-aether-veil" in OS.get_cmdline_user_args()))
    expect("shared catalogue",choices.size()==4+(2 if Wallpaper.Field.available() else 0)+(20 if enabled else 0))
    expect("no alias",Gallery.has("av_eclipse") and not Gallery.has("eclipse"))
    expect("unknown",not Gallery.has("av_../silk") and Gallery.shader("av_invalid")==null)
    var saved:=Codec.default_document()
    for key:String in Gallery.SPATIAL.keys()+Gallery.CLASSIC.keys():
        expect(key+":canonical",key.trim_prefix("av_") in API.KEYS and key in Gallery.TITLES)
        expect(key+":visibility",(key in choices)==enabled and Wallpaper.displayed(key)==(key if enabled else "silk"))
        var write:=Codec.update_known(saved,{"wallpaper":key,"veil_qubits":11})
        expect(key+":legacy",write.ok and write.document.preferences.wallpaper=="silk" and write.document.preferences.get(Codec.FIELD_KEY)==key+"-v1")
        if not write.ok:continue
        var read:=Codec.decode(write.text)
        expect(key+":roundtrip",read.ok and read.preferences.wallpaper==key)
        var update:=Codec.update_known(read.document,{"reduce_motion":true})
        expect(key+":retained",update.ok and update.preferences.wallpaper==key and update.preferences.veil_qubits==11)
        saved=update.document
        if enabled:expect(key+":art",Gallery.shader(key)!=null and Gallery.cover(key)!=null)
    var old:=Codec.update_known(saved,{"wallpaper":"eclipse"})
    expect("original eclipse",old.ok and not old.document.preferences.has(Codec.FIELD_KEY) and old.preferences.wallpaper=="eclipse")
    saved.preferences[Codec.FIELD_KEY]="av_future-v2"
    var future:=Codec.update_known(saved,{"reduce_motion":false})
    expect("unknown preserved",future.ok and future.preferences.wallpaper=="silk" and future.document.preferences[Codec.FIELD_KEY]=="av_future-v2")
    expect("no arbitrary scene",not Codec.update_known(saved,{"wallpaper":"av_file"}).ok)
    var wall:=Wallpaper.new()
    if enabled:
        _native()
        expect("classic",wall.select("av_strata"))
        wall.advance(.1,false,false)
        wall.advance(.1,true,true)
        expect("pause",wall._av_time==0.)
        wall.advance(.1,true,false)
        expect("resume",wall._av_time>0. and wall.material.get_shader_parameter("veil_field").size()==4)
        expect("release",wall.select("silk"))
    else:
        expect("module fallback",not wall.select("av_selene") and wall.kind=="silk" and Gallery.keys().is_empty())
    print("MOBILE_AETHER_VEIL ",JSON.stringify({"enabled":enabled,"choices":choices.size(),"checks":checks,"failures":failures}))
    quit(0 if failures.is_empty() else 1)

func _native()->void:
    expect("API size",API.KEYS.size()==22)
    for key:String in API.KEYS:
        var i:=API.KEYS.find(key)
        var frame:=API.sample_frame(key,2.125)
        expect(key+":bands",frame.size()==(20 if i<14 else 4))
        if frame.is_empty():continue
        var finite:=true
        for band in frame:
            if not band.is_finite():finite=false
        expect(key+":finite",finite)
        expect(key+":movement",frame[0].distance_to(API.sample_band(key,3.25))>.001)
        var period:=120. if i<13 else (40. if i==13 else 2048.)
        expect(key+":wrap",frame[0].is_equal_approx(API.sample_band(key,2.125+period)))
        if i<14 and frame.size()==20:
            var mass:=0.
            for j in range(8,16):mass+=frame[j].dot(Vector4.ONE)
            expect(key+":mass",absf(mass-1.)<.00001)
    expect("clock",is_equal_approx(API.time_effect(8.),.5) and is_equal_approx(API.time_effect(1805.),-.5))
    expect("quiet",API.time_effect(16.)==0. and API.time_effect(1810.)==0.)
    expect("invalid",API.sample_frame("other",0.).is_empty() and API.sample_frame("roses",NAN).is_empty())
    var strokes:PackedFloat32Array=ClassDB.class_call_static(API.API,&"sample_strokes",1.25,432,900)
    expect("sigil",strokes.size()>240 and strokes.size()%12==0)
