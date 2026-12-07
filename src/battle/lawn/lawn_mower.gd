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
## 对齐原版的四处细节：
##   · 影子（`Draw()` 的 `IMAGE_PLANTSHADOW`，草地车偏移 `(-7, 47)`、缩放 1.0）；
##   · 入场：起点 `-80`、250 ms、曲线 `CURVE_EASE_IN_OUT`（= `S(S(t))`），见 `CutScene::AnimateBoard()`；
##   · chomp 减速：待命时碾到第一只是 25 tick、冲刺中再碾到是 50 tick（`MowZombie()`）；
##   · 泳池行有两条分支：没买泳池清洁车时是草坪车冲上水面（`mPosX > 50`）溅水自毁；
##     买过之后换成 `PoolCleaner`（`mMowerType == LAWNMOWER_POOL`），会沉进水里、吸走僵尸、
##     从池子另一头爬上岸，永不溺水（见 `_update_pool_height()` / `mow_zombie()`）；
##   · 屋顶关换成 `RoofCleaner`（`mMowerType == LAWNMOWER_ROOF`）：本作没买屋顶清洁车时
##     屋顶根本不摆车（`Board::InitLawnMowers()` 开局就 return），所以这一支只在已购买时出现。
##     它只改画法（落点 / 影子 / 播放倍率），碾僵尸、速度、chomp 减速与草坪车完全一致。

## 触发（传入行号；宿主据此标记该行推车已用）
signal triggered(lane: int)
## 冲出棋盘（这一行彻底没有推车了）
signal finished(lane: int)

enum State { ROLLING_IN, READY, TRIGGERED, SQUISHED, DONE }
## 车的种类（原版 `LawnMowerType`）：草坪车 / 泳池清洁车 / 屋顶清洁车
enum Kind { LAWN, POOL, ROOF }
## 清洁车的四种高度（原版 `MowerHeight`）：陆地 / 下沉中 / 水里 / 上浮中
enum PoolHeight { LAND, DOWN, IN_POOL, UP }

