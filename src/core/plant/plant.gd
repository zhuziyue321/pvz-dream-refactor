class_name Plant
extends Entity
## 一株植物：`PlantDef`（`plant` 表里的 `pvz:<plant_id>`）+ `PlantAnimator` + 血量。
##
## 建法（不要 `Plant.new()` 之后自己接动画）：
##   var plant := PlantRegistry.create_plant(ModLoader.registries, &"pvz:peashooter")
##   add_child(plant)          ## 入树后自动播 `idle`
##   plant.set_cell(2, 4)      ## 行 / 列；像素位置等草坪层接上再换算
##
## 行为边界：落位 / 待机 · 射击 · 睡眠 · 眨眼动画 / 血量 / 死亡即消失 / 行为组件装配 归这里；
## 开火 / 产阳光 / 爆炸 / 吞食在 `components/` 里（`PlantShooterComponent` 等），
## 咖啡豆唤醒、卡片与图鉴还没移植。
##
## 朝向：植物原画朝右（`_native_facing() = 1`），被魅惑朝左由 `set_facing(-1)` 镜像，
## 本类不收口「魅惑」这件事本身。

## 本株在注册表里的定义（`setup()` 成功后才有）
var definition: PlantDef = null
## 行为组件（射击 / 产阳光 / 爆炸 / 吞食；没有行为的植物为 null）
var behavior: PlantBehaviorComponent = null


## 装配：`PlantDef` → 身份 / 血量（`PlantDef.health`，原版 `mPlantHealth`）+ 动画 + 行为组件
func setup(def: PlantDef) -> bool:
	if def == null:
		Log.error("Plant：植物定义为空，无法装配实体")
		return false
	if def.id == &"":
		Log.error("Plant：植物定义缺 id（%s），装配被拒绝" % def.display_name)
		return false
	definition = def
	var ok := _setup_entity(def.id, def.display_name, def.health)
	if ok:
		set_faction(Entity.Faction.PLANT)
		_setup_behavior()
	return ok


## 按 `PlantDef.behavior` 挂行为组件（只创建、`setup()` 之后再 `add_child`，组件的 `_ready()` 才有参数）
##
## 没写 `behavior` 的植物只是站着 —— 表里是全植物，行为分批补，不因缺行为报错。
func _setup_behavior() -> void:
	if definition == null or not definition.has_behavior():
		return
	var component: PlantBehaviorComponent = null
	match definition.behavior:
		PlantDef.BEHAVIOR_SHOOTER:
			component = PlantShooterComponent.new()
		PlantDef.BEHAVIOR_SUN_PRODUCER:
			component = PlantSunComponent.new()
		PlantDef.BEHAVIOR_BOMB, PlantDef.BEHAVIOR_MINE:
			component = PlantBombComponent.new()
		PlantDef.BEHAVIOR_CHOMPER:
			component = PlantChomperComponent.new()
		_:
			Log.warn("Plant：%s 的行为 %s 还没实现，按「只站着」处理"
				% [String(definition.id), String(definition.behavior)])
			return
	component.setup(self, definition)
	component.name = "BehaviorComponent"
	add_child(component)
	behavior = component


## 植物播放器：`PlantAnimator`（角色别名走 `PlantDef`，待机优先 `full_idle`）
func _create_animator() -> ReanimAnimator:
	var plant_animator := PlantAnimator.new()
	if not plant_animator.setup(definition):
		plant_animator.free()
		return null
	return plant_animator


## 影子参数：原版 `Plant::DrawShadow()` 的偏移 / 缩放 / 无影子名单，见 `ShadowProfile`
func _shadow_profile() -> ShadowProfile:
	return ShadowProfile.for_plant(id)


func _ready() -> void:
	super()
	if definition != null:
		play_idle()


#region 动画
## 待机（`idle` 循环；别名表优先 `full_idle`，豌豆系才有头）
func play_idle() -> bool:
	if animator != null:
		animator.clear_visible_union()
	return play_role(PlantDef.ROLE_IDLE, true)


## 射击 / 产阳光等一次性动作：播完停在末帧
##
## 豌豆系的 `shooting` 只画头（原版是「身体 idle + 头部 shooting」两条 reanim 叠着播），
## 所以这里把「动作 + 待机」的可见部件并起来，身体不会在开火那一瞬间消失。
## [param speed] 原版 `mAnimRate / 12`（豌豆 35 fps → 2.92）。
func play_shoot(speed: float = 1.0) -> bool:
	var ok := play_role(PlantDef.ROLE_SHOOT, false, speed)
	if not ok or animator == null or definition == null:
		return ok
	var names: Array[StringName] = []
	var shoot_name := definition.get_animation_name(PlantDef.ROLE_SHOOT)
	var idle_name := definition.get_animation_name(PlantDef.ROLE_IDLE)
	if shoot_name != &"":
		names.append(shoot_name)
	if idle_name != &"":
		names.append(idle_name)
	animator.set_visible_union(names)
	return ok


## 睡眠（白天蘑菇）：循环
func play_sleep() -> bool:
	return play_role(PlantDef.ROLE_SLEEP, true)


## 眨眼（一次性）
func play_blink() -> bool:
	return play_role(PlantDef.ROLE_BLINK, false)
#endregion


#region 数据转发
## 种子包阳光消耗（原版 `mSeedCost`）
func get_sun_cost() -> int:
	return definition.sun_cost if definition != null else 0


## 冷却时间（秒，原版 `mRefreshTime`）
func get_refresh_seconds() -> float:
	return definition.refresh_seconds if definition != null else 0.0


## 蘑菇类（白天会睡觉）
func is_mushroom() -> bool:
	return definition != null and definition.is_mushroom()


## 水生（只能种水里，或需要睡莲）
func is_aquatic() -> bool:
	return definition != null and definition.is_aquatic()
#endregion


#region 收场
## 植物没有倒地动作：死了立刻从场上消失（原版 `Plant::Die()` 先清格子再销毁）
func _on_died() -> void:
	stop_animation()
	_dispose()


func _log_tag() -> String:
	return "Plant"
#endregion
