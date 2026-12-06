class_name Coin
extends Node2D
## 一枚钱：金币 / 银币 / 钻石（原版 `Coin` 里 `IsMoney()` 的那三支）。
##
## 本作只接「钱不落草坪」的两种来源，运动照原版：
##   · `COIN_MOTION_FROM_PRESENT`（`Coin::FanOutCoins()`）：点开奖励时向上扇开，
##     `5 * (sinθ, cosθ)` 每 tick、摩擦 ×0.95，`mCoinAge >= 80` 转收集；
##   · `COIN_MOTION_LAWNMOWER_COIN`（小推车换钱）：原版 `Collect()` 当场进收集，不扇开。
##
## 收集（`Coin::UpdateCollected()` 的钱那一支）：飞向钱袋右下角的 `(49, 558)`，
## 每 tick 走掉剩余距离的 1/21，边飞边按距离缩到 0.5 倍、淡到 0.35；进 12 px 就 `ScoreCoin()`：
## 发 [signal scored] 交给宿主记账、自己消失。飞行中也还能点（原版钱在收集前一直可点）。
##
## 坐标：挂在战斗场景的 `UILayer`（屏幕坐标），节点原点 = 这枚币的中心；
## 钱袋落点由宿主按棋盘原点换算好传进来（[method setup]）。
##
## 视觉：金 / 银币是**静态贴图 + 背后 `CoinGlow`**（原版 `Coin::Draw()` 就是这么画，
## 金币没有旋转动画）；钻石用 R2GA 转出来的 `Diamond.tscn` 循环播（原版是挂件动画）。

## 飞进钱袋、算进账：参数是这枚币的面值
signal scored(value: int)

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
enum State { FAN, FLY, DONE }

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


func _ready() -> void:
	z_index = Z_INDEX
	_button.pressed.connect(_on_button_pressed)
	_button.disabled = true
	set_process(false)


#region 装配
## 装配一枚（**在 `add_child()` 之前调**）
##
## [param type] 币种；[param bank_target] 收走时飞向哪（屏幕坐标，钱袋角落）。
func setup(type: Type, bank_target: Vector2) -> void:
	_type = type
	_value = int(VALUES.get(type, 1))
	_target = bank_target
	match type:
		Type.GOLD:
			_make_coin(GOLD_TEXTURE)
		Type.SILVER:
			_make_coin(SILVER_TEXTURE)
		Type.DIAMOND:
			_make_diamond()
	var button := get_node_or_null(^"Button") as Button
	if button != null:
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
	_button.disabled = false
	set_process(true)


## 小推车换钱：原版 `COIN_MOTION_LAWNMOWER_COIN` 构造里直接 `Collect()`，不扇开
func collect_now() -> void:
	_state = State.FLY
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
	match _state:
		State.FAN:
			position += _velocity
			_velocity *= FAN_FRICTION
			if _age >= FAN_TICKS:
				_start_collect()
		State.FLY:
			_fly_step()
		_:
			pass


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


#region 点击
## 原版钱在收集前一直可点：点一下跳过剩余扇开时间，直接飞钱袋
func _on_button_pressed() -> void:
	if _state != State.FAN:
		return
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(PICK_SOUND))
	_start_collect()


func _start_collect() -> void:
	if _state == State.DONE:
		return
	_state = State.FLY
	_button.disabled = true
	## 原版转收集那一拍还会让钱袋亮一次（`Board::ShowCoinBank()`），宿主在 `scored` 里做
#endregion
