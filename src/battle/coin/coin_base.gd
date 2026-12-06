class_name CoinBase
extends DropItem
## 钱币基类：金币 / 银币 / 钻石共用的「一枚钱」。
##
## 三种来源，运动都照原版 `CoinMotion`：
##   · `COIN_MOTION_FROM_PRESENT`（`Coin::FanOutCoins()`）：点开奖励时向上扇开，
##     `5 * (sinθ, cosθ)` 每 tick、摩擦 ×0.95，`mCoinAge >= 80` 转收集；
##   · `COIN_MOTION_COIN`（僵尸掉钱，`Board::DropLootPiece()`）：往上抛、`velY += 0.15` 落下，
##     落地停在草坪上停 750 tick（钻石 1500）、最后 15 tick 淡掉，点一下才收（原版也这样）；
##   · `COIN_MOTION_LAWNMOWER_COIN`（小推车换钱）：原版 `Collect()` 当场进收集，不扇开。
##
## 收集（`Coin::UpdateCollected()` 的钱那一支）：飞向钱袋右下角的 `(49, 558)`，
## 每 tick 走掉剩余距离的 1/21，边飞边按距离缩到 0.5 倍、淡到 0.35；进 12 px 就 `ScoreCoin()`：
## 发 [signal scored] 交给宿主记账、自己消失。飞行中也还能点（原版钱在收集前一直可点）。
##
## 子类只给「长什么样 / 值多少 / 多久消失」：
##   · `GoldCoin`   金币 5，R2GA 金币场景循环播转面，落地补一声闷响；
##   · `SilverCoin` 银币 1，同款银色场景（转面动画）；
##   · `DiamondCoin` 钻石 100，R2GA 钻石场景循环播，停 15 秒。
##
## 三种币都是原版的挂件动画（`REANIM_COIN_SILVER` / `REANIM_COIN_GOLD` / `REANIM_DIAMOND`）：
## 「转」不是贴图旋转，而是 reanim 里逐帧改横向 `sx`（立面绕竖轴翻），见 `Coin_silver.reanim`。
##
## 坐标：挂在战斗场景的 `UILayer`（屏幕坐标），节点原点 = 这枚币的中心；
## 钱袋落点、草坪高度、左右边界都由宿主按棋盘原点换算好传进来（[method setup] / [method setup_ground]）。

## 飞进钱袋、算进账：参数是这枚币的面值
signal scored(value: int)
## 没人点、自己淡掉了（原版 `Die()`，这一枚不算钱）
signal expired

## 这一枚的状态
enum State { FAN, FALL, IDLE, FLY, DONE }

## 扇开后多少秒转收集（原版 `if (mCoinAge >= 80) Collect();`）
const FAN_SECONDS := 0.8
## 扇开时的摩擦（原版 `mVelX *= 0.95`；折成秒是 `0.95^(100*delta)`）
const FAN_FRICTION := 0.95
## 到这个距离内算收走（原版钱的 `aScoringDistance = 12`）
const SCORE_DISTANCE := 12.0

## 落草坪后的重力（原版 `COIN_MOTION_COIN` 每 tick `mVelY += 0.15`）
const GROUND_GRAVITY := 0.15
## 撞到左右边反弹的速度区间（原版 `±(0.4 + Rand(0.4))`，px/tick）
const WALL_BOUNCE_MIN := 0.4
const WALL_BOUNCE_MAX := 0.8
## 落地后多久自己淡掉（原版 `GetDisappearTime()`：750 tick，钻石 1500）
const DISAPPEAR_SECONDS := 7.5
const DISAPPEAR_DIAMOND_SECONDS := 15.0
## 落地的闷响（原版 `FOLEY_MONEYFALLS`，只有金币播）
const LAND_SOUND := "res://pak/sounds/moneyfalls.ogg"
## 拾取箭头（原版 `PARTICLE_COIN_PICKUP_ARROW` = `CoinPickupArrow.xml`，
## 只给 2-1 的第一枚钱）；色 `(1, .9, .4)`，1 秒里 0 → 10 → 0 上下浮动
const ARROW_TEXTURE := "res://pak/particles/DownArrow.png"
const ARROW_TINT := Color(1.0, 0.9, 0.4)
const ARROW_BOB := 10.0
const ARROW_PERIOD_SECONDS := 1.0

## 压在战利品（4093）之上，仍让开白场（4095）
const Z_INDEX := 4094

