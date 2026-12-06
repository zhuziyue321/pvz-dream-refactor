class_name LootEffects
extends RefCounted
## 战利品这条线上的原版粒子（`.xml` → [TodParticle] 参数表）。
##
## 翻译了 `Coin::Collect()` 真正用到的三支：
##   · `PARTICLE_STARBURST`（`pak/particles/Starburst.xml`）—— 点开任何奖励都炸的一圈星；
##   · `PARTICLE_PRESENT_PICKUP`（`pak/particles/PresentPickup.xml`）—— 纸条在星爆之外再补一层
##     更大、更慢、往下掉的星（原版 `if (mType == COIN_NOTE)`）；
##   · `PARTICLE_SEED_PACKET_PICKUP`（**`pak/particles/Award.xml`**，不是同名那个 `SeedPacketPickup.xml`）——
##     除纸条外的奖励（钱袋 / 奖杯 / 向日葵 / 铁铲 / 种子包…）从中心放出一团**逐渐撑开的光芒**：
##     8 条缓慢旋转的光线 + 一颗 0.1→25 倍的大光斑 + 4 圈先后炸开的光环
##     （原版 `else if (!aIsEndlessAward) AddTodParticle(SEED_PACKET_PICKUP, 中心, renderOrder - 1)`）。
##
## `PARTICLE_AWARD_PICKUP_ARROW`（`AwardPickupArrow.xml`）不在这——它挂在这件战利品上跟着走，
## 由 [LootDrop] 自己画（柔光呼吸 + 下箭头 0→10→0），点开那一刻一起收掉。
##
## 坐标：传给各方法的 `at` 是 **`UILayer` 的屏幕坐标**（战利品就在那一层）。

## 星爆贴图（`IMAGE_STAR40` / `IMAGE_AWARDRAYS_STAR`）
const STAR40_TEXTURE := "res://pak/particles/Star40.png"
const AWARD_STAR_TEXTURE := "res://pak/particles/AwardRays_star.png"
## `Award.xml` 的三张图：两条长光线（104x298 / 42x295）与一颗 32x32 软光斑
const AWARD_RAYS1_TEXTURE := "res://pak/particles/AwardRays1.png"
const AWARD_RAYS2_TEXTURE := "res://pak/particles/AwardRays2.png"
const AWARD_GLOW_TEXTURE := "res://pak/particles/AwardGlow.png"
## 光线「保底存活几条」的轨道（进度 = 系统寿命的百分比）：
## `SpawnMinActive 0,1 1,1 4,20`（Ray1~4）/ `0,2 1,2 4,21`（Ray5~8）
const RAY_TRACK_EARLY: Array = [[0.0, 0.01], [1.0, 0.01], [4.0, 0.20]]
const RAY_TRACK_LATE: Array = [[0.0, 0.01], [2.0, 0.01], [4.0, 0.21]]


## 点开奖励的星爆（原版 `Coin::Collect()` 末尾那一发 `AddTodParticle(STARBURST)`）
static func burst(parent: Node, at: Vector2, z_index: int = 0) -> void:
	if parent == null:
		return
	for emitter: Dictionary in _emitters(z_index, false):
		TodParticle.spawn(parent, at, emitter)


## 纸条专用的第二层星（原版 `if (mType == COIN_NOTE) AddTodParticle(PRESENT_PICKUP)`）
static func present_pickup(parent: Node, at: Vector2, z_index: int = 0) -> void:
	if parent == null:
		return
	for emitter: Dictionary in _emitters(z_index, true):
		TodParticle.spawn(parent, at, emitter)


