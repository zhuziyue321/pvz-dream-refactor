class_name LawnMower
extends Node2D
## 一行的小推车（原版 `Lawn/LawnMower.cpp`）。
##
## 三条状态：从屏幕外滚进来 → 待命 → 被僵尸触发后向右冲，碾掉这一行碰到的僵尸。
## 每一行有一辆，用掉之后这一行再进僵尸就判负（原版 `ZombiesWon()` 口径），
## 判负仍由 `BattleManager` 统一做，本类只在被触发时把「这行已经用掉了」告诉它。
##
## 触发口径照原版 `LawnMower::Update()`：待命时也每帧扫 `GetLawnMowerAttackRect()`
## （`Rect(mPosX, mPosY, 50, 80)`）与僵尸框重叠；僵尸走到 `BOARD_EDGE` 的进屋回调
## 只作为兜底（车已冲出去 / 判定慢了一帧时仍要把那只碾掉）。
## 被碾的僵尸走 `Zombie.mow_down()`（本体 transform 近似原版 `LawnMoweredZombie`），
## 不再是瞬间 `die()`；差异记在 `docs/模块/关卡1-1.md`。
##
## 对齐原版的三处细节：
##   · 影子（`Draw()` 的 `IMAGE_PLANTSHADOW`，草地车偏移 `(-7, 47)`、缩放 1.0）；
##   · chomp 减速：待命时碾到第一只是 25 tick、冲刺中再碾到是 50 tick（`MowZombie()`）；
##   · 草坪车冲上泳池行（`mPosX > 50`）溅水自毁时播 `SOUND_ZOMBIE_ENTERING_WATER`
##     （`zombiesplash.ogg`；水池清洁车本作没商店，泳池行一律跑草坪车这条分支）。

## 触发（传入行号；宿主据此标记该行推车已用）
signal triggered(lane: int)
## 冲出棋盘（这一行彻底没有推车了）
signal finished(lane: int)

enum State { ROLLING_IN, READY, TRIGGERED, DONE }

## 待命 x（原版滚进来到 `mPosX = -21`，reanim 原点再按贴图偏移画）
const STAND_X := -21.0
## 出场起点兜底（原版 `mPosX = -160`；拿不到地图时用，见 `get_offscreen_x()`）
const OFFSCREEN_X := -160.0
## 起点离可见区左沿再让出的余量（车体宽度 + 一点空白），保证整辆车都在视野外
const OFFSCREEN_MARGIN := 120.0
## 出场时长（原版 `mRollingInCounter` 0→100 tick = 1 秒）
const ROLL_IN_SECONDS := 1.0
## 滚进速度（原版 -160 → -21 用 1 秒 ≈ 139 px/s）；起点被视口推远时按它把时长拉长
const ROLL_IN_SPEED := (STAND_X - OFFSCREEN_X) / ROLL_IN_SECONDS
## 冲刺速度（原版 `aSpeed = 3.33` / tick = 333 px/s）
const MOW_SPEED := 333.0
## 碾到僵尸后的减速下限（原版 chomp 曲线末端 `1.0` / tick = 100 px/s）
const CHOPPED_SPEED := 100.0
## 待命中碾到第一只僵尸的减速帧数（原版 `MowZombie()`：READY 时 `StartMower()` + 25）
const CHOMP_ON_START := 25
## 冲刺中再碾到僵尸的减速帧数（原版 `MowZombie()`：TRIGGERED 时写 50）
const CHOMP_ON_TRIGGERED := 50
## 车头攻击框（原版 `GetLawnMowerAttackRect()`）
const ATTACK_SIZE := Vector2(50.0, 80.0)
## 影子贴图左上角相对车原点的偏移（原版 `Draw()`：`mPosX - 7` / `mPosY + 47`，草地车）
const SHADOW_OFFSET := Vector2(-7.0, 47.0)
## 冲出棋盘的 x：原版 `WIDE_BOARD_WIDTH - WIDESCREEN_OFFSETX = 1040`，
## 本作棋盘层只有 800 宽、16:9 视口右沿在板坐标 ≈933，取 940 免得早退场
const EXIT_X := 940.0

## R2GA 烘焙的 reanim 场景（`pak/reanim/LawnMower.reanim` → `-om auto`）
const ANIM_SCENE := "res://assets/reanim/mowers/lawn_mower/LawnMower.tscn"
## 正常车动作（原版 `SetFramesForLayer("anim_normal")`）
const ANIM_NORMAL := &"LawnMower_normal"
## 场景在车节点里的落点 / 缩放：原版 `LawnMower::Draw()` 把 reanim 画在
## `mPosX + 6`、`mPosY`，而 reanim 自身位置是 `AddReanimation(0, 18)`，
## 再叠 `OverrideScale(0.85, 0.85)` —— 合成后动画根偏移 (6, 18)、缩放 0.85
const ANIM_OFFSET := Vector2(6.0, 18.0)
const ANIM_SCALE := 0.85
## 触发时的播放倍率：原版 `StartMower()` 写 `mAnimRate = 70`，reanim 是 20 fps
const ANIM_SPEED := 3.5

