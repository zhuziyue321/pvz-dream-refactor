class_name PlantCobCannonComponent
extends PlantBehaviorComponent
## 玉米加农炮：照原版 `Plant::UpdateCobCannon()` 的装填 / 上膛 / 就绪 / 开火四态。
##
##   · 种下先空膛装填 `arm_ticks`（原版 500 tick = 5 秒），此时播 `anim_unarmed_idle`；
##   · 装填到点播 `anim_charge` 上膛，播完进就绪（`anim_idle`，玉米已挂在炮口）；
##   · 就绪后由战斗场景接管点击：先点炮身、再点落点（原版 `Board::mCobCannonPlant` 那套）；
##   · 开炮播 `anim_shooting`，播完回空膛，再装填 `reload_ticks`（原版 3000 tick = 30 秒）。
##
## 伤害结算不在本组件：开炮只负责按 `muzzle` 生成 `pvz:cobbig` 并 `launch_cob()` 到落点，
## 落点圈内 1800 / 半径 115 / 上下各一行由 `Bullet._explode_cob()` 走。

## 装备状态
const STATE_ARMING := 0
const STATE_CHARGING := 1
const STATE_READY := 2
const STATE_FIRING := 3

## `anim_charge` 的兜底时长（原版按动画 `mLoopCount` 播完上膛；取不到动画时按 1 秒）
const CHARGE_SECONDS := 1.0
## 原版 `ShouldTriggerTimedEvent(0.5f)` 播 `FOLEY_SHOOP`（上膛的「咔哒」）
const CHARGE_SHOOP_SECONDS := 0.5
## 原版开炮 `ShouldTriggerTimedEvent(0.48f)` 播 `FOLEY_COB_LAUNCH`
const SHOOT_SOUND_SECONDS := 0.48
## `anim_shooting` 的时长（原版 `mShootingCounter = 206`）
const SHOOT_SECONDS := 2.06
## 炮弹飞行时长（`Bullet.launch_cob()` 的弧线）
const COB_FLIGHT_SECONDS := 1.2
## 原版 `FOLEY_SHOOP` / `FOLEY_COB_LAUNCH`
const SHOOP_SOUND := "res://pak/sounds/shoop.ogg"
const LAUNCH_SOUND := "res://pak/sounds/coblaunch.ogg"

var _state := STATE_ARMING
## 当前阶段还剩多久（秒）
var _phase_left := 0.0
## 上膛 / 开炮的定时音效还剩多久（< 0 = 不再响）
var _shoop_left := -1.0
var _launch_sound_left := -1.0
## 就绪时炮口玉米的闪烁（原版 `GetFlashingColor(mMainCounter, 75)`）
var _cob_track: Sprite2D = null
var _flash_clock := 0.0


func _ready() -> void:
	_state = STATE_ARMING
	_phase_left = ticks_to_seconds(float(param(&"arm_ticks", 500)))
	## 宿主 `Plant._ready()` 还要 `play_idle()`，空膛姿势得等它播完再盖
	call_deferred("_play_arming_visual")


func _process(delta: float) -> void:
	if not is_active():
		return
	_advance_sounds(delta)
	if _state == STATE_READY:
		_advance_cob_flash(delta)
	_phase_left -= delta
	if _phase_left > 0.0:
		return
	match _state:
		STATE_ARMING:
			_begin_charge()
		STATE_CHARGING:
			_become_ready()
		STATE_FIRING:
			_begin_reload()


## 现在能不能点它开炮（只剩「就绪」这一态）
func is_ready_to_fire() -> bool:
	return _state == STATE_READY and is_active()


## 战斗场景点炮身时问一句；没就绪返回 false（不接管点击）
func try_begin_aim() -> bool:
	if not is_ready_to_fire():
		return false
	## 原版点炮身那拍给整株加一层「可以点了」的提亮
	plant.set_flash(1.0)
	plant.play_idle(Plant.SHORT_BLEND_SECONDS)
	return true


## 取消瞄准：把提亮收回
func cancel_aim() -> void:
	if plant != null and is_instance_valid(plant):
		plant.set_flash(0.0)