## 金币 / 银币 / 钻石转面动画的动画名（R2GA 把整条时间轴叫 `ALL_ANIMS`）
const COIN_ANIM := &"ALL_ANIMS"
## 原版 `mAnimRate *= RandRangeFloat(0.6, 1.0)`：每枚币的转速略有差别
const COIN_ANIM_RATE_MIN := 0.6
const COIN_ANIM_RATE_MAX := 1.0
## 原版钱的判定框（`mWidth = mHeight = 60`）：动画的柔光比它略宽，判定仍按这格算
const COIN_BOX_SIZE := Vector2(60.0, 60.0)
## 点走的音效（原版钱是 `FOLEY_COIN`）
const PICK_SOUND := "res://pak/sounds/coin.ogg"
## 点击框最小边长（原版钱的 `MouseHitTest()` 用 60x60 框 + `aExtraClickSize`）
const HIT_MIN_SIZE := 60.0
## 开了「自动收集钱币」后，落地多久自己飞向钱袋
const AUTO_COLLECT_DELAY := 0.3

## 面值（子类给）
var _value := 1
## 收走的落点（屏幕坐标，钱袋那个角落）
var _target := Vector2.ZERO
## 速度（px/秒；装配时由原版的 px/tick 换过来）
var _velocity := Vector2.ZERO
## 已经活了多少秒
var _age := 0.0
var _state: State = State.FAN
## 贴图尺寸（缩放 / 淡出按它算基准）
var _size := Vector2(45.0, 45.0)
## 落地高度 / 左右边界（屏幕坐标，宿主换算好传进来）
var _ground_y := 0.0
var _bounds := Rect2()
## 落地后还剩多少秒就淡出（原版 `mDisappearCounter`）
var _disappear_left := 0.0
## 要不要挂拾取箭头（原版 `mNeedsBouncyArrow`）
var _needs_arrow := false
var _arrow: Sprite2D = null
## `_ready()` 之前就装配好了（落草坪 / 推车那些一进场就该跑）
var _armed := false
## 自动收集的倒计时（设置里开了「自动收集钱币」才走）
var _auto_left := AUTO_COLLECT_DELAY
## 转面动画（金币 / 银币才有；钻石的动画在自己那个场景里）
var _anim_player: AnimationPlayer = null


func _ready() -> void:
	super()
	set_process(_armed)
	set_button_enabled(_armed)
	_start_face_anim()


## 这一层的层号（原版钱在战利品之上、白场之下）
func z_layer() -> int:
	return Z_INDEX


## 现在能不能被点：扇开中 / 下落中 / 停在草坪上都算（原版钱在收集前一直可点）
func can_be_picked() -> bool:
	return not _picked and _state in [State.FAN, State.FALL, State.IDLE]


## 被点 / 被滑动到时：飞向钱袋
func request_collect() -> void:
	play_sfx(PICK_SOUND)
	_start_collect()


#region 子类接口
## 面值（原版 `Coin::GetCoinValue()`：金币 5 / 银币 1 / 钻石 100）
func coin_value() -> int:
	return 1


## 币种 id（日志 / 宿主分流用：`gold` / `silver` / `diamond`）
func coin_kind() -> StringName:
	return &"coin"


## 中文名（日志用）
func coin_label() -> String:
	return "钱币"


## 落地后停多久开始淡出（原版 `GetDisappearTime()`）
func disappear_seconds() -> float:
	return DISAPPEAR_SECONDS


## 落地要不要补一声闷响（原版只给金币）
func plays_land_sound() -> bool:
	return false


## 建外观并把固有尺寸写进 `_size`（子类实现，装配时调）
func build_face() -> void:
	pass
#endregion


#region 装配
## 装配一枚「点开奖励扇出来」的币（**在 `add_child()` 之前调**）
##
## [param bank_target] 收走时飞向哪（屏幕坐标，钱袋角落）。
func setup(bank_target: Vector2) -> void:
	_target = bank_target
	_value = coin_value()
	build_face()
	fit_hit_box(_size, 0.0, HIT_MIN_SIZE)


