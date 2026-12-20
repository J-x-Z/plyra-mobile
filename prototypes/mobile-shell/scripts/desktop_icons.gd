# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Original layered marks for the shell. The vector sources are private constants,
## shared by Start, the library, window controls and notifications. No font
## symbol, downloaded SVG or external application's payload is ever interpreted.
static var _images: Dictionary={}
const SYMBOLS={
    "lock":'<rect x="4" y="10" width="16" height="11" rx="2"/><path d="M7 10V7a5 5 0 0 1 10 0v3M12 14v3"/>',
    "logout":'<path d="M12 4H4v16h8m-2-8h11m-5-5 5 5-5 5"/>',
    "about":'<circle cx="12" cy="12" r="9"/><path d="M11 11h1v5m-1 0h3"/><circle cx="12" cy="7.6" r="1.2" fill="white" stroke="none"/>',
    "session":'<path d="M12 2v10M7.1 5.6a8.6 8.6 0 1 0 9.8 0"/>',
    "bluetooth":'<path d="m5 6 13 11-6 5V2l6 5L5 18"/>',
    "clipboard":'<rect x="8" y="2" width="8" height="4" rx="1.5"/><path d="M8 4H6a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V6a2 2 0 0 0-2-2h-2M8 11h8m-8 5h6"/>',
    "desk_battery":'<rect x="2" y="6.5" width="18" height="11" rx="2.6"/><path d="M22.5 10v4M5 10v4m3-4v4m3-4v4"/>',
    "media":'<path d="M8 17V5l12-2v12M8 9l12-2"/><ellipse cx="5" cy="17.5" rx="3" ry="2.5"/><ellipse cx="17" cy="15.5" rx="3" ry="2.5"/>',
    "tray":'<path d="m4 15 8-8 8 8"/>',
    "photos":'<rect x="3" y="4" width="18" height="16" rx="2"/><circle cx="9" cy="10" r="2"/><path d="m3 18 5-4 3 2 5-5 5 5"/>',
    "phone":'<path d="M8 3 4 3 2.6 6c1.1 7.9 7.5 14.3 15.4 15.4l3-1.4v-4l-5-2-2.3 2.2-5.9-5.9L10 8Z"/>',
    "messages":'<rect x="2" y="5" width="20" height="14" rx="2"/><path d="m3 6 9 7 9-7"/>',
    "contacts":'<path d="M5 2h15v20H5zM2 6h4m-4 6h4m-4 6h4m3-1c0-4 7-4 7 0"/><circle cx="12.5" cy="8.5" r="2.5"/>',
    "star":'<path d="m12 2 3 6.4 7 .8-5.2 5 1.4 7L12 18l-6.2 3.2 1.4-7-5.2-5 7-.8Z"/>',
    "camera":'<path d="M2 7h5l2-3h6l2 3h5v13H2Z"/><circle cx="12" cy="13" r="4"/>',
    "weather":'<path d="M6 21a4 4 0 0 1 0-8 6 6 0 0 1 11-1 4.5 4.5 0 1 1 1 9H6Zm7-15a3.5 3.5 0 1 1 6 3M15 1h1m6 3v1m-13-3 1 1"/>',
    "swap":'<path d="M4 7h16l-4-4M20 17H4l4 4"/>',
    "calendar":'<rect x="3" y="4" width="18" height="17" rx="1"/><path d="M7 2v5M17 2v5M3 10h18M7 14h1m3 0h1m3 0h1m-9 3h1m3 0h1"/>',
    "performance":'<path d="M2 13h5l3-9 4 16 3-7h5"/>',
    "calculator":'<rect x="4" y="2" width="16" height="20" rx="3"/><path d="M8 6.5h8M8 11h.15M12 11h.15M16 11h.15M8 14.5h.15M12 14.5h.15M16 14.5V18M8 18h.15M12 18h.15"/>',
    "feather":'<path d="M3 21 16 8M6 18v-5.5L14.5 4a4 4 0 0 1 5.6 5.6L17.7 12H14l1.9 1.9-4.1 4.1H6z"/>',
    "folder":'<path d="M2 6a2 2 0 0 1 2-2h5l2 2h9a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2ZM2 10h20"/>',
    "chat":'<path d="M3 5q0-2 2-2h14q2 0 2 2v11q0 2-2 2h-8l-6 4v-4q-2 0-2-2zM8 10.5h.2m3.8 0h.2m3.8 0h.2"/>',
    "terminal":'<rect x="2" y="4" width="20" height="16" rx="3"/><path d="m6 9 3 3-3 3m6 0h5"/>',
    "wall":'<rect x="5" y="2" width="14" height="20" rx="3"/><path d="m5 16 5-5 3 3 2-2 4 4m-5-9h.2"/>',
    "grip":'<path d="M4 9h16M4 15h16"/>',
    "headset":'<path d="M3 14v-2a9 9 0 0 1 18 0v2"/><rect x="3" y="12" width="5" height="8" rx="2"/><rect x="16" y="12" width="5" height="8" rx="2"/>',
    "gear":'<path d="m14.8 4.4 2.7-.5 2.6 2.6-.5 2.7L22 11v2l-2.4 1.8.5 2.7-2.6 2.6-2.7-.5L13 22h-2l-1.8-2.4-2.7.5-2.6-2.6.5-2.7L2 13v-2l2.4-1.8-.5-2.7 2.6-2.6 2.7.5L11 2h2z"/><circle cx="12" cy="12" r="3.3"/>',
    "options":'<circle cx="12" cy="5" r="1.8" fill="white" stroke="none"/><circle cx="12" cy="12" r="1.8" fill="white" stroke="none"/><circle cx="12" cy="19" r="1.8" fill="white" stroke="none"/>',
    "up":'<path d="m5 15 7-7 7 7"/>',
    "blur":'<path d="M12 2C9 6 5 10 5 14a7 7 0 0 0 14 0c0-4-4-8-7-12zM8.4 14.4a3.6 3.6 0 0 0 3.6 3.3"/>',
    "glass":'<rect x="3" y="3" width="12" height="13" rx="2.4"/><rect x="9" y="8" width="12" height="13" rx="2.4"/>',
    "monitor":'<rect x="2" y="3.5" width="20" height="14" rx="2"/><path d="M12 18v3M8 21h8"/>',
    "signal":'<path d="M4 20v-3m5 3v-8m5 8V7m5 13V3"/>',
    "speaker":'<rect x="5" y="2" width="14" height="20" rx="2"/><circle cx="12" cy="14" r="4"/><path d="M12 6h.1"/>',
    "link":'<path d="M9 8 6 8a4 4 0 0 0 0 8h3m6-8h3a4 4 0 0 1 0 8h-3M8 12h8"/>',
    "battery":'<rect x="1.8" y="6.2" width="18.8" height="11.6" rx="3"/><path d="M23 10v4"/><rect x="4.5" y="9" width="9.5" height="6" rx="1.4" fill="#ffffff" stroke="none"/>',
    "archive":'<rect x="2" y="4" width="20" height="4.5" rx="1.3"/><path d="M4 9v10q0 1.5 1.5 1.5h13Q20 20.5 20 19V9m-11 4h6"/>',
    "document":'<path d="M6 2.5h8l5 5v12a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2v-15a2 2 0 0 1 2-2zM14 3v5h5M8 12h7m-7 4h5"/>',
    "export":'<path d="M8 9H5q-2 0-2 2v8q0 2 2 2h14q2 0 2-2v-8q0-2-2-2h-3M12 15V2m-5 5 5-5 5 5"/>',
    "erase":'<path d="M9 5h10q3 0 3 3v8q0 3-3 3H9l-7-7Z"/><path d="m11 9 6 6m0-6-6 6"/>',
    "search":'<circle cx="10.5" cy="10.5" r="6.8"/><path d="m15.6 15.6 5.2 5.2"/>',
    "controls":'<rect x="2" y="3.5" width="20" height="6.5" rx="3.25"/><rect x="2" y="14" width="20" height="6.5" rx="3.25"/><circle cx="5.4" cy="6.75" r="1" fill="white"/><circle cx="18.6" cy="17.25" r="1" fill="white"/>',
    "menu":'<path d="M4 6h16M4 12h16M4 18h16"/>',
    "library":'<rect x="3" y="3" width="7" height="7" rx="2"/><rect x="14" y="3" width="7" height="7" rx="2"/><rect x="3" y="14" width="7" height="7" rx="2"/><rect x="14" y="14" width="7" height="7" rx="2"/>',
    "workspace":'<rect x="2" y="3.5" width="15" height="13" rx="3"/><path d="M7 20.5h11a4 4 0 0 0 4-4v-9"/>',
    "bell":'<path d="M3.5 17c1.7-2 2.3-3 2.3-7a6.2 6.2 0 0 1 12.4 0c0 4 .6 5 2.3 7 .4.6.1 1.3-.8 1.3H4.3c-.9 0-1.2-.7-.8-1.3ZM9.8 21a3 3 0 0 0 4.4 0M12 2v1.1"/>',
    "back":'<path d="m15.5 4-8 8 8 8"/>',
    "next":'<path d="m8.5 4 8 8-8 8"/>',
    "down":'<path d="m4 8 8 8 8-8"/>',
    "close":'<path d="M6 6l12 12M18 6 6 18"/>',
    "add":'<path d="M12 4v16M4 12h16"/>',
    "minus":'<path d="M4 12h16"/>',
    "check":'<path d="m3.5 12 5.5 5.5 11-12"/>',
    "expand":'<path d="M4 10V4h6m4 0h6v6m0 4v6h-6m-4 0H4v-6"/>',
    "pin":'<path d="M8.5 4 20 15.5m-9.6-9.6-4 5.4-3.3.8-.5 1 8.3 8.3 1-.5.8-3.3 5.4-4M7 17l-5 5"/>',
    "pinned":'<path d="M8.5 4 20 15.5m-9.6-9.6-4 5.4-3.3.8-.5 1 8.3 8.3 1-.5.8-3.3 5.4-4Z" fill="white"/><path d="M7 17l-5 5"/>',
    "edit":'<path d="m14 6 4 4M4 16 16 4a2.8 2.8 0 0 1 4 4L8 20l-5 1Z"/>',
    "sun":'<circle cx="12" cy="12" r="4.5"/><path d="M12 1v3m0 16v3M1 12h3m16 0h3M4 4l2 2m12 12 2 2M4 20l2-2M20 4l-2 2"/>',
    "moon":'<path d="M20.4 15.4A9 9 0 0 1 8.6 3.6a9 9 0 1 0 11.8 11.8Z" fill="white"/>',
    "motion":'<path d="M2 8h5M4 12h4M2 16h5"/><circle cx="15" cy="12" r="6.4"/><path d="M13.6 10 17 12l-3.4 2Z" fill="white"/>',
    "contrast":'<circle cx="12" cy="12" r="9"/><path d="M12 3a9 9 0 0 0 0 18Z" fill="white"/>',
    "wifi":'<path d="M2 8a15 15 0 0 1 20 0M5.6 12a9.6 9.6 0 0 1 12.8 0M9 16a4.5 4.5 0 0 1 6 0"/><circle cx="12" cy="19.7" r=".85" fill="white"/>',
    "volume":'<path d="M2 9h4l5-5v16l-5-5H2zM15 8q4 4 0 8M18 5q7 7 0 14"/>',
    "mute":'<path d="M2 9h4l5-5v16l-5-5H2zM16 9l6 6M22 9l-6 6"/>',
    "home":'<path d="M2 11 12 2l10 9M5 10v10h5v-6h4v6h5V10"/>',
    "photo":'<rect x="2" y="3.5" width="20" height="17" rx="4"/><circle cx="8" cy="9" r="1.7"/><path d="m3 18 5-5 2.5 2.5 5.5-6 5 5"/>',
    "keyboard":'<rect x="1" y="5" width="22" height="14" rx="3"/><path d="M5 9h.1M8.5 9h.1M12 9h.1M15.5 9h.1M19 9h.1M5 12h.1M8.5 12h.1M12 12h.1M15.5 12h.1M19 12h.1M7 15.4h10"/>',
    "more":'<circle cx="5" cy="12" r="1" fill="white"/><circle cx="12" cy="12" r="1" fill="white"/><circle cx="19" cy="12" r="1" fill="white"/>',
    "send":'<path d="M3 11.5 21 3l-8 18-2.6-7.2ZM10.4 13.8 21 3"/>',
    "globe":'<circle cx="12" cy="12" r="10"/><ellipse cx="12" cy="12" rx="4.3" ry="10"/><path d="M2 12h20M4.5 6h15m-15 12h15"/>',
    "refresh":'<path d="M20 4v6h-6M4 20v-6h6M3 10a9 9 0 0 1 16-3l1 3m1 4a9 9 0 0 1-16 3l-1-3"/>',
    "trash":'<path d="M3 6h18M9 6V3h6v3M5 6l1 15h12l1-15M10 10v7m4-7v7"/>',
    "info":'<circle cx="12" cy="12" r="9.5"/><path d="M12 10v7M12 7h.1"/>',
    "save":'<path d="M12 3v12m-5-5 5 5 5-5M3 15v5h18v-5"/>',
    "time":'<circle cx="12" cy="12" r="9.5"/><path d="M12 6v6l4 2.5"/>',
}

