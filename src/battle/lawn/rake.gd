class_name Rake
extends Node2D
## 钉耙（原版 `GridItemType::GRIDITEM_RAKE`，`Lawn/GridItem.cpp::UpdateRake()`）。
##
## 商店买一次给 3 把；每关开始按原版 `Board::PlaceRake()` 在**随机一条普通行**的第 7 列
## 摆一把，同时扣 1 把库存。僵尸走到耙子上 → 播一次挥耙（`swing.ogg`），动画到 80% 时
## 对框内第一只僵尸造成 1800 伤害（`bonk.ogg`），2 秒后耙子消失。
##
## 原版是 GridItem，本作没有 GridItem 基类，这里用独立节点；占格 / 挡种植不在本类
## （原版耙子也不挡种植，只在 `mGridItems` 里画自己）。
##
## 与原版的差异：
##   · 原版 `mGridItemCounter` 从 200 tick 倒数，这里折成 2.0 秒；
##   · 原版 `RakeFindZombie()` 跳 `IsBobsledTeamWithSled()`，本作没有拆队系统，
##     整只雪橇僵尸都不吃耙子伤害（见 `docs/模块/关卡3-6~3-9.md`）。

## 挥耙完（或到寿命）消失时发一次
signal removed

## 原版 `Board::PlaceRake()` 写死的列
const COL := 7
## 耙子攻击框：原版 `Rect(mPosX, mPosY, 63, 80)`（相对格子左上）
const ATTACK_SIZE := Vector2(63.0, 80.0)
## 一次耙击的伤害（原版 `TakeDamage(1800, 0U)`）
const DAMAGE := 1800
## 挥耙动画在 80% 时打伤害（原版 `ShouldTriggerTimedEvent(0.8f)`）
const DAMAGE_FRACTION := 0.8
## 耙子触发后存在 2 秒（原版 `mGridItemCounter = 200`，100 tick/s）
const LIFE_SECONDS := 2.0
## R2GA 烘焙场景（`pak/reanim/Rake.reanim`）
const ANIM_SCENE := "res://assets/reanim/battle/rake/Rake.tscn"
## 单条动画名（Rake.reanim 没有命名动作，R2GA 统一叫 `ALL_ANIMS`）
const ANIM := &"ALL_ANIMS"
## 挥耙时的播放倍率：原版 `mAnimRate = 20`，reanim 20 fps → 1.0
const ANIM_SPEED := 1.0
## 音效（原版 `FOLEY_SWING` / `FOLEY_BONK`）
const SFX_SWING := "res://pak/sounds/swing.ogg"
const SFX_BONK := "res://pak/sounds/bonk.ogg"
## reanim 相对格子左上的落点（原版 `GridToPixelX(...) + 20`）
const DRAW_OFFSET := Vector2(20.0, 0.0)

enum State { ATTRACTING, WAITING, TRIGGERED, DONE }

## 所在行 / 列
var lane: int = -1
var col: int = COL
var state: State = State.ATTRACTING

var _manager: BattleManager = null
var _animator: ReanimAnimator = null
## 攻击框（格子左上起算，世界坐标）
var _attack_rect := Rect2()
## 触发后经过的秒数 / 剩余寿命
var _elapsed := 0.0
var _life_left := 0.0
## 这一耙是否已经结算过伤害
var _damaged := false


## 交给本场管理器摆到某一行；[param col] 默认第 7 列
func setup(battle_manager: BattleManager, row: int, column: int = COL) -> void:
	_manager = battle_manager
	lane = row
	col = column
	var map := _manager.get_map() if _manager != null else null
	if map != null:
		position = map.grid_to_pixel(col, lane) + DRAW_OFFSET
		_attack_rect = Rect2(map.grid_to_pixel(col, lane), ATTACK_SIZE)
	else:
		_attack_rect = Rect2(position - DRAW_OFFSET, ATTACK_SIZE)
	z_index = lane * Entity.Z_INDEX_STEP + 5
	_build_animator()
	set_process(true)


func _ready() -> void:
	if _animator == null:
		_build_animator()


## 装 R2GA 场景并定格在首帧（原版 `mAnimRate = 0` + `PLAY_ONCE_AND_HOLD`）
func _build_animator() -> void:
	if _animator != null:
		return
	_animator = ReanimAnimator.new()
	_animator.name = "Animator"
	if not _animator.setup_scene(ANIM_SCENE, "Rake"):
		_animator.free()
		_animator = null
		return
	add_child(_animator)
	## 原版 `mAnimRate = 0`：先摆出首帧再定格，触发时只把倍率放开、不重新起播
	_animator.play(ANIM, false, ANIM_SPEED)
	_animator.set_frozen(true)


## 出怪选行「拉客」：把本波第一只能进这一行的僵尸固定放到耙子行
## （原版 `PickRowForNewZombie()` 的 `RAKE_ATTRACTING → RAKE_WAITING`）
func attract() -> bool:
	if state != State.ATTRACTING:
		return false
	state = State.WAITING
	return true


func _process(delta: float) -> void:
	if state == State.DONE:
		return
	if state == State.ATTRACTING or state == State.WAITING:
		if _find_zombie() != null:
			_begin_swing()
		return
	_elapsed += delta
	_life_left = maxf(_life_left - delta, 0.0)
	if not _damaged and _reached_damage_frame():
		_hit()
	if _life_left <= 0.0:
		_finish()


## 触发：起挥耙动画 + 挥耙音（原版 `mAnimRate = 20` / `FOLEY_SWING`）
func _begin_swing() -> void:
	state = State.TRIGGERED
	_life_left = LIFE_SECONDS
	_elapsed = 0.0
	_damaged = false
	if _animator != null:
		_animator.set_frozen(false)
	_play_sfx(SFX_SWING)


## 动画走到 80%（拿不到时长时按首帧后立刻结算）
func _reached_damage_frame() -> bool:
	if _animator == null:
		return true
	var length := _animator.get_animation_length(ANIM)
	return length <= 0.0 or _elapsed >= length * DAMAGE_FRACTION


## 对框内第一只僵尸结算伤害（原版 `RakeFindZombie()` + `TakeDamage(1800, 0U)`）
func _hit() -> void:
	_damaged = true
	var zombie := _find_zombie()
	if zombie == null:
		return
	zombie.take_damage(DamageKeys.create(DAMAGE, null, 0, DamageKeys.TYPE_NORMAL))
	_play_sfx(SFX_BONK)


## 框内第一只可被伤害的僵尸（原版 `RakeFindZombie()`）
func _find_zombie() -> Zombie:
	if _manager == null:
		return null
	for zombie: Zombie in _manager.get_zombies():
		if not is_instance_valid(zombie) or not zombie.is_alive():
			continue
		if zombie.lane != lane or zombie.is_mowed():
			continue
		if zombie.definition != null and zombie.definition.is_bobsled():
			continue
		if _overlaps(zombie.get_zombie_rect()):
			return zombie
	return null


## 矩形相交（原版 `GetRectOverlap(...) >= 0`，边贴边也算）
func _overlaps(rect: Rect2) -> bool:
	var overlap_x := minf(_attack_rect.end.x, rect.end.x) - maxf(_attack_rect.position.x, rect.position.x)
	var overlap_y := minf(_attack_rect.end.y, rect.end.y) - maxf(_attack_rect.position.y, rect.position.y)
	return overlap_x >= 0.0 and overlap_y >= 0.0


func _finish() -> void:
	if state == State.DONE:
		return
	state = State.DONE
	visible = false
	removed.emit()
	queue_free()


func _play_sfx(path: String) -> void:
	var stream := AssetRegistry.get_audio(path)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)
