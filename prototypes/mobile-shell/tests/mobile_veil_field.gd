# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
## No user profile or device needed. Pass the launcher's --plyra-pack and
## --plyra-veil arguments with --require-veil to exercise the native library.
const Wallpaper=preload("res://scripts/dynamic_wallpaper.gd")
const Field=preload("res://scripts/veil_field.gd")
const Codec=preload("res://scripts/storage/preferences_codec.gd")
var checks:=0
var failures:Array[String]=[]

func expect(name:String,ok:bool)->void:
    checks+=1
    if not ok:failures.append(name)

func _initialize()->void:
    var args:=OS.get_cmdline_user_args()
    var enabled:=Field.available()
    var wall:=Wallpaper.new()
    expect("requested runtime",enabled==("--require-veil" in args))
    expect("gallery",("veil" in Wallpaper.choices())==enabled)
    expect("fallback",Wallpaper.displayed("veil")==("veil" if enabled else "silk"))
    expect("other choices",Wallpaper.displayed("tide")=="tide" and not wall.select("veil:file"))
    var prefs:=Codec.update_known(Codec.default_document(),{"wallpaper":"veil","display_size":110})
    expect("legacy-safe wire value",prefs.ok and prefs.document.preferences.wallpaper=="silk")
    expect("read back",Codec.decode(prefs.text).preferences.wallpaper=="veil")
    var other:=Codec.update_known(prefs.document,{"dark":true})
    expect("unrelated edit preserves field",other.preferences.wallpaper=="veil")
    var disabled:=Codec.update_known(prefs.document,{"wallpaper":"silk"})
    expect("explicit switch clears field",disabled.preferences.wallpaper=="silk" and not disabled.document.preferences.has(Codec.FIELD_KEY))
    var legacy:Dictionary=prefs.document.duplicate(true)
    legacy.preferences.wallpaper="polar"
    expect("earlier version changed wallpaper",Codec.encode(legacy).preferences.wallpaper=="polar")
    legacy.preferences.wallpaper="silk"
    legacy.preferences[Codec.FIELD_KEY]={"driver":"untrusted"}
    expect("unknown metadata inert",Codec.encode(legacy).preferences.wallpaper=="silk")
    expect("old width defaults to four",not prefs.preferences.has("veil_qubits") and Field.MIN_QUBITS==4 and Field.MAX_QUBITS==14)
    for invalid in [-1,3,15,4294967300,13.5,NAN,INF,null,"14",true,{}]:
        expect("reject width "+str(invalid),not Codec.update_known(prefs.document,{"veil_qubits":invalid}).ok)
    var invalid_saved:Dictionary=prefs.document.duplicate(true)
    invalid_saved.preferences["veil_qubits"]=15
    var safely_read:=Codec.encode(invalid_saved)
    expect("invalid extension preserves unrelated scale",safely_read.ok and not safely_read.preferences.has("veil_qubits") and safely_read.preferences.display_size==110)
    for n in range(4,15):
        var choice:=Codec.update_known(prefs.document,{"wallpaper":"veil","veil_qubits":n})
        var opened:=Codec.decode(choice.text)
        expect("width survives settings round trip "+str(n),opened.ok and opened.preferences.wallpaper=="veil" and opened.preferences.veil_qubits==n and opened.document.preferences.wallpaper=="silk")
    var ink:=Codec.update_known(prefs.document,{"wallpaper":"ink","veil_qubits":11})
    expect("ink survives legacy-safe save",ink.ok and ink.document.preferences.wallpaper=="silk" and Codec.decode(ink.text).preferences.wallpaper=="ink")
    var back:=Codec.update_known(ink.document,{"wallpaper":"veil"})
    expect("switch fields without losing width",back.preferences.wallpaper=="veil" and back.preferences.veil_qubits==11)
    expect("manual legacy choice clears ink",not Codec.update_known(ink.document,{"wallpaper":"polar"}).document.preferences.has(Codec.FIELD_KEY))
    expect("both skins require native library",("ink" in Wallpaper.choices())==enabled and Wallpaper.displayed("ink")==("ink" if enabled else "silk"))
    expect("availability",wall.select("veil")==enabled)
    if enabled:
        var bad:=args.duplicate()
        for i in bad.size():
            if bad[i].begins_with("--plyra-veil="):bad[i]="--plyra-veil="+"0".repeat(64)
        expect("reject mismatched library",Field._descriptor(bad).is_empty())
        bad=args.duplicate()
        bad.append("--plyra-pack")
        expect("reject duplicate anchor",Field._descriptor(bad).is_empty())
        var low:=Wallpaper.new()
        expect("ink selects its own renderer",low.select("ink",11) and low.material.shader==Wallpaper.INK and low._field.qubits==11)
        var plate: Texture2D = wall.material.get_shader_parameter("art_grain")
        expect("shared artwork grain", plate != null and plate == low.material.get_shader_parameter("art_grain"))
        expect("bounded and static", plate != null and plate.get_size() == Vector2(128,128) and plate == Wallpaper.ArtGrain.texture())
        expect("personal photos keep their own pixels", not Wallpaper.PHOTO.code.contains("art_grain"))
        var tile := preload("res://scripts/glass_tile.gd").new()
        tile.setup("notes", "Notes", 0, true)
        tile.set_wallpaper_contrast(false, false, plate)
        expect("artwork carried by high-quality glass", tile._glass.get_shader_parameter("art_grain") == plate)
        tile.set_wallpaper_contrast(true, false, plate)
        expect("photo always clears artwork", not tile._glass.get_shader_parameter("field_glass") and tile._glass.get_shader_parameter("art_grain") == null)
        tile.set_wallpaper_contrast(false, false)
        expect("other themes have no plate", not tile._glass.get_shader_parameter("field_glass") and tile._glass.get_shader_parameter("art_grain") == null)
        tile.free()
        for i in 40:low.advance(.05,true,false)
        var phase:=low._field_seconds
        low.advance(.1,true,true)
        low.advance(.1,false,false)
        expect("slower field freezes when hidden and reduced",is_equal_approx(phase,.88) and low._field_seconds==phase)
        native_checks(wall)
        bands(wall)
    else:
        expect("no simulation or shader swap",wall.kind=="silk" and wall._field==null)
    print("MOBILE_VEIL ",JSON.stringify({"native":enabled,"checks":checks,"failures":failures}))
    quit(0 if failures.is_empty() else 1)

