# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Trusted in-process platform adapter, never a chat/message or launch authority.
## Subclass on the target device; default methods perform no I/O or controls.
## Signals and methods belong to the main thread. Marshal worker data first.
## v1 retains four capabilities and boolean/percentage controls. Optional v2
## adds volume.write_mute with {muted: bool}, network_selection and audio_output
## with bounded {items: [{id, label}], selected: id}. Selection commands contain
## an already authorized opaque ID only, never a password, command or device path.
## Emit the same protocol version in its request's control result; fresh observed
## status, rather than the ACK, remains the only authority for displayed values.
signal status_received(event: Dictionary)
signal control_received(event: Dictionary)
signal disconnected(reason: String)

func begin(_owner_epoch: String) -> bool:
	return false

func submit(_request: Dictionary) -> bool:
	return false

func revoke(_owner_epoch: String, _reason: String) -> void:
	# Idempotently retire this session's subscriptions and pending requests only.
	pass

func poll(_now_ms: int) -> void:
	pass
