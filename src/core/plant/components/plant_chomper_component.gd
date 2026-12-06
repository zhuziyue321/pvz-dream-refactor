class_name PlantChomperComponent
extends PlantBehaviorComponent
## 大嘴花：照原版 `Plant::UpdateChomper()` 的状态机。
##
##   READY    ：右侧一格多（`Rect(mX + 80, mY, 40, 格高)`）有僵尸 → 播 `bite`，等 70 tick；
##   BITING   ：0.7 秒后把目标一口吞掉（原版 `DieWithLoot()`，这里走 `Zombie.die()`），
##              切 `chew` 循环，开始消化；
##   DIGESTING：4000 tick（40 秒）后播 `swallow`；
##   SWALLOWING：`swallow` 播完回 `idle`，重新 READY。
##
## 原版的额外射程（目标正在啃植物时攻击框左扩 60）也保留：同行僵尸在啃东西时能被咬到。
## 咬合那一下照原版播 `FOLEY_BIGCHOMP`（咬空的也响）；被咬的如果是巨人 / 冰车那一类，
## 原版只扣 40 点、另播 `FOLEY_SPLAT`、不吞 —— 这些类型还没落地，等它们的场景接上再补。
## 没接的细节：头盔 / 护盾 / 长杆 / 报纸的「先掉再吞」、被吞僵尸的掉头演出，
## 见 `docs/模块/植物.md`。

## 咬下去前的前摇（原版 `mStateCountdown = 70`）
const BITE_TICKS := 70
## 原版 `UpdateChomper()` 咬合时的 `FOLEY_BIGCHOMP`（`TodFoley.cpp` 记的 -2 dB）
const BITE_FOLEY := "res://pak/sounds/bigchomp.ogg"
const BITE_FOLEY_VOLUME_DB := -2.0
## 消化时间（原版 `mStateCountdown = 4000`）
const CHEW_TICKS := 4000
## 原版各段动画帧率
const BITE_ANIM_FPS := 24.0
const CHEW_ANIM_FPS := 15.0
const SWALLOW_ANIM_FPS := 12.0
## R2GA 转出的 `.tres` 是 reanim 的 12 fps
const REANIM_FPS := 12.0
## 攻击框：原版 `Rect(mX + 80, mY, 40, mHeight)`
const BITE_RECT := Rect2(80.0, 0.0, 40.0, 80.0)
## 目标正在啃植物时，攻击框再向左扩这么多（原版 `aRect.mX -= 60`）
const EATING_REACH := 60.0

enum State { READY, BITING, DIGESTING, SWALLOWING }

var _state := State.READY
var _countdown := 0.0
var _target: Zombie = null


func _ready() -> void:
	if plant != null and plant.animator != null:
		plant.animator.animation_finished.connect(_on_animation_finished)


func _process(delta: float) -> void:
	if not is_active():
		return
	match _state:
		State.READY:
			var zombie := find_target()
			if zombie != null:
				_target = zombie
				_state = State.BITING
				_countdown = ticks_to_seconds(BITE_TICKS)
				play_action(&"bite", false, BITE_ANIM_FPS / REANIM_FPS)
		State.BITING:
			_countdown -= delta
			if _countdown <= 0.0:
				_do_bite()
		State.DIGESTING:
			_countdown -= delta
			if _countdown <= 0.0:
				_state = State.SWALLOWING
				play_action(&"swallow", false, SWALLOW_ANIM_FPS / REANIM_FPS)
		State.SWALLOWING:
			pass


#region 内部
## 一口吞：目标还在就处决，然后切消化
func _do_bite() -> void:
	## 原版先 `PlayFoley(FOLEY_BIGCHOMP)`，再判目标 —— 咬空也响这一声
	_play_sound(BITE_FOLEY, BITE_FOLEY_VOLUME_DB)
	if _target != null and is_instance_valid(_target) and _target.is_alive():
		_target.die()
	_target = null
	_state = State.DIGESTING
	_countdown = ticks_to_seconds(CHEW_TICKS)
	play_action(&"chew", true, CHEW_ANIM_FPS / REANIM_FPS)


func _play_sound(path: String, volume_db: float = 0.0) -> void:
	var stream := AssetRegistry.get_audio(path)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream, volume_db)


## `swallow` 播完回待机
func _on_animation_finished(anim_name: StringName) -> void:
	if definition == null or not is_active() or _state != State.SWALLOWING:
		return
	if anim_name != definition.get_animation_name(&"swallow"):
		return
	_state = State.READY
	plant.play_idle()


## 找目标：基础射程优先；没有再考虑「正在啃植物」的同行僵尸（射程左扩 60）
func find_target() -> Zombie:
	var zombie := find_zombie_in_rect(Rect2(plant.position + BITE_RECT.position, BITE_RECT.size))
	if zombie != null:
		return zombie
	var wide := Rect2(plant.position + Vector2(BITE_RECT.position.x - EATING_REACH, 0.0),
		Vector2(BITE_RECT.size.x + EATING_REACH, BITE_RECT.size.y))
	var best: Zombie = null
	for other in get_zombies():
		if other.lane != plant.lane or not other.is_eating():
			continue
		if rect_overlap(wide, other.get_zombie_rect()) <= 0.0:
			continue
		if best == null or other.position.x < best.position.x:
			best = other
	return best


func play_action(role: StringName, loop: bool, speed: float = 1.0) -> void:
	if definition == null or plant == null:
		return
	var anim_name := definition.get_animation_name(role)
	if anim_name == &"":
		return
	plant.play_animation(anim_name, loop, speed)
#endregion