## 待命 x（原版滚进来到 `mPosX = -21`，reanim 原点再按贴图偏移画）
const STAND_X := -21.0
## 出生点兜底（原版 `LawnMowerInitialize()` 的 `mPosX = -160`，车还不可见；拿不到地图时用）
const OFFSCREEN_X := -160.0
## 起点离可见区左沿再让出的余量（车体宽度 + 一点空白），保证整辆车都在视野外
const OFFSCREEN_MARGIN := 120.0
## 入场起点：原版开局走 `CutScene::AnimateBoard()` 的 `-80` → `-21`，
## 不是 `LawnMower::Update()` 里补车那条 `-160` → `-21` 的 100 tick 分支
## （本作没有商店补车，只照开局这条）
const ROLL_IN_START_X := -80.0
## 入场时长（原版 `TimeLawnMowerDuration = 250` ms）
const ROLL_IN_SECONDS := 0.25
## 入场均速（原版 `-80` → `-21` 用 0.25 秒 = 236 px/s）；
## 起点被视口推远时按它把时长拉长，画面上的速度与原版一致
const ROLL_IN_SPEED := (STAND_X - ROLL_IN_START_X) / ROLL_IN_SECONDS
## 冲刺速度（原版 `aSpeed = 3.33` / tick = 333 px/s）
const MOW_SPEED := 333.0
## 碾到僵尸后的减速下限（原版 chomp 曲线末端 `1.0` / tick = 100 px/s）
const CHOPPED_SPEED := 100.0
## 待命中碾到第一只僵尸的减速时长（原版 `MowZombie()`：READY 时 `StartMower()` + 25 tick）
##
## 注意 chomp 曲线的窗口恒为 50 tick，这里的 25 只是「从窗口中点起算」，
## 所以待命碾到第一只那一刻就已经是最慢（见 `_chomp_speed()`）。
const CHOMP_ON_START_SECONDS := 0.25
## 冲刺中再碾到僵尸的减速时长（原版 `MowZombie()`：TRIGGERED 时写 50 tick）
const CHOMP_ON_TRIGGERED_SECONDS := 0.5
## 碾到僵尸时的碎裂音（原版 `MowZombie()` 的 `FOLEY_SPLAT`：三份录音随机挑一条）
const SPLAT_SOUNDS := [
	"res://pak/sounds/splat.ogg",
	"res://pak/sounds/splat2.ogg",
	"res://pak/sounds/splat3.ogg",
]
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
## 泳池清洁车（`pak/reanim/PoolCleaner.reanim` → `-om auto`）
const POOL_ANIM_SCENE := "res://assets/reanim/mowers/pool_cleaner/PoolCleaner.tscn"
const POOL_ANIM_LAND := &"PoolCleaner_land"
const POOL_ANIM_WATER := &"PoolCleaner_water"
const POOL_ANIM_SUCK := &"PoolCleaner_suck"
const POOL_ANIM_LANDSUCK := &"PoolCleaner_landsuck"
## 清洁车 reanim 缩放：原版 `LawnMowerInitialize()` 对它 `OverrideScale(0.8, 0.8)`
const POOL_ANIM_SCALE := 0.8
## 清洁车触发后的 reanim 倍率：原版 `StartMower()` 写 `mAnimRate = 35`（reanim 12 fps）
const POOL_ANIM_SPEED := 35.0 / 12.0
## 清洁车待命 / 冲刺时的 reanim 落点：原版 `Draw()` 在 (6,18) 上再 `-33` / `(-10,-7)`
const POOL_READY_OFFSET := Vector2(6.0, -15.0)
const POOL_TRIGGERED_OFFSET := Vector2(-4.0, 11.0)
## 清洁车在水里的影子偏移（原版 `Draw()` 对 POOL 再 `(-17,-8)`）
const POOL_SHADOW_OFFSET := Vector2(-24.0, 39.0)
## 泳池清洁车速度：原版 `Update()` 对 `LAWNMOWER_POOL` 用 `aSpeed = 2.5`（250 px/s）
const POOL_SPEED := 250.0
## 被僵王火球压扁后的残留时长（原版 `SquishMower()` 写 `mSquishedCounter = 500`）
const SQUISH_SECONDS := 5.0
## 压扁后的车体变换（原版 `OverrideScale(0.85, 0.22)` + `SetPosition(-11, 65)`）
const SQUISH_SCALE := Vector2(0.85, 0.22)
const SQUISH_OFFSET := Vector2(-11.0, 65.0)
## 压扁音（原版 `FOLEY_SQUISH`；pak 里没有同名文件，用碾压的 splat 代替）
const SQUISH_SOUND := "res://pak/sounds/splat.ogg"

