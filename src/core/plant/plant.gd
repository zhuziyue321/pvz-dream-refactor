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
## 原版 `Plant::DoBlink()`：`mBlinkCountdown = 400 + Rand(400)` tick（4~8 秒一次）
const BLINK_TICKS_MIN := 400
const BLINK_TICKS_MAX := 800
## 原版 `Plant::AttachBlinkAnim()`：`aBlinkReanim->mAnimRate = 15.0`
const BLINK_FPS := 15.0
## R2GA 转出的 `.tres` 默认 12 fps（实际按动画自己的 `step` 折算）
const REANIM_FPS := 12.0
## 原版 `PARTICLE_MINDCONTROL`：20 颗光点向外散开（`MindControl.xml`）
const MIND_CONTROL_PARTICLE := {
	"texture": "res://pak/particles/MindControl.png",
	"count_min": 20,
	"count_max": 20,
	"duration": 40.0,
	"system_duration": 40,
	"radius_min": 30.0,
	"radius_max": 30.0,
	"speed_min": 100.0,
	"speed_max": 110.0,
	"even_spacing": true,
	"alpha_track": [[0.0, 0.0, "linear"], [0.7, 0.1], [0.7, 0.85], [0.0, 1.0]],
	"scale_track": [[0.3, 0.0, "linear"], [0.8, 0.5], [0.3, 1.0]],
	"friction_x": 0.1,
	"friction_y": 0.1,
	"spin_start": 180.0,
}
## 原版 `FOLEY_FLOOP`：迷糊菇生效
const HYPNOSIS_SOUND := "res://pak/sounds/floop.ogg"

## 本株在注册表里的定义（`setup()` 成功后才有）
var definition: PlantDef = null
## 行为组件（射击 / 产阳光 / 爆炸 / 吞食；没有行为的植物为 null）
var behavior: PlantBehaviorComponent = null
## 白天蘑菇睡着（原版 `mIsAsleep`）：行为停摆、画面播 `sleep`
var _asleep := false
## 本场是不是夜晚（原版 `mBoard` 的昼夜）；没有地图（图鉴 / 卡面）按夜晚，免得预览里睡成一片
var _stage_is_night := true
## 同格叠种层数（0 = 直接种在格上；1 = 种在莲叶 / 咖啡豆下面那株之上）
var stack_level := 0
## 待机用的动作名（阳光菇长大后切成 `bigidle`；默认 `idle`）
var idle_role := PlantDef.ROLE_IDLE

## 外部给的闪白强度（0~1；产阳光的「憋亮」走这里）
var _flash_amount := 0.0
## 被啃闪白剩余 tick（原版 `mEatenFlashCountdown`）
var _eaten_flash_ticks := 0.0
## 被啃停摆剩余秒数（原版 `mRecentlyEatenCountdown`）
var _eaten_freeze_left := 0.0
## 距下一次眨眼还有多少秒（单场景植物；豌豆系由 `PlantAnimator` 管，地雷由行为组件管）
var _blink_countdown := 0.0
## 正在播的眨眼动画名（空 = 没在眨）
var _blink_anim: StringName = &""
## 眨眼期间按住了「眨眼 + 待机」的可见并集（见 `_play_blink_animation()`）
var _blink_union_held := false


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
		PlantDef.BEHAVIOR_NUT:
			component = PlantNutComponent.new()
		PlantDef.BEHAVIOR_SQUASH:
			component = PlantSquashComponent.new()
		PlantDef.BEHAVIOR_FREEZE_BOMB, PlantDef.BEHAVIOR_DOOM:
			component = PlantInstantComponent.new()
		PlantDef.BEHAVIOR_GRAVE_BUSTER:
			component = PlantGraveBusterComponent.new()
		PlantDef.BEHAVIOR_WAKE:
			component = PlantWakeComponent.new()
		PlantDef.BEHAVIOR_HYPNOSIS, PlantDef.BEHAVIOR_LILY_PAD:
			## 没有每帧行为：迷糊菇等被吃、莲叶等别人叠上来
			component = PlantBehaviorComponent.new()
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
##
## 叠种（莲叶 / 咖啡豆）每高一层多 2，同格时上层盖住下层，仍低于僵尸。
func _z_index_offset() -> int:
	return 10 + stack_level * 2


func _ready() -> void:
	super()
	if definition != null:
		play_idle()
	_blink_countdown = _roll_blink_delay()
	if animator != null and not animator.animation_finished.is_connected(_on_blink_finished):
		animator.animation_finished.connect(_on_blink_finished)
	## 白天蘑菇要睡：延后一拍，别被 `play_idle()` 覆盖
	if is_mushroom() and not _stage_is_night:
		_apply_day_sleep.call_deferred()


