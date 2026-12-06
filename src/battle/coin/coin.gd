class_name Coin
extends Node2D
## 一枚钱：金币 / 银币 / 钻石（原版 `Coin` 里 `IsMoney()` 的那三支）。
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
## 坐标：挂在战斗场景的 `UILayer`（屏幕坐标），节点原点 = 这枚币的中心；
## 钱袋落点、草坪高度、左右边界都由宿主按棋盘原点换算好传进来（[method setup] / [method setup_ground]）。
##
## 视觉：金 / 银币是**静态贴图 + 背后 `CoinGlow`**（原版 `Coin::Draw()` 就是这么画，
## 金币没有旋转动画）；钻石用 R2GA 转出来的 `Diamond.tscn` 循环播（原版是挂件动画）。

## 飞进钱袋、算进账：参数是这枚币的面值
signal scored(value: int)
## 没人点、自己淡掉了（原版 `Die()`，这一枚不算钱）
signal expired

## 原版逻辑帧率（100 tick/秒）
const TICK_RATE := 100.0
const MAX_TICKS_PER_FRAME := 5
## 扇开后多少 tick 转收集（原版 `if (mCoinAge >= 80) Collect();`）
const FAN_TICKS := 80
## 扇开时的摩擦（原版 `mVelX *= 0.95`）
const FAN_FRICTION := 0.95
## 收集时每 tick 走掉剩余距离的比例（原版 `aDeltaX / 21`）
const FLY_STEP_PER_TICK := 1.0 / 21.0
## 到这个距离内算收走（原版钱的 `aScoringDistance = 12`）
const SCORE_DISTANCE := 12.0
## 飞行中的缩放 / 透明度（原版 `Clamp(距离 * 0.05, 0.5, 1.0)` / `0.035 → 0.35`）
const SCALE_PER_PX := 0.05
const SCALE_MIN := 0.5
const ALPHA_PER_PX := 0.035
const ALPHA_MIN := 0.35

## 落草坪后的重力（原版 `COIN_MOTION_COIN` 每 tick `mVelY += 0.15`）
const GROUND_GRAVITY := 0.15
## 撞到左右边反弹的速度区间（原版 `±(0.4 + Rand(0.4))`）
const WALL_BOUNCE_MIN := 0.4
const WALL_BOUNCE_MAX := 0.8
## 落地后多久自己淡掉（原版 `GetDisappearTime()`：750 tick，钻石 1500）
const DISAPPEAR_TICKS := 750
const DISAPPEAR_DIAMOND_TICKS := 1500
## 淡出用多少 tick（原版 `StartFade()` 把 `mFadeCount` 置 15）
const FADE_TICKS := 15
## 落地的闷响（原版 `FOLEY_MONEYFALLS`，只有金币播）
const LAND_SOUND := "res://pak/sounds/moneyfalls.ogg"
## 拾取箭头（原版 `PARTICLE_COIN_PICKUP_ARROW` = `CoinPickupArrow.xml`，
## 只给 2-1 的第一枚钱；色 `(1, .9, .4)`，1 秒里 0 → 10 → 0 上下浮动）
const ARROW_TEXTURE := "res://pak/particles/DownArrow.png"
const ARROW_TINT := Color(1.0, 0.9, 0.4)
const ARROW_BOB := 10.0
const ARROW_PERIOD_TICKS := 100.0

## 压在战利品（4093）之上，仍让开白场（4095）
const Z_INDEX := 4094

const GOLD_TEXTURE := "res://pak/reanim/coin_gold_dollar.png"
const SILVER_TEXTURE := "res://pak/reanim/coin_silver_dollar.png"
const GLOW_TEXTURE := "res://pak/reanim/CoinGlow.png"
const DIAMOND_SCENE := "res://assets/reanim/coins/diamond/Diamond.tscn"
## 钻石动画名（R2GA 把整条时间轴叫 `ALL_ANIMS`）
const DIAMOND_ANIM := &"ALL_ANIMS"
## 点走的音效（原版钱是 `FOLEY_COIN`）
const PICK_SOUND := "res://pak/sounds/coin.ogg"
## 点击框最小边长（原版钱的 `MouseHitTest()` 用 60x60 框 + `aExtraClickSize`）
const HIT_MIN_SIZE := 60.0

## 币种
enum Type { GOLD, SILVER, DIAMOND }

## 这一枚的状态
enum State { FAN, FALL, IDLE, FLY, DONE }

## 面值（原版 `Coin::GetCoinValue()`：金币 5 / 银币 1 / 钻石 100）
const VALUES: Dictionary = {
	Type.GOLD: 5,
	Type.SILVER: 1,
	Type.DIAMOND: 100,
}

@onready var _button: Button = $Button

