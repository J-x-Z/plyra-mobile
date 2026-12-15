# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Replaceable storage interface. No filesystem access unless explicitly selected.
var value: Dictionary = {}
var fail_next := false
func read() -> Dictionary: return {"error": OK, "value": value.duplicate(true)}
func commit(document: Dictionary) -> Error:
    if fail_next:
        fail_next = false
        return ERR_FILE_CANT_WRITE
    value = document.duplicate(true)
    return OK
