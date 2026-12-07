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
## 原版 `PlayBodyReanim()` 的 `theBlendTime = 20`：20 tick（100 tick/s）= 0.2 秒的换动作混合。
## 原版几乎每个换动作点都传它（射击 20 / 回待机 20 / 睡眠 20 / 土豆雷起身 20），
## 只有咀嚼、窝瓜下砸、爆炸这类「接缝本来就是同一姿势」的传 0。
const TRANSITION_BLEND_SECONDS := 0.2
## 原版少数换动作只混 10 tick（胆小菇趴下 / 起身、窝瓜回头、咬咬碑落地后转啃）
const SHORT_BLEND_SECONDS := 0.1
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
## 模仿者复制体的洗淡近似（原版 `FILTERVARIATION_WASHED_OUT`）：整体压到 62% 灰
const IMITATER_WASHED_TINT := Color(0.62, 0.62, 0.62, 1.0)
## 原版 `FILTERVARIATION_LESS_WASHED_OUT` 的近似：75% 灰
const IMITATER_LESS_WASHED_TINT := Color(0.75, 0.75, 0.75, 1.0)
## 原版 `Plant::DrawSeedType()` 里用「轻洗淡」的五张：迷糊菇 / 窝瓜 / 土豆雷 / 大蒜 / 莲叶
const IMITATER_LESS_WASHED_IDS: Array[StringName] = [
	&"pvz:hypno_shroom", &"pvz:squash", &"pvz:potato_mine", &"pvz:garlic", &"pvz:lily_pad",
]
## 原版 `Plant::Squish()`：被碾后尸体留在场上 `mDisappearCountdown = 500` tick
const SQUISH_TICKS := 500
## 原版 `FOLEY_SQUISH`（pak 里没有 squish 音，用最接近的 splat2）
const SQUISH_SOUND := "res://pak/sounds/splat2.ogg"
## 原版 `Squish()` 里「一压就炸」的灰烬植物
const SQUISH_EXPLOSIVE_IDS: Array[StringName] = [
	&"pvz:cherry_bomb", &"pvz:jalapeno", &"pvz:doom_shroom", &"pvz:ice_shroom",
	&"pvz:explode_o_nut",
]
## 睡眠 Z 的贴图（`Dream` 自制素材；原版是 `REANIM_SLEEPING` 里那三个 Z）
const SLEEP_Z_TEXTURE := "res://assets/image/plant/zzz.png"
## 三个 Z 的基准位置（相对格子左上；原版睡眠 reanim 挂在 `(mX + 50, mY + 40)`）
const SLEEP_Z_OFFSETS: Array[Vector2] = [
	Vector2(50.0, 18.0), Vector2(58.0, 0.0), Vector2(66.0, -18.0),
]
## 原版 Z 的尺寸约 24x36（200x300 的原图缩到 0.12）
const SLEEP_Z_SCALE := 0.12

