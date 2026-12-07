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
##
## 动画分两段（原版 `BossHeadSpitContact()`）：`anim_form` 吐出来那一下播一遍（rate 16），
## 之后换成 `anim_role` 循环滚动（rate 2）；y 每帧按当前 x 重取行高
## （原版 `UpdateBossFireball()` 的 `aPosY = GetPosYBasedOnRow(aPosX + 75) - 90`），
## 所以屋顶斜坡上球是顺着坡滚的。
##
## 滚动时挂原版 `Fireball_Trail.xml` 的两个发射器（见 [BossParticles]）：球身甩火星，
## 地面每滚一段留一块碎石。粒子挂在 [member Node.get_parent]（战场层）上而不是球身上，
## 已吐出的粒子才不会被球一起拖走。

## 原版球速取 `GetTrackVelocity("_ground")`，屋顶一行约 400 px/s
const SPEED := 400.0
## 出屏判定（原版 `mPosX < -180`）
const EXIT_X := -180.0
## 球心到植物框中心的横向距离在此以内算压到
const SQUISH_HALF_WIDTH := 60.0
## 压植物的采样间隔（每帧扫全场太费，10 次/秒够）
const SQUISH_INTERVAL := 0.1
## 行高取样点相对球心的横向偏移（原版 `aPosX + 75`）
const ROW_SAMPLE_OFFSET := 75.0
## 球心到行基准线的纵向偏移（原版 `-90`）
const Y_OFFSET := -90.0
## 每滚这么多像素留一块地面碎石（原版地面碎石是每帧按概率补，这里折算成距离）
const TRAIL_GROUND_STEP := 42.0
## 球身火星的吐出间隔（原版 `SpawnRate 15,80 0`：约 15~80 颗/秒）
const TRAIL_EMBERS_INTERVAL := 0.04

## 两种球的动画场景
const FIRE_SCENE := "res://assets/reanim/zombies/zombie_boss_fireball/Zombie_boss_fireball.tscn"
const ICE_SCENE := "res://assets/reanim/zombies/zombie_boss_iceball/Zombie_boss_iceball.tscn"
## 吐出那一下（原版 `anim_form`，rate 16；火 / 冰各一套动画名）
const FIRE_FORM := &"Zombie_boss_fireball_form"
const FIRE_ROLE := &"Zombie_boss_fireball_role"
const ICE_FORM := &"Zombie_boss_iceball_form"
const ICE_ROLE := &"Zombie_boss_iceball_role"

## 是不是火球（false = 冰球）
var is_fire := true
## 走哪一行
var lane := 0
## 压植物的服务：`Callable(lane: int, x: float) -> void`
var squish_service: Callable = Callable()
## 取行高的地图（原版 `GetPosYBasedOnRow()`；没有就按 `lane * 100`）
var row_map: BattleMap = null

var _animator: ReanimAnimator = null
var _squish_left := 0.0
var _form_anim := FIRE_FORM
var _role_anim := FIRE_ROLE
## 最后一颗地面碎石的 x（球往左滚，记绝对值方便比距离）
var _trail_mark_x := 0.0
var _trail_embers_left := 0.0


func setup(fire: bool, row: int) -> void:
	is_fire = fire
	lane = row


func _ready() -> void:
	z_index = 250
	if not is_fire:
		_form_anim = ICE_FORM
		_role_anim = ICE_ROLE
	_animator = ReanimAnimator.new()
	_animator.name = "Animator"
	var path := FIRE_SCENE if is_fire else ICE_SCENE
	if not _animator.setup_scene(path, "BossBall", true):
		Log.warn("僵王球：%s 载入失败" % path)
		_animator.free()
		_animator = null
		return
	add_child(_animator)
	_animator.animation_finished.connect(_on_animation_finished)
	_trail_mark_x = position.x
	## 原版 `BossHeadSpitContact()`：`anim_form` rate 16（素材 12 fps → 1.33 倍）
	if not _animator.play(_form_anim, false, 16.0 / 12.0):
		_on_animation_finished(&"")


func _process(delta: float) -> void:
	position.x -= SPEED * delta
	if row_map != null:
		position.y = row_map.get_zombie_y(position.x + ROW_SAMPLE_OFFSET, lane) + Y_OFFSET
	_tick_trail(delta)
	if position.x <= EXIT_X:
		queue_free()
		return
	_squish_left -= delta
	if _squish_left > 0.0:
		return
	_squish_left = SQUISH_INTERVAL
	if squish_service.is_valid():
		squish_service.call(lane, position.x)


## 滚动拖尾：球身火星按时间吐，地面碎石按距离留（原版两个发射器都在球 reanim 的 track 上）
func _tick_trail(delta: float) -> void:
	var parent := get_parent()
	if parent == null:
		return
	_trail_embers_left -= delta
	if _trail_embers_left <= 0.0:
		_trail_embers_left = TRAIL_EMBERS_INTERVAL
		BossParticles.embers(parent, position, is_fire)
	if absf(position.x - _trail_mark_x) >= TRAIL_GROUND_STEP:
		_trail_mark_x = position.x
		## `position.y` 是球心（地面线往上 90），碎石要落在行基准线上
		BossParticles.ground_mark(parent, Vector2(position.x, position.y - Y_OFFSET), is_fire)


## `anim_form` 播完就换滚动循环（原版 `anim_role` rate 2 → 素材 12 fps 下 0.1667 倍）
func _on_animation_finished(anim_name: StringName) -> void:
	if _animator == null or anim_name == _role_anim:
		return
	_animator.play(_role_anim, true, 2.0 / 12.0)