static func symbol(key: String,size: int=24) -> Texture2D:
    var identity:=key if SYMBOLS.has(key) else "library"
    var px:=clampi(size,10,192)
    var name: String="symbol:%s:%d"%[identity,px]
    if _images.has(name): return _images[name]
    var svg: String='<svg width="%d" height="%d" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><g fill="none" stroke="white" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">%s</g></svg>'%[px,px,SYMBOLS[identity]]
    return _render(name,svg,1.0)

static func _render(key: String,svg: String,scale: float) -> Texture2D:
    var image:=Image.new()
    if image.load_svg_from_string(svg,scale)!=OK:
        push_error("Invalid built-in vector "+key)
        return null
    if scale>1.0: image.generate_mipmaps()
    var result:=ImageTexture.create_from_image(image)
    if _images.size()>160: _images.clear()
    _images[key]=result
    return result

static func _gradient(identity: String,a: String,b: String,c: String) -> String:
    return '<linearGradient id="%s" x1="0" y1="0" x2=".22" y2="1"><stop stop-color="#%s"/><stop offset=".56" stop-color="#%s"/><stop offset="1" stop-color="#%s"/></linearGradient>'%[identity,a,b,c]

static func window_command(key:String,px:int) -> Texture2D:
    var close:=key=="close"
    var cache_key:="window:%s:%d"%[key,px]
    if _images.has(cache_key):return _images[cache_key]
    # Alpha-only marks. All states inherit their ink from the title bar.
    var glyph:='<path d="M6 6l12 12M18 6 6 18"/>' if close else '<rect x="5.5" y="5.5" width="13" height="13" rx=".8"/>'
    var svg:='<svg width="%d" height="%d" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'%[px,px]
    return _render(cache_key,svg+'<g stroke="white" fill="none" stroke-width="1.65" stroke-linecap="square">'+glyph+'</g></svg>',1.0)


