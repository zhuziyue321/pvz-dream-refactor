class_name WhackAZombieDirector
extends Node
## 「打僵尸」的关卡机关：从墓碑里按原版节奏放怪 + 空手点击的锤子判定。
##
## 分工：
##   · 墓碑的**实体 / 遮挡 / 咬咬碑**在通用部分（`GraveStone` + `BattleManager`）；
##     本类只按波次决定「什么时候补墓碑、什么时候从哪座碑冒出谁」；
##   · 锤子是**光标 + 一次命中**：光标动画在 `HammerCursor`，命中查询 / 头盔结算在
##     `BattleManager.whack_zombie_at()` / `Zombie.take_hammer_hit()`。
##
## 规则照 `../stabledecompile-master/Lawn/Challenge.cpp` 的 `WhackAZombieSpawning()`：
##   波 = 20 秒窗口；窗口里每隔 0.3~2 秒冒一组（1~3 只），最后 3 秒不再冒；
##   第 12 波 20 只路障 / 铁桶齐出；每波开头把墓碑补到至少 5 座。
##
## 与原版的差异（数值都写在常量里，方便回归）：
##   · 补墓碑从「波前 1 秒」挪到「波次开始」（`wave_started` 是唯一可靠的波边界）；
##   · 出土时长沿用 `Zombie.RISE_SECONDS`（1.5 秒），原版这一关会压成 0.5 秒；
##   · 砸死掉 3 个 25 阳光的概率 13%（原版窗口 2500~5000 / 30000）。

## 开局 9 座（原版 `WhackAZombieInitialize()`）
const INITIAL_GRAVES := 9
## 每波补到至少这么多座（原版 `WhackAZombiePlaceGraves(max(1, 5 - count))`）
const GRAVE_KEEP := 5
## 墓碑只在第 4~9 列（0 起 3~8）
const GRAVE_COL_MIN := 3
const GRAVE_COL_MAX := 8
## 最后一波从墓碑里齐出的只数上限（原版 `aZombieCount = 20`）
const FINAL_WAVE_COUNT := 20
## 最后一波的走路速度上限（原版 `aMaxSpeed = 2`）
const FINAL_WAVE_SPEED_CAP := 2.0
## 出土时长（原版 `mPhaseCounter = 50` tick = 0.5 秒；普通关是 1.5 秒）
const RISE_SECONDS := 0.5
## 每组只数 / 铁桶 / 路障的阶段权重（原版 `aDoubleChance` 等六张表）
const DOUBLE_CHANCE: Array[int] = [0, 30, 10, 10, 15, 18]
const TRIPLE_CHANCE: Array[int] = [0, 0, 0, 0, 10, 13]
const PAIL_CHANCE: Array[int] = [0, 0, 0, 10, 15, 15]
const CONE_CHANCE: Array[int] = [0, 0, 30, 30, 30, 30]
## 组间隔（秒）：原版 100→30 / 200→60 tick，按波数线性缩短
const GROUP_MIN_START := 1.0
const GROUP_MIN_END := 0.3
const GROUP_MAX_START := 2.0
const GROUP_MAX_END := 0.6
## 一波最后几秒不再冒新怪（原版 `mZombieCountDown < 300` 直接 return）
const WAVE_TAIL_SECONDS := 3.0
## 锤子判定半径（原版圆心 = 鼠标上方 20、半径 45）
const HAMMER_RADIUS := 45.0
## 锤死掉阳光：原版 `RandRangeInt(2500, 5000)` / 30000，每次 3 个 25 阳光
const SUN_DROP_WINDOW := 30000
const SUN_DROP_MIN := 2500
const SUN_DROP_MAX := 5000
const SUN_DROP_COUNT := 3
const SUN_DROP_VALUE := 25
## 音效
const SFX_SWING := "res://pak/sounds/swing.ogg"
const SFX_BONK := "res://pak/sounds/bonk.ogg"
const SFX_PLASTIC := "res://pak/sounds/plastichit.ogg"
const SFX_SHIELD := "res://pak/sounds/shieldhit.ogg"
## 命中特效（`Pow.xml`：0.2→0.5 倍、50 tick 淡出）
const POW_PARTICLE := {
	"texture": "res://pak/particles/Pow.png",
	"count": 1,
	"duration": 50.0,
	"system_duration": 50,
	"scale_start_min": 0.2,
	"scale_start_max": 0.2,
	"scale_min": 0.5,
	"scale_max": 0.5,
	"alpha_fade_from": 0.9,
	"z_index": 5000,
}

