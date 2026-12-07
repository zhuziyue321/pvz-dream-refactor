class_name ShadowProfile
extends RefCounted
## 一个角色的影子参数（原版 `Plant::DrawShadow()` / `Zombie::DrawShadow()` 的产物）。
##
## 三条口径都照原版：
##   · 贴图固定 `pak/images/plantshadow.png`（白天）/ `plantshadow2.png`（夜晚），86x36，
##     **左上角锚点**（原版 `TodDrawImageCelCenterScaledF` 名不副实，见 `ShadowSprite`）；
##   · `offset` 就是原版 DrawShadow 里的 `aShadowOffsetX / aShadowOffsetY`（贴图左上角，
##     相对角色场景原点 / reanim 原点的 800x600 坐标）；
##   · `scale_factor` = 原版 `aScale`（植物 0.5 / 1.3 / 1.4、僵尸 0.6 / 1.5 这些例外）。
##
## 资料出处：`../stabledecompile-master/Lawn/Plant.cpp` 的 `Plant::DrawShadow`（约 4645 行）、
## `Lawn/Zombie.cpp` 的 `Zombie::DrawShadow`（约 11294 行）与 `Zombie::HasShadow`。
##
## 只列**例外**：没列出的植物 / 僵尸走默认偏移与 1.0 缩放。id 与
## `PlantData.PLANTS` / `ZombieData.ZOMBIES` 对齐。
##
## 僵尸的默认偏移为什么是 (8, 100)：原版先画影子再画身体，影子画在
## `mPos + (20s - 20, 92)`，而 reanim 原点画在 `mPos + (15, -8)`（s = 1，正常走路），
## 两者相减即 `(8, 100)`。植物原点是 `mX/mY`（= 格子左上），影子直接是 `(-3, 51)`。

## 植物默认影子偏移（原版 `Plant::DrawShadow` 的 `aShadowOffsetX/-Y = -3/51`）
const PLANT_DEFAULT_OFFSET := Vector2(-3.0, 51.0)
## 僵尸默认影子偏移（见文件头推导）
const ZOMBIE_DEFAULT_OFFSET := Vector2(8.0, 100.0)

## 植物例外表：id → `{offset, scale, visible}`
const PLANT_OVERRIDES: Dictionary = {
	## 土豆雷的 0.65 → 1.0 是跟状态走的，表里给不出，由 `PlantBombComponent._update_shadow()` 每帧改
	&"pvz:puff_shroom": {"offset": Vector2(-3.0, 42.0), "scale": 0.5},
	&"pvz:sun_shroom": {"offset": Vector2(-3.0, 42.0)},
	&"pvz:umbrella_leaf": {"offset": Vector2(-5.0, 50.0), "scale": 0.5},
	&"pvz:fume_shroom": {"offset": Vector2(-3.0, 47.0), "scale": 1.3},
	&"pvz:gloom_shroom": {"offset": Vector2(-3.0, 47.0), "scale": 1.3},
	&"pvz:cabbage_pult": {"offset": Vector2(-3.0, 47.0)},
	&"pvz:melon_pult": {"offset": Vector2(-3.0, 47.0)},
	&"pvz:winter_melon": {"offset": Vector2(-3.0, 47.0)},
	&"pvz:kernel_pult": {"offset": Vector2(0.0, 47.0)},
	&"pvz:scaredy_shroom": {"offset": Vector2(-9.0, 55.0)},
	&"pvz:chomper": {"offset": Vector2(-15.0, 57.0)},
	&"pvz:flower_pot": {"offset": Vector2(-4.0, 46.0)},
	&"pvz:tall_nut": {"offset": Vector2(-3.0, 54.0), "scale": 1.3},
	&"pvz:pumpkin": {"offset": Vector2(-3.0, 46.0), "scale": 1.4},
	&"pvz:cactus": {"offset": Vector2(-8.0, 50.0)},
	&"pvz:plantern": {"offset": Vector2(-3.0, 57.0)},
	## 原版还会按跳跃高度把影子留在原地；这里没有跳跃，取落地时的 51 + 5
	&"pvz:squash": {"offset": Vector2(-3.0, 56.0)},
	## 原版 DrawShadow 开头的整段 return：水面 / 贴地 / 悬浮类不画影子
	&"pvz:lily_pad": {"visible": false},
	&"pvz:starfruit": {"visible": false},
	&"pvz:tangle_kelp": {"visible": false},
	&"pvz:sea_shroom": {"visible": false},
	&"pvz:cob_cannon": {"visible": false},
	&"pvz:spikeweed": {"visible": false},
	&"pvz:spike_rock": {"visible": false},
	&"pvz:grave_buster": {"visible": false},
	&"pvz:cattail": {"visible": false},
	&"pvz:coffee_bean": {"visible": false},
}