## 装配一枚「掉在草坪上」的币（原版 `COIN_MOTION_COIN`，**在 `add_child()` 之前调**）
##
## [param ground_y] 落地高度（屏幕坐标，宿主已按棋盘 80~521 钳过）；
## [param bounds] 左右的中心点允许范围（屏幕坐标；撞边按原版反弹）；
## [param with_arrow] 要不要挂拾取箭头（原版只给 2-1 的第一枚钱）。
func setup_ground(ground_y: float, bounds: Rect2, with_arrow := false) -> void:
	_value = coin_value()
	build_face()
	fit_hit_box(_size, 0.0, HIT_MIN_SIZE)
	_ground_y = ground_y
	_bounds = bounds
	## 原版：`mVelY = -3 - Rand(2)`、`mVelX = -0.5 + Rand(1)`（px/tick → px/s）
	_velocity = Vector2(randf_range(-0.5, 0.5), -3.0 - randf_range(0.0, 2.0)) * TICK_RATE
	## 原版 `GetDisappearTime()`：钻石 / 挂了拾取箭头的钱停 15 秒，其余 7.5 秒
	_disappear_left = DISAPPEAR_DIAMOND_SECONDS if with_arrow else disappear_seconds()
	_needs_arrow = with_arrow
	_state = State.FALL
	_armed = true


## 扇开：原版 `FanOutCoins()` 写进 `mVelX/mVelY` 的那个初速（px/tick，转成 px/秒）
func launch(velocity: Vector2) -> void:
	_velocity = velocity * TICK_RATE
	_state = State.FAN
	_armed = true
	set_button_enabled(true)
	set_process(true)


## 小推车换钱：原版 `COIN_MOTION_LAWNMOWER_COIN` 构造里直接 `Collect()`，不扇开
func collect_now() -> void:
	_state = State.FLY
	_armed = true
	set_button_enabled(false)
	set_process(true)
	_start_collect()
#endregion


#region 取用（宿主 / 探针）
func get_value() -> int:
	return _value


func get_kind() -> StringName:
	return coin_kind()


func get_label() -> String:
	return coin_label()


func get_state() -> State:
	return _state


## 已经落地停在草坪上了（原版 `mHitGround`）
func has_hit_ground() -> bool:
	return _state == State.IDLE or _state == State.FLY
#endregion


#region 推进
func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	_age += delta
	## 原版 `Coin::Update()`：`mFadeCount != 0` 时只走淡出，压过抛落 / 收集
	if is_fading():
		return
	match _state:
		State.FAN:
			position += _velocity * delta
			_velocity *= pow(FAN_FRICTION, delta * TICK_RATE)
			if _age >= FAN_SECONDS:
				_start_collect()
		State.FALL:
			_fall_step(delta)
		State.IDLE:
			_idle_step(delta)
		State.FLY:
			_fly_step(delta)
		_:
			pass


## 原版 `UpdateFall()` 的非 `FROM_PRESENT` 分支：抛物线落下，撞墙反弹
func _fall_step(delta: float) -> void:
	if position.y + _velocity.y * delta < _ground_y:
		position += _velocity * delta
		_velocity.y += GROUND_GRAVITY * TICK_RATE * TICK_RATE * delta
		if _bounds.size.x > 0.0:
			if position.x > _bounds.end.x:
				position.x = _bounds.end.x
				_velocity.x = -(WALL_BOUNCE_MIN + randf() * (WALL_BOUNCE_MAX - WALL_BOUNCE_MIN)) \
					* TICK_RATE
			elif position.x < _bounds.position.x:
				position.x = _bounds.position.x
				_velocity.x = (WALL_BOUNCE_MIN + randf() * (WALL_BOUNCE_MAX - WALL_BOUNCE_MIN)) \
					* TICK_RATE
		return
	## 落地：钉在草坪高度，金币补一声闷响（原版 `PlayGroundSound()` 只给金币）
	position.y = _ground_y
	position.x = round(position.x)
	_state = State.IDLE
	_auto_left = AUTO_COLLECT_DELAY
	_bob_arrow()
	if plays_land_sound():
		play_sfx(LAND_SOUND)
	if _needs_arrow:
		_add_pickup_arrow()


## 停在草坪上：原地等，到点淡出（原版 `GetDisappearTime()`）
func _idle_step(delta: float) -> void:
	_bob_arrow()
	## 设置里开了「自动收集钱币」：落地 0.3 秒后自己飞向钱袋
	if GameplaySettings.is_auto_collect_coin() and not _picked:
		_auto_left -= delta
		if _auto_left <= 0.0:
			_start_collect()
			return
	else:
		_auto_left = AUTO_COLLECT_DELAY
	_disappear_left -= delta
	if _disappear_left <= 0.0:
		_start_fade()


## 原版 `StartFade()`：最后 0.15 秒线性淡掉，淡完直接消失（不给钱）
func _start_fade() -> void:
	if is_fading():
		return
	set_button_enabled(false)
	start_fade(FADE_SECONDS, _expire)