## 本株在注册表里的定义（`setup()` 成功后才有）
var definition: PlantDef = null
## 行为组件（射击 / 产阳光 / 爆炸 / 吞食；没有行为的植物为 null）
var behavior: PlantBehaviorComponent = null
## 白天蘑菇睡着（原版 `mIsAsleep`）：行为停摆、画面播 `sleep`
var _asleep := false
## 被碾扁（原版 `mSquished`）：行为停摆、尸体留在场上 500 tick 再消失
var _squished := false
var _squish_left := 0.0
## 花盆 / 莲叶落地 100 tick 无敌（原版 `STATE_FLOWERPOT_INVULNERABLE` / `STATE_LILYPAD_INVULNERABLE`）
var _invul_left := 0.0
## 咖啡豆唤醒的 100 tick 弹跳（原版 `mWakeUpCounter`）
var _wake_left := 0.0
var _wake_sound_left := 0.0
## 睡觉时头顶的三个 Z（原版 `REANIM_SLEEPING` 的近似）
var _sleep_z_root: Node2D = null
var _sleep_z_sprites: Array[Sprite2D] = []
var _sleep_z_phase := 0.0
## 本场是不是夜晚（原版 `mBoard` 的昼夜）；没有地图（图鉴 / 卡面）按夜晚，免得预览里睡成一片
var _stage_is_night := true
## 同格叠种层数（0 = 直接种在格上；1 = 种在莲叶 / 咖啡豆下面那株之上）
var stack_level := 0
## 本株是不是模仿者变出来的（原版 `mImitaterType != SEED_NONE` 的同一件事）
##
## 只有 `BattleManager.morph_plant()` 建的那株会是 true；本体永远是 false（原版本体只是
## `SEED_IMITATER`，洗淡的是「变出来的那株」）。
var is_imitater_copy := false
## 模仿者本体的「被模仿植物」id（`pvz:peashooter`；空 = 不是模仿者 / 还没挑）
##
## 由 `BattleManager.place_plant()` 按卡面写入，`PlantImitaterComponent` 变身时读它。
## 注意：**模仿者本体自己的 `id` 仍是 `pvz:imitater`**（原版 `mSeedType = SEED_IMITATER` +
## `mImitaterType` 两个字段），所以被吃 / 被铲 / 图鉴都按「模仿者本体」算。
var imitater_target: StringName = &""
## 待机用的动作名（阳光菇长大后切成 `bigidle`；默认 `idle`）
var idle_role := PlantDef.ROLE_IDLE
## 我是僵尸的「纸板植物」（原版 `BITVARIATION_IZOMBIE`）：棕褐色剪影、不产阳光；
## 向日葵被啃掉血时掉阳光（见 `_on_izombie_damaged`）
var _izombie_paper := false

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
## 眨眼叠层（单场景植物专用：主层照常播待机，这层只画闭眼 / 表情部件）
var _blink_layer: ReanimAnimator = null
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
		PlantDef.BEHAVIOR_SPIKE:
			component = PlantSpikeComponent.new()
		PlantDef.BEHAVIOR_TORCHWOOD:
			component = PlantTorchwoodComponent.new()
		PlantDef.BEHAVIOR_TANGLE_KELP:
			component = PlantTangleKelpComponent.new()
		PlantDef.BEHAVIOR_ROW_FIRE:
			component = PlantJalapenoComponent.new()
		PlantDef.BEHAVIOR_LIGHT:
			component = PlantPlanternComponent.new()
		PlantDef.BEHAVIOR_BLOVER:
			component = PlantBloverComponent.new()
		PlantDef.BEHAVIOR_CACTUS:
			component = PlantCactusComponent.new()
		PlantDef.BEHAVIOR_MAGNET:
			component = PlantMagnetComponent.new()
		PlantDef.BEHAVIOR_UMBRELLA:
			component = PlantUmbrellaComponent.new()
		PlantDef.BEHAVIOR_MARIGOLD:
			component = PlantMarigoldComponent.new()
		PlantDef.BEHAVIOR_COIN_MAGNET:
			component = PlantCoinMagnetComponent.new()
		PlantDef.BEHAVIOR_COB_CANNON:
			component = PlantCobCannonComponent.new()
		PlantDef.BEHAVIOR_IMITATER:
			component = PlantImitaterComponent.new()
		PlantDef.BEHAVIOR_HYPNOSIS, PlantDef.BEHAVIOR_LILY_PAD, PlantDef.BEHAVIOR_PUMPKIN:
			## 没有每帧行为：迷糊菇等被吃、莲叶 / 南瓜头等别人叠上来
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


## 镜像：眨眼叠层是独立实例，`Entity._apply_facing()` 只翻主播放器，这里补上（魅惑朝左）
func _apply_facing() -> void:
	super()
	if _blink_layer != null and is_instance_valid(_blink_layer):
		_blink_layer.set_facing_left(facing != _native_facing())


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
	## 花盆 / 莲叶落地 100 tick 不可被啃（原版 `STATE_*_INVULNERABLE`；只在实际战场里给）
	if definition != null and find_battle_map() != null \
			and (definition.id == FLOWER_POT_ID or definition.behavior == PlantDef.BEHAVIOR_LILY_PAD):
		_invul_left = 100.0 / TICKS_PER_SECOND


