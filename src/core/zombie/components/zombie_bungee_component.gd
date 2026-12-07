class_name ZombieBungeeComponent
extends Node
## 蹦极僵尸（屋顶）：从天上落到一格、停 3 秒、抓走最上面的植物，再升空消失。
##
## 照原版 `Zombie::UpdateZombieBungee()` 的相位：
##   · `DIVING`：从 600 px 高空落向目标格（原版 `mAltitude` 3000 → 0，画面上限 600 px，
##     8 px/tick ≈ 3.75 秒）；这一段只播 `drop`、不啃、不推进位移，受击框跟着抬高；
##   · `AT_BOTTOM`：落地播 `idle`，原版 `mPhaseCounter = 300`（3 秒）；
##   · `GRABBING`：播 `grab`（播一次停住），播完把这一格最上面的植物交给
##     `BattleManager.steal_plant_at()` 移除（花盆 / 莲叶垫底那层留下）；
##   · `RAISING`：播 `raise`，0.75 秒升到 600 px 后 `DieNoLoot()`（不掉战利品）。
##
## 目标格由 `BattleManager.pick_bungee_target()` 选（有植物权重 10000 / 空格 1，
## 跳过墓碑、咬咬碑、玉米加农炮和别的蹦极已盯上的格）。
##
## 差异 / 裁剪：
##   · 原版被抓住的植物会跟着蹦极一起升空；本作抓走即移除，不画「拎着植物上升」；
##   · 萝卜伞已接：落到保护圈里播 `block` + boing，原地改回升空；
##   · 原版空降时地面有靶心贴图；本作没接；
##   · 原版在抓取过程中被打死会把植物放回，本作植物已经移除（只影响这一种极端时序）。

## 进场高度（原版画面上的 600 px 上限；逻辑 mAltitude 3000 只用于时间换算）
const ENTRY_HEIGHT := 600.0
## 降落时长（原版 3000 / 8 px per tick = 375 tick）
const DIVE_SECONDS := 3.75

## 这一只的进场高度与降落时长（由投放方改；默认 600 px / 3.75 秒）。
##
## 僵王 `BossBungeeSpawn()` 写 `mAltitude = mPosY - 30`：只有 30 px 高、8 px/tick 落，
## 约 4 tick（0.04 秒）就落地，和波次蹦极从 600 px 高空吊下来完全不是一回事。
var start_height := ENTRY_HEIGHT
## 从 `start_height` 落到地面的时长（投放方按 30 px / 800 px/s 折算，约 0.0375 秒）
var dive_seconds := DIVE_SECONDS
## 落地停留（原版 `mPhaseCounter = 300`）
const IDLE_SECONDS := 3.0
## 升空时长（原版 `mAltitude += 8` 到 600）
const RAISE_SECONDS := 0.75
## 抓取动作长度取不到时的兜底
const GRAB_FALLBACK_SECONDS := 0.8
## 抓取动作播完到升空之间留一点停顿，别让 grab 末帧直接跳 raise
const GRAB_HOLD_SECONDS := 0.2
## 空投落点相对蹦极的横向偏移（原版 `theDroppedZombie->mPosX = mPosX - 15.0f`）
const DROP_X_OFFSET := 15.0

const SOUND_SCREAMS: Array[String] = [
	"res://pak/sounds/bungee_scream.ogg",
	"res://pak/sounds/bungee_scream2.ogg",
	"res://pak/sounds/bungee_scream3.ogg",
]
const SOUND_GRASSSTEP := "res://pak/sounds/grassstep.ogg"
const SOUND_FLOOP := "res://pak/sounds/floop.ogg"

enum Phase { WAIT, DIVING, AT_BOTTOM, GRABBING, RAISING, DONE }

## 本只盯着的格（`x = 列, y = 行`；`x < 0` = 没目标）。
## `BattleManager.pick_bungee_target()` 靠它避开「两只蹦极抢同一格」。
var target_cell := Vector2i(-1, -1)
## 空投模式（5-5 蹦极闪电战）：落地不抓植物，改为把这只僵尸放到目标格
var drop_carry: Zombie = null

var _zombie: Zombie = null
var _drop_mode := false
var _phase: Phase = Phase.WAIT
var _timer := 0.0
var _height := ENTRY_HEIGHT
var _started := false


func setup(host: Zombie) -> void:
	_zombie = host