func native_checks(wall:Wallpaper)->void:
    var initial:Vector4=wall.material.get_shader_parameter("uField")
    expect("three Z moments and pair contrast",initial.distance_to(Vector4(.5795766,.37216884,-.72318509,.10997894))<.00001)
    var field:=Field.new()
    expect("adjacent interpolation",field.at(.0625).distance_to(initial.lerp(field.at(.125),.5))<.00001)
    expect("wrap seam",field.at(2047.999999).distance_to(field.at(2048.000001))<.00001)
    for hz in [24,30,60,90,120,144]:
        var replay:=Wallpaper.new()
        replay.select("veil")
        for frame in 4*hz:replay.advance(1.0/hz,true,false)
        var point:Vector4=replay.material.get_shader_parameter("uField")
        expect("same four seconds at %d Hz"%hz,point.distance_to(field.at(4.))<.00001 and point.distance_to(initial)>.5)
    wall.advance(.05,true,false,.1)
    expect("throttled upload",wall.material.get_shader_parameter("uField")==initial)
    wall.advance(.05,true,false,.1)
    var held:Vector4=wall.material.get_shader_parameter("uField")
    expect("throttled clock",held.distance_to(field.at(.1))<.00001)
    for arg in [[2.,true,true],[2.,false,false],[NAN,true,false],[INF,true,false],[-1.,true,false]]:
        wall.advance(arg[0],arg[1],arg[2])
    expect("frozen",wall.material.get_shader_parameter("uField")==held and is_equal_approx(wall._field_seconds,.1))
    wall.advance(40.,true,false)
    expect("no catchup",is_equal_approx(wall._field_seconds,.2))
    var next:Vector4=wall.material.get_shader_parameter("uField")
    wall.set_view(Vector2(432,900),1.)
    expect("pan independent",wall.material.get_shader_parameter("uPan")>0. and wall.material.get_shader_parameter("uField")==next)
    wall.select("polar")
    for i in 120:wall.advance(1./60.,true,false)
    expect("dormant until reselected",is_equal_approx(wall._field_seconds,.2) and wall.select("veil") and wall.material.get_shader_parameter("uField")==next)

func bands(wall:Wallpaper) -> void:
    expect("wire limit independent of UI",not wall.select("veil",15) and not wall.select("veil",3) and wall._field.qubits==4)
    for n in range(4,15):
        var start:=wall._field_seconds
        var reference:=Field.new()
        var ok:=wall.select("veil",n) and reference.configure(n) and wall._field_seconds==start
        for k in 4:
            var value:Vector4=wall.material.get_shader_parameter(Field.BANDS[k])
            ok=ok and value==reference.at(start,k) and value.is_finite()
            for lane in 4:
                var signal_index:=4*k+lane
                if signal_index>=n:ok=ok and value[lane]==0.
                elif k>0:ok=ok and absf(value[lane]-reference.at(12.,k)[lane])>.00001
        expect("active and unused lanes "+str(n),ok)
    var last:Vector4=wall.material.get_shader_parameter("uDetailC")
    wall.select("veil",4,true)
    expect("crossfade starts at displayed field",wall.material.get_shader_parameter("uDetailC")==last)
    wall.advance(.08,true,false)
    var partial:Vector4=wall.material.get_shader_parameter("uDetailC")
    expect("smooth preview blend",partial.distance_to(last*.5)<.00001)
    wall.select("veil",8,true)
    expect("interrupt remains continuous",wall.material.get_shader_parameter("uDetailC")==partial)
    for i in 3:wall.advance(.08,true,false)
    expect("retired channels cleared",wall.material.get_shader_parameter("uDetailB")==Vector4.ZERO and wall.material.get_shader_parameter("uDetailC")==Vector4.ZERO)
    wall.select("veil",14)
    wall.select("veil",4)
    expect("instant change clears all prior channels",wall.material.get_shader_parameter("uDetailA")==Vector4.ZERO and wall.material.get_shader_parameter("uDetailB")==Vector4.ZERO and wall.material.get_shader_parameter("uDetailC")==Vector4.ZERO)
    for hz in [24,60,120]:
        var replay:=Wallpaper.new()
        replay.select("veil",14)
        for i in 4*hz:replay.advance(1./hz,true,false)
        var edge:Vector4=replay.material.get_shader_parameter("uDetailC")
        expect("14-wire clock at "+str(hz),edge.distance_to(Vector4(-.596476,-.624366,0.,0.))<.00001)
