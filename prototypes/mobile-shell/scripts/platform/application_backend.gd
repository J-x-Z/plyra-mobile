# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Trusted local adapter interface. Defaults never open applications or provide surfaces.
## The packaged Linux adapter opts into this interface explicitly.
## Optional v2 input is explicitly negotiated by version2 capabilities with
## pointer/key/preedit booleans. Legacy lifecycle/frame/touch/text stay version1.
## A v2 success result echoes the exact submitted payload. It is an ACK, not
## evidence that a real Linux window, seat or text-input protocol was connected.
signal event_received(event: Dictionary)
signal frame_received(envelope: Dictionary, texture: Texture2D)
signal capabilities_changed()
# A complete replacement of the presented catalogue only. Never rotate a
# client epoch for installing an unrelated app. Changing capabilities still
# requires capabilities_changed and revokes all prior input leases.
signal catalogue_changed()

func capabilities() -> Dictionary:
    return {"schema":"plyra.mobile.application-capabilities","version":1,"backend_id":"unavailable","revision":1,"available":false,"catalog":false,"launch":false,"focus":false,"show":false,"resize":false,"close":false,"surface":false,"touch":false,"text":false}

func catalogue() -> Array:
    return []

func submit(_request: Dictionary) -> bool:
    return false

func cancel_request(_request_id: int, _epoch: String) -> void:
    pass

func revoke_input(_lease: Dictionary, _reason: String) -> void:
    # Cancel this owner's primary contact and discard its queued input. The lease
    # contains the exact source frame, contact ID and last normalized position.
    # V2 leases additionally have kind=pointer/key/preedit and their exact
    # pointer/key/composition ID. Release only this epoch's owned state; do not
    # synthesize a new press, focus or commit while cancelling.
    # Implementations must be idempotent and cannot grant new focus here.
    pass

func revoke_epoch(_epoch: String, _reason: String) -> void:
    # A real adapter must relinquish input/surface leases and cancel work for this
    # owner epoch. This is not permission to kill unrelated application processes.
    pass

func poll(_delta: float) -> void:
    pass
