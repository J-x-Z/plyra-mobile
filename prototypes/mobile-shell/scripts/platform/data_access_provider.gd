# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Trusted main-thread local adapter, not a portal implementation or RPC authority.
## No default device/file/browser/clipboard I/O. The host must separately own
## real OS consent, fixed-argument URI dispatch and ephemeral file handles.
signal result_received(event: Dictionary)
signal disconnected(reason: String)

func capabilities() -> Dictionary:
	return {"schema": "plyra.mobile.data-access-capabilities", "version": 1, "operations": {"select_file": false, "open_file": false, "open_uri": false, "clipboard_read": false, "clipboard_write": false}}

func begin(_owner_epoch: String) -> bool:
	return false

func submit(_request: Dictionary) -> bool:
	return false

func cancel(_request_id: int, _owner_epoch: String) -> void:
	# Retire this request/dialog only; cancellation does not undo completed OS I/O.
	pass

func release_grant(_grant_id: String, _owner_epoch: String) -> void:
	# Release this adapter's transient handle, never global or persistent permissions.
	pass

func revoke(_owner_epoch: String, _reason: String) -> void:
	# Clear this owner's dialogs, subscriptions and queued sensitive payloads only.
	pass

func poll(_now_ms: int) -> void:
	pass
