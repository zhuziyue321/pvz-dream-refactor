class_name PlantImitaterComponent
extends PlantBehaviorComponent
## 模仿者本体：种下后先是一株 300 血的茄子，约 3 秒后「变身」成被模仿的植物（原版 `Plant::UpdateImitater()`）。
##
## 三段（原版 `PlantState::STATE_IMITATER_MORPHING` 那一套）：
##   ① 落地：`mStateCountdown = 200` tick（2 秒）里只是本体，**被啃掉就白种了**（原版的惩罚，
##      不要提前变身）；
##   ② 变身：`anim_explode` 以 26 fps 播一次（原版 `PlayBodyReanim("anim_explode",
##      PLAY_ONCE_AND_HOLD, 0, 26.0f)`），播到 80% 时原地撒 `PARTICLE_IMITATER_MORPH`
##      （`ShouldTriggerTimedEvent(0.8f)`）；
##   ③ 播完：发 `battle.plant_morph_requested`，由 `BattleManager.morph_plant()` 收掉本体、
##      在**同一格同一层**建被模仿的植物（洗淡，见 `Plant.set_imitater_copy()`）。
##
## 被模仿的 id 存在宿主 `plant.imitater_target` 上（`BattleManager.place_plant()` 按卡面写入）。
## 本体自己始终 `id = pvz:imitater`（原版 `mSeedType = SEED_IMITATER`）：被吃 / 被铲 / 被
## 关卡清场都按本体算，变身只是「本体退场 + 目标上场」。

## 原版 `mStateCountdown = 200` tick：先站 2 秒再变身
const MORPH_TICKS := 200.0
## 原版 `PlayBodyReanim(..., 26.0f)`：变身动画 26 fps（.tres 是 48 fps 源帧，按 step 折算）
const EXPLODE_FPS := 26.0
## `anim_explode` 找不到时的兜底源帧率（R2GA 默认 12 fps）
const REANIM_FPS := 12.0
## 原版 `ShouldTriggerTimedEvent(0.8f)`：动画播到 80% 冒烟
const PARTICLE_AT := 0.8
## 原版 `ImitaterMorph()` 的 `(mX + 40, mY + 40)`：一格 80x80 的正中
const PARTICLE_OFFSET := Vector2(40.0, 40.0)

## 原版 `PARTICLE_IMITATER_MORPH` 的 `ImitaterClouds`：一圈慢慢胀开的雾
##
## `.xml`：SpawnMinActive 1 / ParticleAlpha 1,70 0,90 / ParticleScale .3 1.2 /
## ParticleDuration 60 / Animated 1（2 帧）/ RandomLaunchSpin 1 / ParticleSpinSpeed 200
const MORPH_CLOUDS := {
	"texture": "res://pak/particles/ImitaterClouds.png",
	"cols": 2,
	"frames": 2,
	"count": 1,
	"duration": 60.0,
	"system_duration": 60,
	"scale_track": [[0.3, 0.0, "linear"], [1.2, 1.0]],
	"alpha_track": [[1.0, 0.0, "linear"], [1.0, 0.7], [0.0, 0.9]],
	"random_launch_spin": true,
	"spin_min": 200.0,
	"spin_max": 200.0,
}
## 原版 `ImitaterMorph` 的 `ImitaterPuffs`：40% 起补到 10 颗、向外飞散的碎雾
##
## `.xml`：SpawnMinActive 0,20 10,40 / SpawnMaxLaunched 10 / ParticleAlpha 0 1,20 /
## ParticleScale [0.6 .8] [1.2 1.5] / SystemAlpha 1,60 0 / Circle 半径 1~10 /
## ParticleDuration 60 / ParticleSpinSpeed [300 400]；`Field Away` 用「初速 + 摩擦」近似。
const MORPH_PUFFS := {
	"texture": "res://pak/particles/ImitaterPuffs.png",
	"cols": 8,
	"frames": 8,
	"spawn_min_active_track": [[0.0, 0.0, "linear"], [0.0, 0.2], [10.0, 0.4]],
	"duration": 60.0,
	"system_duration": 60,
	"alpha_fade_from": 0.6,
	"alpha_track": [[0.0, 0.0, "linear"], [1.0, 0.2]],
	"scale_start_min": 0.6,
	"scale_start_max": 0.8,
	"scale_min": 1.2,
	"scale_max": 1.5,
	"radius_min": 1.0,
	"radius_max": 10.0,
	"random_angle": true,
	"speed_min": 100.0,
	"speed_max": 150.0,
	"friction_x": 0.05,
	"friction_y": 0.05,
	"random_launch_spin": true,
	"spin_min": 300.0,
	"spin_max": 400.0,
}