var manager: BattleManager = null
## 锤子光标（宿主建好后注入；`whack_at()` 只负责命中，挥击动画归它）
var cursor: HammerCursor = null

var _host: Node = null
## 当前波（1 起）
var _wave := 0
## 是否在「这一波持续冒怪」的窗口里（最后一波齐出完就关）
var _spawning := false
## 距离下一组还有多久
var _group_left := 0.0
var _rng := RandomNumberGenerator.new()


## 接管一场打僵尸：订阅波次，清掉上一场的状态
func setup(battle_manager: BattleManager, host: Node) -> bool:
	if battle_manager == null or battle_manager.level == null:
		Log.error("打僵尸：战斗管理器或关卡定义为空")
		return false
	manager = battle_manager
	_host = host
	_rng.randomize()
	_wave = 0
	_spawning = false
	_group_left = 0.0
	if not manager.wave_started.is_connected(_on_wave_started):
		manager.wave_started.connect(_on_wave_started)
	Log.info("打僵尸：机关就绪（墓碑 %d 座）" % manager.get_graves().size())
	return true


## 停掉放怪（胜负 / 退出关卡时）
func stop() -> void:
	_spawning = false
	set_process(false)


#region 波次 / 放怪
func _on_wave_started(wave: int, total: int, _is_flag: bool) -> void:
	if manager == null:
		return
	_wave = wave
	_grow_graves()
	if wave >= total:
		_spawning = false
		_spawn_final_wave()
		return
	_spawning = true
	## 原版 `mChallengeStateCounter = 1`：开波下一拍就冒第一组
	_group_left = 0.02


func _process(delta: float) -> void:
	if not _spawning or manager == null or manager.flow == null:
		return
	if not manager.flow.is_running():
		return
	## 最后一波已经发完 / 进入最后一波的收尾窗口：不再冒新怪
	if manager.flow.all_waves_are_spawned:
		_spawning = false
		return
	if manager.flow.get_countdown() < WAVE_TAIL_SECONDS:
		return
	_group_left -= delta
	if _group_left > 0.0:
		return
	_spawn_group()
	_group_left = _next_group_delay()


## 每波开头把墓碑补到至少 5 座（原版波前 100 tick 做；这里放在波边界）
func _grow_graves() -> void:
	if manager == null:
		return
	var missing := maxi(1, GRAVE_KEEP - manager.get_graves().size())
	var columns: Array[Dictionary] = []
	var remaining := missing
	while remaining > 0:
		var col := _rng.randi_range(GRAVE_COL_MIN, GRAVE_COL_MAX)
		columns.append({"col": col, "count": 1})
		remaining -= 1
	manager.spawn_graves(columns)


## 从墓碑里冒一组：只数 / 类型按当前阶段权重掷（原版同一段代码）
func _spawn_group() -> void:
	var graves := _usable_graves()
	if graves.is_empty():
		return
	var phase := clampi((_wave - 1) * 6 / 12, 0, 5)
	var count := 1
	## 原版两次独立掷：先判 3 只，没中再判 2 只
	if _rng.randi_range(0, 99) < TRIPLE_CHANCE[phase]:
		count = 3
	elif _rng.randi_range(0, 99) < DOUBLE_CHANCE[phase]:
		count = 2
	count = mini(count, graves.size())
	var zombie_id := _pick_type(phase, count)
	for i in count:
		var index := _rng.randi_range(0, graves.size() - 1)
		var grave: GraveStone = graves[index]
		graves.remove_at(index)
		var zombie := manager.spawn_zombie_from_grave(zombie_id, grave.lane, grave.col, _wave,
			RISE_SECONDS)
		if zombie == null:
			continue
		zombie.set_walk_speed(_roll_speed(_wave))
	Log.info("打僵尸：第 %d 波从墓碑冒 %d 只（阶段 %d / 类型 %s）"
		% [_wave, count, phase, String(zombie_id)])


## 最后一波：剩下的墓碑各冒一只路障 / 铁桶，最多 20 只（原版 `aIsFinalWave` 分支）
func _spawn_final_wave() -> void:
	var graves := _usable_graves()
	if graves.is_empty():
		return
	var count := mini(graves.size(), FINAL_WAVE_COUNT)
	for i in count:
		var index := _rng.randi_range(0, graves.size() - 1)
		var grave: GraveStone = graves[index]
		graves.remove_at(index)
		var zombie_id := &"pvz:cone" if _rng.randi_range(0, 1) == 0 else &"pvz:bucket"
		var zombie := manager.spawn_zombie_from_grave(zombie_id, grave.lane, grave.col, _wave,
			RISE_SECONDS)
		if zombie == null:
			continue
		zombie.set_walk_speed(_rng.randf_range(0.5, FINAL_WAVE_SPEED_CAP))
	Log.info("打僵尸：最后一波从墓碑齐出 %d 只" % count)


