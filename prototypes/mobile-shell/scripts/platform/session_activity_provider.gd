# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Implemented by a trusted local compositor/session host. Native Window focus
## does not identify an OS lockscreen or a foreground external client.
signal state_received(state: Dictionary)
signal disconnected(reason: String)
func begin(_owner_epoch: String) -> bool: return false
func revoke(_owner_epoch: String,_reason: String) -> void: pass
func poll(_delta: float) -> void: pass