#region 动画
## 登记植物动画状态：待机 / 射击 / 睡眠（`Entity._setup_entity()` 调）
##
## 射击是**一次性**动作，播完自动回待机；「动作 + 待机」的可见并集也登记在这里，
## 由状态机在进入 / 退出时整体开关（见 `AnimationStateMachine._enter_state()`）。
## 眨眼**不走状态机**：它要按「眨眼 + 待机」全帧可见并集播（见 `_play_blink_animation()`），
## 而状态机的并集只读第 0 帧，闭眼帧会被压掉。入口只有 `play_blink()`。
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
## [param blend_seconds] 原版 `FindTargetAndFire()` 起手就是 `StartBlend(20)`：
## 头从待机任意相位硬切到 `shooting` 第 0 帧会跳一下，必须混 0.2 秒。
func play_shoot(speed: float = 1.0, blend_seconds: float = 0.0) -> bool:
	## 原版 `FindTargetAndFire()` 起手先 `EndBlink()`：闭眼层不能叠在开火上
	end_blink()
	return play_state(PlantDef.ROLE_SHOOT, false, true, speed, blend_seconds)


## 后脑勺开火（双向射手）：原版 `mHeadReanimID2` 播 `anim_splitpea_shooting`，
## 与正面的头各播各的、互不打断（见 `PlantAnimator.play_back_shoot()`）。
##
## 只有双向射手有这一层；其它植物 / 单场景实例静默返回 false。
func play_back_shoot(speed: float = 1.0, blend_seconds: float = 0.0) -> bool:
	end_blink()
	var plant_animator := animator as PlantAnimator
	if plant_animator == null:
		return false
	return plant_animator.play_back_shoot(speed, blend_seconds)


## 收掉正在播的眨眼（原版 `Plant::EndBlink()`）
##
## 单场景植物的眨眼是自己播的一条动画，被别的动作顶掉后 `_blink_anim` 还挂着，
## `_advance_blink()` 下一帧会误判「眨眼被顶掉」再拉回待机 —— 于是吞掉刚刚起手的动作。
## 所以起手动作前必须显式清掉；分层实例由 `PlantAnimator._play_shoot_layers()` 收眨眼层。
func end_blink() -> void:
	_blink_anim = &""
	_clear_blink_union()


## 睡眠（白天蘑菇）：循环
##
## 原版 `SetSleeping()` 里 `StartBlend(20)` 后才换 `anim_sleep` —— 待机与睡姿差得远，
## 硬切会看到蘑菇「啪」地换了个姿势。
func play_sleep(blend_seconds: float = 0.0) -> bool:
	var ok := play_state(PlantDef.ROLE_SLEEP, false, false,
			AnimationStateMachine.NO_SPEED, blend_seconds)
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


## 模仿者本体记下「要变成谁」（`BattleManager.place_plant()` 在入树前写）
func set_imitater_target(target: StringName) -> void:
	imitater_target = target


## 模仿者复制出来的植株：原版画的时候挂 `FILTERVARIATION_WASHED_OUT`（洗淡）
##
## 这里用动画根节点的 `modulate` 近似压成灰；闪白 / 冰冻仍走 `Plant.set_flash()` 那套，
## 两者叠着看问题不大（原版也是滤镜与 additive 叠加）。
##
## [param less_washed] 对应原版 `FILTERVARIATION_LESS_WASHED_OUT`：迷糊菇 / 窝瓜 / 土豆雷 /
## 大蒜 / 莲叶这五张原画本来就偏暗，洗淡轻一档（由 `BattleManager.morph_plant()` 按 id 判断）。
func set_imitater_copy(value: bool, less_washed: bool = false) -> void:
	is_imitater_copy = value
	var tint := Color.WHITE
	if value:
		tint = IMITATER_LESS_WASHED_TINT if less_washed else IMITATER_WASHED_TINT
	if animator != null:
		animator.modulate = tint


## 我是僵尸的纸板植物：原版 `IZombieDrawPlant()` 的四层棕褐剪影，这里用 `modulate` 近似
func set_izombie_paper(value: bool) -> void:
	_izombie_paper = value
	if animator != null:
		animator.modulate = Color(0.88, 0.74, 0.56, 1.0) if value else Color.WHITE


func is_izombie_paper() -> bool:
	return _izombie_paper