## 除纸条外的奖励：中心放一团逐渐撑开的光芒（`Award.xml`，原版 `PARTICLE_SEED_PACKET_PICKUP`）
##
## 原版 `else if (!aIsEndlessAward) AddTodParticle(SEED_PACKET_PICKUP, 中心, renderOrder - 1)`。
## 13 个发射器逐项照 `Award.xml` 的**轨道**翻（进度 = 该粒子 / 系统寿命的百分比，原版
## `FloatTrackEvaluate` 语义，`EaseIn` 就是 t²）：
##   · `AwardRay1~8`：`ParticleScale .4 EaseIn 10,10` —— 0.4 倍起，在寿命前 10%（150 tick）
##     里按 t² 长到 **10 倍**（`AwardRays1/2.png` 本身就是 104x298 / 42x295 的长光条，
##     10 倍就是戳出屏幕的光柱）；`SpawnMinActive 0,1 1,1 4,20` —— 第 1%（15 tick）先冒
##     1 条（Ray5~8 是 2 条），到 20%~21%（300~315 tick）才长到 4 条，所以是**一条条多起来的**；
##     `ParticleAlpha .7 .9,50` —— 出生 0.7，寿命过半亮到 0.9；`ParticleBrightness .1~.4` 折进 tint；
##   · `AwardGlow`：`SpawnMinActive 0,18 1,18` —— 第 18%（270 tick ≈ 2.7 s）才出现；
##     `ParticleScale .1 EaseIn 150,25` —— 0.1 倍在前 25%（375 tick）里按 t² 撑到 **150 倍**
##     （32x32 的软光斑 → 4800 px，把屏幕浇白，正好接上后段 `LOOT_FADE_WHITE` 的白场）；
##   · `AwardFlash1~4`：`ParticleScale 1 25`（整段寿命线性 1→25 倍）、`ParticleAlpha .2,50 0`
##     （前半段 0.2、后半段淡到 0；Flash1 是 `.6,50 0` 且只活 30 tick）——出现时刻是
##     `SpawnMinActive` 的**阶跃**：Flash1 第 0 tick，Flash2~4 在 40% / 60% / 80% ×
##     `SystemDuration 200` = 80 / 120 / 160 tick。
##
## 时间轴：0 tick 第一圈闪光 → 15 tick 起光柱 → 160 tick 第四圈闪光 → 270 tick 光斑撑开 →
## 600 tick 白场盖住。全部压在奖励下面（`z_index`）。
##
## [param follow]：原版 `AttachParticle(mAttachmentID, aParticle, w/2, h/2)` —— 点开后奖励自己
## 飞向棋盘中心并放大到 2 倍，这团光是**挂在他身上**一起走的。传一个返回 `Vector2` 的
## `Callable`（战利品中心），整个粒子系统每帧跟着挪。
static func seed_packet_pickup(parent: Node, at: Vector2, z_index: int = 0,
		follow := Callable()) -> void:
	if parent == null:
		return
	## 8 条光线：图 / 初始角 `ParticleSpinAngle` / 亮度 / 转速 / 保底数量轨道
	var rays: Array = [
		[AWARD_RAYS1_TEXTURE, 0.0, 0.1, -30.0, -60.0, RAY_TRACK_EARLY],
		[AWARD_RAYS2_TEXTURE, 90.0, 0.3, -30.0, -60.0, RAY_TRACK_EARLY],
		[AWARD_RAYS1_TEXTURE, 180.0, 0.2, -30.0, -60.0, RAY_TRACK_EARLY],
		[AWARD_RAYS2_TEXTURE, 270.0, 0.4, -30.0, -60.0, RAY_TRACK_EARLY],
		[AWARD_RAYS1_TEXTURE, 0.0, 0.1, -41.0, -70.0, RAY_TRACK_LATE],
		[AWARD_RAYS1_TEXTURE, 180.0, 0.2, -41.0, -70.0, RAY_TRACK_LATE],
		[AWARD_RAYS2_TEXTURE, 90.0, 0.3, -41.0, -70.0, RAY_TRACK_LATE],
		[AWARD_RAYS2_TEXTURE, 270.0, 0.4, -41.0, -70.0, RAY_TRACK_LATE],
	]
	for ray: Array in rays:
		TodParticle.spawn(parent, at, _award_ray(z_index, ray, follow))
	## `AwardGlow`：第 18% 出现，0.1 → 150 倍在寿命前 25% 里撑开，一直亮到系统结束
	TodParticle.spawn(parent, at, _award_glow(z_index, {
		"spawn": [[0.0, 0.18], [1.0, 0.18]],
		"scale": [[0.1, 0.0, "ease_in"], [150.0, 0.25]],
		"duration": 1500,
		"system_duration": 1500,
		"fade_from": 0.0,
		"tint": Color.WHITE,
		"additive": true,
	}, follow))
	## `AwardFlash1~4`：整段寿命 1→25 倍、前半段恒定后半段淡到 0
	var flashes: Array = [
		{"spawn": [[1.0, 0.0]], "duration": 30, "system_duration": 30,
			"fade_from": 0.6, "tint": Color(0.5, 0.5, 0.25), "additive": true},
		{"spawn": [[0.0, 0.4], [1.0, 0.4]], "duration": 40, "system_duration": 200,
			"fade_from": 0.2, "tint": Color(1.0, 1.0, 0.8), "additive": false},
		{"spawn": [[0.0, 0.6], [1.0, 0.6]], "duration": 40, "system_duration": 200,
			"fade_from": 0.2, "tint": Color(1.0, 1.0, 0.8), "additive": false},
		{"spawn": [[0.0, 0.8], [1.0, 0.8]], "duration": 40, "system_duration": 200,
			"fade_from": 0.2, "tint": Color(1.0, 1.0, 0.8), "additive": false},
	]
	for flash: Dictionary in flashes:
		TodParticle.spawn(parent, at, _award_glow(z_index, flash, follow))


