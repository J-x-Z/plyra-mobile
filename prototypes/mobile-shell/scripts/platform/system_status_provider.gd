# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Trusted in-process platform adapter, never a chat/message or launch authority.
## Subclass on the target device; default methods perform no I/O or controls.
## Signals and methods belong to the main thread. Marshal worker data first.
## v1 retains four capabilities and boolean/percentage controls. Optional v2
## adds volume.write_mute with {muted: bool}, network_selection and audio_output
## with bounded {items: [{id, label}], selected: id}. Selection commands contain
## an already authorized opaque ID only, never a password, command or device path.
## v3 adds BlueZ devices and explicitly requested Wi-Fi scans/joins. Only
## a new Wi-Fi join carries a password, through the single local pipe write.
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

# FVPROV1 1354 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI5NTQwZTRmZGFmYjNjM2E5NDYyMDEzYWE2YWQ1N2JjODQ1YjZkMmE0NzZlY2NhYmI2MzExNGE1YmY4ODhhYTM4IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjZUMTI6MDI6NTJaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjI2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3BsYXRmb3JtL3N5c3RlbV9zdGF0dXNfcHJvdmlkZXIuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiIwNTA5ODU2ZDY2MmRlNzY5NTAyOGQxNGRlNzk1NzI4ZGE4Y2ZhNDk3OTFmYmRmMjhjMTI2YmI5OGZhYWYyNzM2YzEyY2FmOTExNDBmMDUxZjcyMDU5NjQ5MzliNzJjMmE1ZDFkZmI0Mjk4YTk1NzNiYTdkZjgxMjk2ZGNlMGQwNyJ9XX1d FVPROV1-END
