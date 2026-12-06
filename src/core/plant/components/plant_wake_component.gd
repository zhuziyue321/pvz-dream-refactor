class_name PlantWakeComponent
extends PlantBehaviorComponent
## 咖啡豆：照原版 `Plant::UpdateCoffeeBean()`。
##
## 种在睡着的蘑菇头上（叠种一层），叫醒下面那株，自己播 `anim_crumble` 后消失。
## 原版是 `mWakeUpCounter = 100` 慢慢醒；本作 `Plant.wake_up()` 直接换回待机 + `wakeup.ogg`。
##
## 种下去时咖啡豆只占 `stack_level = 1`，下面的蘑菇仍是本格的主植物（见 `BattleManager`）。

## 原版 `anim_crumble` 播完即 `Die()`；缺动画时按 0.6 秒兜底
const CRUMBLE_FALLBACK_SECONDS := 0.6

var _done := false
var _fallback := CRUMBLE_FALLBACK_SECONDS


func _ready() -> void:
	if plant != null and plant.animator != null:
		plant.animator.animation_finished.connect(_on_animation_finished)
	_wake.call_deferred()


func _process(delta: float) -> void:
	if _done or not is_active():
		return
	_fallback -= delta
	if _fallback <= 0.0:
		_finish()


#region 内部
## 叫醒下面那株（原版 `GetTopPlantAt(..., TOPPLANT_ONLY_NORMAL_POSITION)`）
func _wake() -> void:
	if not is_active():
		return
	var under := get_plant_under()
	if under != null and under.is_asleep():
		under.wake_up()
	if not play_action(&"crumble", false, 1.0, Plant.TRANSITION_BLEND_SECONDS):
		_fallback = 0.0


func _on_animation_finished(anim_name: StringName) -> void:
	if definition == null or _done:
		return
	if anim_name == definition.get_animation_name(&"crumble"):
		_finish()


func _finish() -> void:
	if _done or not is_active():
		return
	_done = true
	plant.die()


## [param blend_seconds] 换动作的姿势混合（原版 `PlayBodyReanim()` 的 `theBlendTime`）
func play_action(role: StringName, loop: bool, speed: float = 1.0,
		blend_seconds: float = 0.0) -> bool:
	if definition == null or plant == null:
		return false
	var anim_name := definition.get_animation_name(role)
	if anim_name == &"":
		return false
	return plant.play_animation(anim_name, loop, speed, blend_seconds)
#endregion