#region 动画
## 登记植物动画状态：待机 / 射击 / 睡眠 / 眨眼（`Entity._setup_entity()` 调）
##
## 射击是**一次性**动作，播完自动回待机；「动作 + 待机」的可见并集也登记在这里，
## 由状态机在进入 / 退出时整体开关（见 `AnimationStateMachine._enter_state()`）。
func _setup_animation_states() -> void:
	if anim_state == null:
		return
	## 待机倍率按实例随机（原版非豌豆系 `RandRangeFloat(10, 15)`；见 `PlantAnimator.get_idle_speed()`）
	anim_state.register(PlantDef.ROLE_IDLE, PlantDef.ROLE_IDLE, true,
			Callable(self, "_idle_anim_speed"))
	anim_state.register(PlantDef.ROLE_SHOOT, PlantDef.ROLE_SHOOT, false, 1.0,
			PlantDef.ROLE_IDLE, false,
			[PlantDef.ROLE_SHOOT, PlantDef.ROLE_IDLE])
	anim_state.register(PlantDef.ROLE_SLEEP, PlantDef.ROLE_SLEEP, true)
	anim_state.register(PlantDef.ROLE_BLINK, PlantDef.ROLE_BLINK, false, 1.0,
			PlantDef.ROLE_IDLE, false,
			[PlantDef.ROLE_BLINK, PlantDef.ROLE_IDLE])


## 直连播动画（组件播 `grow` / `bite` / `explode` …）：先撤掉眨眼按住的那套可见并集
##
## 眨眼期间按的是「眨眼 + 待机」的并集（见 `_play_blink_animation()`）；别的动作这时起手，
## 若不撤掉，新动作只会按那两条的并集显示 —— 整株缺件。
func play_animation(anim_name: StringName, loop: bool = true, speed: float = 1.0,
		blend_seconds: float = 0.0) -> bool:
	_clear_blink_union()
	return super(anim_name, loop, speed, blend_seconds)


## 待机（`idle` 循环；别名表优先 `full_idle`，豌豆系才有头）
##
## [param blend_seconds] 见 `Entity.play_animation()`：原版 `PlayIdleAnim()` 用
## `PlayBodyReanim(..., 20, rate)`，回到待机也带 0.2 秒混合（大嘴花吞完尤其明显）。
func play_idle(blend_seconds: float = 0.0) -> bool:
	var ok := false
	if idle_role == PlantDef.ROLE_IDLE:
		ok = play_state(idle_role, false, false,
				AnimationStateMachine.NO_SPEED, blend_seconds)
	else:
		## 大小形态切换（阳光菇 `bigidle`）：状态机只登记了 `idle`，这里直接播
		ok = play_animation(definition.get_animation_name(idle_role), true, 1.0, blend_seconds)
	## 待机自己会写全部件的 `visible`，按住的那套并集这时候才撤
	_clear_blink_union()
	return ok


## 射击 / 产阳光等一次性动作：播完回待机
##
## 豌豆系的 `shooting` 只画头（原版是「身体 idle + 头部 shooting」两条 reanim 叠着播），
## 状态机把「动作 + 待机」的可见部件并起来，身体不会在开火那一瞬间消失。
## [param speed] 原版 `mAnimRate / 12`（豌豆 35 fps → 2.92）。
func play_shoot(speed: float = 1.0) -> bool:
	## 原版 `FindTargetAndFire()` 起手先 `EndBlink()`：闭眼层不能叠在开火上
	end_blink()
	return play_state(PlantDef.ROLE_SHOOT, false, true, speed)


## 收掉正在播的眨眼（原版 `Plant::EndBlink()`）
##
## 单场景植物的眨眼是自己播的一条动画，被别的动作顶掉后 `_blink_anim` 还挂着，
## `_advance_blink()` 下一帧会误判「眨眼被顶掉」再拉回待机 —— 于是吞掉刚刚起手的动作。
## 所以起手动作前必须显式清掉；分层实例由 `PlantAnimator._play_shoot_layers()` 收眨眼层。
func end_blink() -> void:
	_blink_anim = &""
	_clear_blink_union()


## 睡眠（白天蘑菇）：循环
func play_sleep() -> bool:
	var ok := play_state(PlantDef.ROLE_SLEEP)
	_clear_blink_union()
	return ok


## 眨眼（一次性，播完回待机）
func play_blink() -> bool:
	return _start_blink_animation(_pick_blink_animation())


