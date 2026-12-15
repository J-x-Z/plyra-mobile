# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
const Locale=preload("res://scripts/localization.gd")
const Preferences=preload("res://scripts/storage/preferences_codec.gd")
var checks: Array=[]
var failures:=0
func check(name: String,value: bool) -> void:
    checks.append({"name":name,"passed":value})
    if not value: failures+=1
func _initialize() -> void:
    if "--verify" not in OS.get_cmdline_user_args(): quit(2);return
    check("default_chinese_preserved",Locale.activate("zh_CN") and Locale.text("设置")=="设置")
    check("english_translation_interface",Locale.activate("en") and Locale.text("设置")=="Settings")
    check("terminal_english", Locale.text("运行中") == "Running" and Locale.text("回车") == "Enter" and Locale.text("轻触输入") == "Type here")
    check("built_in_catalogue_and_extensions",Locale.text("系统监视器")=="System monitor" and Locale.text("单位换算")=="Unit converter" and Locale.text("系统设置")=="System settings")
    var too_many:={}
    for n in 513:too_many[str(n)]="test"
    check("external_limit_unchanged",not Locale.install("fr",too_many))
    check("unknown_source_keeps_literal_text",Locale.text("Untranslated fixture")=="Untranslated fixture")
    check("new_user_translation_catalogue",Locale.install("fr",{"设置":"Paramètres"}) and Locale.activate("fr") and Locale.text("设置")=="Paramètres")
    check("catalogue_update_replaces_old_version",Locale.install("fr",{"设置":"Réglages"}) and Locale.text("设置")=="Réglages")
    check("invalid_catalogue_atomic",not Locale.install("fr",{"设置":"bad"+String.chr(0x202e)}) and Locale.text("设置")=="Réglages")
    for locale in ["x","/tmp/en","en\nUS",true,123]: check("invalid_locale_rejected_"+str(locale),not Locale.activate(locale))
    var data:=Preferences.default_document();var known:=Preferences.update_known(data,{"locale":"en"})
    check("language_preference_roundtrip",known.ok and Preferences.decode_bytes(known.text.to_utf8_buffer()).preferences.locale=="en")
    var date:={"year":2026,"month":10,"day":13,"weekday":2}
    Locale.activate("en");check("english_date_has_no_chinese_literal",Locale.date_text(date)=="2026-10-13")
    Locale.activate("zh_CN");check("chinese_date_retained",Locale.date_text(date).contains("星期二"))
    for resource in Locale._catalogues.values(): TranslationServer.remove_translation(resource)
    Locale._catalogues.clear()
    print("MOBILE_LOCALIZATION "+JSON.stringify({"passed":failures==0,"checks":checks,"failures":failures,"complete_english_translation":false}))
    quit(0 if failures==0 else 1)