## 屋顶清洁车（`pak/reanim/RoofCleaner.reanim` → `-om auto`）。这份 reanim 没有命名动作，
## 只有一条 9 帧的整轴循环，R2GA 把它装进 `AnimLib` 的 `ALL_ANIMS`。
const ROOF_ANIM_SCENE := "res://assets/reanim/mowers/roof_cleaner/RoofCleaner.tscn"
const ROOF_ANIM_ALL := &"ALL_ANIMS"
## 触发后的 reanim 倍率：原版 `StartMower()` 对非泳池车一律写 `mAnimRate = 70`（reanim 12 fps）
const ROOF_ANIM_SPEED := 70.0 / 12.0
## 待命 / 冲刺时的 reanim 落点：原版 `Draw()` 在 (6,18) 上再 `mTransY -= 40`；
## 触发后改 `(-10, -4)`（`mTransX -= 10` / `mTransY -= 4`）
const ROOF_READY_OFFSET := Vector2(6.0, -22.0)
const ROOF_TRIGGERED_OFFSET := Vector2(-4.0, 14.0)
## 屋顶车的影子偏移（原版 `Draw()` 对 ROOF 再 `(-9, -36)`、`aScaleY = 1.2`；
## 触发后 `aShadowY += 36` 落回地面那一档）
const ROOF_SHADOW_OFFSET := Vector2(-16.0, 11.0)
const ROOF_SHADOW_TRIGGERED_OFFSET := Vector2(-16.0, 47.0)
const ROOF_SHADOW_SCALE_Y := 1.2
## 下水 / 上岸的垂直速度：原版 `mAltitude ±= 2` / tick（120 px/s）
const POOL_SINK_SPEED := 120.0
## 水里下沉深度（原版 `mAltitude <= -28` 切 `MOWER_HEIGHT_IN_POOL`）
const POOL_SINK_DEPTH := 28.0
## 水面在棋盘坐标里的左右沿（原版 `UpdatePool()` 写死的 `mPosX > 26 && mPosX < 660`）
const POOL_RANGE_MIN := 26.0
const POOL_RANGE_MAX := 660.0
## 草皮车冲进水里自毁的那朵水花（原版 `AddReanimation(mPosX, mPosY + 25, mRenderOrder + 1,
## REANIM_SPLASH)` + `OverrideScale(1.2, 0.8)`）
const POOL_SPLASH_OFFSET := Vector2(0.0, 25.0)
const POOL_SPLASH_SCALE := Vector2(1.2, 0.8)
const POOL_SPLASH_SOUND := "res://pak/sounds/zombiesplash.ogg"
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
## 这辆是哪种车（原版 `LawnMowerType`）
var kind: Kind = Kind.LAWN
## 这辆是不是泳池清洁车（泳池行 + 买过 `STORE_ITEM_POOL_CLEANER`）
var pool_cleaner: bool:
	get:
		return kind == Kind.POOL
## 这辆是不是屋顶清洁车（屋顶场景 + 买过 `STORE_ITEM_ROOF_CLEANER`）
var roof_cleaner: bool:
	get:
		return kind == Kind.ROOF
## 清洁车当前高度 / 离地高度（原版 `mMowerHeight` / `mAltitude`）
var _pool_height: PoolHeight = PoolHeight.LAND
var _altitude := 0.0

var _chomp_left := 0.0
## 被压扁后还要留多久（原版 `mSquishedCounter`）
var _squish_left := 0.0
## 入场插值（手写而非 `Tween`：原版曲线 `S(S(t))` 在 Godot 里没有对应的 ease/trans）
var _intro_running := false
var _intro_delay := 0.0
var _intro_elapsed := 0.0
var _intro_seconds := ROLL_IN_SECONDS
var _intro_start_x := 0.0
## 动画播放器（R2GA 烘焙场景）
var _animator: ReanimAnimator = null
## 影子（清洁车下水后要藏起来）
var _shadow: ShadowSprite = null


func _ready() -> void:
	## 压在同一行的僵尸(30)之上、子弹(45)之下（Dream：`lane * 50 + 40`）
	z_index = lane * Entity.Z_INDEX_STEP + 40
	position.x = get_offscreen_x()
	if pool_cleaner:
		_setup_pool_animator()
	elif roof_cleaner:
		_setup_roof_animator()
	else:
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


## 清洁车：`PoolCleaner.reanim`，待命定格 `anim_land`，缩放 0.8、原点比草坪车再抬 33 px
## （原版 `LawnMowerInitialize()` 的 `OverrideScale(0.8)` + `Draw()` 的 `mTransY -= 33`）
func _setup_pool_animator() -> void:
	_animator = ReanimAnimator.new()
	_animator.name = "Animator"
	_animator.position = POOL_READY_OFFSET
	_animator.scale = Vector2(POOL_ANIM_SCALE, POOL_ANIM_SCALE)
	if not _animator.setup_scene(POOL_ANIM_SCENE, "PoolCleaner"):
		_animator.free()
		_animator = null
		return
	add_child(_animator)
	_animator.play_static(POOL_ANIM_LAND)