## 挂在茎轨上的点（豌豆口）按**当前姿势**换算；原版 `GetPeaHeadOffset()` 取的是 `mTransX/mTransY`
##
## [param point] 是按基准帧量的坐标（`PlantShooterComponent.PEA_MUZZLE`）；
## 呼吸时茎在动，出膛点要跟着动 1 px 左右，不能拿常量直接当板坐标。
func get_attachment_offset(point: Vector2) -> Vector2:
	var plant_animator := animator as PlantAnimator
	if plant_animator == null:
		return point
	return plant_animator.map_through_stem(point)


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
## 被啃白闪（原版 `Zombie::AnimateChewEffect()`，跟**咬合音效**的两个相位走，约 2 次/秒）
func note_eaten() -> void:
	_eaten_flash_ticks = EATEN_FLASH_TICKS
	keep_eaten_freeze()
	_apply_flash()


## 被啃定身续期（原版 `Zombie::EatPlant()`：**每一口** 4 tick 都把 `mRecentlyEatenCountdown` 顶回 50）
##
## 被啃期间动画是持续定住的，不能只靠咬合音效那两拍续 —— 两口之间会漏出 0.1 秒的晃动。
func keep_eaten_freeze() -> void:
	_eaten_freeze_left = EATEN_FREEZE_SECONDS
	if animator != null and not animator.is_frozen():
		animator.set_frozen(true)


func _process(delta: float) -> void:
	_advance_eaten(delta)
	_advance_blink(delta)


## 被啃闪白 / 定身的计时
func _advance_eaten(delta: float) -> void:
	if _eaten_freeze_left > 0.0:
		_eaten_freeze_left = maxf(_eaten_freeze_left - delta, 0.0)
		if _eaten_freeze_left <= 0.0 and animator != null:
			animator.set_frozen(false)
	if _eaten_flash_ticks > 0.0:
		_eaten_flash_ticks = maxf(_eaten_flash_ticks - delta * TICKS_PER_SECOND, 0.0)
		_apply_flash()


## 通用眨眼（原版 `Plant::UpdateBlink()` → `DoBlink()`）
##
## 只管单场景植物：豌豆系的眨眼在 `PlantAnimator` 三层里自己走，地雷待发有自己的节拍
## （`PlantBombComponent`），两者都跳过。需要素材里有眨眼动画，没有就静默不眨。
## 只在待机状态眨眼 —— 咬 / 吞 / 引信这些一次性动作播到一半不能被眨眼打断。
func _advance_blink(delta: float) -> void:
	if animator == null or not is_alive() or _asleep:
		return
	if _blink_anim != &"":
		## 兜底：动画被别的动作顶掉时信号收不到，这里补一次回待机
		if animator.get_current_animation() != _blink_anim:
			_blink_anim = &""
			play_idle()
		return
	var plant_animator := animator as PlantAnimator
	if plant_animator == null or plant_animator.is_layered():
		return
	if behavior != null and behavior.handles_own_blink():
		return
	if anim_state != null and not anim_state.is_in_state(PlantDef.ROLE_IDLE):
		return
	if _eaten_freeze_left > 0.0:
		return
	_blink_countdown -= delta
	if _blink_countdown > 0.0:
		return
	_blink_countdown = _roll_blink_delay()
	_start_blink_animation(_pick_blink_animation())


## 开始一次眨眼：记下动画名，按「眨眼 + 待机」的可见并集播；播不起来就不算在眨
func _start_blink_animation(anim_name: StringName) -> bool:
	if anim_name == &"":
		return false
	_blink_anim = anim_name
	if _play_blink_animation(anim_name, BLINK_FPS * _blink_step(anim_name)):
		return true
	_blink_anim = &""
	return false


## 播眨眼动画，并把「眨眼 + 待机」的可见并集按住
##
## R2GA 的每条动作都把**全部部件**的 `visible` 写死：`blink` 只开闭眼那一两帧，
## 叶子 / 茎 / 脸全是 false（向日葵 `SunFlower_blink`、坚果 `Wallnut_blink_*` 都是）。
## 单播等于把整株藏掉 —— 4~8 秒随机眨一次，看着就是「整株凭空消失一下」。
## 兜法与射击、土豆雷待发眨眼同一套：可见并集把待机的部件一起亮着
## （见 `ReanimAnimator.set_visible_union()`）。
func _play_blink_animation(anim_name: StringName, speed: float) -> bool:
	if not play_animation(anim_name, false, speed):
		return false
	if animator == null or definition == null:
		return true
	var names: Array[StringName] = [anim_name]
	var idle_name := definition.get_animation_name(idle_role)
	if idle_name != &"":
		names.append(idle_name)
	animator.set_visible_union(names)
	_blink_union_held = true
	return true


## 撤掉眨眼的可见并集（没按住时什么都不做）
func _clear_blink_union() -> void:
	if not _blink_union_held:
		return
	_blink_union_held = false
	if animator != null:
		animator.clear_visible_union()


