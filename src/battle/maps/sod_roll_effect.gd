class_name SodRollEffect
extends Node2D
## 首周目铺草皮时从左往右滚的草皮卷：原版 `CutScene::Update()` 在
## `TimeRollSodStart..End`（6000~8000ms）同时干三件事 ——
## `AddReanimation(REANIM_SODROLL)` + `AddTodParticle(PARTICLE_SOD_ROLL, ...)`
## + `PlayFoley(FOLEY_DIGGER)`（结束再 `StopFoley`）。这里把三件套收在一个临时节点里。
##
## 1-1 只加一卷（偏移 0 / 泥点 35,348）；1-2 加两卷（0,-102 / 0,111）配泥点 (35,246)/(35,459)，
## 1-4 也是两卷（-3,-198 / -3,203）配 (32,150)/(32,511)。偏移与泥点由关卡参数给。
##
## 逐帧数据导出自 `pak/reanim/SodRoll.reanim`（24fps × 48 帧 = 2 秒，与草皮揭示同步）：
##   [x, y, sx, sy, kx]，x/y = 原版左上角（reanim 的 pivot 平移使旋转/缩放绕左上角，
##   与 `loadbar_reanim_data.gd` 同口径），kx = 角度（度），Godot 用 `deg_to_rad()`。
##   `.reanim` 运行时读不到（未进包），所以数据留在脚本常量里；本文件不手改，
##   改动画就重新导出这两个数组。
##
## 层级：挂在 `BattleMap` 的 `Terrain`（草皮揭示层）上，画在揭示图之上；
## 原版是 RENDER_LAYER_ZOMBIE 的前后两层，本关此刻场上还没有实体，视觉等价。

const BODY_TEXTURE := "res://pak/reanim/SodRoll.png"
const CAP_TEXTURE := "res://pak/reanim/SodRollCap.png"
## 原版 `FOLEY_DIGGER` = `SOUND_DIGGER_ZOMBIE`（TodFoley.cpp）
const DIGGER_FOLEY := "res://pak/sounds/digger_zombie.ogg"
## 原版 `AddTodParticle(35, 348, ..., PARTICLE_SOD_ROLL)`
const PARTICLE_ORIGIN := Vector2(35.0, 348.0)

## `pak/particles/SodRoll.xml` 逐字段翻译（SpawnRate 200→100/s、SystemPosition 0→740/30→0）
const SOD_ROLL_DIRT := {
	"texture": "res://pak/images/dirtsmall.png",
	"cols": 8,
	"rows": 2,
	"row": 0,
	"frames": 8,
	"spawn_rate": 200.0,            ## SpawnRate 200 100（按 0.01 积到每 tick）
	"spawn_rate_end": 100.0,
	"system_duration": 200,         ## SystemDuration（tick）
	"duration_min": 10,             ## ParticleDuration [10 25]
	"duration_max": 25,
	"scale_min": 0.7,               ## ParticleScale [.7 .9]
	"scale_max": 0.9,
	"speed_min": 100.0,             ## LaunchSpeed 100.0
	"speed_max": 100.0,
	"angle_min": 90.0,              ## LaunchAngle [90 180]
	"angle_max": 180.0,
	"box_x": [0.0, 25.0, 0.0, 1.0],  ## EmitterBoxX [0 25] [0 1]
	"box_y": [-130.0, 0.0, -100.0, 0.0],  ## EmitterBoxY [-130 0] [-100 0]
	"friction_x": 0.05,             ## Field Friction (0.05, 0.05)
	"friction_y": 0.05,
	"accel_x": 0.0,                 ## Field Acceleration (0, 10.0)
	"accel_y": 10.0,
	"system_position_x": [0.0, 740.0],  ## SystemField SystemPosition X 0 740
	"system_position_y": [30.0, 0.0],   ## SystemField SystemPosition Y 30 0
	"random_launch_spin": true,     ## RandomLaunchSpin 1
	"spin_min": -1720.0,            ## ParticleSpinSpeed [-1720 1720]
	"spin_max": 1720.0,
	"particle_alpha_fade_from": 0.7,  ## ParticleAlpha 1,70 0
	"alpha_fade_from": 0.8,         ## SystemAlpha 1,80 0
}