## 淡完 / 超时收走：原版 `Die()`（这一枚不算钱；释放由基类 `start_fade()` 收尾）
func _expire() -> void:
	if _state == State.DONE:
		return
	_state = State.DONE
	set_process(false)
	expired.emit()


## 原版 `UpdateCollected()` 的钱那一支：指数逼近钱袋，缩 / 淡按剩余距离
func _fly_step(delta: float) -> void:
	if fly_step(_target, delta) < SCORE_DISTANCE:
		_score()


## 原版 `ScoreCoin()`：进账后立刻 `Die()`（没有淡出）
func _score() -> void:
	if _state == State.DONE:
		return
	_state = State.DONE
	set_process(false)
	scored.emit(_value)
	queue_free()
#endregion


#region 拾取箭头
## 原版 `PARTICLE_COIN_PICKUP_ARROW`：一枚染成 (1, .9, .4) 的下箭头，挂在币中心上下浮动
func _add_pickup_arrow() -> void:
	if _arrow != null and is_instance_valid(_arrow):
		return
	var texture := AssetRegistry.get_texture(ARROW_TEXTURE)
	if texture == null:
		return
	_arrow = Sprite2D.new()
	_arrow.name = "PickupArrow"
	_arrow.texture = texture
	_arrow.modulate = ARROW_TINT
	_arrow.z_index = 1
	add_child(_arrow)


## y 走 `0 → 10 → 0`（1 秒一个来回，缓入缓出）
func _bob_arrow() -> void:
	if _arrow == null or not is_instance_valid(_arrow):
		return
	var phase := fmod(_age, ARROW_PERIOD_SECONDS) / ARROW_PERIOD_SECONDS
	_arrow.position.y = ARROW_BOB * 0.5 * (1.0 - cos(TAU * phase))
#endregion


#region 内部
## 挂一段「挂件动画」：原版三枚币都不是静态贴图，而是 `Coin::CoinInitialize()` 里
## 挂的 Reanimation（`REANIM_COIN_SILVER` / `REANIM_COIN_GOLD` / `REANIM_DIAMOND`）。
## 这里放 R2GA 转出来的场景（`Coin_silver` / `Coin_gold` / `Diamond`，场景里要有 `AnimLib`）。
##
## **只摆位置、不在这里播**：`AnimationPlayer.play()` 要求节点已经入树，
## 而 `setup()` / `setup_ground()` 都在 `add_child()` 之前调，播放在 [method _ready] 里做。
##
## [param face_size] 判定框（原版 `mWidth`/`mHeight`）；
## [param rate_min] / [param rate_max] 播放速率的随机区间（原版 `mAnimRate` 的随机，见调用方）。
func make_face_anim(scene_path: String, face_size: Vector2,
		rate_min: float = COIN_ANIM_RATE_MIN, rate_max: float = COIN_ANIM_RATE_MAX) -> void:
	_size = face_size
	var instance := AssetRegistry.instantiate(scene_path)
	var face := instance as Node2D
	if face == null:
		Log.error("钱币：挂件动画场景实例化失败（%s）" % scene_path)
		if instance != null:
			instance.free()
		return
	face.name = "Face"
	add_child(face)
	_anim_player = face.get_node_or_null(^"AnimLib") as AnimationPlayer
	if _anim_player == null:
		Log.error("钱币：挂件动画场景里没有 AnimLib（%s）" % scene_path)
		return
	_anim_player.speed_scale = randf_range(rate_min, rate_max)


## 原版 `CoinInitialize()` 的另一笔随机：`mAnimTime = RandRangeFloat(0, 0.99)` ——
## 一把币同时落地时不会整齐划一地转；转面 / 钻石这一段都在这里起播。
func _start_face_anim() -> void:
	if _anim_player == null or not is_instance_valid(_anim_player):
		return
	_anim_player.play(COIN_ANIM)
	var length := _anim_player.current_animation_length
	if length > 0.0:
		_anim_player.seek(randf() * length, true)


## 原版 `UpdateCollected()` 的收走那一拍（点 / 扇开结束 / 推车 / 自动收集共用）
func _start_collect() -> void:
	if _state == State.DONE:
		return
	cancel_fade()
	_state = State.FLY
	mark_picked()
	set_button_enabled(false)
	_velocity = Vector2.ZERO
	## 原版转收集那一拍还会让钱袋亮一次（`Board::ShowCoinBank()`），宿主在 `scored` 里做
#endregion
