class_name PlantBombComponent
extends PlantBehaviorComponent
## 一次性爆破植物：定时炸弹（樱桃炸弹）与地雷（土豆雷）。
##
## 两种模式共用「到点 → 圆形范围伤害 → 本体消失」，差别只在触发条件（原版口径）：
##   · 定时炸弹：`Plant::PlantInitialize()` 里 `mDoSpecialCountdown = 100`（1 秒），
##     种下就播 `explode`；到点 `DoSpecial()` 以 `(mX + 40, mY + 40)` 为圆心、半径 115、
##     上下各一行全灭（`KillAllZombiesInRadius(..., 115, 1, ...)`）。
##   · 地雷：埋 1500 tick（15 秒），起身播完 `rise` 才待发；同行僵尸踩到
##     `Rect(mX - 40, mY, 95, 80)` 就炸，圆心 `(mX + 20, mY + 40)`、半径 60、只打同行。
##
## 伤害一律 1800（原版对普通 / 路障 / 铁桶都是必杀），走 `Zombie.take_damage()`
## 让血量与掉部件仍由僵尸自己处理。

## 原版樱桃炸弹 / 火爆辣椒的 `mDoSpecialCountdown`
const DEFAULT_FUSE_SECONDS := 1.0
## 原版土豆雷的 `mStateCountdown = 1500`
const DEFAULT_ARM_SECONDS := 15.0
## 原版土豆雷起身 `PlayBodyReanim("anim_rise", ..., 24.0f)`
const RISE_ANIM_FPS := 24.0
## R2GA 转出的 `.tres` 是 reanim 的 12 fps
const REANIM_FPS := 12.0

## 模式
enum Mode { TIMED, MINE }
## 地雷的三个阶段
enum MineState { BURIED, RISING, ARMED }

var _mode := Mode.TIMED
var _damage := 1800
var _radius := 115.0
var _row_range := 1
## 圆心相对植物原点的偏移
var _center_offset := Vector2(40.0, 40.0)
## 炸弹引信 / 地雷埋设剩余秒数
var _countdown := 0.0
var _mine_state := MineState.BURIED
var _exploded := false


func setup(host: Plant, def: PlantDef) -> void:
	super.setup(host, def)
	_mode = Mode.MINE if definition != null and definition.behavior == PlantDef.BEHAVIOR_MINE \
		else Mode.TIMED
	_damage = int(param(&"damage", 1800))
	_radius = float(param(&"radius", 115.0))
	_row_range = int(param(&"row_range", 1))
	if _mode == Mode.TIMED:
		_countdown = float(param(&"fuse", DEFAULT_FUSE_SECONDS))
		_center_offset = Vector2(40.0, 40.0)
	else:
		_countdown = float(param(&"arm_time", DEFAULT_ARM_SECONDS))
		_center_offset = Vector2(20.0, 40.0)


func _ready() -> void:
	if _mode == Mode.TIMED:
		## 原版种下就切到 `anim_explode`（引信点燃那一帧起）。
		## 延后一拍：组件 `_ready()` 先于宿主 `Plant._ready()` 的 `play_idle()`，直接播会被覆盖。
		play_action.call_deferred(&"explode", false)
	else:
		## 埋着：`idle` 是土堆；`rise` 播完才算待发
		play_action(&"idle", true)
		if plant != null and plant.animator != null:
			plant.animator.animation_finished.connect(_on_animation_finished)


func _process(delta: float) -> void:
	if not is_active():
		return
	if _mode == Mode.TIMED:
		_countdown -= delta
		if _countdown <= 0.0:
			_explode()
		return
	match _mine_state:
		MineState.BURIED:
			_countdown -= delta
			if _countdown <= 0.0:
				_mine_state = MineState.RISING
				play_action(&"rise", false, RISE_ANIM_FPS / REANIM_FPS)
		MineState.ARMED:
			if find_zombie_in_rect(get_trigger_rect()) != null:
				_explode()


#region 内部
## 地雷起身动画播完：切待发循环
func _on_animation_finished(anim_name: StringName) -> void:
	if _mode != Mode.MINE or not is_active():
		return
	if _mine_state == MineState.RISING and definition != null \
			and anim_name == definition.get_animation_name(&"rise"):
		_mine_state = MineState.ARMED
		play_action(&"armed", true)


## 地雷触发框（原版普通僵尸分支：`mX` 左扩 40、宽 95）
func get_trigger_rect() -> Rect2:
	return Rect2(plant.position + Vector2(-40.0, 0.0), Vector2(95.0, CELL_HEIGHT))


## 爆炸：圆范围内逐个结算，然后本体消失（原版 `DoSpecial()` 末尾 `Die()`）
func _explode() -> void:
	if _exploded:
		return
	_exploded = true
	var center := plant.position + _center_offset
	for zombie in get_zombies_in_radius(center, _radius, _row_range):
		zombie.take_damage(_damage)
	if plant != null and is_instance_valid(plant):
		plant.die()


## 播放一个动作（没有该动作时退回 `idle`，不因为动画缺失而不爆炸）
func play_action(role: StringName, loop: bool, speed: float = 1.0) -> void:
	if definition == null or plant == null:
		return
	var anim_name := definition.get_animation_name(role)
	if anim_name == &"":
		return
	plant.play_animation(anim_name, loop, speed)
#endregion