const FRAME_COUNT := 48
## SodRoll 轨道：sy 首帧给 0.8、后续缺省沿用（脚本里显式写全）
const BODY_FRAMES = [
	[10.3,244.0,0.8,0.8,0], [26.5,244.4,0.788,0.8,0], [42.6,244.9,0.775,0.8,0],
	[58.8,245.3,0.763,0.8,0], [75,245.7,0.75,0.8,0], [91.1,246.1,0.738,0.8,0],
	[107.3,246.6,0.725,0.8,0], [123.4,247,0.713,0.8,0], [139.6,247.4,0.7,0.8,0],
	[155.7,247.8,0.688,0.8,0], [171.9,248.3,0.675,0.8,0], [188.1,248.7,0.663,0.8,0],
	[204.2,249.1,0.65,0.8,0], [220.4,249.5,0.638,0.8,0], [236.5,250,0.625,0.8,0],
	[252.7,250.4,0.613,0.8,0], [268.8,250.8,0.6,0.8,0], [285,251.2,0.588,0.8,0],
	[301.2,251.6,0.575,0.8,0], [317.3,252.1,0.563,0.8,0], [333.5,252.5,0.55,0.8,0],
	[349.6,252.9,0.538,0.8,0], [365.8,253.3,0.525,0.8,0], [382,253.8,0.513,0.8,0],
	[398.1,254.2,0.5,0.8,0], [414.3,254.6,0.488,0.8,0], [430.4,255,0.475,0.8,0],
	[446.6,255.5,0.463,0.8,0], [462.7,255.9,0.45,0.8,0], [478.9,256.3,0.438,0.8,0],
	[495,256.7,0.425,0.8,0], [511.2,257.2,0.413,0.8,0], [527.4,257.6,0.4,0.8,0],
	[543.5,258,0.388,0.8,0], [559.6,258.4,0.375,0.8,0], [575.8,258.8,0.363,0.8,0],
	[592,259.3,0.35,0.8,0], [608.1,259.7,0.338,0.8,0], [624.3,260.1,0.325,0.8,0],
	[640.5,260.5,0.313,0.8,0], [656.6,261,0.3,0.8,0], [672.8,261.4,0.288,0.8,0],
	[688.9,261.8,0.275,0.8,0], [705.1,262.2,0.263,0.8,0], [721.3,262.7,0.25,0.8,0],
	[737.4,263.1,0.238,0.8,0], [753.6,263.5,0.225,0.8,0], [769.7,263.9,0.213,0.8,0],
]

## SodRollCap 轨道：kx=ky、sx=sy，逐帧照抄
const CAP_FRAMES = [
	[7.3,326.7,0.8,0.8,0], [30,322.2,0.787,0.787,12.0], [54.7,319,0.774,0.774,26.1],
	[81.5,317.8,0.761,0.761,42.3], [109.2,320,0.749,0.749,60.4], [136.7,326.5,0.737,0.737,80.5],
	[161.8,337.5,0.724,0.724,102.3], [182.5,352.4,0.711,0.711,126.3], [196.8,368.8,0.699,0.699,152.2],
	[203.5,383.6,0.687,0.687,180.0], [203.7,392.6,0.674,0.674,209.6], [201,392.7,0.662,0.662,241.2],
	[200.9,382.6,0.65,0.65,274.3], [209.2,364.7,0.636,0.636,309.4], [229.8,345.4,0.624,0.624,346.4],
	[261.7,333,0.612,0.612,384.8], [298.8,333.7,0.599,0.599,425.2], [330.7,348.5,0.587,0.587,467.0],
	[348.5,370.9,0.574,0.574,510.7], [350.4,388.6,0.562,0.562,555.5], [343.8,391.1,0.549,0.549,602.2],
	[342.8,376.6,0.537,0.537,650.1], [358.9,354.4,0.524,0.524,699.7], [392.1,340.6,0.512,0.512,750.3],
	[430,345.7,0.5,0.5,802.5], [455.3,366.5,0.487,0.487,855.6], [460.5,386.7,0.475,0.475,909.8],
	[454.3,389.8,0.462,0.462,965.2], [455.6,373.7,0.449,0.449,1021.6], [477.3,353.2,0.437,0.437,1078.9],
	[513.5,347.8,0.424,0.424,1136.9], [544.7,362.1,0.412,0.412,1195.3], [556.6,382.7,0.4,0.4,1254.7],
	[553.7,389.8,0.387,0.387,1314.4], [554.6,377.8,0.374,0.374,1374.3], [573.8,359.7,0.362,0.362,1434.7],
	[606.8,354.2,0.349,0.349,1494.9], [635.7,366.1,0.337,0.337,1555.1], [648.2,383.1,0.325,0.325,1615.2],
	[648.6,388.8,0.312,0.312,1674.9], [652.8,379.3,0.3,0.3,1733.8], [671,365.3,0.287,0.287,1792.5],
	[699.5,360.6,0.274,0.274,1849.9], [725.8,368.4,0.262,0.262,1906.3], [741.4,380.9,0.25,0.25,1961.7],
	[748,387.7,0.237,0.237,2015.3], [753.9,384.9,0.225,0.225,2067.5], [766.4,376.5,0.212,0.212,2117.4],
]

