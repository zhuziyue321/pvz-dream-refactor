class_name ZombiePoolSplash
extends Node2D
## 泳池水花：原版 `Zombie::PoolSplash()` 的三样东西 —— `REANIM_SPLASH` + 水花粒子。
##
## | 来源 | 资源 | 用在哪 |
## | ---- | ---- | ------ |
## | 溅起的水环 | `assets/reanim/effects/splash/splash.tscn`（`pak/reanim/splash.reanim`） | 进出水 / 潜水僵尸跳水 |
## | 水滴 | `pak/particles/PlantingPool.xml`（16 颗，`PlantingEffect.WATER`） | 原版 `PARTICLE_PLANTING_POOL`，两种水花都有 |
## | 水面碎花 | `pak/particles/PoolSplash.xml`（`waterparticle.png`） | 原版 `PARTICLE_POOL_SPLASH`，只有 `PoolSplash()` 有 |
##
## 原版只有两套组合：
##   · `PoolSplash()`（普通僵尸进 / 出水、潜水僵尸爬上岸）= 水环 + 水滴 + 水面碎花，落点 `(mX+23, mY+78)`；
##   · 潜水僵尸跳水那一下 = 水环 + 水滴，落点 `(mX-47, mY+73)`、缩放 `(1.2, 0.8)`，没有水面碎花。
##
## **一次调用 = 一个临时节点**：建好、播完自己 `queue_free()`，调用方不用管回收。
##
## 与原版的差异：`PoolSplash.xml` 的 `ParticleStretch`（水滴拉长）与 `ImageRow 1`
## （越界行，贴图只有一行）没做，统一取第 0 行；水滴的 `Field Position Y 6 -20 -5`
## 折成一点向上漂的加速度。

## 原版 `REANIM_SPLASH`
const SPLASH_SCENE := "res://assets/reanim/effects/splash/splash.tscn"
## 水环播完后还留一点余量再删（动画 0.722 秒，保险 1.2 秒）
const EFFECT_LIFETIME := 1.2

## 水花粒子相对水环原点的落点：原版 `mYPos + 42` / `mXPos + 37`
const DROPS_OFFSET := Vector2(37.0, 42.0)

## 水花组合（原版只有这两套）
enum Burst {
	FULL,  ## `PoolSplash()`：水滴 + 水面碎花
	JUMP,  ## 潜水僵尸跳水：只有 `PARTICLE_PLANTING_POOL` 的水滴
}

## `particles/PoolSplash.xml` 逐字段翻译（原版 tick 100 次/秒）
const POOL_SPLASH := {
	"texture": "res://pak/images/waterparticle.png",
	"cols": 6,                   ## ImageFrames 1，贴图 6 列
	"rows": 1,
	"row": 0,                    ## 原版 ImageRow 1 越界（贴图只有一行），取第 0 行
	"frames": 1,
	## SpawnMinActive 1,49 0,50 → 第 0 秒 1 颗、第 0.3 秒补到 49 颗
	"spawn_min_active_track": [[1.0, 0.0], [49.0, 0.5]],
	"duration": 50,              ## ParticleDuration 50
	"system_duration": 60,       ## SystemDuration 60
	"scale_min": 1.5,            ## ParticleScale 1.5
	"scale_max": 1.5,
	"radius_min": 0.0,
	"radius_max": 0.0,
	"speed_min": 0.3,            ## ParticleStretch .1 .8 .5 的近似：原地抖一下
	"speed_max": 0.8,
	"angle_min": 90.0,
	"angle_max": 90.0,
	"friction_x": 0.0,
	"friction_y": 0.0,
	"accel_x": 0.0,
	"accel_y": -5.0,             ## Field Position Y 6 -20 -5 → 向上漂
	"spin_min": 0.0,
	"spin_max": 0.0,
	"random_launch_spin": false,
	"alpha_track": [[1.0, 0.0], [0.0, 0.95]],  ## ParticleAlpha 1,95 0
}


## 在泳池里放一次水花（节点自己入树、播完自毁）
##
## [param host] 溅水的僵尸（提供父层 / 层级）
## [param offset] 相对僵尸原点的偏移（照原版 `PoolSplash()` 的几组数）
## [param scale] 水环缩放（普通 `(0.8, 0.8)`；潜水僵尸跳水 `(1.2, 0.8)`）
## [param burst] `Burst.FULL` = 水滴 + 水面碎花；`Burst.JUMP` = 只有水滴
static func spawn(host: Zombie, offset: Vector2, scale: Vector2,
		burst: Burst = Burst.FULL) -> ZombiePoolSplash:
	if host == null or not host.is_inside_tree():
		return null
	return spawn_at(host.get_parent(), host.position + offset, host.z_index + 1, scale, burst)


## 不挂在僵尸身上的那一版（小推车冲进水里自毁也播同一组水花）
##
## [param parent] 草坪层
## [param at] 草坪层坐标（调用方自己算好落点）
static func spawn_at(parent: Node, at: Vector2, z: int, scale: Vector2,
		burst: Burst = Burst.FULL) -> ZombiePoolSplash:
	if parent == null:
		return null
	var effect := ZombiePoolSplash.new()
	effect.name = "ZombiePoolSplash"
	effect.position = at
	effect.z_index = z
	parent.add_child(effect)
	effect._setup(scale, burst)
	return effect


func _setup(scale: Vector2, burst: Burst) -> void:
	var splash := AssetRegistry.instantiate(SPLASH_SCENE) as Node2D
	if splash != null:
		splash.scale = scale
		add_child(splash)
		var player := splash.get_node_or_null("AnimLib") as AnimationPlayer
		if player != null:
			player.play(&"ALL_ANIMS")
	else:
		Log.warn("泳池水花：取不到 %s" % SPLASH_SCENE)
	var drops: Dictionary = PlantingEffect.WATER.duplicate()
	drops["z_index"] = 0
	TodParticle.spawn(self, DROPS_OFFSET, drops)
	if burst == Burst.FULL:
		var mist: Dictionary = POOL_SPLASH.duplicate()
		mist["z_index"] = 0
		TodParticle.spawn(self, DROPS_OFFSET, mist)
	var tree := get_tree()
	if tree != null:
		tree.create_timer(EFFECT_LIFETIME, false).timeout.connect(queue_free)
