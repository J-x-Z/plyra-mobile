# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Plyra tuning, not OEM timings. Inputs are measured from the original
## contact in client pixels or elapsed seconds. No per-frame accumulation.
# Local UI transitions only. Never scale input deadlines, media, timer
# durations, live sensor sampling, wallpaper or the global engine clock.
const SPEEDS:=[75,100,125,150,200]
const DEFAULT_SPEED:=125

static func speed(prefs:Dictionary) -> float:
    var value:Variant=prefs.get("animation_speed",DEFAULT_SPEED)
    if (value is int or value is float) and value in SPEEDS:return float(value)*.01
    return DEFAULT_SPEED*.01

static func multiplier(percent:int) -> String:
    return str(float(percent)*.01)+"×" if percent%100 else str(int(percent/100))+"×"

# The moving reflection is shared across tile sizes. One slow round trip
# crosses the whole handset without a bright pass at every tile seam.
static func home_wave(seconds:float,quiet:bool) -> float:
    return 0.0 if quiet else .78*sin(TAU*fmod(seconds,36.0)/36.0)

static func response(t:float) -> float:
    if t<=0:return 0.0
    if t>=1:return 1.0
    # Lightly underdamped, less than two percent overshoot.
    var x:=t*7.6
    return 1.0-exp(-x)*(cos(5.7*t)+1.333333*sin(5.7*t))

static func lift(travel:float,height:float) -> float:
    var x:=maxf(0.0,travel)/maxf(1.0,height*.26)
    return clampf(1.0-exp(-1.68*x),0.0,1.0)

static func card_pull(source:Rect2,travel:float,horizontal:float) -> Rect2:
    var p:=lift(travel,source.size.y)
    var edge:=source.size*(1.0-.368*p)
    var up:=-source.size.y*(.042*sin(p*PI)+.011*p)
    var signed_x:=source.size.x*.12*tanh(horizontal/maxf(1.0,source.size.x*.36))*p
    return Rect2(source.get_center()+Vector2(signed_x,up)-edge*.5,edge)

static func cascade(t:float,index:int,delay:float=.085) -> float:
    return clampf((t-index*delay)/maxf(.1,1.0-index*delay),0.0,1.0)

static func shade_pull(travel:float,height:float) -> float:
    return clampf(1.0-exp(-maxf(0,travel)/maxf(1.0,height*.223)),0.0,1.0)

# FVPROV1 2036 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJhOGU3NTEyYmFiZTJkNzQ5MDAxYmRlNTU3YzhjNzBjOTExYjY5NDhiNWVlMWJhNWQ0YTM4YzU1ZjljNjk2YWNhIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3Bob25lX21vdGlvbi5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6ImUwMmMwNDA2MzFiMTQxODVlMGNmZWQ2MGY0NGNiZjY1NmIyMjI2NjM1ZWQxMGE5N2U1YTgyODg1Zjg2Y2ZkNDg1Nzg1MzQ0ZWJlMjIxOGYyYjJhN2Q3NGM5NGEwYmM1MWRkOTRmOGRjYWJhY2JjMzA3NWQ0ZDAzNWM5Y2I4ZDBjIn1dfV0= FVPROV1-END