## 屋顶清洁车：`RoofCleaner.reanim` 没有命名动作（整轴 9 帧一条循环），待命定格首帧；
## 缩放仍是草坪车的 0.85（原版只在 POOL 分支 `OverrideScale(0.8)`），落点比草坪车再抬 40 px
func _setup_roof_animator() -> void:
	_animator = ReanimAnimator.new()
	_animator.name = "Animator"
	_animator.position = ROOF_READY_OFFSET
	_animator.scale = Vector2(ANIM_SCALE, ANIM_SCALE)
	if not _animator.setup_scene(ROOF_ANIM_SCENE, "RoofCleaner"):
		_animator.free()
		_animator = null
		return
	add_child(_animator)
	_animator.play_static(ROOF_ANIM_ALL)


## 影子：原版 `LawnMower::Draw()` 先画 `IMAGE_PLANTSHADOW` 再画车，夜里换 `IMAGE_PLANTSHADOW2`；
## 车体 0.85 缩放不影响影子（原版影子 `aScale` 保持 1.0）
func _setup_shadow() -> void:
	var profile := ShadowProfile.new()
	if pool_cleaner:
		profile.offset = POOL_SHADOW_OFFSET
	elif roof_cleaner:
		profile.offset = ROOF_SHADOW_OFFSET
		profile.scale_y_factor = ROOF_SHADOW_SCALE_Y
	else:
		profile.offset = SHADOW_OFFSET
	var shadow := ShadowSprite.new()
	shadow.name = "Shadow"
	add_child(shadow)
	## 影子排在 Body 之前（同层兄弟按子节点顺序绘制，先加的是下面那层）
	move_child(shadow, 0)
	shadow.apply(profile)
	_shadow = shadow
	## 原版 `StageIsNight()` 选 `IMAGE_PLANTSHADOW2`；地图在推车之前装配好，这里直接问它
	if manager != null:
		var map := manager.get_map()
		if map != null:
			shadow.set_night(map.is_night())


func _process(delta: float) -> void:
	if manager == null:
		return
	match state:
		State.ROLLING_IN:
			_advance_intro(delta)
		State.READY:
			## 原版 READY 时也扫攻击框；埋在房子边上的僵尸还没走到 BOARD_EDGE 就会被碾
			_mow_in_lane()
		State.TRIGGERED:
			var speed := _chomp_speed()
			if _chomp_left > 0.0:
				_chomp_left = maxf(_chomp_left - delta, 0.0)
			position.x += speed * delta
			_align_to_row()
			if pool_cleaner:
				_update_pool_height(delta)
			_mow_in_lane()
			if pool_cleaner:
				## 清洁车不溺水，从池子另一头上岸后一直冲到棋盘右沿
				if position.x >= EXIT_X:
					_finish(false)
			else:
				var map := manager.get_map()
				var in_pool := map != null and map.is_pool_row(lane)
				## 原版 LAWNMOWER_LAWN 冲上水道会在 x>50 时溅水自毁（没买泳池清洁车）
				if in_pool and position.x > 50.0:
					_finish(true)
				elif position.x >= EXIT_X:
					_finish(false)
		State.SQUISHED:
			## 原版 `Update()` 的 `MOWER_SQUISHED` 分支：压扁后数 500 tick 才彻底消失
			_squish_left -= delta
			if _squish_left <= 0.0:
				_finish(false)


## 收场（冲过右沿 / 水里自毁 / 压扁后超时）
##
## 原版 `LawnMower::Update()` 里「草皮车冲上水道、`mPosX > 50`」那一支会先铺一朵 `REANIM_SPLASH`
## 水花 + `PARTICLE_PLANTING_POOL` 水滴，再播 `SOUND_ZOMBIE_ENTERING_WATER` 才 `Die()`。
func _finish(drowned: bool = false) -> void:
	state = State.DONE
	visible = false
	if drowned:
		var parent := get_parent()
		if parent != null:
			ZombiePoolSplash.spawn_at(parent, position + POOL_SPLASH_OFFSET, z_index + 1,
				POOL_SPLASH_SCALE)
		var splash := AssetRegistry.get_audio(POOL_SPLASH_SOUND)
		if splash != null:
			SoundManager.play_sfx_with_pool(splash)
	finished.emit(lane)
	set_process(false)


