class_name LootCoin
extends Node2D
## 点开战利品时飞散出来的一枚金币 / 银币 / 钻石（原版 `Coin::FanOutCoins()` 那一批）。
##
## 照原版 `COIN_MOTION_FROM_PRESENT` + `UpdateCollected()` 的「钱」那一支：
##   1. **散开**：从战利品中心按 `5 * (sinθ, cosθ)` 每 tick 飞出去（`FanOutCoins` 给的初速），
##      摩擦 ×0.95，`mCoinAge >= 80` 就转收集；
##   2. **收走**：飞向钱袋（棋盘 `(49, 558)` 那个角落），每 tick 走掉剩余距离的 1/21，
##      边飞边按距离缩到 0.5 倍、淡到 0.35；进 12 px 就消失。
##
## **只做表现、不记账**：面值已经由 `LootDef.coins` 一次性记进本关金币（见 `模块/战利品.md`），
## 这里再记一遍会翻倍。原版是靠这批币一枚枚 `ScoreCoin()` 加钱，我们照总额等价。
##
## 视觉：金 / 银币是静态贴图 + 背后一圈 `CoinGlow`（原版 `Coin::Draw()` 就是这么画的，
## 金币没有旋转动画）；钻石用 R2GA 转出来的 `Diamond.tscn` 循环播（原版是挂件动画）。

## 原版逻辑帧率（100 tick/秒）
const TICK_RATE := 100.0
const MAX_TICKS_PER_FRAME := 5
## 散开后多少 tick 转「收集」（原版 `if (mCoinAge >= 80) Collect();`）
const FAN_TICKS := 80
## 散开时的摩擦（原版 `mVelX *= 0.95`）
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

## 币种
enum Kind { GOLD, SILVER, DIAMOND }

## 这一枚的状态
enum State { FAN, FLY, DONE }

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
	set_process(false)


#region 装配
## 装配一枚（**在 `add_child()` 之前调**）
##
## [param kind] 币种；[param target] 收走时飞向哪（屏幕坐标，通常是钱袋角落）。
func setup(kind: Kind, target: Vector2) -> void:
	_target = target
	match kind:
		Kind.GOLD:
			_make_coin(GOLD_TEXTURE)
		Kind.SILVER:
			_make_coin(SILVER_TEXTURE)
		Kind.DIAMOND:
			_make_diamond()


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
		Log.error("战利品：金币贴图取不到（%s）" % texture_path)
		return
	var coin := Sprite2D.new()
	coin.name = "Coin"
	coin.texture = texture
	_size = texture.get_size()
	add_child(coin)


## 钻石：R2GA 场景循环播（原版是 `Diamond.reanim` 的挂件动画）
func _make_diamond() -> void:
	var instance := AssetRegistry.instantiate(DIAMOND_SCENE)
	var diamond := instance as Node2D
	if diamond == null:
		Log.error("战利品：钻石场景实例化失败（%s）" % DIAMOND_SCENE)
		if instance != null:
			instance.free()
		return
	diamond.name = "Diamond"
	add_child(diamond)
	var player := diamond.get_node_or_null(^"AnimLib") as AnimationPlayer
	if player != null:
		player.play(DIAMOND_ANIM)
	_size = Vector2(68.0, 52.0)


## 散开：原版 `FanOutCoins()` 写进 `mVelX/mVelY` 的那个初速（px/tick）
func launch(velocity: Vector2) -> void:
	_velocity = velocity
	_state = State.FAN
	set_process(true)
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
				_state = State.FLY
		State.FLY:
			var remaining := pow(1.0 - FLY_STEP_PER_TICK, 1.0)
			position = _target + (position - _target) * remaining
			var distance := position.distance_to(_target)
			if distance < SCORE_DISTANCE:
				_state = State.DONE
				queue_free()
				return
			scale = Vector2.ONE * clampf(distance * SCALE_PER_PX, SCALE_MIN, 1.0)
			modulate.a = clampf(distance * ALPHA_PER_PX, ALPHA_MIN, 1.0)
		_:
			pass
#endregion
