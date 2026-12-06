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
## 一共 13 个发射器，按出场顺序：
##   · 8 条长光线（`AwardRays1/2.png`）：4 个方向各 2 条，`ParticleSpinAngle` 0/90/180/270，
##     `ParticleBrightness` .1~.4 当亮度，`-30~-70 度/秒` 慢慢转，`ParticleScale .4 EaseIn 10`；
##   · 1 颗大光斑（`AwardGlow.png`）：第 18 tick 出现，`0.1 → 25` 倍在 150 tick 里撑开；
##   · 4 圈闪光：第 0 / 40 / 60 / 80 tick 各炸一圈，`1 → 25` 倍、40 tick 散去。
##
## 全都活 1500 tick（原版就这么长，白场盖住后自然看不见）；加色混合，压在奖励下面。
static func seed_packet_pickup(parent: Node, at: Vector2, z_index: int = 0) -> void:
	if parent == null:
		return
	## 8 条光线：图 / 角度 / 亮度 / 转速 / 出场时间轴（Ray1~4 早 1 tick，Ray5~8 晚一点）
	var rays: Array = [
		[AWARD_RAYS1_TEXTURE, 0.0, 0.1, -30.0, -60.0, [[0, 1], [1, 1], [4, 20]]],
		[AWARD_RAYS2_TEXTURE, 90.0, 0.3, -30.0, -60.0, [[0, 1], [1, 1], [4, 20]]],
		[AWARD_RAYS1_TEXTURE, 180.0, 0.2, -30.0, -60.0, [[0, 1], [1, 1], [4, 20]]],
		[AWARD_RAYS2_TEXTURE, 270.0, 0.4, -30.0, -60.0, [[0, 1], [1, 1], [4, 20]]],
		[AWARD_RAYS1_TEXTURE, 0.0, 0.1, -41.0, -70.0, [[0, 2], [1, 2], [4, 21]]],
		[AWARD_RAYS1_TEXTURE, 180.0, 0.2, -41.0, -70.0, [[0, 2], [1, 2], [4, 21]]],
		[AWARD_RAYS2_TEXTURE, 90.0, 0.3, -41.0, -70.0, [[0, 2], [1, 2], [4, 21]]],
		[AWARD_RAYS2_TEXTURE, 270.0, 0.4, -41.0, -70.0, [[0, 2], [1, 2], [4, 21]]],
	]
	for ray: Array in rays:
		TodParticle.spawn(parent, at, _award_ray(z_index, ray))
	## 大光斑（`AwardGlow`）：第 18 tick 出现，`0.1 → 25` 倍在 150 tick 里撑开
	TodParticle.spawn(parent, at, _award_glow(z_index, {
		"track": [[0, 18], [1, 18]],
		"scale_from": 0.1,
		"ramp": 150,
		"duration": 1500,
		"system_duration": 1500,
		"tint": Color.WHITE,
		"additive": true,
	}))
	## 四圈闪光（`AwardFlash1~4`）：0 / 40 / 60 / 80 tick 各炸一圈，`1 → 25` 倍、40 tick 散去
	var flashes: Array = [
		{"track": [[1, 0]], "tint": Color(0.5, 0.5, 0.25), "additive": true},
		{"track": [[0, 40], [1, 40]], "tint": Color(1.0, 1.0, 0.8), "additive": false},
		{"track": [[0, 60], [1, 60]], "tint": Color(1.0, 1.0, 0.8), "additive": false},
		{"track": [[0, 80], [1, 80]], "tint": Color(1.0, 1.0, 0.8), "additive": false},
	]
	for flash: Dictionary in flashes:
		TodParticle.spawn(parent, at, _award_glow(z_index, {
			"track": flash["track"],
			"scale_from": 1.0,
			"ramp": 40,
			"duration": 40,
			"system_duration": 200,
			## `ParticleAlpha .2,50 0`
			"alpha": 0.2,
			"fade_from": 0.5,
			"tint": flash["tint"],
			"additive": flash["additive"],
		}))


## 一条光线（`AwardRay1~8`）：初始角度固定、慢慢反向转，0 → 0.4 倍在 10 tick 里长开
static func _award_ray(z_index: int, ray: Array) -> Dictionary:
	return {
		"texture": ray[0],
		"cols": 1,
		"rows": 1,
		"frames": 1,
		"count": 0,
		"spawn_min_active": ray[5],
		"duration": 1500,
		"system_duration": 1500,
		"scale_start_min": 0.0,
		"scale_start_max": 0.0,
		"scale_min": 0.4,
		"scale_max": 0.4,
		"scale_ramp_ticks": 10,
		"spin_start": ray[1],
		"spin_min": ray[3],
		"spin_max": ray[4],
		## `ParticleAlpha .7 .9,50`：慢慢亮到 0.9（开头 8 tick 从 0 亮起近似「逐渐出现」）
		"alpha": 0.9,
		"particle_alpha_fade_in": 8,
		## `ParticleBrightness` 原版是乘在 RGB 上，这里折成灰度 tint
		"tint": Color(ray[2], ray[2], ray[2]),
		"additive": true,
		"z_index": z_index,
	}


## 一颗光斑 / 一圈闪光：`AwardGlow.png` 从 `scale_from` 长到 25 倍
static func _award_glow(z_index: int, spec: Dictionary) -> Dictionary:
	var scale_from := float(spec.get("scale_from", 0.1))
	return {
		"texture": AWARD_GLOW_TEXTURE,
		"cols": 1,
		"rows": 1,
		"frames": 1,
		"count": 0,
		"spawn_min_active": spec.get("track", [[1, 0]]),
		"duration": int(spec.get("duration", 1500)),
		"system_duration": int(spec.get("system_duration", 1500)),
		"scale_start_min": scale_from,
		"scale_start_max": scale_from,
		"scale_min": 25.0,
		"scale_max": 25.0,
		"scale_ramp_ticks": maxi(int(spec.get("ramp", 150)), 1),
		"alpha": float(spec.get("alpha", 1.0)),
		"particle_alpha_fade_from": float(spec.get("fade_from", 1.0)),
		"tint": spec.get("tint", Color.WHITE),
		"additive": bool(spec.get("additive", true)),
		"z_index": z_index,
	}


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
