# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
## Exact manifest PCKPacker fallback; never included in the development pack.
func _initialize() -> void:
    var arguments := OS.get_cmdline_user_args()
    if arguments.size() != 2: quit(2); return
    if FileAccess.file_exists(arguments[1]) or FileAccess.get_file_as_bytes(arguments[0]).size()>4*1024*1024: quit(2); return
    var parser := JSON.new()
    if parser.parse(FileAccess.get_file_as_string(arguments[0])) != OK or not parser.data is Array: quit(2); return
    if parser.data.is_empty() or parser.data.size()>512: quit(2); return
    var seen: Dictionary={};var total:=0
    for entry in parser.data:
        if not entry is Dictionary or not entry.get("pack_path") is String or not entry.get("source_path") is String: quit(2); return
        var target: String=entry.pack_path
        if not target.begins_with("res://") or target.contains("..") or seen.has(target): quit(2); return
        var source:=FileAccess.open(entry.source_path,FileAccess.READ)
        if source==null or source.get_length()>32*1024*1024: quit(2); return
        total+=source.get_length();seen[target]=true
        if total>256*1024*1024: quit(2); return
    var packer := PCKPacker.new()
    var error := packer.pck_start(arguments[1])
    if error != OK: push_error("pck_start failed: %d" % error); quit(3); return
    var count := 0
    for entry in parser.data:
        if not entry is Dictionary or not entry.get("pack_path") is String or not entry.get("source_path") is String: quit(2); return
        error = packer.add_file(entry.pack_path,entry.source_path)
        if error != OK: push_error("add_file failed: " + entry.pack_path); quit(3); return
        count += 1
    error = packer.flush()
    if error != OK: push_error("PCK flush failed: %d" % error); quit(3); return
    print("MOBILE_PACK_CREATED " + JSON.stringify({"files":count,"input_bytes":total,"method":"exact PCKPacker including only verified import products"}))
    quit(0)