## 碾压（原版 `Plant::Squish()`）：不扣血，按规则改成「整株压扁 / 触发爆炸 / 免疫」
##
## 压扁伤害由冰车等载具用 `DamageKeys.TYPE_SQUISH` 发；这一钩子把血条完全让开，
## 只决定演出（原版 `Squish()` 根本不走 `TakeDamage`）。
func _modify_damage(damage: Dictionary) -> int:
	if StringName(damage.get(DamageKeys.TYPE, &"")) != DamageKeys.TYPE_SQUISH:
		return super._modify_damage(damage)
	if _squished:
		return 0
	## 睡着 / 窝瓜已起身：免疫（原版 `if (!mIsAsleep)` 与 `SEED_SQUASH && mState != NOTREADY` 直接 return）
	if _asleep:
		return 0
	if definition != null and definition.id in SQUISH_EXPLOSIVE_IDS:
		## 灰烬植物被压先炸（原版 `DoSpecial()`）；冰菇 / 末日菇走 `PlantInstantComponent`
		if behavior is PlantBombComponent:
			(behavior as PlantBombComponent).detonate()
		elif behavior is PlantInstantComponent:
			(behavior as PlantInstantComponent).detonate()
		return 0
	if definition != null and definition.id == &"pvz:potato_mine" and behavior is PlantBombComponent:
		## 原版：已起身的土豆雷被压先炸；还埋着的走普通压扁
		if (behavior as PlantBombComponent).is_armed_mine():
			(behavior as PlantBombComponent).detonate()
			return 0
	elif behavior is PlantSquashComponent and not (behavior as PlantSquashComponent).is_ready():
		return 0
	_squish()
	return 0


## 原版 `Squish()` 的收场：停行为、冻在当前帧、500 tick 后消失
func _squish() -> void:
	_squished = true
	_squish_left = float(SQUISH_TICKS) / TICKS_PER_SECOND
	_asleep = false
	_hide_sleep_z()
	_blink_anim = &""
	_clear_blink_union()
	if behavior != null:
		behavior.set_process(false)
		behavior.set_physics_process(false)
	if animator != null:
		animator.set_frozen(true)
	## 原版把渲染层压到墓碑层（南瓜头 +1、花盆 -1）；这里用 z_index 近似「压在其它植物之后」
	if definition != null:
		if definition.id == &"pvz:pumpkin":
			z_index += 1
		elif definition.id == FLOWER_POT_ID:
			z_index -= 1
	SoundManager.play_foley(AssetRegistry.get_audio(SQUISH_SOUND))


## 被压扁了没有（僵尸不再啃它、别的系统也别再把它当活植物）
func is_squished() -> bool:
	return _squished


## 我是僵尸：向日葵每掉 40 血掉一颗阳光（原版 `Zombie::EatPlant()` 的
## `IZombiePlantDropRemainingSun()` 每 40 血一档；啃到 0 也算一档）
func _on_damaged(damage: Dictionary) -> void:
	if not _izombie_paper or id != &"pvz:sunflower":
		return
	var applied := int(damage.get(DamageKeys.APPLIED, 0))
	if applied <= 0:
		return
	var after := int(damage.get(DamageKeys.HEALTH, get_health()))
	var before := after + applied
	@warning_ignore("integer_division")
	var drops := maxi(before / 40 - maxi(after, 0) / 40, 0)
	if drops <= 0:
		return
	for index in drops:
		CoreEvents.emit(CoreEvents.BATTLE_SUN_SPAWN_REQUESTED, {
			"position": position + Vector2(5.0 * index, 0.0) + Sun.CENTER_OFFSET,
			"value": Sun.DEFAULT_VALUE,
			"scale": 1.0,
			"plant": self,
		})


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
	if _squished:
		_squish_left -= delta
		if _squish_left <= 0.0:
			die()
		return
	if _invul_left > 0.0:
		_invul_left = maxf(_invul_left - delta, 0.0)
	_advance_wake(delta)
	_advance_sleep_z(delta)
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