## 本车负责的行
var lane: int = 0
## 当前状态
var state: State = State.ROLLING_IN
## 本场管理器（碾僵尸 / 通知用）
var manager: BattleManager = null

var _chomp_counter := 0
## 入场缓动（滚动途中被触发 / 直接落位时要 kill，别把车又拉回待命位）
var _intro_tween: Tween = null
## 动画播放器（R2GA 烘焙场景）
var _animator: ReanimAnimator = null


func _ready() -> void:
	## 压在同一行的僵尸(30)之上、子弹(45)之下（Dream：`lane * 50 + 40`）
	z_index = lane * Entity.Z_INDEX_STEP + 40
	position.x = get_offscreen_x()
	_setup_animator()
	_setup_shadow()


## 入场起点 x：原版 `-160` 是按「可见区左沿 = 棋盘左沿」量的；本作 16:9 视口比棋盘宽
## （1066 下棋盘左沿在 133），照搬 -160 会让车屁股露在屏幕左沿。
## 相机归位时可见区左沿在世界 0，换算到板坐标是 `-origin.x`，再往左让出车宽才是视野外。
func get_offscreen_x() -> float:
	var view_left := OFFSCREEN_X
	if manager != null and manager.get_map() != null:
		view_left = -manager.get_map().get_battle_origin().x
	return minf(OFFSCREEN_X, view_left - OFFSCREEN_MARGIN)


## 装 R2GA 场景：待命 / 入场时原版 `mAnimRate = 0`（轮子不转），先定格在首帧
func _setup_animator() -> void:
	_animator = ReanimAnimator.new()
	_animator.name = "Animator"
	_animator.position = ANIM_OFFSET
	_animator.scale = Vector2(ANIM_SCALE, ANIM_SCALE)
	if not _animator.setup_scene(ANIM_SCENE, "LawnMower"):
		_animator.free()
		_animator = null
		return
	add_child(_animator)
	_animator.play_static(ANIM_NORMAL)


## 影子：原版 `LawnMower::Draw()` 先画 `IMAGE_PLANTSHADOW` 再画车，夜里换 `IMAGE_PLANTSHADOW2`；
## 车体 0.85 缩放不影响影子（原版影子 `aScale` 保持 1.0）
func _setup_shadow() -> void:
	var profile := ShadowProfile.new()
	profile.offset = SHADOW_OFFSET
	var shadow := ShadowSprite.new()
	shadow.name = "Shadow"
	add_child(shadow)
	## 影子排在 Body 之前（同层兄弟按子节点顺序绘制，先加的是下面那层）
	move_child(shadow, 0)
	shadow.apply(profile)
	## 原版 `StageIsNight()` 选 `IMAGE_PLANTSHADOW2`；地图在推车之前装配好，这里直接问它
	if manager != null:
		var map := manager.get_map()
		if map != null:
			shadow.set_night(map.is_night())


func _process(delta: float) -> void:
	if manager == null:
		return
	match state:
		State.READY:
			## 原版 READY 时也扫攻击框；埋在房子边上的僵尸还没走到 BOARD_EDGE 就会被碾
			_mow_in_lane()
		State.TRIGGERED:
			var speed := MOW_SPEED
			if _chomp_counter > 0:
				## 原版走 `TodAnimateCurve(... CURVE_BOUNCE_SLOW_MIDDLE)`，这里线性近似
				speed = lerpf(CHOPPED_SPEED, MOW_SPEED,
					float(_chomp_counter) / float(CHOMP_ON_TRIGGERED))
				_chomp_counter -= 1
			position.x += speed * delta
			_mow_in_lane()
			var map := manager.get_map()
			var in_pool := map != null and map.is_pool_row(lane)
			## 原版 LAWNMOWER_LAWN 冲上水道会在 x>50 时溅水自毁（没买泳池清洁车）
			if in_pool and position.x > 50.0:
				_finish(true)
			elif position.x >= EXIT_X:
				_finish(false)


func _finish(drowned: bool = false) -> void:
	state = State.DONE
	visible = false
	## 原版这条分支播 `SOUND_ZOMBIE_ENTERING_WATER`（pak：zombiesplash.ogg）
	if drowned:
		var splash := AssetRegistry.get_audio("res://pak/sounds/zombiesplash.ogg")
		if splash != null:
			SoundManager.play_sfx_with_pool(splash)
	finished.emit(lane)
	set_process(false)


