class_name BossBall
extends Node2D
## 僵王吐出来的火球 / 冰球（原版 `BossHeadSpit()` → `Zombie` 类型的 `ZOMBIE_BOSS_FIREBALL` /
## `ZOMBIE_BOSS_ICEBALL`）。
##
## 只做三件事：往左滚、压死同一行上的植物、出左沿消失。
## 课件里 `x < -180` 才删（原版 `mPosX < -180`），所以它会一路滚过小推车的位置。
##
## 压植物的判定照原版 `CheckSquish(ATTACKTYPE_BALL)`：球心与本行植物的碰撞框
## 横向距离 ≤ [constant SQUISH_HALF_WIDTH]。植物由 [member squish_service] 回调交给
## `BattleManager` 处理（本类不反向引用战斗管理器）。

## 原版球速取 `GetTrackVelocity("_ground")`，屋顶一行约 400 px/s
const SPEED := 400.0
## 出屏判定（原版 `mPosX < -180`）
const EXIT_X := -180.0
## 球心到植物框中心的横向距离在此以内算压到
const SQUISH_HALF_WIDTH := 60.0
## 压植物的采样间隔（每帧扫全场太费，10 次/秒够）
const SQUISH_INTERVAL := 0.1

## 两种球的动画场景
const FIRE_SCENE := "res://assets/reanim/zombies/zombie_boss_fireball/Zombie_boss_fireball.tscn"
const ICE_SCENE := "res://assets/reanim/zombies/zombie_boss_iceball/Zombie_boss_iceball.tscn"
const ANIMATION := &"ALL_ANIMS"

## 是不是火球（false = 冰球）
var is_fire := true
## 走哪一行
var lane := 0
## 压植物的服务：`Callable(lane: int, x: float) -> void`
var squish_service: Callable = Callable()

var _animator: ReanimAnimator = null
var _squish_left := 0.0


func setup(fire: bool, row: int) -> void:
	is_fire = fire
	lane = row


func _ready() -> void:
	z_index = 250
	_animator = ReanimAnimator.new()
	_animator.name = "Animator"
	var path := FIRE_SCENE if is_fire else ICE_SCENE
	if not _animator.setup_scene(path, "BossBall", true):
		Log.warn("僵王球：%s 载入失败" % path)
		_animator.free()
		_animator = null
	else:
		add_child(_animator)
		_animator.play(ANIMATION, true)


func _process(delta: float) -> void:
	position.x -= SPEED * delta
	if position.x <= EXIT_X:
		queue_free()
		return
	_squish_left -= delta
	if _squish_left > 0.0:
		return
	_squish_left = SQUISH_INTERVAL
	if squish_service.is_valid():
		squish_service.call(lane, position.x)