## 开炮：落点是板坐标里的伤害圈圆心，[param row] 是点中的行
func fire_at(target_center: Vector2, row: int) -> bool:
	if not is_ready_to_fire():
		return false
	_state = STATE_FIRING
	_phase_left = SHOOT_SECONDS
	_launch_sound_left = SHOOT_SOUND_SECONDS
	if _cob_track != null:
		_cob_track.modulate = Color.WHITE
	plant.set_flash(0.0)
	_play_role(&"shooting", false)
	var parent := plant.get_parent()
	if parent == null:
		return false
	var muzzle: Vector2 = plant.position + (param(&"muzzle", Vector2(-44.0, -184.0)) as Vector2)
	var bullet_id: StringName = param(&"bullet", &"pvz:cobbig")
	var bullet := BulletRegistry.create(ModLoader.registries, bullet_id,
			plant.faction, plant)
	if bullet == null:
		return false
	bullet.set_cell(row)
	parent.add_child(bullet)
	bullet.launch_cob(muzzle, target_center, COB_FLIGHT_SECONDS)
	Log.info("玉米加农炮：开炮（行 %d，落点 %s）" % [row, str(target_center)])
	return true


## 定时音效（原版 `ShouldTriggerTimedEvent(0.5 / 0.48)`）
func _advance_sounds(delta: float) -> void:
	if _shoop_left >= 0.0:
		_shoop_left -= delta
		if _shoop_left < 0.0:
			SoundManager.play_foley(AssetRegistry.get_audio(SHOOP_SOUND))
	if _launch_sound_left >= 0.0:
		_launch_sound_left -= delta
		if _launch_sound_left < 0.0:
			SoundManager.play_foley(AssetRegistry.get_audio(LAUNCH_SOUND))


## 就绪时炮口的玉米一闪一闪（原版 `aCobTrack->mTrackColor = GetFlashingColor(counter, 75)`，周期 0.75 秒）
func _advance_cob_flash(delta: float) -> void:
	if _cob_track == null and plant != null and plant.animator != null:
		_cob_track = plant.animator.find_child("CobCannon_cob", true, false) as Sprite2D
	if _cob_track == null:
		return
	_flash_clock += delta
	var pulse := (sin(_flash_clock / 0.75 * TAU) + 1.0) * 0.5
	## 0.75 周期里从原色亮到 1.6 倍再回来（大于 1 的 modulate 在 HDR 管线里就是提亮）
	var gain := lerpf(1.0, 1.6, pulse)
	_cob_track.modulate = Color(gain, gain, gain, 1.0)


## 某段动作的原生时长（秒）；取不到用兜底
func _role_seconds(role: StringName, fallback: float) -> float:
	if definition == null or plant == null or plant.animator == null:
		return fallback
	var anim_name := definition.get_animation_name(role)
	if anim_name == &"":
		return fallback
	var length := plant.animator.get_animation_length(anim_name)
	return length if length > 0.0 else fallback


## 装填到点：播 `anim_charge` 上膛
func _begin_charge() -> void:
	_state = STATE_CHARGING
	_phase_left = _role_seconds(&"charge", CHARGE_SECONDS)
	_shoop_left = CHARGE_SHOOP_SECONDS
	_play_role(&"charge", false)


## 上膛完成：换成挂着玉米的待机
func _become_ready() -> void:
	_state = STATE_READY
	_phase_left = 0.0
	_flash_clock = 0.0
	## 就绪后的待机 / 眨眼都站「玉米已上膛」那条
	plant.idle_role = &"idle"
	plant.play_idle(Plant.SHORT_BLEND_SECONDS)
	Log.info("玉米加农炮：就绪（行 %d 列 %d）" % [plant.lane, plant.col])


## 开炮动画播完：回空膛，开始下一轮 30 秒装填
func _begin_reload() -> void:
	_state = STATE_ARMING
	_phase_left = ticks_to_seconds(float(param(&"reload_ticks", 3000)))
	_play_arming_visual()


func _play_arming_visual() -> void:
	if plant == null or not is_instance_valid(plant) or not plant.is_alive():
		return
	## 空膛待机也是「待机」：眨眼 / 回待机都得站这一条
	plant.idle_role = &"unarmed_idle"
	if not _play_role(&"unarmed_idle", true):
		plant.play_idle(Plant.SHORT_BLEND_SECONDS)


## 按动作角色播（`unarmed_idle` / `charge` / `shooting` 在场景里叫
## `CobCannon_unarmed_idle` 这种带前缀的全名，要走 `PlantDef.get_animation_name()`）
func _play_role(role: StringName, loop: bool) -> bool:
	if definition == null or plant == null:
		return false
	var anim_name := definition.get_animation_name(role)
	if anim_name == &"":
		return false
	return plant.play_animation(anim_name, loop, 1.0, Plant.SHORT_BLEND_SECONDS)