#region 装配 / 入场
## 交给本场管理器，按行的 y 摆好；车先在屏幕外等 `play_intro()`
func setup(battle_manager: BattleManager, row: int, y: float) -> void:
	manager = battle_manager
	lane = row
	position = Vector2(get_offscreen_x(), y)
	state = State.ROLLING_IN
	set_process(true)


## 从屏幕外滚到待命位（原版 `MOWER_ROLLING_IN` 的 100 tick 缓动）
##
## 起点被视口推远时按 [constant ROLL_IN_SPEED] 把时长拉长，别让车在 1 秒里横穿整个画面。
func play_intro(delay: float = 0.0) -> void:
	if state != State.ROLLING_IN:
		return
	var distance := maxf(STAND_X - position.x, 0.0)
	var seconds := maxf(distance / ROLL_IN_SPEED, 0.05)
	_intro_tween = create_tween()
	_intro_tween.tween_interval(delay)
	_intro_tween.tween_property(self, "position:x", STAND_X, seconds) \
		.set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_QUAD)
	_intro_tween.tween_callback(_on_rolled_in)


## 续玩快照直接落位：车已经在这一局里待命过，不再重播 1 秒入场
func snap_to_ready() -> void:
	_kill_intro_tween()
	position.x = STAND_X
	state = State.READY
	set_process(true)


## 打断入场缓动（滚动途中被触发 / 直接落位）：否则 tween 会把冲刺中的车拉回待命位
func _kill_intro_tween() -> void:
	if _intro_tween != null and _intro_tween.is_valid():
		_intro_tween.kill()
	_intro_tween = null


func _on_rolled_in() -> void:
	if state == State.ROLLING_IN:
		state = State.READY
#endregion


#region 触发 / 碾僵尸
## 这一行还能不能救（进屋判定用它）
func can_save() -> bool:
	return state == State.READY or state == State.ROLLING_IN


## 被触发：开始向右冲，并立刻碾掉撞上来的那只
func trigger() -> bool:
	if not can_save():
		return false
	_begin_trigger()
	_mow_in_lane()
	return true


func _begin_trigger() -> void:
	state = State.TRIGGERED
	_kill_intro_tween()
	triggered.emit(lane)
	## 原版 `StartMower()`：`mAnimRate = 70`（轮子飞转）+ FOLEY_LAWNMOWER
	if _animator != null:
		_animator.play(ANIM_NORMAL, true, ANIM_SPEED)
	var stream := AssetRegistry.get_audio("res://pak/sounds/lawnmower.ogg")
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)
	set_process(true)


## 扫这一行、车头攻击框碰到的僵尸（原版 `Update()` 里逐帧扫 `GetLawnMowerAttackRect()`）
func _mow_in_lane() -> void:
	if manager == null:
		return
	var attack := Rect2(position.x, position.y, ATTACK_SIZE.x, ATTACK_SIZE.y)
	for zombie: Zombie in manager.get_zombies():
		if not is_instance_valid(zombie) or not zombie.is_alive() or zombie.is_boss():
			continue
		if zombie.lane != lane or zombie.is_mowed():
			continue
		if not _hits(zombie, attack):
			continue
		mow_zombie(zombie)


## 攻击框与僵尸框相交（原版 `GetRectOverlap(...) > 0`；浮点不能走 `mini`，会被截成整数）
func _hits(zombie: Zombie, attack: Rect2) -> bool:
	var rect := zombie.get_zombie_rect()
	var overlap_x := minf(attack.position.x + attack.size.x, rect.position.x + rect.size.x) \
			- maxf(attack.position.x, rect.position.x)
	var overlap_y := minf(attack.position.y + attack.size.y, rect.position.y + rect.size.y) \
			- maxf(attack.position.y, rect.position.y)
	return overlap_x > 0.0 and overlap_y > 0.0


## 碾掉一只僵尸（进屋兜底也走这里，绕过攻击框直接结算）
##
## 去重靠 `Zombie.is_mowed()`（原版判 `mZombiePhase != PHASE_ZOMBIE_MOWERED`），
## 不再自己存 instance_id —— 节点释放后 id 会被复用，字典会把新僵尸当旧的跳过。
func mow_zombie(zombie: Zombie) -> void:
	if zombie == null or not is_instance_valid(zombie) or not zombie.is_alive():
		return
	if zombie.is_boss() or zombie.is_mowed():
		return
	## 原版 `MowZombie()`：待命中碾到第一只先 `StartMower()`，减速只给 25；
	## 冲刺中再碾到的才按 50 算
	var was_ready := can_save()
	if was_ready:
		_begin_trigger()
	if not zombie.mow_down():
		return
	_chomp_counter = CHOMP_ON_START if was_ready else CHOMP_ON_TRIGGERED
#endregion