## 这一波能出怪的墓碑（还立着、没在消失、上面没有正在啃的咬咬碑）
func _usable_graves() -> Array[GraveStone]:
	var out: Array[GraveStone] = []
	if manager == null:
		return out
	for grave: GraveStone in manager.get_graves():
		if grave == null or not is_instance_valid(grave):
			continue
		if grave.is_dying() or not grave.is_risen():
			continue
		var plant := manager.get_plant_at(grave.lane, grave.col)
		if plant != null and plant.is_alive() and plant.id == &"pvz:grave_buster":
			continue
		out.append(grave)
	return out


## 类型：铁桶只在「不是一次三只」时出（原版 `aZombieCount < 3`）；
## 铁桶 / 路障各掷一次（原版两个独立 `RandRangeInt(0, 99)`，不是一张累积表）
func _pick_type(phase: int, count: int) -> StringName:
	if count < 3 and _rng.randi_range(0, 99) < PAIL_CHANCE[phase]:
		return &"pvz:bucket"
	if _rng.randi_range(0, 99) < CONE_CHANCE[phase]:
		return &"pvz:cone"
	return &"pvz:normal"


## 组间隔：原版 `TodAnimateCurve(1, 12, wave, 100→30 / 200→60, LINEAR)`
func _next_group_delay() -> float:
	var t := clampf(float(_wave - 1) / 11.0, 0.0, 1.0)
	var min_seconds := lerpf(GROUP_MIN_START, GROUP_MIN_END, t)
	var max_seconds := lerpf(GROUP_MAX_START, GROUP_MAX_END, t)
	return _rng.randf_range(min_seconds, max_seconds)


## 走路速度：原版 `mVelX = RandRangeFloat(0.5, maxSpeed)`，
## `maxSpeed = TodAnimateCurve(1, 12, wave, 1, 3, EASE_IN)`（最后一波单独用 2）
func _roll_speed(wave: int) -> float:
	var t := clampf(float(wave - 1) / 11.0, 0.0, 1.0)
	var max_speed := 1.0 + 2.0 * t * t
	return _rng.randf_range(0.5, max_speed)
#endregion


#region 锤子
## 鼠标点在板坐标 [param point] 上：挥一下锤子，命中最近 / 最上层的一只
##
## `HammerCursor` 已经在宿主那边播过挥击；这里只放音效 / 粒子 / 掉阳光。
func whack_at(point: Vector2) -> void:
	if manager == null:
		return
	_play_sfx(SFX_SWING)
	var zombie := manager.whack_zombie_at(point, HAMMER_RADIUS)
	if zombie == null:
		return
	if zombie.is_alive():
		## 头盔吃掉了这一下：铁桶金属声 / 路障塑料声
		var helmet := zombie.definition.helmet_kind if zombie.definition != null else &""
		_play_sfx(SFX_SHIELD if helmet == &"bucket" else SFX_PLASTIC)
		return
	_play_sfx(SFX_BONK)
	if manager.get_map() != null:
		TodParticle.spawn(manager.get_map().get_lawn(),
			point + Vector2(-3.0, 9.0), POW_PARTICLE)
	_drop_sun(zombie)


## 锤死掉阳光：13% 掉 3 个 25（原版 `DropLootPiece()` 的 3 个袋子）
func _drop_sun(zombie: Zombie) -> void:
	if zombie == null or not is_instance_valid(zombie):
		return
	if _rng.randi_range(0, SUN_DROP_WINDOW - 1) >= _rng.randi_range(SUN_DROP_MIN, SUN_DROP_MAX):
		return
	for i in SUN_DROP_COUNT:
		CoreEvents.emit(CoreEvents.BATTLE_SUN_SPAWN_REQUESTED, {
			"position": zombie.position + Vector2(_rng.randf_range(-24.0, 24.0),
				-_rng.randf_range(30.0, 60.0) - float(i) * 6.0),
			"value": SUN_DROP_VALUE,
		})
#endregion


func _play_sfx(path: String) -> void:
	var stream := AssetRegistry.get_audio(path)
	if stream != null:
		SoundManager.play_foley(stream)
