# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Trusted, in-process language algorithm interface. No executable, path,
## process, network or surrounding-text interface is provided.
signal result_ready(result: Dictionary)
func capabilities() -> Dictionary:
    return {"local":true,"network":false,"context":"composition_only"}
func request(_packet: Dictionary) -> void:
    pass
func cancel(_request_id: int) -> void:
    pass
