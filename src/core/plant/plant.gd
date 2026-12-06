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

## 占格碰撞框尺寸（原版 `Plant::PlantInitialize()` 的 `mWidth/mHeight = 80x80`）
##
## 吃植物（`ZombieEatComponent`）/ 撑杆跳（`ZombieVaultComponent`）/ 调试框都以它为准，
## 组件别再各存一份 `PLANT_RECT_SIZE`。
const COLLISION_SIZE := Vector2(80.0, 80.0)

## 原版逻辑帧率（100 tick/s）：闪白计数是 tick 口径
const TICKS_PER_SECOND := 100.0
## 被啃闪白的峰值与衰减（原版 `Zombie::AnimateChewEffect()` 每口顶到 25 tick，每 tick 掉 1）
const EATEN_FLASH_TICKS := 25.0
## 亮度 = 计数 × 3（原版 `ClampInt(mEatenFlashCountdown * 3, 0, 255)`）
const EATEN_FLASH_GRAYNESS_PER_TICK := 3.0
## additive 灰度的满值口径（原版 255）
const FLASH_FULL_GRAYNESS := 255.0
## 被啃后待机动画定住多久（原版 `Zombie::EatPlant()` 的 `mRecentlyEatenCountdown = 50`）
const EATEN_FREEZE_SECONDS := 0.5

## 本株在注册表里的定义（`setup()` 成功后才有）
var definition: PlantDef = null
## 行为组件（射击 / 产阳光 / 爆炸 / 吞食；没有行为的植物为 null）
var behavior: PlantBehaviorComponent = null

## 外部给的闪白强度（0~1；产阳光的「憋亮」走这里）
var _flash_amount := 0.0
## 被啃闪白剩余 tick（原版 `mEatenFlashCountdown`）
var _eaten_flash_ticks := 0.0
## 被啃停摆剩余秒数（原版 `mRecentlyEatenCountdown`）
var _eaten_freeze_left := 0.0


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


## 植物播放器：`PlantAnimator`（角色别名走 `PlantDef`；战斗里优先分层播放）
##
## 豌豆系（有 `idle` + `head_idle` + `shooting` + `blink`）走 `setup_layered()`：
## 身体 / 头 / 眨眼三层叠播，等于原版 `mBodyReanimID` + `mHeadReanimID` + `mBlinkReanimID`。
## 其它植物（以及分层场景缺挂点）退回单场景 `setup()`，行为与原来一致。
func _create_animator() -> ReanimAnimator:
	var plant_animator := PlantAnimator.new()
	if plant_animator.setup_layered(definition):
		return plant_animator
	plant_animator.free()
	return null


## 影子参数：原版 `Plant::DrawShadow()` 的偏移 / 缩放 / 无影子名单，见 `ShadowProfile`
func _shadow_profile() -> ShadowProfile:
	return ShadowProfile.for_plant(id)


## 同一行内植物压在钉耙(20)之上、僵尸(30)之下（Dream：`row * 50 + 10`）
func _z_index_offset() -> int:
	return 10


func _ready() -> void:
	super()
	if definition != null:
		play_idle()


#region 动画
## 登记植物动画状态：待机 / 射击 / 睡眠 / 眨眼（`Entity._setup_entity()` 调）
##
## 射击是**一次性**动作，播完自动回待机；「动作 + 待机」的可见并集也登记在这里，
## 由状态机在进入 / 退出时整体开关（见 `AnimationStateMachine._enter_state()`）。
func _setup_animation_states() -> void:
	if anim_state == null:
		return
	anim_state.register(PlantDef.ROLE_IDLE, PlantDef.ROLE_IDLE, true)
	anim_state.register(PlantDef.ROLE_SHOOT, PlantDef.ROLE_SHOOT, false, 1.0,
			PlantDef.ROLE_IDLE, false,
			[PlantDef.ROLE_SHOOT, PlantDef.ROLE_IDLE])
	anim_state.register(PlantDef.ROLE_SLEEP, PlantDef.ROLE_SLEEP, true)
	anim_state.register(PlantDef.ROLE_BLINK, PlantDef.ROLE_BLINK, false, 1.0,
			PlantDef.ROLE_IDLE)


