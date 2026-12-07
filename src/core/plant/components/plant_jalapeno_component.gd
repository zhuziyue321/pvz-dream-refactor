class_name PlantJalapenoComponent
extends PlantBombComponent
## 火爆辣椒：引信机制与樱桃炸弹完全一样（种下点燃、1 秒后 `DoSpecial()`），
## 只有「炸什么」不同 —— 照原版 `Plant::DoSpecial()` 的 SEED_JALAPENO 分支：
##   · `FOLEY_JALAPENO_IGNITE`（`jalapeno.ogg`）+ `FOLEY_JUICY`；
##   · `Board::DoFwoosh(mRow)`：整行铺 12 团火（`REANIM_JALAPENO_FIRE`，先循环 `flame`，
##     50 tick 后换 `done`、100 tick 后消失）；
##   · `ShakeBoard(3, -4)`；
##   · `Plant::BurnRow(mRow)`：**整行**僵尸（不限 x）全部 `ApplyBurn()`，冰车留下的冰道清空。
## 引信抖动、`explode` 动画拉满引信、响完 `Die()` 都复用 `PlantBombComponent`。

## 原版 `FoleyType::FOLEY_JALAPENO_IGNITE`
const IGNITE_SOUND := "res://pak/sounds/jalapeno.ogg"
## 原版 `DoFwoosh()`：12 团火，`x = 750 * i / 11 + 10`，`y = 该行 y - 10`
const FWOOSH_COUNT := 12
const FWOOSH_SPAN := 750.0
const FWOOSH_X_OFFSET := 10.0
const FWOOSH_Y_OFFSET := -10.0
## 原版 `mFwooshCountDown = 100`：第 50 tick 换 `anim_done`、第 100 tick 消失
const FWOOSH_SWITCH_SECONDS := 0.5
const FWOOSH_TOTAL_SECONDS := 1.0


## 炸：整行烧掉 + 铺火 + 震屏（原版 `DoSpecial()` 的辣椒分支）
func _explode() -> void:
	if _exploded:
		return
	_exploded = true
	## 抖动收掉，免得铺火的起点跟着偏
	if plant != null and plant.animator != null:
		plant.animator.position = Vector2.ZERO
	_play_sound(IGNITE_SOUND)
	_play_sound(JUICY_SOUND)
	_burn_row()
	_spawn_fwoosh()
	_shake_board()
	if plant != null and is_instance_valid(plant):
		plant.die()


## 原版 `Plant::BurnRow(mRow)`：整行僵尸全部烧死（不限 x），顺带清掉这一行的冰道
func _burn_row() -> void:
	for zombie in get_zombies():
		if zombie.lane != plant.lane and not zombie.is_boss():
			continue
		zombie.apply_burn(plant)
	## 原版 `Plant::BurnRow()` 之后 `mIceTimer[mRow] = min(...,20)`：这一行的冰道立刻化掉
	var map := plant.find_battle_map() if plant != null else null
	if map != null:
		map.melt_ice_row(plant.lane)


## 整行 12 团火（挂战场层，跟着这一行的 y 铺开）
func _spawn_fwoosh() -> void:
	var parent := plant.get_parent() if plant != null else null
	if parent == null:
		return
	var z := plant.z_index + 1
	for index in FWOOSH_COUNT:
		var at := Vector2(FWOOSH_X_OFFSET + FWOOSH_SPAN * index / float(FWOOSH_COUNT - 1),
				plant.position.y + FWOOSH_Y_OFFSET)
		OneShotEffect.spawn_fire(parent, at, z,
				FWOOSH_SWITCH_SECONDS, FWOOSH_TOTAL_SECONDS)
