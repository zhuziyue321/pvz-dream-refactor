class_name ZombieChewEffect
extends RefCounted
## 僵尸啃植物的「咬合」演出：原版 `Zombie::AnimateChewSound()` / `AnimateChewEffect()`（`Lawn/Zombie.cpp`）。
##
## 调用方是 `ZombieEatComponent`，但**不是每次掉血都调**：原版 `Zombie::Animate()` 用
## 身体 reanim 的 `ShouldTriggerTimedEvent(0.14 / 0.68)` 判「这一帧手咬下去了」，
## 音效 / 碎屑跟着**动画**走，伤害（每 4 tick 一口 4 点）是另一套时钟。挂错地方会让
## 100 点/秒变成每秒 25 声。
##
## | 啃什么 | 音效 | 音量 | 粒子 |
## | ------ | ---- | ---- | ---- |
## | 普通植物 | `chomp.ogg` / `chomp2.ogg` 随机（原版 `FOLEY_CHOMP` 两个样本） | 0 dB | — |
## | 坚果 / 高坚果 / 南瓜壳 / 爆炸坚果 / 巨型坚果 | `chompsoft.ogg`（`FOLEY_CHOMP_SOFT`） | +4 dB | `WallnutEatSmall.xml` 坚果碎屑 |
## | 咬死植物的最后一口（`Zombie::EatPlant()` 末尾） | `gulp.ogg`（`SOUND_GULP`） | 0 dB | — |
##
## 被啃的植物每口都会 additive 闪一下白、并定住待机动画 0.5 秒（原版 `AnimateChewEffect()` 的
## `mEatenFlashCountdown` 与 `EatPlant()` 的 `mRecentlyEatenCountdown`），落到 `Plant.note_eaten()`
## （白闪与产阳光的那份取大值，见 `模块/植物.md` §4）。
##
## 碎屑落点照原版 `mPosX + 37` / `mPosY + 40`（`aDrawPos.mBodyY` 是绘制偏移，本项目没有，按 0），
## 层级 = `MakeRenderOrder(RENDER_LAYER_PROJECTILE, mRow, 0)`，即同行僵尸（+30）之上 15；
## **不挂**在僵尸身上：咬完就留在原地。

## 原版 `FOLEY_CHOMP`：同一 FoleyType 两个样本，随机取一个
const CHOMP_FOLEY: Array[String] = [
	"res://pak/sounds/chomp.ogg",
	"res://pak/sounds/chomp2.ogg",
]
## 原版 `FOLEY_CHOMP_SOFT`（`TodFoley.cpp` 记的 +4 dB）
const CHOMP_SOFT_FOLEY := "res://pak/sounds/chompsoft.ogg"
const CHOMP_SOFT_VOLUME_DB := 4.0
## 咬死植物那一口（原版 `Zombie::EatPlant()` 的 `PlaySample(SOUND_GULP)`）
const GULP_FOLEY := "res://pak/sounds/gulp.ogg"

## 限流键：一个 FoleyType 的所有样本共用一条，几株坚果被围啃时不会糊成一片
## （口径见 `SoundManager.play_foley()`）
const CHOMP_GATE_KEY := &"foley:chomp"
const CHOMP_SOFT_GATE_KEY := &"foley:chomp_soft"

## 原版软啃分支的植物（`SEED_WALLNUT` / `TALLNUT` / `PUMPKINSHELL` / `EXPLODE_O_NUT` / `GIANT_WALLNUT`）
const SOFT_PLANTS: Array[StringName] = [
	&"pvz:wall_nut", &"pvz:tall_nut", &"pvz:pumpkin", &"pvz:explode_o_nut", &"pvz:giant_wall_nut",
]
## 会掉碎屑的坚果（原版 `PARTICLE_WALLNUT_EAT_SMALL` 那一支；爆炸坚果同支换红色）
const CRUMB_PLANTS: Array[StringName] = [
	&"pvz:wall_nut", &"pvz:tall_nut", &"pvz:explode_o_nut", &"pvz:giant_wall_nut",
]
## 碎屑出生点（原版 `mPosX + 37, mPosY + 40`）
const CRUMB_OFFSET := Vector2(37.0, 40.0)
## 碎屑层级相对僵尸的偏移（僵尸在本行 +30，投射物层 +45）
const CRUMB_Z_OFFSET := 15
## 爆炸坚果的碎屑染色（原版 `OverrideColor(nullptr, Color(255, 64, 64))`）
const CRUMB_EXPLODE_TINT := Color(1.0, 64.0 / 255.0, 64.0 / 255.0)

