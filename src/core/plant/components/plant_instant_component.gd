class_name PlantInstantComponent
extends PlantBehaviorComponent
## 一次性范围植物：冰川菇（`BEHAVIOR_FREEZE_BOMB`）与末日菇（`BEHAVIOR_DOOM`）。
##
## 共同点：种下就进入 `STATE_DOINGSPECIAL`，`mDoSpecialCountdown = 100`（1 秒）后结算，然后自己消失。
##   · 冰川菇（原版 `DoSpecial()` 的 `SEED_ICESHROOM`）：`FOLEY_FROZEN` + `IceZombies()` +
##     `PARTICLE_ICE_TRAP`（全屏白闪 + 40 颗雪花），每个僵尸 `HitIceTrap()`（冰冻 4~6 秒 + 20 伤害）。
##   · 末日菇（原版 `UpdateDoomShroom()` + `DoSpecial()`）：播 `anim_explode`（23 fps）+ 倒吸气音，
##     到点 `SOUND_DOOMSHROOM`、半径 250 / 上下各 3 行烧死、清掉本格其它植物、留 180 秒弹坑、
##     `PARTICLE_DOOM`、`ShakeBoard(3, -4)`。
##
## 弹坑记在 `BattleManager`（`add_crater()`）；本组件只负责发请求。

const FUSE_SECONDS := 1.0
## 原版 `UpdateDoomShroom()`：`anim_explode` 的 `mAnimRate = 23.0f`
const DOOM_ANIM_FPS := 23.0
## R2GA 转出的 `.tres` 是 reanim 的 12 fps
const REANIM_FPS := 12.0
## 原版 `SOUND_DOOMSHROOM` / `FOLEY_FROZEN` / 倒吸气
const DOOM_SOUND := "res://pak/sounds/doomshroom.ogg"
const REVERSE_EXPLOSION_SOUND := "res://pak/sounds/reverse_explosion.ogg"
const FROZEN_SOUND := "res://pak/sounds/frozen.ogg"
## 末日菇半径 / 跨行（原版 `KillAllZombiesInRadius(mRow, x, y, 250, 3, true, ...)`）
const DOOM_RADIUS := 250.0
const DOOM_ROW_RANGE := 3
## 弹坑存在时长（原版 `mGridItemCounter = 18000` tick）
const CRATER_SECONDS := 180.0
## 冰冻结界：冰封 4~6 秒（原版 `HitIceTrap()`：没被减速 400~600 tick，已被减速 300~400）
const FREEZE_SECONDS_MIN := 4.0
const FREEZE_SECONDS_MAX := 6.0
const FREEZE_SECONDS_CHILLED_MIN := 3.0
const FREEZE_SECONDS_CHILLED_MAX := 4.0
## 原版 `HitIceTrap()` 每次 20 伤害（`TakeDamage(20, 1U)`）
const ICE_DAMAGE := 20

## `IceTrap.xml`：全屏白闪（原版 `FullScreen 1`，这里用 1600 倍白像素等效铺满）
const ICE_FLASH := {
	"texture": "res://pak/particles/WhitePixel.png",
	"count": 1,
	"duration": 30.0,
	"system_duration": 30,
	"scale_min": 1600.0,
	"scale_max": 1600.0,
	"alpha_track": [[0.5, 0.0, "linear"], [0.0, 1.0]],
	"tint": Color(0.5, 1.0, 1.0),
}
## `IceTrap.xml` 的雪花：40 颗、半径 200 内向外飞、0.4 秒
const ICE_SNOWFLAKES := {
	"texture": "res://pak/particles/SnowFlakes.png",
	"cols": 3,
	"rows": 1,
	"row": 0,
	"frames": 3,
	"count_min": 40,
	"count_max": 40,
	"duration": 40.0,
	"system_duration": 40,
	"radius_min": 0.0,
	"radius_max": 200.0,
	"speed_min": 200.0,
	"speed_max": 200.0,
	"random_angle": true,
	"accel_y": 5.0,
	"scale_track": [[0.3, 0.0, "linear"], [1.5, 0.1], [1.5, 0.7], [0.0, 1.0]],
	"alpha_track": [[1.0, 0.0, "linear"], [1.0, 0.8], [0.0, 1.0]],
	"random_launch_spin": true,
	"spin_min": -600.0,
	"spin_max": 600.0,
}
## `Doom.xml` 的主体（简化成 3 个发射器：茎 / 底座 / 蘑菇云，加「轰」字与全屏橙闪）
const DOOM_STEM := {
	"texture": "res://pak/particles/DoomShroom_Explosion_Stem.png",
	"count": 1,
	"duration": 150.0,
	"system_duration": 400,
	"scale_min": 1.15,
	"scale_max": 0.9,
	"alpha_track": [[1.0, 0.0, "linear"], [1.0, 0.9], [0.0, 1.0]],
}
const DOOM_BASE := {
	"texture": "res://pak/particles/DoomShroom_Explosion_Base.png",
	"cols": 3,
	"rows": 1,
	"row": 0,
	"frames": 3,
	"count": 1,
	"duration": 150.0,
	"system_duration": 400,
}
const DOOM_CAP := {
	"texture": "res://pak/particles/DoomShroom_Explosion_Top.png",
	"count_min": 12,
	"count_max": 16,
	"duration": 150.0,
	"system_duration": 400,
	"box_x": [-90.0, 90.0],
	"box_y": [-160.0, -60.0],
	"scale_min": 0.5,
	"scale_max": 0.8,
	"alpha_track": [[1.0, 0.0, "linear"], [1.0, 0.9], [0.0, 1.0]],
	"random_launch_spin": true,
	"spin_min": -300.0,
	"spin_max": 300.0,
}
const DOOM_WORD := {
	"texture": "res://pak/particles/Doom.png",
	"count": 1,
	"duration": 150.0,
	"system_duration": 400,
	"alpha_track": [[1.0, 0.0, "linear"], [1.0, 0.9], [0.0, 1.0]],
}
const DOOM_FLASH := {
	"texture": "res://pak/particles/WhitePixel.png",
	"count": 1,
	"duration": 50.0,
	"system_duration": 50,
	"scale_min": 1600.0,
	"scale_max": 1600.0,
	"alpha_track": [[1.0, 0.0, "linear"], [0.0, 1.0]],
	"tint": Color(1.0, 0.45, 0.2),
}