static func badge(key:String) -> Texture2D:
    if _images.has(key):return _images[key]
    var hue:=float(abs(key.hash())%360)/360
    var a:=Color.from_hsv(fposmod(hue+.03,1),.45,1).to_html(false)
    var b:=Color.from_hsv(hue,.68,.8).to_html(false)
    var c:=Color.from_hsv(fposmod(hue-.07,1),.87,.56).to_html(false)
    var shape:='<rect x="7" y="7" width="114" height="114" rx="10" fill="url(#shell)" stroke="#ffffff" stroke-opacity=".6" stroke-width="1.5"/>'
    return _render(key,'<svg width="128" height="128" viewBox="0 0 128 128" xmlns="http://www.w3.org/2000/svg"><defs>'+_gradient("shell",a,b,c)+'</defs>'+shape+'</svg>',1.5)


# The same folded, rectilinear silhouettes scale from a 39 dp list entry
# to a wide lens. Cutouts remain transparent on a glass face.
const MARKS={
    "weather":'<path d="M34 21a10 10 0 1 1 16 11M44 3V9M60 10l-5 5M56 24h6M28 9l5 5" stroke="FOLD"/><path d="M15 54a11 11 0 0 1-1-22A16 16 0 0 1 44 33a11 11 0 1 1 4 21Z"/>',
    "phone":'<path d="M11 7H22L28 20L21 27Q26 37 37 43L44 36L57 42V53L51 58Q15 53 6 14Z"/><path stroke="FOLD" d="M37 8Q54 10 56 27M36 18Q45 19 46 28"/>',
    "messages":'<path d="M5 14H59V50H5ZM6 15L32 35L58 15"/><path d="M12 43L24 33M40 33L52 43" stroke="FOLD"/>',
    "contacts":'<path d="M12 6H55V58H12ZM23 47V44C23 34 44 34 44 44V47"/><circle cx="33.5" cy="24" r="7.5"/><path d="M5 17H19M5 32H19M5 47H19" stroke="FOLD"/>',
    "camera":'<path d="M5 19H18L24 10H40L46 19H59V53H5ZM11 25H18"/><circle cx="32" cy="34" r="12"/><path d="M26 34A6 6 0 0 1 32 28M47 25H53" stroke="FOLD"/>',
    "calendar":'<path d="M6 11H58V57H6ZM6 24H58M18 5V17M46 5V17"/><path d="M14 34H19M29 34H34M44 34H49M14 46H19M29 46H34" stroke="FOLD"/>',
    "converter":'<path d="M6 20H56L44 8M58 44H8L20 56"/><path d="M6 28V35M16 28V32M26 28V35M36 28V32M46 28V35M56 28V32" stroke="FOLD"/>',
    "performance":'<path d="M6 31V14L16 6H56V31M56 42V49L47 58H6V42"/><path d="M2 34H17L24 18L36 47L43 31H62" stroke="FOLD"/>',
    "notes":'<path d="M12 5H38L52 19V59H12ZM38 5V19H52M21 29H43M21 38H43M21 47H35"/><path fill="FOLD" stroke="none" d="M38 5L52 19H38Z"/>',
    "chat":'<path d="M5 10H45V37H25L13 47V37H5Z"/><path stroke="FOLD" fill="FOLD" fill-opacity=".35" d="M32 46H41L50 54V46H59V20H53"/><path d="M14 20H36M14 28H28"/>',
    "files":'<path d="M6 52V12H24L30 18H53V26M6 52H51L59 26H14Z"/><path fill="FOLD" fill-opacity=".35" stroke="none" d="M14 26H59L51 52H6Z"/>',
    "photos":'<path d="M6 11H58V53H6ZM6 47L21 32L32 42L44 28L58 43"/><path d="M6 47L21 32L32 42L44 28L58 43V53H6Z" fill="FOLD" stroke="none" fill-opacity=".42"/><circle fill="FOLD" stroke="none" cx="21" cy="22" r="5"/>',
    "terminal":'<path d="M5 11H59V53H5ZM15 22L26 32L15 42"/><path d="M32 42H48" stroke="FOLD"/>',
    "calculator":'<path d="M6 18H26M16 8V28M38 18H58M8 39L24 55M24 39L8 55"/><path d="M38 42H58M38 51H58" stroke="FOLD"/>',
    "settings":'<path d="M26 5H38L39.5 12L45 14L51 11L58 21L52 27V37L58 43L51 53L45 50L39.5 52L38 59H26L24.5 52L19 50L13 53L6 43L12 37V27L6 21L13 11L19 14L24.5 12Z"/><circle cx="32" cy="32" r="10" stroke="FOLD"/>',
    "clock":'<circle cx="32" cy="32" r="26"/><path d="M32 14V32L45 40" stroke="FOLD"/>',
    "external":'<path d="M7 7H27V27H7ZM37 7H57V27H37ZM7 37H27V57H7ZM37 37H57V57H37Z"/>'
}