## 待机（`idle` 循环；别名表优先 `full_idle`，豌豆系才有头）
func play_idle() -> bool:
	return play_state(PlantDef.ROLE_IDLE)


## 射击 / 产阳光等一次性动作：播完回待机
##
## 豌豆系的 `shooting` 只画头（原版是「身体 idle + 头部 shooting」两条 reanim 叠着播），
## 状态机把「动作 + 待机」的可见部件并起来，身体不会在开火那一瞬间消失。
## [param speed] 原版 `mAnimRate / 12`（豌豆 35 fps → 2.92）。
func play_shoot(speed: float = 1.0) -> bool:
	return play_state(PlantDef.ROLE_SHOOT, false, true, speed)


## 睡眠（白天蘑菇）：循环
func play_sleep() -> bool:
	return play_state(PlantDef.ROLE_SLEEP)


## 眨眼（一次性，播完回待机）
func play_blink() -> bool:
	return play_state(PlantDef.ROLE_BLINK, false, true)


## 白闪（0 = 原样，1 = 最亮）：原版 `mEatenFlashCountdown` 折算的 additive 提亮
##
## 产阳光植物「冒阳光前憋亮」就靠它（见 `PlantSunComponent`），被啃的白闪走
## `flash_eaten()`；两条来源取**大值**（原版 `Plant::Draw()` 里是 else-if 互斥的同一份计数）。
func set_flash(amount: float) -> void:
	_flash_amount = clampf(amount, 0.0, 1.0)
	_apply_flash()


## 被僵尸咬一口：整株 additive 闪一下白 + 待机动画定住 0.5 秒
##
## 原版两个计数在两个函数里一起被顶满：`Zombie::AnimateChewEffect()` 把
## `mEatenFlashCountdown` 顶到 25，`Zombie::EatPlant()` 把 `mRecentlyEatenCountdown` 置 50；
## `Plant::Animate()` 见后者 > 0 就 `mAnimRate = 0` —— 于是被啃的植物「僵住不晃、每口闪白」。
## 由 `ZombieChewEffect` 每口调一次。
func note_eaten() -> void:
	_eaten_flash_ticks = EATEN_FLASH_TICKS
	_eaten_freeze_left = EATEN_FREEZE_SECONDS
	if animator != null:
		animator.set_frozen(true)
	_apply_flash()


func _process(delta: float) -> void:
	if _eaten_freeze_left > 0.0:
		_eaten_freeze_left = maxf(_eaten_freeze_left - delta, 0.0)
		if _eaten_freeze_left <= 0.0 and animator != null:
			animator.set_frozen(false)
	if _eaten_flash_ticks > 0.0:
		_eaten_flash_ticks = maxf(_eaten_flash_ticks - delta * TICKS_PER_SECOND, 0.0)
		_apply_flash()


## 实际写进动画层：产阳光的白闪与被啃的白闪取较大值
func _apply_flash() -> void:
	if animator == null:
		return
	var eaten := clampf(_eaten_flash_ticks * EATEN_FLASH_GRAYNESS_PER_TICK / FLASH_FULL_GRAYNESS,
			0.0, 1.0)
	animator.set_flash(maxf(_flash_amount, eaten))
#endregion


#region 数据转发
## 碰撞矩形（原版 `mWidth x mHeight` 铺在种植锚点上的 80x80；坐标 = 草坪层坐标）
func get_collision_rect() -> Rect2:
	return Rect2(position, COLLISION_SIZE)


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
##
## 灰烬 / 吞噬 / 碾压这些死亡方法也走这一套（`Entity._play_*_death()` 默认汇到这里）；
## 以后要加「烧成灰」「被砸扁」的植物演出，再按方法单独覆盖对应钩子。
func _play_default_death() -> void:
	stop_animation()
	_dispose()


func _log_tag() -> String:
	return "Plant"
#endregion
