# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Physical QWERTY positions for wl_keyboard. Text goes through text-input-v3,
## never through a guessed key sequence.
const FIXED = {
    KEY_ESCAPE:1, KEY_BACKSPACE:14, KEY_TAB:15, KEY_ENTER:28, KEY_SPACE:57,
    KEY_CAPSLOCK:58, KEY_NUMLOCK:69, KEY_SCROLLLOCK:70, KEY_KP_ENTER:96,
    KEY_KP_DIVIDE:98, KEY_KP_MULTIPLY:55, KEY_KP_SUBTRACT:74, KEY_KP_ADD:78,
    KEY_KP_PERIOD:83, KEY_KP_0:82, KEY_KP_1:79, KEY_KP_2:80, KEY_KP_3:81,
    KEY_KP_4:75, KEY_KP_5:76, KEY_KP_6:77, KEY_KP_7:71, KEY_KP_8:72, KEY_KP_9:73,
    KEY_HOME:102, KEY_UP:103, KEY_PAGEUP:104, KEY_LEFT:105, KEY_RIGHT:106,
    KEY_END:107, KEY_DOWN:108, KEY_PAGEDOWN:109, KEY_INSERT:110, KEY_DELETE:111,
    KEY_F11:87, KEY_F12:88, KEY_PRINT:99, KEY_PAUSE:119, KEY_MENU:127
}
const ROWS = {2:"1234567890-=",16:"QWERTYUIOP[]",30:"ASDFGHJKL;'\u0060",43:"\\ZXCVBNM,./"}

static func evdev(key: Dictionary) -> int:
    var code:=int(key.physical_keycode)
    if code==0: code=int(key.keycode)
    var right:=int(key.location)==KEY_LOCATION_RIGHT
    match code:
        KEY_SHIFT: return 54 if right else 42
        KEY_CTRL: return 97 if right else 29
        KEY_ALT: return 100 if right else 56
        KEY_META: return 126 if right else 125
    if code>=KEY_F1 and code<=KEY_F10: return 59+code-KEY_F1
    if FIXED.has(code): return int(FIXED[code])
    if code>0 and code<128:
        var ch:=String.chr(code).to_upper()
        for first in ROWS:
            var offset:int=ROWS[first].find(ch)
            if offset>=0: return first+offset
    return 0