## 咖啡豆唤醒的弹跳（原版 `Plant::Draw()` 的 `mWakeUpCounter` 分支）
##
## 100 tick 里最后 70 tick 做一次 `EASE_SIN_WAVE` 的竖向压弹（1.0 → 0.8），
## 第 60 tick 播 `FOLEY_WAKEUP`（即唤醒后 0.4 秒）。
func _advance_wake(delta: float) -> void:
	if _wake_left <= 0.0:
		return
	_wake_left = maxf(_wake_left - delta, 0.0)
	_wake_sound_left -= delta
	if _wake_sound_left <= 0.0 and _wake_sound_left > -1.0:
		_wake_sound_left = -1.0
		SoundManager.play_foley(AssetRegistry.get_audio("res://pak/sounds/wakeup.ogg"))
	var counter := _wake_left * TICKS_PER_SECOND
	var factor := 1.0
	if counter <= 70.0:
		## `TodAnimateCurveFloat(70, 0, counter, 1.0, 0.8, EASE_SIN_WAVE)`
		var progress := 1.0 - counter / 70.0
		factor = 1.0 - 0.2 * sin(progress * PI * 0.5)
	if animator != null:
		animator.scale.y = factor
		animator.position.y = 80.0 - 80.0 * factor


## 睡觉头顶的 Z：三个 Sprite 按 3 秒一轮错开淡入淡出（原版 `REANIM_SLEEPING` 的近似）
func _advance_sleep_z(delta: float) -> void:
	if _sleep_z_sprites.is_empty():
		return
	_sleep_z_phase = fmod(_sleep_z_phase + delta, 3.0)
	for index in _sleep_z_sprites.size():
		var sprite := _sleep_z_sprites[index]
		if not is_instance_valid(sprite):
			continue
		var phase := fmod(_sleep_z_phase / 3.0 + float(index) * 0.33, 1.0)
		var alpha := sin(phase * PI)
		sprite.modulate.a = clampf(alpha, 0.0, 1.0)
		sprite.scale = Vector2.ONE * SLEEP_Z_SCALE * (0.8 + 0.2 * phase)
		sprite.position = SLEEP_Z_OFFSETS[index] + Vector2(0.0, -8.0 * phase)


## 开始睡：挂三个 Z
func _show_sleep_z() -> void:
	if not _sleep_z_sprites.is_empty():
		return
	var texture := AssetRegistry.get_texture(SLEEP_Z_TEXTURE)
	if texture == null:
		return
	_sleep_z_root = Node2D.new()
	_sleep_z_root.name = "SleepZ"
	add_child(_sleep_z_root)
	for index in SLEEP_Z_OFFSETS.size():
		var sprite := Sprite2D.new()
		sprite.texture = texture
		sprite.centered = true
		sprite.scale = Vector2.ONE * SLEEP_Z_SCALE
		sprite.position = SLEEP_Z_OFFSETS[index]
		sprite.z_index = 1
		_sleep_z_root.add_child(sprite)
		_sleep_z_sprites.append(sprite)
	_sleep_z_phase = 0.0


## 醒来 / 死亡：收掉 Z
func _hide_sleep_z() -> void:
	if _sleep_z_root != null and is_instance_valid(_sleep_z_root):
		_sleep_z_root.queue_free()
	_sleep_z_root = null
	_sleep_z_sprites.clear()


## 通用眨眼（原版 `Plant::UpdateBlink()` → `DoBlink()`）
##
## 只管单场景植物：豌豆系的眨眼在 `PlantAnimator` 三层里自己走，地雷待发有自己的节拍
## （`PlantBombComponent`），两者都跳过。需要素材里有眨眼动画，没有就静默不眨。
## 只在待机状态眨眼 —— 咬 / 吞 / 引信这些一次性动作播到一半不能被眨眼打断。
func _advance_blink(delta: float) -> void:
	if animator == null or not is_alive() or _asleep:
		return
	if _blink_anim != &"":
		## 兜底：眨眼叠层被停掉 / 播不动时补一次收尾（主层不参与眨眼，比对动画名已无意义）
		if _blink_layer == null or not _blink_layer.is_playing():
			_blink_anim = &""
			_clear_blink_union()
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