## 配成空投：把 [param carry] 吊到 [param cell]，落地即放下（原版 `Zombie::BungeeDropZombie()`）
##
## 目标格是预设的，不走 `pick_bungee_target()`；被吊的僵尸在降落期间不画（原版
## `Zombie::Draw()` 对 `HEIGHT_GETTING_BUNGEE_DROPPED` 直接 return），落地才显示并开走。
func setup_drop(carry: Zombie, cell: Vector2i) -> void:
	drop_carry = carry
	target_cell = cell
	_drop_mode = true



## 进树后由 `Zombie._start_special_components()` 调：先藏起来，等出生点写完再定位
func start() -> void:
	if _started:
		return
	_started = true
	if _zombie != null:
		_zombie.visible = false
	call_deferred("_begin")


## 已经选中一格、还没抓完（`BattleManager` 选目标时用来排重）
func has_target() -> bool:
	return target_cell.x >= 0 and _phase != Phase.DONE


func get_phase() -> int:
	return _phase


## 原版 `Zombie::EffectedByDamage()`：只有落到目标格（`BUNGEE_AT_BOTTOM`）与抓取段吃伤害，
## 其余相位（等待 / 空降 / 升空 / 已退场）整段免疫
func is_hittable() -> bool:
	return _phase == Phase.AT_BOTTOM or _phase == Phase.GRABBING


func _begin() -> void:
	if _zombie == null or not is_instance_valid(_zombie) or not _zombie.is_alive():
		return
	var cell := target_cell
	if cell.x < 0:
		if not _zombie.bungee_target_service.is_valid():
			Log.warn("蹦极僵尸：没有注入选目标服务，直接退场")
			_zombie.disappear(&"bungee_no_service")
			return
		cell = _zombie.bungee_target_service.call()
		target_cell = cell
	if cell.x < 0:
		Log.info("蹦极僵尸：找不到可落的目标格，直接退场")
		_zombie.disappear(&"bungee_no_target")
		return
	var map := _find_map()
	var lane: int = cell.y
	_zombie.set_cell(lane)
	var x := 0.0
	var y := _zombie.position.y
	if map != null:
		x = map.grid_to_pixel(cell.x, lane).x
		y = map.get_zombie_y(x, lane)
	_zombie.position = Vector2(x, y)
	_zombie.set_motion_hold(true)
	_zombie.set_eat_blocked(true)
	_zombie.set_visual_offset(-start_height)
	if _zombie.shadow != null:
		_zombie.shadow.visible = false
	_zombie.play_bungee_drop()
	if _drop_mode:
		_stage_carry(x, lane)
	_zombie.visible = true
	_phase = Phase.DIVING
	_timer = dive_seconds
	_play(SOUND_SCREAMS[randi() % SOUND_SCREAMS.size()])


## 空投：把被吊的僵尸先摆到落点、藏起来、按住不动；落地由 [method _release_carry] 放开
func _stage_carry(x: float, lane: int) -> void:
	var carry := drop_carry
	if carry == null or not is_instance_valid(carry):
		return
	carry.set_cell(lane)
	var map := _find_map()
	var y := carry.position.y
	if map != null:
		y = map.get_zombie_y(x - DROP_X_OFFSET, lane)
	carry.position = Vector2(x - DROP_X_OFFSET, y)
	carry.set_motion_hold(true)
	carry.set_eat_blocked(true)
	## 跟着蹦极的高度一起抬上去：落地前既看不见也打不到（原版 mAltitude 抬受击框）
	carry.set_visual_offset(-ENTRY_HEIGHT)
	carry.visible = false
	if carry.shadow != null:
		carry.shadow.visible = false



func _process(delta: float) -> void:
	if _zombie == null or not is_instance_valid(_zombie):
		return
	if not _zombie.is_alive():
		## 吊着僵尸时被打死：先把被吊的那只放开，别让它永远藏着拖住清场
		if _drop_mode and _phase != Phase.DONE:
			_release_carry()
			_phase = Phase.DONE
		return
	match _phase:
		Phase.DIVING:
			_timer -= delta
			_height = start_height * clampf(_timer / maxf(dive_seconds, 0.001), 0.0, 1.0)
			_zombie.set_visual_offset(-_height)
			if _timer <= 0.0:
				_land()
		Phase.AT_BOTTOM:
			_timer -= delta
			if _timer <= 0.0:
				_grab()
		Phase.GRABBING:
			_timer -= delta
			if _timer <= 0.0:
				_lift()
		Phase.RAISING:
			_timer -= delta
			_height = ENTRY_HEIGHT * (1.0 - clampf(_timer / RAISE_SECONDS, 0.0, 1.0))
			_zombie.set_visual_offset(-_height)
			if _timer <= 0.0:
				_phase = Phase.DONE
				_zombie.disappear(&"bungee_leave")