## 眨眼播完：回待机
func _on_blink_finished(anim_name: StringName) -> void:
	if anim_name != _blink_anim:
		return
	_blink_anim = &""
	play_idle()


## 下一次眨眼的间隔（原版 `400 + Rand(400)` tick）
func _roll_blink_delay() -> float:
	return float(randi_range(BLINK_TICKS_MIN, BLINK_TICKS_MAX)) / TICKS_PER_SECOND


## 这一株眨眼播哪一段：坚果按原版权重挑 twitch / twice / thrice，其余用别名表里的 `blink`
func _pick_blink_animation() -> StringName:
	if definition == null:
		return &""
	if id == &"pvz:wall_nut":
		var hit := randi() % 10
		if hit < 1:
			return _animation_name(&"blink_twitch")
		if hit < 7:
			return _animation_name(&"blink_twice")
		return _animation_name(&"blink_thrice")
	return _animation_name(&"blink")


## `<reanim>_<后缀>` 这条动画；场景里没有就返回空
func _animation_name(suffix: StringName) -> StringName:
	if definition == null or animator == null:
		return &""
	var anim_name := StringName(definition.reanim_name + "_" + String(suffix))
	if animator.get_animation(anim_name) == null:
		return &""
	return anim_name


## 眨眼动画的源帧长（速度 = 15 fps × step，30 fps 的源不会播快）
func _blink_step(anim_name: StringName) -> float:
	var animation := animator.get_animation(anim_name) if animator != null else null
	if animation == null or animation.step <= 0.0:
		return 1.0 / REANIM_FPS
	return animation.step


## 待机倍率（状态机 `ROLE_IDLE` 用；随机值 / `idle_rate` 都在 `PlantAnimator` 里算好）
func _idle_anim_speed() -> float:
	var plant_animator := animator as PlantAnimator
	if plant_animator == null:
		return 1.0
	return plant_animator.get_idle_speed()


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


## 莲叶这类「可以往上叠」的载体
func is_carrier() -> bool:
	return definition != null and definition.behavior == PlantDef.BEHAVIOR_LILY_PAD


## 白天睡着的蘑菇不干活（原版 `mIsAsleep`）；行为组件与眨眼都看它
func is_asleep() -> bool:
	return _asleep


## 设置昼夜：夜晚不睡；白天蘑菇立刻趴下（原版 `Plant::SetSleeping()`）
func set_stage_night(night: bool) -> void:
	_stage_is_night = night
	if not is_inside_tree() or not is_mushroom():
		return
	if night:
		if _asleep:
			wake_up()
	elif is_alive():
		_apply_day_sleep()


## 白天一到就睡（`_ready()` 里延后一拍调，等 `play_idle()` 先落地）
func _apply_day_sleep() -> void:
	if is_mushroom() and not _stage_is_night and is_alive():
		set_asleep(true)


## 睡 / 醒：切换动作，并停掉正在眨的那一段（原版 `SetSleeping()` 只换 body 层）
func set_asleep(value: bool) -> void:
	if _asleep == value or not is_alive():
		return
	_asleep = value
	_blink_anim = &""
	_clear_blink_union()
	if animator != null:
		animator.set_frozen(false)
	if _asleep:
		if not play_sleep():
			play_idle()
	else:
		play_idle()


## 咖啡豆叫醒（原版 `mWakeUpCounter = 100` 渐醒；这里直接换回待机 + 播唤醒音）
func wake_up() -> void:
	if not _asleep:
		return
	set_asleep(false)
	SoundManager.play_foley(AssetRegistry.get_audio("res://pak/sounds/wakeup.ogg"))


## 被僵尸咬到嘴里的瞬间：迷糊菇策反那只僵尸，自己消失
##
## 原版在 `Zombie::AnimateChewSound()` 第一口咬合音里判 `SEED_HYPNOSHROOM`（且没睡着），
## 植物直接 `Die()`、僵尸 `StartMindControlled()` + `PARTICLE_MINDCONTROL` + `FOLEY_FLOOP`。
## 返回 true = 已经生效，啃食组件这一口不要再扣血。
func try_hypnotize(eater: Zombie) -> bool:
	if definition == null or definition.behavior != PlantDef.BEHAVIOR_HYPNOSIS:
		return false
	if eater == null or not eater.is_alive() or eater.is_mind_controlled():
		return false
	if _asleep or not is_alive():
		return false
	eater.start_mind_controlled()
	var parent := get_parent()
	if parent != null:
		TodParticle.spawn(parent, position + Vector2(40.0, 40.0), MIND_CONTROL_PARTICLE)
	SoundManager.play_foley(AssetRegistry.get_audio(HYPNOSIS_SOUND))
	die()
	return true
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