## 播眨眼：**不动主层**，另起一个小实例只显示 blink 动画里真正亮着的部件
##
## R2GA 转出的 `blink` 是一条独立动作：身体部件的轨道全是空白帧（坐标 0,0、隐藏），
## 真正有画面的只有眼睛 / 表情那一两条（向日葵 `Anim_blink`、坚果 `Anim_blink_twice`）。
## 拿它去替换整株动画 —— 不管加不加可见并集 —— 都会把整株拽到 (0,0)（实测瞬移 80 px），
## 或者把整株藏掉。所以照原版 `AttachBlinkAnim()` 的做法：眨眼单独一层叠在身体上。
func _play_blink_animation(anim_name: StringName, speed: float) -> bool:
	var layer := _ensure_blink_layer()
	if layer == null:
		return false
	if not layer.play(anim_name, false, speed):
		return false
	## 全帧并集：多数植物的闭眼帧在 blink 中段才亮（`Plantern_blink` / `Cactus_blink` …），
	## 只按第 0 帧收会把闭眼帧本身压掉，等于不眨眼
	layer.set_visible_union([anim_name], true)
	layer.show()
	_blink_union_held = true
	return true


## 眨眼叠层：同场景的第二个实例，只画 blink 里亮着的部件（懒建，整株共用一份）
func _ensure_blink_layer() -> ReanimAnimator:
	if _blink_layer != null and is_instance_valid(_blink_layer):
		return _blink_layer
	if animator == null or definition == null or definition.scene_path == "":
		return null
	var layer := ReanimAnimator.new()
	layer.name = "BlinkLayer"
	if not layer.setup_scene(definition.scene_path, "Plant/BlinkLayer", true):
		layer.free()
		return null
	layer.set_draw_scale(definition.draw_scale)
	layer.set_facing_left(facing != _native_facing())
	layer.animation_finished.connect(_on_blink_finished)
	add_child(layer)
	layer.hide()
	_blink_layer = layer
	return layer


## 撤掉眨眼的可见并集（没按住时什么都不做）
func _clear_blink_union() -> void:
	if not _blink_union_held:
		return
	_blink_union_held = false
	if animator != null:
		animator.clear_visible_union()
	if _blink_layer != null:
		_blink_layer.clear_visible_union()
		_blink_layer.hide()


## 眨眼播完：收掉叠层（主层一直在待机，不用重播）
func _on_blink_finished(anim_name: StringName) -> void:
	if anim_name != _blink_anim:
		return
	_blink_anim = &""
	_clear_blink_union()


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
	## 高坚果没有 `anim_blink_twitch`（原版 `AttachBlinkAnim()` 的同一套权重，
	## 只是 twitch 分支在 `TrackExists()` 上就过不去），只剩 twice / thrice 两档
	if id == &"pvz:tall_nut":
		var hit := randi() % 10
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
## 碰撞矩形（原版 `Plant::GetPlantRect()`；坐标 = 草坪层坐标）
##
## 默认左右各内缩 10（`Rect(mX+10, mY, mWidth-20, mHeight)`），三个特型照原版单独给：
## 高坚果 `(mX+10, 80 宽)`、南瓜壳 `(mX, 60 宽)`、玉米炮 `(mX, 140x80)`。
## 僵尸啃食的「重叠 ≥ 20」和撑杆跳的落点判定都吃这个框，别按 80x80 重算。
func get_collision_rect() -> Rect2:
	if id == &"pvz:tall_nut":
		return Rect2(position + Vector2(10.0, 0.0), COLLISION_SIZE)
	if id == &"pvz:pumpkin":
		return Rect2(position, Vector2(COLLISION_SIZE.x - 20.0, COLLISION_SIZE.y))
	if id == &"pvz:cob_cannon":
		return Rect2(position, Vector2(140.0, COLLISION_SIZE.y))
	return Rect2(position + Vector2(10.0, 0.0),
			Vector2(COLLISION_SIZE.x - 20.0, COLLISION_SIZE.y))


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


## 所在战场的棋盘（植物挂在 `BattleMap.get_lawn()` 下，往上找）；不在战场里返回 null
func find_battle_map() -> BattleMap:
	var node: Node = get_parent()
	while node != null:
		if node is BattleMap:
			return node as BattleMap
		node = node.get_parent()
	return null