## `particles/WallnutEatSmall.xml` 逐字段翻译；贴图 40x8 = 5 帧 × 8x8
##
## `SpawnMaxLaunched 3` 是**整条系统总共只发射 3 颗**，`SpawnRate 40→0` 在前 0.1 秒就撒完，
## 所以按一次性 `count = 3` 落地（与 `PARTICLE_POWIE` 的处理同一口径）。
## 没接的只有 `Field Position X 0 [-40 10]`（发射器整体漂移，幅度几像素）。
const WALLNUT_CRUMBS := {
	"texture": "res://pak/particles/WallnutParticlesSmall.png",
	"cols": 5,
	"rows": 1,
	"row": 0,
	"frames": 5,
	"count": 3,                      ## SpawnMaxLaunched 3
	"system_duration": 200,          ## SystemDuration（2 秒）
	"duration_min": 30.0,            ## ParticleDuration [30 60]
	"duration_max": 60.0,
	"scale_min": 0.9,                ## ParticleScale [.9 1.1]
	"scale_max": 1.1,
	"radius_min": 0.0,               ## EmitterRadius [0 10]
	"radius_max": 10.0,
	"speed_min": 100.0,              ## LaunchSpeed [100 120]
	"speed_max": 120.0,
	"angle_min": 180.0,              ## LaunchAngle [180 210]：0 = 正下，180~210 = 斜上偏左
	"angle_max": 210.0,
	"accel_y": 8.0,                  ## Field Acceleration Y 8
	"spin_min": -1400.0,             ## ParticleSpinSpeed [-1400 1400]
	"spin_max": 1400.0,
	"random_launch_spin": true,      ## RandomLaunchSpin 1
	"alpha_fade_from": 0.8,          ## SystemAlpha 1,80 0
	"particle_alpha_fade_from": 0.8, ## ParticleAlpha 1,80 0
}


## 咬到一口：音效 + 碎屑 + 被啃植物闪白
##
## [param plant] 这一口正对着的植物（`ZombieEatComponent._find_prey()`）；没有（咬空 /
## 目标刚被吃掉）也照原版播普通 chomp。
static func play(zombie: Zombie, plant: Plant) -> void:
	if zombie == null or not is_instance_valid(zombie):
		return
	var chewable := plant != null and is_instance_valid(plant)
	if chewable and SOFT_PLANTS.has(plant.id):
		SoundManager.play_foley(AssetRegistry.get_audio(CHOMP_SOFT_FOLEY),
				CHOMP_SOFT_VOLUME_DB, CHOMP_SOFT_GATE_KEY)
	else:
		var path := CHOMP_FOLEY[randi() % CHOMP_FOLEY.size()]
		SoundManager.play_foley(AssetRegistry.get_audio(path), 0.0, CHOMP_GATE_KEY)
	if chewable:
		_spawn_crumbs(zombie, plant)
		note_eaten(plant)


## 咬死植物的最后一口：原版在 `mPlantHealth <= 0` 那一支 `PlaySample(SOUND_GULP)`
static func gulp() -> void:
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(GULP_FOLEY))


## 被啃的植物闪白 + 停摆（原版 `mEatenFlashCountdown` / `mRecentlyEatenCountdown`）
static func note_eaten(plant: Plant) -> void:
	if plant == null or not is_instance_valid(plant) or not plant.is_alive():
		return
	plant.note_eaten()


#region 内部
## 坚果碎屑：撒在僵尸身前、同行投射物层，不跟僵尸走
static func _spawn_crumbs(zombie: Zombie, plant: Plant) -> void:
	if not CRUMB_PLANTS.has(plant.id):
		return
	if not zombie.is_inside_tree():
		return
	var parent := zombie.get_parent()
	if parent == null:
		return
	var definition: Dictionary = WALLNUT_CRUMBS.duplicate()
	definition["z_index"] = zombie.z_index + CRUMB_Z_OFFSET
	if plant.id == &"pvz:explode_o_nut":
		definition["tint"] = CRUMB_EXPLODE_TINT
	TodParticle.spawn(parent, zombie.position + CRUMB_OFFSET, definition)
#endregion
