class_name PlantShooterComponent
extends PlantBehaviorComponent
## 直线射手（豌豆 / 寒冰 / 双发）：照原版 `Plant::FindTargetZombie()` + `Plant::Fire()`。
##
## 节拍（原版 `mLaunchCounter`）：
##   · 出场时 `mLaunchCounter = Rand(0, mLaunchRate)`，所以第一发是随机的；
##   · 每次结算后 `mLaunchCounter = mLaunchRate - Rand(15)`（1.5 秒 ± 0.15）；
##   · **先重置倒计时、再找目标**：前方没僵尸也照常重新计时（不攒发）。
##
## 开火（原版 `mShootingCounter`）：起手先播 `shooting` 动画，第一颗在 32 tick（0.32 秒）后
## 从豌豆口出来；双发是 51 tick 的计数器在第 26 / 1 tick 各出一颗（0.25s、0.50s）。
## 本组件只发**同一行**的直线弹；三线 / 裂荚 / 投手另算（行为不同，未移植）。

## 首颗的出膛延迟（原版 `mShootingCounter = 33`，第 1 tick 开火 → 32 tick）
const FIRST_SHOT_TICKS := 32
## 双发第一颗的延迟（`mShootingCounter = 51`，第 26 tick 开火 → 25 tick）
const BURST_FIRST_SHOT_TICKS := 25
## 原版射击动画帧率（豌豆 35 fps / 双发 45 fps），数据表可用 `shoot_fps` 覆盖
const DEFAULT_SHOOT_FPS := 35.0
## R2GA 转出的 `.tres` 是 reanim 的 12 fps
const REANIM_FPS := 12.0
## 原版 `Plant::Fire()` 的豌豆口：`GetPeaHeadOffset()`（stem 轨道 37.6/48.7）+ (24, -33)，
## 豌豆系三株共用同一套头部骨架 → 板坐标偏移（相对植物原点 = 格子左上）
const PEA_MUZZLE := Vector2(61.6, 15.7)
## 攻击框：原版 `GetPlantAttackRect(WEAPON_PRIMARY)` 的默认分支 = `Rect(mX + 60, mY, 棋盘余下宽度, 格高)`
const ATTACK_LEFT := 60.0

var _bullet_id: StringName = &"pvz:pea"
var _burst := 1
var _burst_interval := 0.25
var _shoot_fps := DEFAULT_SHOOT_FPS
## 距下一次开火判定还有多少秒
var _reload := 0.0
## 本轮的待发子弹（还剩多少秒出膛，按先后顺序）
var _pending: Array[float] = []
var _rng := RandomNumberGenerator.new()


func setup(host: Plant, def: PlantDef) -> void:
	super.setup(host, def)
	_bullet_id = StringName(param(&"bullet", &"pvz:pea"))
	_burst = maxi(int(param(&"burst", 1)), 1)
	_burst_interval = float(param(&"burst_interval", 0.25))
	_shoot_fps = float(param(&"shoot_fps", DEFAULT_SHOOT_FPS))
	_rng.randomize()


func _ready() -> void:
	## 原版 `mLaunchCounter = Rand(0, mLaunchRate)`：出场后随机一段才开始第一次
	var rate := definition.launch_rate if definition != null else 150
	_reload = ticks_to_seconds(float(_rng.randi_range(0, maxi(rate, 1))))
	if plant != null and plant.animator != null:
		plant.animator.animation_finished.connect(_on_animation_finished)


func _process(delta: float) -> void:
	if not is_active():
		return
	_advance_pending(delta)
	## 原版两个计数器各走各的：`mLaunchCounter` 不因「还在出膛」而停
	_reload -= delta
	if _reload <= 0.0:
		_fire_beat()


#region 内部
## 一个开火节拍：先重置倒计时，再找同行前方僵尸（没目标就白等一轮）
func _fire_beat() -> void:
	var rate := definition.launch_rate if definition != null else 150
	_reload = ticks_to_seconds(float(rate - _rng.randi_range(0, 15)))
	if find_zombie_in_rect(get_attack_rect()) == null:
		return
	plant.play_shoot(_shoot_fps / REANIM_FPS)
	for index in _burst:
		var delay := ticks_to_seconds(float(FIRST_SHOT_TICKS))
		if _burst > 1:
			delay = ticks_to_seconds(float(BURST_FIRST_SHOT_TICKS)) + index * _burst_interval
		_pending.append(delay)


## 推进待发子弹：到点就出一颗
func _advance_pending(delta: float) -> void:
	if _pending.is_empty():
		return
	for index in range(_pending.size() - 1, -1, -1):
		_pending[index] -= delta
		if _pending[index] > 0.0:
			continue
		_pending.remove_at(index)
		_spawn_bullet()


## 出一颗子弹：挂到植物同一层（战场层），同一行里后加的节点画在上面
func _spawn_bullet() -> void:
	if not is_active():
		return
	var parent := plant.get_parent()
	if parent == null:
		return
	var bullet := BulletRegistry.spawn(ModLoader.registries, _bullet_id,
		plant.position + PEA_MUZZLE, Entity.Faction.PLANT, plant)
	if bullet == null:
		Log.warn("植物射击：子弹 %s 建不出来（%s）" % [String(_bullet_id), String(plant.id)])
		return
	bullet.set_cell(plant.lane)
	parent.add_child(bullet)


## 射击动作播完回待机（`shooting` 是一次性动画，播完停在末帧）
func _on_animation_finished(anim_name: StringName) -> void:
	if not is_active() or definition == null:
		return
	if anim_name == definition.get_animation_name(PlantDef.ROLE_SHOOT) and _pending.is_empty():
		plant.play_idle()


## 攻击框：从植物右侧 60px 一直延伸到棋盘右沿，高度一格
func get_attack_rect() -> Rect2:
	return Rect2(plant.position + Vector2(ATTACK_LEFT, 0.0),
		Vector2(BOARD_WIDTH - ATTACK_LEFT, CELL_HEIGHT))
#endregion
