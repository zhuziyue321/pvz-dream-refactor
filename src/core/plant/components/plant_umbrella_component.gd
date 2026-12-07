class_name PlantUmbrellaComponent
extends PlantBehaviorComponent
## 萝卜伞（雨伞叶）：保护自己周围 3×3 格的植物，挡下蹦极僵尸的空降抓取。
##
## 原版口径：
##   · `Board::FindUmbrellaPlant()`：行差 / 列差都 ≤ 1（`GridInRange(..., 1, 1)`）；
##   · `Zombie::BungeeLanding()`：落到目标格前先找伞；找到就播 `SOUND_BOING` +
##     `FOLEY_UMBRELLA`，伞播 `anim_block`，蹦极直接改回 `PHASE_BUNGEE_RISING`，不抓植物；
##   · 投石车的篮球落到伞上也会被弹开（投石车僵尸还没移植，见 `docs/模块/僵尸.md`）。
##
## 本组件不持有别的植物 / 僵尸，只回答「这格在不在我的保护圈里」并在被挡时播一下动作。

## 保护半径（原版 `GridInRange(..., 1, 1)`）
const PROTECT_RANGE := 1
## `anim_block` 原版按 12 fps 播一遍（R2GA 的 `.tres` 就是 12 fps）
const BLOCK_FPS := 12.0
## 挡下时的「弹开」音效（原版 `SOUND_BOING` + `FOLEY_UMBRELLA`）
const BOUNCE_SOUND := "res://pak/sounds/boing.ogg"

var _blocking := false


## 这一格在不在保护圈里（含斜对角，行 / 列差都 ≤ 1）
func protects_cell(lane_: int, col_: int) -> bool:
	if not is_active() or plant == null:
		return false
	return absi(lane_ - plant.lane) <= PROTECT_RANGE \
			and absi(col_ - plant.col) <= PROTECT_RANGE


## 挡下蹦极 / 投石车：播 `block`（播完回 idle），补一声 boing
func block() -> void:
	if plant == null or not is_active():
		return
	SoundManager.play_foley(AssetRegistry.get_audio(BOUNCE_SOUND))
	if _blocking:
		return
	_blocking = true
	var name := definition.get_animation_name(&"block") if definition != null else &""
	if name == &"" or not plant.play_animation(name, false, 1.0, Plant.SHORT_BLEND_SECONDS):
		_blocking = false
		return
	if plant.animator != null:
		plant.animator.animation_finished.connect(_on_animation_finished, CONNECT_ONE_SHOT)


func _on_animation_finished(_anim_name: StringName) -> void:
	_blocking = false
	if plant != null and is_instance_valid(plant) and plant.is_alive():
		plant.play_idle(Plant.TRANSITION_BLEND_SECONDS)