enum Kind { FREEZE, DOOM }

var _kind := Kind.FREEZE
var _countdown := FUSE_SECONDS
var _triggered := false
var _rng := RandomNumberGenerator.new()


func setup(host: Plant, def: PlantDef) -> void:
	super.setup(host, def)
	_kind = Kind.DOOM if definition != null \
			and definition.behavior == PlantDef.BEHAVIOR_DOOM else Kind.FREEZE
	_countdown = float(param(&"fuse", FUSE_SECONDS))
	_rng.randomize()


func _ready() -> void:
	if _kind == Kind.DOOM:
		SoundManager.play_foley(AssetRegistry.get_audio(REVERSE_EXPLOSION_SOUND))
		_play_action.call_deferred()


## 外部强制引爆（原版 `Squish()` 里灰烬植物被压先 `DoSpecial()`）
func detonate() -> void:
	if _triggered:
		return
	_triggered = true
	if _kind == Kind.DOOM:
		_do_doom()
	else:
		_do_freeze()


func _process(delta: float) -> void:
	if not is_active() or _triggered:
		return
	_countdown -= delta
	if _countdown <= 0.0:
		_triggered = true
		if _kind == Kind.DOOM:
			_do_doom()
		else:
			_do_freeze()


#region 内部
func _play_action() -> void:
	if not is_active() or plant.animator == null or definition == null:
		return
	var anim_name := definition.get_animation_name(&"explode")
	if anim_name == &"":
		return
	var length := plant.animator.get_animation_length(anim_name)
	var speed := DOOM_ANIM_FPS / REANIM_FPS
	if length > 0.0 and _countdown > 0.0:
		speed = length / _countdown
	plant.play_animation(anim_name, false, speed)


## 冰川菇：全屏冰冻（原版 `IceZombies()`）
func _do_freeze() -> void:
	SoundManager.play_foley(AssetRegistry.get_audio(FROZEN_SOUND))
	var parent := plant.get_parent()
	var center := plant.position + Vector2(40.0, 40.0)
	if parent != null:
		TodParticle.spawn(parent, center, ICE_FLASH)
		TodParticle.spawn(parent, center, ICE_SNOWFLAKES)
	for zombie in _all_zombies():
		zombie.hit_ice_trap()
	plant.die()


## 末日菇：大范围烧死 + 清格 + 弹坑（原版 `DoSpecial()` 的 `SEED_DOOMSHROOM`）
func _do_doom() -> void:
	SoundManager.play_foley(AssetRegistry.get_audio(DOOM_SOUND))
	var center := plant.position + Vector2(40.0, 40.0)
	for zombie in get_zombies_in_radius(center, DOOM_RADIUS, DOOM_ROW_RANGE,
			DamageRangeFlags.ALL):
		zombie.apply_burn(plant)
	## 原版 `KillAllPlantsNearDoom()`：同一格里的其它植物一起没
	_kill_stacked_plants()
	var parent := plant.get_parent()
	if parent != null:
		TodParticle.spawn(parent, center, DOOM_FLASH)
		TodParticle.spawn(parent, center + Vector2(0.0, -75.0), DOOM_STEM)
		TodParticle.spawn(parent, center + Vector2(-4.0, 10.0), DOOM_BASE)
		TodParticle.spawn(parent, center + Vector2(0.0, -60.0), DOOM_CAP)
		TodParticle.spawn(parent, center + Vector2(0.0, -20.0), DOOM_WORD)
	_shake_board()
	_request_crater()
	plant.die()


## 同一格（含叠种）里除自己以外的植物全灭
func _kill_stacked_plants() -> void:
	var parent := plant.get_parent()
	if parent == null:
		return
	for child: Node in parent.get_children():
		var other := child as Plant
		if other != null and other != plant and other.is_alive() \
				and other.lane == plant.lane and other.col == plant.col:
			other.die()


## 让管理器记一个 180 秒弹坑（管理器不在时静默跳过）
func _request_crater() -> void:
	var manager := _find_manager()
	if manager != null:
		manager.add_crater(plant.lane, plant.col, CRATER_SECONDS)


func _find_manager() -> BattleManager:
	var node: Node = plant
	while node != null:
		if node is BattleManager:
			return node
		node = node.get_parent()
	return null


## 全场僵尸（不分行；冰川菇打全屏）
func _all_zombies() -> Array[Zombie]:
	var out: Array[Zombie] = []
	var parent := plant.get_parent() if plant != null else null
	if parent == null:
		return out
	for child: Node in parent.get_children():
		var zombie := child as Zombie
		if zombie != null and zombie.is_alive() and zombie.is_zombie_side():
			out.append(zombie)
	return out


## 原版 `mBoard->ShakeBoard(3, -4)`
func _shake_board() -> void:
	var camera := plant.get_viewport().get_camera_2d() as BattleCamera
	if camera != null:
		camera.shake(Vector2(3.0, -4.0))
#endregion