## 这一枚的面值与币种
var _type: Type = Type.GOLD
var _value := 5
## 收走的落点（屏幕坐标，钱袋那个角落）
var _target := Vector2.ZERO
## 每 tick 的速度
var _velocity := Vector2.ZERO
## 已经活了多少 tick
var _age := 0
var _state: State = State.FAN
var _accum := 0.0
## 贴图尺寸（缩放 / 淡出按它算基准）
var _size := Vector2(45.0, 45.0)
## 落地高度 / 左右边界（屏幕坐标，宿主换算好传进来）
var _ground_y := 0.0
var _bounds := Rect2()
## 落地后还剩多少 tick 就淡出（原版 `mDisappearCounter`）
var _disappear_left := 0.0
## 淡出还剩多少 tick（原版 `mFadeCount`；> 0 时只走淡出，不再动）
var _fade_left := 0
## 要不要挂拾取箭头（原版 `mNeedsBouncyArrow`）
var _needs_arrow := false
var _arrow: Sprite2D = null
## `_ready()` 之前就装配好了（落草坪 / 推车那些一进场就该跑）
var _armed := false


func _ready() -> void:
	z_index = Z_INDEX
	_button.pressed.connect(_on_button_pressed)
	_button.disabled = not _armed
	set_process(_armed)


#region 装配
## 装配一枚「点开奖励扇出来」的币（**在 `add_child()` 之前调**）
##
## [param type] 币种；[param bank_target] 收走时飞向哪（屏幕坐标，钱袋角落）。
func setup(type: Type, bank_target: Vector2) -> void:
	_type = type
	_value = int(VALUES.get(type, 1))
	_target = bank_target
	_build_visual()


## 装配一枚「掉在草坪上」的币（原版 `COIN_MOTION_COIN`，**在 `add_child()` 之前调**）
##
## [param ground_y] 落地高度（屏幕坐标，宿主已按棋盘 80~521 钳过）；
## [param bounds] 左右的中心点允许范围（屏幕坐标；撞边按原版反弹）；
## [param with_arrow] 要不要挂拾取箭头（原版只给 2-1 的第一枚钱）。
func setup_ground(type: Type, ground_y: float, bounds: Rect2, with_arrow := false) -> void:
	_type = type
	_value = int(VALUES.get(type, 1))
	_build_visual()
	_ground_y = ground_y
	_bounds = bounds
	## 原版：`mVelY = -3 - Rand(2)`、`mVelX = -0.5 + Rand(1)`
	_velocity = Vector2(randf_range(-0.5, 0.5), -3.0 - randf_range(0.0, 2.0))
	## 原版 `GetDisappearTime()`：钻石 / 挂了拾取箭头的钱停 1500 tick，其余 750
	_disappear_left = float(DISAPPEAR_DIAMOND_TICKS if type == Type.DIAMOND or with_arrow \
		else DISAPPEAR_TICKS)
	_needs_arrow = with_arrow
	_state = State.FALL
	_armed = true


## 建外观并记下尺寸
func _build_visual() -> void:
	match _type:
		Type.GOLD:
			_make_coin(GOLD_TEXTURE)
		Type.SILVER:
			_make_coin(SILVER_TEXTURE)
		Type.DIAMOND:
			_make_diamond()
	_fit_button()


## 点击框：最小 60x60（原版钱的 `MouseHitTest()` 用 60x60 框 + `aExtraClickSize`）
func _fit_button() -> void:
	var button := get_node_or_null(^"Button") as Button
	if button == null:
		return
	var side := maxf(maxf(_size.x, _size.y), HIT_MIN_SIZE)
	button.offset_left = -side * 0.5
	button.offset_top = -side * 0.5
	button.offset_right = side * 0.5
	button.offset_bottom = side * 0.5


## 金币 / 银币：静态贴图 + 背后一圈柔光（原版 `IMAGE_REANIM_COINGLOW` + `*_DOLLAR`）
func _make_coin(texture_path: String) -> void:
	var glow_texture := AssetRegistry.get_texture(GLOW_TEXTURE)
	if glow_texture != null:
		var glow := Sprite2D.new()
		glow.name = "Glow"
		glow.texture = glow_texture
		glow.scale = Vector2(0.75, 0.75)
		add_child(glow)
	var texture := AssetRegistry.get_texture(texture_path)
	if texture == null:
		Log.error("金币：贴图取不到（%s）" % texture_path)
		return
	var coin := Sprite2D.new()
	coin.name = "Face"
	coin.texture = texture
	_size = texture.get_size()
	add_child(coin)


## 钻石：R2GA 场景循环播（原版是 `Diamond.reanim` 的挂件动画）
func _make_diamond() -> void:
	var instance := AssetRegistry.instantiate(DIAMOND_SCENE)
	var diamond := instance as Node2D
	if diamond == null:
		Log.error("金币：钻石场景实例化失败（%s）" % DIAMOND_SCENE)
		if instance != null:
			instance.free()
		return
	diamond.name = "Diamond"
	add_child(diamond)
	var player := diamond.get_node_or_null(^"AnimLib") as AnimationPlayer
	if player != null:
		player.play(DIAMOND_ANIM)
	_size = Vector2(68.0, 52.0)


## 扇开：原版 `FanOutCoins()` 写进 `mVelX/mVelY` 的那个初速（px/tick）
func launch(velocity: Vector2) -> void:
	_velocity = velocity
	_state = State.FAN
	_armed = true
	_button.disabled = false
	set_process(true)