enum Phase { WAITING, MORPHING, DONE }

var _phase := Phase.WAITING
## 变身前剩下的秒数（原版 `mStateCountdown` 折成秒）
var _countdown := 2.0
## 变身动画名（`<reanim>_explode`）
var _explode_name: StringName = &""
## 烟雾是否已经冒过（一场只冒一次）
var _puff_played := false


func _ready() -> void:
	if plant != null and plant.animator != null:
		plant.animator.animation_finished.connect(_on_animation_finished)
	_countdown = ticks_to_seconds(float(param(&"morph_ticks", MORPH_TICKS)))
	if plant != null and plant.imitater_target == &"":
		Log.warn("模仿者：种下时没有模仿对象，本体将一直站着（%s）" % _log_tag())
		set_process(false)


func _process(delta: float) -> void:
	if not is_active():
		return
	match _phase:
		Phase.WAITING:
			_countdown -= delta
			if _countdown <= 0.0:
				_begin_morph()
		Phase.MORPHING:
			_play_puff_when_due()


#region 内部
## 2 秒到：播 `anim_explode`（26 fps，一次不循环）；没有这条动画就直接变身
func _begin_morph() -> void:
	_phase = Phase.MORPHING
	if definition == null or plant == null or plant.animator == null:
		_morph()
		return
	_explode_name = definition.get_animation_name(&"explode")
	if _explode_name == &"":
		_morph()
		return
	var animation := plant.animator.get_animation(_explode_name)
	var step := animation.step if animation != null else 1.0 / REANIM_FPS
	## 原版 `PLAY_ONCE_AND_HOLD`：播完停在最后一帧，等 `mLoopCount > 0` 再收场
	if not plant.play_animation(_explode_name, false, EXPLODE_FPS * step):
		_explode_name = &""
		_morph()


## 动画播到 80%：原版 `ShouldTriggerTimedEvent(0.8f)` → `PARTICLE_IMITATER_MORPH`
func _play_puff_when_due() -> void:
	if _puff_played or _explode_name == &"" or plant == null or plant.animator == null:
		return
	var length := plant.animator.get_animation_length(_explode_name)
	var playhead := plant.animator.get_playback_position(_explode_name)
	if length <= 0.0 or playhead < length * PARTICLE_AT:
		return
	_puff_played = true
	var parent := plant.get_parent()
	if parent == null:
		return
	var at := plant.position + PARTICLE_OFFSET
	TodParticle.spawn(parent, at, MORPH_CLOUDS)
	TodParticle.spawn(parent, at, MORPH_PUFFS)


## `anim_explode` 播完：原版 `mLoopCount > 0` → `ImitaterMorph()`
func _on_animation_finished(anim_name: StringName) -> void:
	if _phase != Phase.MORPHING or not is_active():
		return
	if anim_name == _explode_name:
		_morph()


## 变身：交给战斗管理器换株（收本体 + 原地建目标植物），成功与否都由它兜底
func _morph() -> void:
	if _phase == Phase.DONE:
		return
	_phase = Phase.DONE
	if plant == null or not is_instance_valid(plant):
		return
	var target := plant.imitater_target
	if target == &"":
		return
	CoreEvents.emit(CoreEvents.BATTLE_PLANT_MORPH_REQUESTED, {
		"plant": plant,
		"target_id": target,
		"lane": plant.lane,
		"col": plant.col,
	})


## 日志前缀（同族组件口径：`模仿者 @ (lane, col)`）
func _log_tag() -> String:
	if plant == null:
		return "模仿者"
	return "模仿者 @ (%d, %d)" % [plant.lane, plant.col]
#endregion