## 落地：空投模式先放下被吊的僵尸再升空；偷植物模式先看目标格在不在萝卜伞的保护圈里
## —— 在就弹回去（原版 `BungeeLanding()` 的 `FindUmbrellaPlant()` 分支：播 boing、
## 伞播 `anim_block`、改 `PHASE_BUNGEE_RISING`，不抓植物）；否则回地面高度、播 idle、
## 开始 3 秒停留。
func _land() -> void:
	if _drop_mode:
		_release_carry()
		_height = 0.0
		_zombie.set_visual_offset(0.0)
		if _zombie.shadow != null:
			_zombie.shadow.visible = false
		_zombie.play_bungee_raise()
		_phase = Phase.RAISING
		_timer = RAISE_SECONDS
		_play(SOUND_GRASSSTEP)
		return
	var umbrella := _find_umbrella()
	if umbrella != null:
		_bounce_off_umbrella(umbrella)
		return
	_height = 0.0
	_zombie.set_visual_offset(0.0)
	if _zombie.shadow != null:
		_zombie.shadow.visible = true
	_zombie.play_bungee_idle()
	_phase = Phase.AT_BOTTOM
	_timer = IDLE_SECONDS
	_play(SOUND_GRASSSTEP)


## 空投落地：被吊的僵尸显形、松手、开走（原版 `mZombieHeight = HEIGHT_ZOMBIE_NORMAL` + `StartWalkAnim(0)`）
func _release_carry() -> void:
	var carry := drop_carry
	drop_carry = null
	if carry == null or not is_instance_valid(carry):
		return
	if not carry.is_alive() or not carry.is_inside_tree():
		return
	carry.set_visual_offset(0.0)
	carry.visible = true
	carry.set_motion_hold(false)
	carry.set_eat_blocked(false)
	if carry.shadow != null:
		carry.shadow.visible = true
	carry.play_walk(0.0)


## 被萝卜伞弹开：伞播 block，蹦极原地改回升空，直接退场
func _bounce_off_umbrella(umbrella: Plant) -> void:
	var component := umbrella.behavior as PlantUmbrellaComponent
	if component != null:
		component.block()
	_play(PlantUmbrellaComponent.BOUNCE_SOUND)
	_height = 0.0
	_zombie.set_visual_offset(0.0)
	if _zombie.shadow != null:
		_zombie.shadow.visible = false
	_zombie.play_bungee_raise()
	_phase = Phase.RAISING
	_timer = RAISE_SECONDS
	Log.info("蹦极僵尸：目标格被萝卜伞挡住，弹回升空")


## 蹦极先离场（被打死 / 场景收尾）也不能把被吊的僵尸留在「藏着 + 按住」的状态
func _exit_tree() -> void:
	if _drop_mode:
		_release_carry()


## 目标格里（含 3×3 斜对角）有没有萝卜伞
func _find_umbrella() -> Plant:
	var parent := _zombie.get_parent()
	if parent == null:
		return null
	for child: Node in parent.get_children():
		var plant := child as Plant
		if plant == null or not plant.is_alive():
			continue
		var component := plant.behavior as PlantUmbrellaComponent
		if component != null and component.protects_cell(target_cell.y, target_cell.x):
			return plant
	return null


## 抓取：播 grab，播完由 `_lift()` 真正移除植物
func _grab() -> void:
	var seconds: float = _zombie.play_bungee_grab()
	_phase = Phase.GRABBING
	_timer = maxf(seconds, GRAB_FALLBACK_SECONDS) + GRAB_HOLD_SECONDS


## 升空：把目标格最上面的植物交给战斗管理器移除，再播 raise 往上走
func _lift() -> void:
	if _zombie.bungee_steal_service.is_valid():
		_zombie.bungee_steal_service.call(target_cell.y, target_cell.x)
	if _zombie.shadow != null:
		_zombie.shadow.visible = false
	_zombie.play_bungee_raise()
	_phase = Phase.RAISING
	_timer = RAISE_SECONDS
	_play(SOUND_FLOOP)


func _find_map() -> BattleMap:
	var node := _zombie.get_parent()
	while node != null:
		if node is BattleMap:
			return node as BattleMap
		node = node.get_parent()
	return null


func _play(path: String) -> void:
	if _zombie == null or not _zombie.is_inside_tree():
		return
	var stream := AssetRegistry.get_audio(path)
	if stream == null:
		Log.warn("蹦极僵尸：缺少音效 %s" % path)
		return
	SoundManager.play_foley(stream)