## 僵尸例外表：id → `{offset, scale, visible}`
const ZOMBIE_OVERRIDES: Dictionary = {
	## 原版 `HasShadow()` 直接否掉的三种
	&"pvz:zomboni": {"visible": false},
	&"pvz:catapult": {"visible": false},
	&"pvz:boss": {"visible": false},
	&"pvz:football": {"offset": Vector2(26.0, 116.0)},
	&"pvz:newspaper": {"offset": Vector2(14.0, 104.0)},
	&"pvz:pole_vaulter": {"offset": Vector2(21.0, 111.0)},
	&"pvz:bobsled": {"offset": Vector2(5.0, 113.0)},
	&"pvz:imp": {"offset": Vector2(10.0, 107.0), "scale": 0.6},
	&"pvz:digger": {"offset": Vector2(2.0, 105.0)},
	&"pvz:snorkel": {"offset": Vector2(20.0, 105.0)},
	&"pvz:dolphin_rider": {"offset": Vector2(4.0, 111.0)},
	&"pvz:yeti": {"offset": Vector2(-12.0, 120.0)},
	&"pvz:gargantuar": {"offset": Vector2(12.0, 107.0), "scale": 1.5},
	&"pvz:redeye_gargantuar": {"offset": Vector2(12.0, 107.0), "scale": 1.5},
	## 气球僵尸在空中：影子随高度下移，这里没有高度，只留贴地那 13
	&"pvz:balloon": {"offset": Vector2(8.0, 113.0)},
	## 蹦极原版还会按高度缩，取落地时的 1.0
	&"pvz:bungee": {"offset": Vector2(-4.0, 100.0)},
}

## 是否画影子
var visible := true
## 影子中心相对角色原点的偏移（800x600 像素）
var offset := Vector2.ZERO
## 影子缩放（原版 `aScale`）
var scale_factor := 1.0
## 竖向额外缩放（原版个别分支只改 `aScaleY`：屋顶清洁车 1.2，其余一律 1.0）
var scale_y_factor := 1.0


## 植物影子参数（按 `plant` 表 id）
static func for_plant(plant_id: StringName) -> ShadowProfile:
	return _build(PLANT_DEFAULT_OFFSET, PLANT_OVERRIDES.get(plant_id))


## 僵尸影子参数（按 `zombie` 表 id）
static func for_zombie(zombie_id: StringName) -> ShadowProfile:
	return _build(ZOMBIE_DEFAULT_OFFSET, ZOMBIE_OVERRIDES.get(zombie_id))


static func _build(default_offset: Vector2, override: Variant) -> ShadowProfile:
	var profile := ShadowProfile.new()
	profile.offset = default_offset
	if override is Dictionary:
		var data: Dictionary = override
		profile.visible = bool(data.get("visible", true))
		var raw_offset: Variant = data.get("offset")
		if raw_offset is Vector2:
			profile.offset = raw_offset
		profile.scale_factor = float(data.get("scale", 1.0))
	return profile
