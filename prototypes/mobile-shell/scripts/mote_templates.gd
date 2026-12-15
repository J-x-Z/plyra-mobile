# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Compiled template metadata only. Never resolves user or scene resource paths.
const LEGACY := ["bear","cat","dog","rabbit","otter"]
const ORIGINAL := ["original"]
const SKELETAL := ["companion_bear","panda","snow_leopard","wolf","red_fox","pipe_sprite","river_otter","corgi","red_panda","scout_mecha_angular","scout_mecha_round"]
const IDS := ["companion_bear","panda","snow_leopard","wolf","red_fox","bear","cat","dog","rabbit","otter","pipe_sprite","river_otter","corgi","red_panda","scout_mecha_angular","scout_mecha_round","original"]
const LABELS := ["奶油熊","熊猫","雪豹","炭灰狼","赤狐","旧版熊","旧版猫","旧版犬","旧版兔","旧版水獭","管道精灵","精修水獭","柯基","小熊猫","棱角侦察机甲","圆润侦察机甲","原版圆团"]
const DEFAULT_ID := "companion_bear"

static func valid(value: Variant) -> bool:
    return value is String and value in IDS
