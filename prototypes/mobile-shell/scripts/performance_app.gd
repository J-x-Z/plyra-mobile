# SPDX-License-Identifier: GPL-3.0-only
extends ScrollContainer
const Graph=preload("res://scripts/performance_graph.gd")
const Feed=preload("res://scripts/performance_feed.gd")
const Local=preload("res://scripts/localization.gd")
var _stack:=VBoxContainer.new()
var _description:=Label.new()
var _style:Array=[]
var _source:Feed
var _graphs:Array[Graph]=[]

func _init() -> void:
    name="PerformanceHistory"
    vertical_scroll_mode=ScrollContainer.SCROLL_MODE_SHOW_NEVER
    horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    size_flags_vertical=SIZE_EXPAND_FILL
    _stack.size_flags_horizontal=SIZE_EXPAND_FILL
    add_child(_stack)
    _description.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    _description.text="最近 60 秒 · 每秒更新，仅在查看时采样"
    _stack.add_child(_description)

    # Build the graph frames with the rest of the layout. Only a real
    # window may subscribe to the feed, never a prepared phone view.
    for key in ["cpu","ram","temp","fps","step","heap"]:
        var graph:=Graph.new()
        graph.metric=key
        graph.hide()
        _stack.add_child(graph)
        _graphs.append(graph)

func bind(source:Feed) -> void:
    if _source==source:return
    assert(_source==null)
    _source=source
    _source.watch(self)
    for graph in _graphs:graph.bind(_source,graph.metric)

func configure(unit:float,preferences:Dictionary) -> void:
    _style=[unit,preferences.dark,preferences.reduce_transparency,preferences.reduce_motion]
    _stack.add_theme_constant_override("separation",roundi(12*unit))
    _description.add_theme_font_size_override("font_size",roundi(14*unit))
    _description.add_theme_color_override("font_color",Color("bfcedf") if preferences.dark else Color("21334a"))
    for graph in _graphs:graph.configure.callv(_style)