## 往上找战斗流程（`BattleManager.get_flow()`）；图鉴 / 卡面里没有，返回 null
func find_battle_flow() -> BattleFlow:
	var node: Node = get_parent()
	while node != null:
		if node.has_method(&"get_flow"):
			var flow: Variant = node.call(&"get_flow")
			if flow is BattleFlow:
				return flow as BattleFlow
		node = node.get_parent()
	return null


## 本关战利品是否已经掉了（原版 `Board::HasLevelAwardDropped()`）：
## 最后一波清完 → 流程进 WIN，此时产阳光 / 产钱的植物停手
func is_level_award_dropped() -> bool:
	var flow := find_battle_flow()
	return flow != null and flow.phase == BattleFlow.Phase.WIN


## 这一行能不能出弹（三重射手的上下两行）：越过棋盘 / 本关没开这一行都不打
func can_shoot_lane(lane: int) -> bool:
	var map := find_battle_map()
	if map == null:
		return lane >= 0
	return lane >= 0 and lane < map.rows and map.can_use_row(lane)


## 莲叶 / 花盆这类「可以往上叠」的载体（原版 `GetPlantsOnLawn()` 的
## `mUnderPlant`：莲叶上能放水生植物，屋顶的花盆上能放任何非水生植物）
const FLOWER_POT_ID := &"pvz:flower_pot"
func is_carrier() -> bool:
	if definition == null:
		return false
	return definition.behavior == PlantDef.BEHAVIOR_LILY_PAD or definition.id == FLOWER_POT_ID


## 地刺类（原版 `Plant::IsSpiky()`）：僵尸不啃、撑杆跳也不跳它
func is_spiky() -> bool:
	return definition != null and definition.behavior == PlantDef.BEHAVIOR_SPIKE


## 大蒜（原版 `SEED_GARLIC`）：僵尸咬一口就被恶心到换行，不继续啃
func is_garlic() -> bool:
	return definition != null and definition.id == &"pvz:garlic"


## 僵尸能不能把这一株当啃食 / 撑杆跳目标（原版 `Zombie::CanTargetPlant()`）
##
## 地刺与缠绕水草不在 `mPlants` 的可选目标里（僵尸踩过去 / 踩进来被缠），
## 其它植物照常。地刺类在 4-1 还会多出「钢地刺」，同样按 `is_spiky()` 收口。
func can_be_eaten() -> bool:
	if definition == null or _squished or _invul_left > 0.0:
		return false
	return not is_spiky() and definition.behavior != PlantDef.BEHAVIOR_TANGLE_KELP


## 僵尸这一口能不能真的咬下去（原版 `Zombie::EatPlant()` 的白名单）
##
## 原版对三类植物「咬了也 return、不扣血」：
##   · 醒着的灰烬 / 定时炸弹（樱桃、火爆辣椒）—— 反正马上要炸；
##   · 已经起身的土豆雷 —— 一碰就炸，咬不动；
##   · 还没就绪的窝瓜（`mState != NOTREADY`）—— 已经在起跳，压不到。
## 埋着的土豆雷 / 待命的窝瓜照常可以咬。
func accepts_zombie_bite(_zombie: Zombie) -> bool:
	if behavior is PlantBombComponent:
		var bomb := behavior as PlantBombComponent
		if bomb.is_mine():
			return not bomb.is_armed_mine()
		return false
	if behavior is PlantSquashComponent:
		return (behavior as PlantSquashComponent).is_ready()
	return true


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
		if not play_sleep(TRANSITION_BLEND_SECONDS):
			play_idle(TRANSITION_BLEND_SECONDS)
		_show_sleep_z()
	else:
		play_idle(TRANSITION_BLEND_SECONDS)
		_hide_sleep_z()


## 咖啡豆叫醒（原版 `mWakeUpCounter = 100`：1 秒弹跳 + 第 60 tick 播唤醒音）
func wake_up() -> void:
	if not _asleep:
		return
	set_asleep(false)
	_wake_left = 1.0
	_wake_sound_left = 0.4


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
	_hide_sleep_z()
	_dispose()


func _log_tag() -> String:
	return "Plant"
#endregion