var _body: Sprite2D = null
var _cap: Sprite2D = null
var _elapsed := 0.0
var _seconds := 2.0
var _offset := Vector2.ZERO
var _particle_origin := PARTICLE_ORIGIN
var _player: AudioStreamPlayer = null
var _finished := false


## 建节点并立刻开播；调用方不用管回收（结束 / 离树都自清）
##
## [param offset] 原版 `AddReanimation` 的落点（1-2 / 1-4 各卷的上下偏移）
## [param particle_origin] 原版 `AddTodParticle` 的落点（每卷一份泥点）
static func spawn(parent: Node, seconds: float, offset := Vector2.ZERO,
		particle_origin := PARTICLE_ORIGIN) -> SodRollEffect:
	if parent == null:
		return null
	var effect := SodRollEffect.new()
	effect.name = "SodRoll"
	effect._offset = offset
	effect._particle_origin = particle_origin
	parent.add_child(effect)
	effect.start(seconds)
	return effect


func _ready() -> void:
	_body = _make_sprite("SodRoll", BODY_TEXTURE)
	_cap = _make_sprite("SodRollCap", CAP_TEXTURE)


func _make_sprite(node_name: String, texture_path: String) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.name = node_name
	sprite.texture = AssetRegistry.get_texture(texture_path)
	## reanim 的 x/y 是左上角，旋转/缩放也绕左上角（见文件头）
	sprite.centered = false
	add_child(sprite)
	return sprite


## 与草皮揭示同一条时间轴：秒数由关卡参数给，帧位置按比例取（24fps 的 48 帧）
func start(seconds: float) -> void:
	if _finished:
		return
	_seconds = maxf(seconds, 0.01)
	_apply_frame(0.0)
	_player = SoundManager.play_sfx_looped(AssetRegistry.get_audio(DIGGER_FOLEY))
	TodParticle.spawn(self, _particle_origin, SOD_ROLL_DIRT)
	set_process(true)


func _process(delta: float) -> void:
	_elapsed += delta
	var t := clampf(_elapsed / _seconds, 0.0, 1.0)
	_apply_frame(t)
	if t >= 1.0:
		_finish()


func _apply_frame(t: float) -> void:
	var cursor := t * float(FRAME_COUNT - 1)
	var index := mini(int(cursor), FRAME_COUNT - 2)
	var weight := cursor - float(index)
	_apply_track(_body, BODY_FRAMES, index, weight)
	_apply_track(_cap, CAP_FRAMES, index, weight)


func _apply_track(sprite: Sprite2D, frames: Array, index: int, weight: float) -> void:
	if sprite == null:
		return
	var a: Array = frames[index]
	var b: Array = frames[index + 1]
	sprite.position = Vector2(
		lerpf(float(a[0]), float(b[0]), weight),
		lerpf(float(a[1]), float(b[1]), weight)) + _offset
	sprite.scale = Vector2(
		lerpf(float(a[2]), float(b[2]), weight),
		lerpf(float(a[3]), float(b[3]), weight))
	sprite.rotation = deg_to_rad(lerpf(float(a[4]), float(b[4]), weight))


func _finish() -> void:
	if _finished:
		return
	_finished = true
	set_process(false)
	if _body != null:
		_body.visible = false
	if _cap != null:
		_cap.visible = false
	SoundManager.stop_sfx_looped(_player)
	_player = null
	queue_free()


func _exit_tree() -> void:
	## 中途退关 / 重开地图时也别把 digger 循环音留在 SoundManager 上
	SoundManager.stop_sfx_looped(_player)
	_player = null
