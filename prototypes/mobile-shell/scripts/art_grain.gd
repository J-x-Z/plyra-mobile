# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## A fixed FileVeil print for the two original quantum wallpapers.
## All copies use the same four grayscale blocks. No installation or device data.
const BLOCKS := [
    "808c8c7a565c86b074808674626e8cb6747a807a6e748caa868c86807a747a80aa9e928680745c50a4928c8c8c805c447a747486a4a4805c504a5680b0bca480",
    "80747486aaa47a508c807a8c9e92744a8c868086928c74567a747a80868c868056626e7a808ca4b05c6e74747480a4bc868c8c7a5c5c80a4b0b6aa8050445c80",
    "80a4bcb080564a505c80a4a48674747a445c808c8c8c92a4505c748086929eaa807a747a80868c86aa8c746e7a807a74b68c6e6274868074b0865c567a8c8c80",
    "805c445080aab6b0a4805c5c7a8c8c86bca4807474746e5cb0a48c807a6e625680868c86807a747a56748c928680868c4a74929e8c7a808c507aa4aa86747480",
]
const ROWS := [
    "0012320311211232",
    "3333022223300232",
    "0020022000310222",
    "2103111231021311",
    "2303020211332130",
    "0121010312111222",
    "1322033301101203",
    "2011300023121223",
    "3013122033300302",
    "0123211130302210",
    "1033000223330032",
    "0020123230121010",
    "2030000200211110",
    "0002100023320000",
    "0002222210100133",
    "0021231203301111",
]
static var _texture: ImageTexture

static func texture() -> ImageTexture:
    if _texture == null:
        var blocks: Array[Image] = []
        for code: String in BLOCKS:
            blocks.append(Image.create_from_data(8, 8, false, Image.FORMAT_R8, code.hex_decode()))
        var plate := Image.create_empty(128, 128, false, Image.FORMAT_R8)
        for y in ROWS.size():
            for x in ROWS[y].length():
                var block := blocks[ROWS[y].unicode_at(x) - 48]
                plate.blit_rect(block, Rect2i(0, 0, 8, 8), Vector2i(x, y) * 8)
        _texture = ImageTexture.create_from_image(plate)
    return _texture

# FVPROV1 1809 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIzZTM0MWZmZTY2NzM4ZDRkODBjYjUwNGYyMmM5ODA5MmMwNDg4MjNkOTYwMDE1MmQ3MjhkZTExMjNkOTE3NzM2IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL2FydF9ncmFpbi5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6IjFhYmIyOTJjZDQzZjZmMDQwZDZjY2IyOWRjODZmMWQ3MjA1ZmY4YmE3MTQwNTNmYmRkN2VkZmE5MzIwZGM3ZjE5Mzc4NDI4MTU0M2FiMmYxM2I4ZTlhZGQyZmZlNGJhZGY0NDRiZWFmOTUwNzQ4ZDJiMGUzNGFjZjJlZTg1NzA5In1dfV0= FVPROV1-END