#region 装配 / 入场
## 交给本场管理器，按行的 y 摆好；车先在屏幕外等 `play_intro()`
##
## [param as_kind] 车种：屋顶场景传 [constant Kind.ROOF]、泳池行且买过清洁车传 [constant Kind.POOL]，
## 其余 [constant Kind.LAWN]（必须在 `add_child()` 前设好，`_ready()` 要按它选场景）
func setup(battle_manager: BattleManager, row: int, y: float,
		as_kind: Kind = Kind.LAWN) -> void:
	manager = battle_manager
	lane = row
	kind = as_kind
	position = Vector2(get_offscreen_x(), y)
	state = State.ROLLING_IN
	set_process(true)


## 从屏幕外滚到待命位（原版开局`CutScene::AnimateBoard()`：`-80` → `-21`、250 ms、
## `TodCurves::CURVE_EASE_IN_OUT`）
##
## 起点被视口推远时按 [constant ROLL_IN_SPEED] 把时长拉长，别让车在固定时间里横穿整个画面。
func play_intro(delay: float = 0.0) -> void:
	if state != State.ROLLING_IN:
		return
	_intro_running = true
	_intro_delay = maxf(delay, 0.0)
	_intro_elapsed = 0.0
	_intro_start_x = position.x
	_intro_seconds = maxf((STAND_X - _intro_start_x) / ROLL_IN_SPEED, 0.05)
	set_process(true)


## 入场逐帧推进：`t ∈ [0,1]` 走原版曲线，到 1 就切待命
func _advance_intro(delta: float) -> void:
	if not _intro_running:
		return
	if _intro_delay > 0.0:
		_intro_delay = maxf(_intro_delay - delta, 0.0)
		return
	_intro_elapsed += delta
	var t := clampf(_intro_elapsed / _intro_seconds, 0.0, 1.0)
	position.x = lerpf(_intro_start_x, STAND_X, _tod_ease_in_out(t))
	if t >= 1.0:
		_on_rolled_in()


## 原版 `TodCurveS()`（`TodCommon.cpp`）：`3t² - 2t³`，即 smoothstep
static func _tod_curve_s(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)


## 原版 `TodCurves::CURVE_EASE_IN_OUT` = `TodCurveS(TodCurveS(t))`（两次 smoothstep，两端更缓）
static func _tod_ease_in_out(t: float) -> float:
	return _tod_curve_s(_tod_curve_s(t))


## 原版 `TodCurveBounce()`：`1 - |2t - 1|`（中点抬到 1，两端回 0）
static func _tod_curve_bounce(t: float) -> float:
	return 1.0 - absf(2.0 * t - 1.0)


## 原版 `TodCurveInvQuad()`：`2t - t²`（缓出）
static func _tod_curve_inv_quad(t: float) -> float:
	return 2.0 * t - t * t


## 原版 `TodCurves::CURVE_BOUNCE_SLOW_MIDDLE` = `TodCurveInvQuad(TodCurveBounce(t))`
static func _tod_bounce_slow_middle(t: float) -> float:
	return _tod_curve_inv_quad(_tod_curve_bounce(t))


func _on_rolled_in() -> void:
	_intro_running = false
	if state == State.ROLLING_IN:
		state = State.READY
#endregion


#region 触发 / 碾僵尸
## 冲刺中的车速（原版 `Update()`）：chomp 计数 > 0 时按
## `TodAnimateCurveFloat(50, 0, mChompCounter, aSpeed, 1.0f, CURVE_BOUNCE_SLOW_MIDDLE)`
## 从 333 压到 100 再回到 333。窗口固定 50 tick，待命碾到第一只是从 25 tick 起算
## （t 从 0.5 开始，一上来就最慢），冲刺中再碾到才是完整的一趟减速
func _chomp_speed() -> float:
	var base_speed := POOL_SPEED if pool_cleaner else MOW_SPEED
	if _chomp_left <= 0.0:
		return base_speed
	var t := 1.0 - clampf(_chomp_left / CHOMP_ON_TRIGGERED_SECONDS, 0.0, 1.0)
	return lerpf(base_speed, CHOPPED_SPEED, _tod_bounce_slow_middle(t))