static func app(key:String,glass:bool=false) -> Texture2D:
    if not MARKS.has(key):key="external"
    var name:="tile:"+key if glass else "app:"+key
    if _images.has(name):return _images[name]
    var ink:="white" if glass else "#243861"
    var accent:="#aef1ff" if glass else "#1879d7"
    var path:String=MARKS[key].replace("FOLD",accent)
    var svg:='<svg width="128" height="128" viewBox="0 0 64 64" xmlns="http://www.w3.org/2000/svg">'
    svg+='<g fill="none" stroke="%s" stroke-width="3.8" stroke-linejoin="round" stroke-linecap="butt">%s</g>'%[ink,path]
    return _render(name,svg+'</svg>',2.0)

# FVPROV1 13794 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJiOTBhMTZkZmE3Y2Q1OWM2MDFhN2FjMjRmMmNkOTQ1YjcyMGMxN2EyY2I0YTgwMmUwZmRmNmQ3NGQ0MzRkYTViIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL2Rlc2t0b3BfaWNvbnMuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiI1M2M5NTBhNTliMTRhNzBjNDQxN2FmZGYzYjM5YzRkMGMyZWU3NmMyZGVjODgzMDEzMjYzYjE0MmU3NjM0MDBhZTJmOTE4M2I0Yzc5NDAzOTRjM2E5OWI2OTZiZDk0ODM0ODgwM2IyMTdmZDU1Mjg5YWI1NjIyYWQ4YzZjNWQwNSJ9XX1d FVPROV1-END