## 小推车换钱：原版 `COIN_MOTION_LAWNMOWER_COIN` 构造里直接 `Collect()`，不扇开
func collect_now() -> void:
	_state = State.FLY
	_armed = true
	_button.disabled = true
	set_process(true)
	_start_collect()
#endregion


#region 取用（宿主 / 探针）
func get_value() -> int:
	return _value


func get_type() -> Type:
	return _type


func get_state() -> State:
	return _state


## 已经落地停在草坪上了（原版 `mHitGround`）
func has_hit_ground() -> bool:
	return _state == State.IDLE or _state == State.FLY
#endregion


#region 推进
func _process(delta: float) -> void:
	_accum += delta * TICK_RATE
	var ticks := mini(floori(_accum), MAX_TICKS_PER_FRAME)
	if ticks <= 0:
		return
	_accum = minf(_accum - float(ticks), float(MAX_TICKS_PER_FRAME))
	for _i in ticks:
		_tick()


func _tick() -> void:
	_age += 1
	## 原版 `Coin::Update()`：`mFadeCount != 0` 时只走淡出，压过抛落 / 收集
	if _fade_left > 0:
		_fade_left -= 1
		modulate.a = float(_fade_left) / float(FADE_TICKS)
		if _fade_left <= 0:
			_expire()
		return
	match _state:
		State.FAN:
			position += _velocity
			_velocity *= FAN_FRICTION
			if _age >= FAN_TICKS:
				_start_collect()
		State.FALL:
			_fall_step()
		State.IDLE:
			_idle_step()
		State.FLY:
			_fly_step()
		_:
			pass


## 原版 `UpdateFall()` 的非 `FROM_PRESENT` 分支：抛物线落下，撞墙反弹
func _fall_step() -> void:
	if position.y + _velocity.y < _ground_y:
		position += _velocity
		_velocity.y += GROUND_GRAVITY
		if _bounds.size.x > 0.0:
			if position.x > _bounds.end.x:
				position.x = _bounds.end.x
				_velocity.x = -(WALL_BOUNCE_MIN + randf() * (WALL_BOUNCE_MAX - WALL_BOUNCE_MIN))
			elif position.x < _bounds.position.x:
				position.x = _bounds.position.x
				_velocity.x = WALL_BOUNCE_MIN + randf() * (WALL_BOUNCE_MAX - WALL_BOUNCE_MIN)
		return
	## 落地：钉在草坪高度，金币补一声闷响（原版 `PlayGroundSound()` 只给金币）
	position.y = _ground_y
	position.x = round(position.x)
	_state = State.IDLE
	_bob_arrow()
	if _type == Type.GOLD:
		SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(LAND_SOUND))
	if _needs_arrow:
		_add_pickup_arrow()


## 停在草坪上：原地数 tick，到点淡出（原版 `GetDisappearTime()`）
func _idle_step() -> void:
	_bob_arrow()
	_disappear_left -= 1.0
	if _disappear_left <= 0.0:
		_start_fade()


## 原版 `StartFade()`：最后 15 tick 线性淡掉，淡完直接消失（不给钱）
func _start_fade() -> void:
	if _fade_left > 0:
		return
	_fade_left = FADE_TICKS
	_button.disabled = true


## 淡完 / 超时收走：原版 `Die()`（这一枚不算钱）
func _expire() -> void:
	if _state == State.DONE:
		return
	_state = State.DONE
	set_process(false)
	expired.emit()
	queue_free()


## 原版 `UpdateCollected()` 的钱那一支：指数逼近钱袋，缩 / 淡按剩余距离
func _fly_step() -> void:
	position = _target + (position - _target) * pow(1.0 - FLY_STEP_PER_TICK, 1.0)
	var distance := position.distance_to(_target)
	if distance < SCORE_DISTANCE:
		_score()
		return
	scale = Vector2.ONE * clampf(distance * SCALE_PER_PX, SCALE_MIN, 1.0)
	modulate.a = clampf(distance * ALPHA_PER_PX, ALPHA_MIN, 1.0)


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
	var phase := fmod(float(_age % int(ARROW_PERIOD_TICKS)) / ARROW_PERIOD_TICKS, 1.0)
	_arrow.position.y = ARROW_BOB * 0.5 * (1.0 - cos(TAU * phase))
#endregion


#region 点击
## 原版钱在收走前一直可点：点一下立刻飞钱袋（扇开中 / 草坪上都算）
func _on_button_pressed() -> void:
	if _state != State.FAN and _state != State.FALL and _state != State.IDLE:
		return
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(PICK_SOUND))
	_start_collect()


func _start_collect() -> void:
	if _state == State.DONE:
		return
	_state = State.FLY
	_button.disabled = true
	_fade_left = 0
	modulate.a = 1.0
	_velocity = Vector2.ZERO
	## 原版转收集那一拍还会让钱袋亮一次（`Board::ShowCoinBank()`），宿主在 `scored` 里做
#endregion