## 清洁车的水面进出（原版 `UpdatePool()`）：进池下沉 28 px 换 `anim_water`，
## 出池上浮换回 `anim_land`；水里不画影子。
func _update_pool_height(delta: float) -> void:
	var in_range := position.x > POOL_RANGE_MIN and position.x < POOL_RANGE_MAX
	match _pool_height:
		PoolHeight.LAND:
			if in_range:
				_play_pool_splash("res://pak/sounds/zombiesplash.ogg")
				_pool_height = PoolHeight.DOWN
		PoolHeight.DOWN:
			_altitude = maxf(_altitude - POOL_SINK_SPEED * delta, -POOL_SINK_DEPTH)
			if _altitude <= -POOL_SINK_DEPTH:
				_altitude = -POOL_SINK_DEPTH
				_pool_height = PoolHeight.IN_POOL
				if _animator != null:
					_animator.play(POOL_ANIM_WATER, true, POOL_ANIM_SPEED)
		PoolHeight.IN_POOL:
			if not in_range:
				_altitude = -POOL_SINK_DEPTH
				_pool_height = PoolHeight.UP
				_play_pool_splash("res://pak/sounds/plant_water.ogg")
				if _animator != null:
					_animator.play(POOL_ANIM_LAND, true, POOL_ANIM_SPEED)
		PoolHeight.UP:
			_altitude = minf(_altitude + POOL_SINK_SPEED * delta, 0.0)
			if _altitude >= 0.0:
				_altitude = 0.0
				_pool_height = PoolHeight.LAND
	_apply_pool_draw()


## 清洁车每帧的 reanim 落点：待命 / 冲刺两套偏移，再按 `mAltitude` 上下浮
func _apply_pool_draw() -> void:
	if _animator == null:
		return
	var base := POOL_TRIGGERED_OFFSET if state == State.TRIGGERED else POOL_READY_OFFSET
	_animator.position = base + Vector2(0.0, -_altitude)
	if _shadow != null:
		_shadow.visible = _pool_height == PoolHeight.LAND


func _play_pool_splash(path: String) -> void:
	var stream := AssetRegistry.get_audio(path)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)


## 车 y 跟着当前 x 重算（原版 `Update()`：`mPosY = GetPosYBasedOnRow(mPosX + 40, mRow) + 23`）。
## 平地上是定值；屋顶斜坡这类随 x 变的地形才看得出，泳池水面同理
func _align_to_row() -> void:
	if manager == null:
		return
	var map := manager.get_map()
	if map == null:
		return
	position.y = map.get_zombie_y(position.x + 40.0, lane) + 23.0


## 这一行还能不能救（进屋判定用它）
func can_save() -> bool:
	return state == State.READY or state == State.ROLLING_IN


## 被僵王火球压扁（原版 `LawnMower::SquishMower()`）：车不再能救场，压成薄片留 5 秒再消失。
##
## 原版只改 reanim 的缩放 / 落点并播 `FOLEY_SQUISH`，不触发冲刺、也不掉钱。
func squish_by_ball() -> void:
	if state == State.DONE or state == State.SQUISHED:
		return
	_intro_running = false
	state = State.SQUISHED
	_squish_left = SQUISH_SECONDS
	_chomp_left = 0.0
	if _animator != null:
		_animator.scale = SQUISH_SCALE
		_animator.position = SQUISH_OFFSET
	if _shadow != null:
		_shadow.visible = false
	var stream := AssetRegistry.get_audio(SQUISH_SOUND)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)
	set_process(true)