## 一条光线（`AwardRay1~8`）：初始角固定、慢慢反向转；0.4 → 10 倍在寿命前 10% 里 EaseIn 长开
static func _award_ray(z_index: int, ray: Array, follow := Callable()) -> Dictionary:
	var definition := {
		"texture": ray[0],
		"cols": 1,
		"rows": 1,
		"frames": 1,
		"count": 0,
		"spawn_min_active_track": ray[5],
		"duration": 1500,
		"system_duration": 1500,
		## `ParticleScale .4 EaseIn 10,10`
		"scale_track": [[0.4, 0.0, "ease_in"], [10.0, 0.10]],
		"spin_start": ray[1],
		"spin_min": ray[3],
		"spin_max": ray[4],
		## `ParticleAlpha .7 .9,50`
		"alpha_track": [[0.7, 0.0], [0.9, 0.5]],
		## `ParticleBrightness` 原版是乘在 RGB 上，这里折成灰度 tint
		"tint": Color(ray[2], ray[2], ray[2]),
		"additive": true,
		"z_index": z_index,
	}
	if follow.is_valid():
		definition["follow"] = follow
	return definition


## 一颗光斑 / 一圈闪光：`AwardGlow.png` 按 `scale` 轨道撑开，按 `spawn` 轨道决定何时出现
static func _award_glow(z_index: int, spec: Dictionary, follow := Callable()) -> Dictionary:
	var duration := int(spec.get("duration", 1500))
	var fade_from := float(spec.get("fade_from", 0.2))
	var definition := {
		"texture": AWARD_GLOW_TEXTURE,
		"cols": 1,
		"rows": 1,
		"frames": 1,
		"count": 0,
		"spawn_min_active_track": spec.get("spawn", [[1.0, 0.0]]),
		"duration": duration,
		"system_duration": int(spec.get("system_duration", duration)),
		"scale_track": spec.get("scale", [[1.0, 0.0], [25.0, 1.0]]),
		"tint": spec.get("tint", Color.WHITE),
		"additive": bool(spec.get("additive", true)),
		"z_index": z_index,
	}
	## `ParticleAlpha .2,50 0`：前半段恒定、后半段淡到 0（`0` 表示没这条轨道 = 恒 1）
	if fade_from > 0.0:
		definition["alpha_track"] = [[fade_from, 0.0], [0.0, 1.0]]
	if follow.is_valid():
		definition["follow"] = follow
	return definition


## 三个发射器：25 黄星 / 20 白蓝星 / 5 黄光芒星（`tint` = 原版 `ParticleRed/Green/Blue`）
##
## [param heavy] = `PresentPickup` 那支：更慢更大、往下沉（`Acceleration Y 5.0`）。
static func _emitters(z_index: int, heavy: bool) -> Array[Dictionary]:
	return [
		_emitter(STAR40_TEXTURE, 25, Color(1.0, 0.9, 0.2), z_index, heavy),
		_emitter(STAR40_TEXTURE, 20, Color(1.0, 1.0, 0.7), z_index, heavy),
		_emitter(AWARD_STAR_TEXTURE, 5, Color(1.0, 0.65, 0.0), z_index, heavy),
	]


## 一个发射器：两个 xml 的公共段 + 这一支的数量 / 颜色
static func _emitter(texture: String, count: int, tint: Color, z_index: int,
		heavy: bool) -> Dictionary:
	return {
		"texture": texture,
		"cols": 1,
		"rows": 1,
		"frames": 1,
		"count": count,
		"radius_min": 1.0,
		"radius_max": 50.0 if heavy else 75.0,
		"speed_min": 300.0 if heavy else 500.0,
		"speed_max": 600.0 if heavy else 1800.0,
		"duration": 50,
		"system_duration": 50,
		"scale_min": 0.2 if heavy else 0.1,
		"scale_max": 0.5 if heavy else 0.3,
		"random_angle": true,
		"friction_x": 0.05,
		"friction_y": 0.05,
		"accel_y": 5.0 if heavy else 0.5,
		"spin_min": -720.0,
		"spin_max": 720.0,
		"random_launch_spin": true,
		"alpha_fade_from": 0.8,
		"additive": true,
		"tint": tint,
		"z_index": z_index,
	}