## 被触发：开始向右冲，并立刻碾掉撞上来的那只
func trigger() -> bool:
	if not can_save():
		return false
	_begin_trigger()
	_mow_in_lane()
	return true


## 原地报废（原版 `LawnMower::Die()`）：过关时没用掉的车逐辆折金币，走的就是这一下
func die() -> void:
	if state == State.DONE:
		return
	_finish(false)


func _begin_trigger() -> void:
	state = State.TRIGGERED
	_intro_running = false
	triggered.emit(lane)
	if pool_cleaner:
		## 原版 `StartMower()`：清洁车 `mAnimRate = 35` + `FOLEY_POOL_CLEANER`；
		## Draw 里冲刺帧再往左下挪 `(-10,-7)`
		if _animator != null:
			_animator.position = POOL_TRIGGERED_OFFSET
			_animator.play(POOL_ANIM_LAND, true, POOL_ANIM_SPEED)
		var cleaner_stream := AssetRegistry.get_audio("res://pak/sounds/pool_cleaner.ogg")
		if cleaner_stream != null:
			SoundManager.play_sfx_with_pool(cleaner_stream)
	elif roof_cleaner:
		## 原版 `StartMower()` 对非泳池车都走这一支：`mAnimRate = 70` + FOLEY_LAWNMOWER。
		## 屋顶车的轮子 / 刷子从这一拍开始转；影子同时落回地面那一档（`aShadowY += 36`）
		if _animator != null:
			_animator.position = ROOF_TRIGGERED_OFFSET
			_animator.play(ROOF_ANIM_ALL, true, ROOF_ANIM_SPEED)
		if _shadow != null:
			_shadow.set_shadow_offset(ROOF_SHADOW_TRIGGERED_OFFSET)
		var roof_stream := AssetRegistry.get_audio("res://pak/sounds/lawnmower.ogg")
		if roof_stream != null:
			SoundManager.play_sfx_with_pool(roof_stream)
	else:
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
		## 原版 `LawnMower::Update()`：待命中的车只被「有头」僵尸主动触发；
		## 掉头（临界以下）的僵尸走到车头也不发车。已经冲起来的车照碾。
		if state == State.READY and not zombie.has_head():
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
##
## 清洁车不碾，是「吸」：原版 `MowZombie()` 对 `LAWNMOWER_POOL` 播 `anim_suck` /
## `anim_landsuck` + `FOLEY_SHOOP`，然后 `DieWithLoot()`（直接死、照常掉钱）。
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
	if pool_cleaner:
		_play_pool_suck()
		zombie.set_death_cause(&"pool_cleaner")
		## 原版 `DieWithLoot()`：整只被吸进去、立刻不见，但照常掉钱
		zombie.die(DeathMethods.DEVOUR)
		_chomp_left = CHOMP_ON_START_SECONDS if was_ready else CHOMP_ON_TRIGGERED_SECONDS
		return
	if not zombie.mow_down():
		return
	_play_splat()
	_chomp_left = CHOMP_ON_START_SECONDS if was_ready else CHOMP_ON_TRIGGERED_SECONDS


## 清洁车吸僵尸的动作：水里 `anim_suck`、岸上 `anim_landsuck`（原版播一次停住）
func _play_pool_suck() -> void:
	var suck_stream := AssetRegistry.get_audio("res://pak/sounds/shoop.ogg")
	if suck_stream != null:
		SoundManager.play_sfx_with_pool(suck_stream)
	if _animator == null:
		return
	var anim := POOL_ANIM_SUCK if _pool_height == PoolHeight.IN_POOL else POOL_ANIM_LANDSUCK
	_animator.play(anim, false, POOL_ANIM_SPEED)


## 原版 `MowZombie()` 的 `FOLEY_SPLAT`：每碾一只播一声，三份录音随机挑一条
func _play_splat() -> void:
	var stream := AssetRegistry.get_audio(String(SPLAT_SOUNDS[randi() % SPLAT_SOUNDS.size()]))
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)
#endregion
