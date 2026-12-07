class_name Zombie
extends Entity
## 一只僵尸：`ZombieDef`（`zombie` 表里的 `pvz:<类型>`）+ `ZombieAnimator` + 本体血量。
##
## 建法（不要 `Zombie.new()` 之后自己接动画）：
##   var zombie := ZombieRegistry.create_zombie(ModLoader.registries, &"pvz:cone")
##   add_child(zombie)          ## 入树后自动朝左、播 `walk`
##   zombie.set_cell(2)         ## 僵尸只占行（列恒为 -1）
##
## 行为边界（白天五种已接完）：走路（`ZombieWalkComponent`）/ 啃食（`ZombieEatComponent`）/
## 动画切换 / 本体血量 + 头盔护盾与掉部件 / **掉头后的临界（残血流失，`ZombieCriticalValueComponent`）** /
## 进屋判负 / 倒地演出后消失 归这里；
## 撑杆跳另有 `ZombieVaultComponent`，旗帜另有旗杆挂件。
## 冰车 / 巨人 / 蹦极等其它场景的特殊行为还没移植。
##
## 朝向：僵尸原画朝左（`_native_facing() = -1`），所以默认 `facing = -1` 是**不镜像**；
## `set_facing(1)`（掉头往右跑）才翻。与植物正好相反，别按植物那套写。

## 走进房子（原版 `Board::ZombiesWon()` 的触发点）：由行走组件到 `BOARD_EDGE` 时发一次
signal reached_house()
## 护盾被打掉（原版 `TakeDamage()` 的盾归零分支）：读报僵尸据此进入「看傻 → 暴走」
##
## [param kind] 盾的种类（`door` / `newspaper`）；[param damage_index] 破盾前的破损档（0/1/2），
## 掉落粒子按这一档取贴图。只有战斗伤害会发；推车 / 烧死整只收场时直接清血，不走这里。
signal shield_depleted(kind: StringName, damage_index: int)

## 原版 `Zombie::PlayDeathAnim()` 的倒地帧率：普通僵尸 `RandRangeFloat(24.0, 30.0)`
## （数据表 `death_rate` 覆盖定速类型，见 `ZombieDef.death_rate`）
const DEATH_ANIM_RATE_MIN := 24.0
const DEATH_ANIM_RATE_MAX := 30.0
## 原版换动作的 `theBlendTime = 20`：`Reanimation::Update()` 每个逻辑 tick（100 tick/s）
## 把 `mBlendCounter` 减 1，所以 20 = **0.2 秒**（不是 20 个动画帧）
##
## `PlayDeathAnim()` / `StartEating()` / `StopEating()` → `StartWalkAnim(20)` / 撑杆跳起跳
## 各级换动作都用这个值。不混的话，循环动画走到一半直接切到另一段第 0 帧，
## 手 / 脚 / 头会在一帧内平移十几像素（啃食、倒地起手最明显）。
const TRANSITION_BLEND_SECONDS := 0.2
## 原版 `Zombie::UpdateDeath()`：倒地动画播完 `mZombieFade = 100`（tick）后 `DieNoLoot()`；按秒存
const DEATH_FADE_SECONDS := 1.0
## 原版 `DrawReanim()` 的 `alpha = 255 * mZombieFade / 10`：只有最后 10 tick（0.1 秒）在淡出
const DEATH_FADE_ALPHA_SECONDS := 0.1
## 动画信号兜底：倒地时长之外多留这么多秒，免得信号丢了留个不动的尸体
const DIE_FALLBACK_MARGIN := 0.5

## 原版 `LawnMoweredZombie.reanim` 的 8 帧（`mAnimRate = 8` → 每帧 0.125 秒）：
## 被碾后本体只做变换（翻滚 + 位移 + 缩扁），播完即 `DieWithLoot()`；
## 这里用同一组关键帧插值本体 transform，不额外换贴图。
const MOW_FRAME_SECONDS := 1.0 / 8.0
const MOW_OFFSETS: Array[Vector2] = [
	Vector2(0.0, 0.0), Vector2(70.8, -7.9), Vector2(134.9, 22.8),
	Vector2(172.5, 82.9), Vector2(175.5, 92.2), Vector2(178.7, 101.4),
	Vector2(181.8, 110.6), Vector2(184.9, 119.8),
]
const MOW_ROTATIONS: Array[float] = [0.0, 0.569, 1.138, 1.707, 1.707, 1.707, 1.707, 1.707]
const MOW_SCALES: Array[Vector2] = [
	Vector2(1.001, 1.0), Vector2(0.999, 0.999), Vector2(0.999, 0.999),
	Vector2(1.0, 1.0), Vector2(0.815, 1.010), Vector2(0.631, 1.020),
	Vector2(0.447, 1.031), Vector2(0.263, 1.042),
]

## 原版逻辑帧率：`mAnimTicksPerFrame` 是「每动画帧占几个逻辑 tick」
const LOGIC_TICKS_PER_SECOND := 100.0
## R2GA 转出来的动画按 reanim 的 12 fps 生成（`.tres` 的 `step = 1/12`）：
## 原版 `mAnimRate` 是「每秒动画帧数」，换算成播放倍率要除以它。
const REANIM_FPS := 12.0
## 原版 `UpdateAnimSpeed()`：普通僵尸吃的时候 `ApplyAnimRate(36.0)`
const EAT_ANIM_RATE := 36.0
## 原版走路 `mAnimTicksPerFrame`：`mVelX < 0.3` 时 12 tick/帧，否则 15
const WALK_TICKS_PER_FRAME_SLOW := 12.0
const WALK_TICKS_PER_FRAME_FAST := 15.0
## 原版 `Zombie::UpdateGroan()`：`mGroanCounter` 在 500~1500 tick（5~15 秒）里抽一次；
## 到期后 `Rand(zombieCount) == 0` 才真正叫，叫完重置（巨人换 `FOLEY_LOW_GROAN`）
const GROAN_SECONDS_MIN := 5.0
const GROAN_SECONDS_MAX := 15.0
const GROAN_SOUNDS: Array[String] = [
	"res://pak/sounds/groan.ogg",
	"res://pak/sounds/groan2.ogg",
	"res://pak/sounds/groan3.ogg",
	"res://pak/sounds/groan4.ogg",
	"res://pak/sounds/groan5.ogg",
	"res://pak/sounds/groan6.ogg",
]
const LOW_GROAN_SOUNDS: Array[String] = [
	"res://pak/sounds/lowgroan.ogg",
	"res://pak/sounds/lowgroan2.ogg",
]
## 原版 `Zombie::UpdateDamageStates()` / `GetBodyDamageIndex()` 的两档阈值：
## 掉胳膊 `< 2/3`、掉头 `< 1/3`，都是整数除法口径（判阈走 `is_body_below()`）

## 原版 `Zombie::ApplyChill(true)`：`mChilledCounter = 1000` tick = 10 秒
const CHILL_SECONDS := 10.0
## 僵王残血闪灰的血量门槛（原版 `BOSS_FLASH_HEALTH_FRACTION`：`< 总量 / 10` 才闪）
const BOSS_FLASH_HEALTH_FRACTION := 10
## 闪灰一轮的时长（原版 40 tick）
const BOSS_FLASH_PERIOD := 40.0 / 60.0
## 原版 `DrawReanim()` 的冰冻染色：整张图先按 `Color(75, 75, 255)` 用普通混合画一遍，
## 再以同一颜色 additive 画一遍；对不透明像素等价于「源色 × 2 × (75,75,255)/255」，
## 所以这里给整只一个超亮 modulate（R/G 0.588、B 2.0）一次画出来（与 Dream 同口径）。
## 差别只在半透明边缘：原版两遍叠加，这里一遍乘法，冰晶 / 掉落防具的边缘会略淡。
const ICE_TINT := Color(0.5882353, 0.5882353, 2.0)
## 原版 `ApplyChill()` 首次命中播 `FoleyType::FOLEY_FROZEN`
const FROZEN_FOLEY := "res://pak/sounds/frozen.ogg"
## 进水那一拍的水花声（原版 `PoolSplash(true)` 的 `FoleyType::FOLEY_ZOMBIESPLASH`）
const POOL_SPLASH_SOUND := "res://pak/sounds/zombiesplash.ogg"
## 潜水僵尸跳水入水声（原版 `UpdateZombieSnorkel()` 的 `FOLEY_ZOMBIE_ENTERING_WATER`）
const WATER_ENTER_SOUND := "res://pak/sounds/zombie_entering_water.ogg"
## 出水那一拍（原版 `PoolSplash(false)` 的 `FoleyType::FOLEY_PLANT_WATER`）
const WATER_EXIT_SOUND := "res://pak/sounds/plant_water.ogg"
## 原版 `Zombie::DragUnder()`：`mZombieHeight = HEIGHT_DRAGGED_UNDER`，绘制时整体往下沉
const DRAG_UNDER_SINK := 22.0
## 原版 `Zombie::GetZombieRect()` 的默认框（相对僵尸原点；其余僵尸类型共用这一份）
const ZOMBIE_RECT := Rect2(36.0, 0.0, 42.0, 115.0)
## 潜水僵尸泳姿的啃食框（原版 `PHASE_SNORKEL_WALKING_IN_POOL` 的 `Rect(-5, 0, 55, 115)`）
const SNORKEL_POOL_ATTACK_RECT := Rect2(-5.0, 0.0, 55.0, 115.0)
## 腾空时的攻击框（原版 `GetZombieAttackRect()`：`PHASE_POLEVAULTER_IN_VAULT` /
## `PHASE_DOLPHIN_JUMPING` 统一给 `(-40, 0, 100, 115)`，盖住起跳前后的整段轨迹）
const AIRBORNE_ATTACK_RECT := Rect2(-40.0, 0.0, 100.0, 115.0)
## 原版 `mWidth`：走回头（`IsWalkingBackwards()`）时受击框按 `mWidth - x - w` 水平镜像
const ZOMBIE_BODY_WIDTH := 120.0
## 巨人（含红眼）的 `mWidth`：`ZombieInitialize()` 的巨人分支改成 180，镜像中线跟着右移
const GARGANTUAR_BODY_WIDTH := 180.0
## 棋盘宽（原版 `WIDE_BOARD_WIDTH` = 800）：场外僵尸不吃伤害
const BOARD_WIDTH := 800.0
## 掉胳膊：原版 `SetupReanimForLostArm()` 按类型分支 —— 只藏**下臂和手**，
## 大臂留着并把贴图换成断口（同函数 `SetImageOverride(..., IMAGE_REANIM_ZOMBIE_*_UPPER2)`）。
## 表字段：`hidden` 要藏的前缀 / `upper` 留下的大臂 track / `upper_broken` 断口贴图 /
## `particle` 手臂粒子出生点 track（原版 `GetTrackPosition()`）。
const LOST_ARM_DEFAULT := {
	"hidden": [&"Zombie_outerarm_lower", &"Zombie_outerarm_hand"],
	"upper": &"Zombie_outerarm_upper",
	"upper_broken": "res://pak/reanim/Zombie_outerarm_upper2.png",
	"particle": &"Zombie_outerarm_lower",
}
## 撑杆跳僵尸的掉胳膊分支（节点名带 `polevaulter` 前缀）
const LOST_ARM_POLE_VAULTER := {
	"hidden": [&"Zombie_polevaulter_outerarm_lower", &"Zombie_outerarm_hand"],
	"upper": &"Zombie_polevaulter_outerarm_upper",
	"upper_broken": "res://pak/reanim/Zombie_polevaulter_outerarm_upper2.png",
	"particle": &"Zombie_polevaulter_outerarm_lower",
}
## 橄榄球（`Zombie_football_leftarm_*`；原版 `SetupReanimForLostArm()` 的 FOOTBALL 分支）
const LOST_ARM_FOOTBALL := {
	"hidden": [&"Zombie_football_leftarm_lower", &"Zombie_football_leftarm_hand"],
	"upper": &"Zombie_football_leftarm_upper",
	"upper_broken": "res://pak/reanim/zombie_football_leftarm_upper2.png",
	"particle": &"Zombie_football_leftarm_hand",
}
## 舞王 / 伴舞（原版 `SetupReanimForLostArm()` 的 DANCER / BACKUP_DANCER 分支：
## 只藏下臂和一只外面的手，大臂不换断口贴图）
const LOST_ARM_DANCER := {
	"hidden": [&"Zombie_disco_outerarm_lower", &"Zombie_disco_outerhand_point"],
	"upper": &"",
	"upper_broken": "",
	"particle": &"Zombie_disco_outerarm_lower",
}
const LOST_ARM_BACKUP_DANCER := {
	"hidden": [&"Zombie_disco_outerarm_lower", &"Zombie_disco_outerhand"],
	"upper": &"",
	"upper_broken": "",
	"particle": &"Zombie_disco_outerarm_lower",
}
## 掉头：原版 `SetupReanimForLostHead()` 的 `anim_head` / `anim_hair` / `anim_tongue`
const LOST_HEAD_PREFIXES: Array[StringName] = [
	&"Anim_head",
	&"Anim_hair",
	&"Anim_tongue",
]
## 头盔 / 护盾部件：原版 `AttachHelmet()` / `AttachShield()` 的 track 名
const GEAR_TRACKS := {
	&"cone": &"Anim_cone",
	&"bucket": &"Anim_bucket",
	&"door": &"Anim_screendoor",
	&"football": &"Zombie_football_helmet",
	&"newspaper": &"Zombie_paper_paper",
	&"digger_hardhat": &"Zombie_digger_hardhat",
}
## 读报僵尸的报纸破了：藏报纸 / 报纸手，放回被报纸挡住的左小臂（原版 `DetachShield()`）
const NEWSPAPER_HIDDEN: Array[StringName] = [
	&"Zombie_paper_paper", &"Zombie_paper_hands", &"Zombie_paper_hands2",
]
const NEWSPAPER_NORMAL_ARMS: Array[StringName] = [&"Zombie_paper_leftarm_lower"]
## 铁网门掉了要藏的门 / 门手臂（原版 `DetachShield()` → `ShowDoorArms(false)`）
const DOOR_HIDDEN: Array[StringName] = [
	&"Anim_screendoor", &"Zombie_innerarm_screendoor",
	&"Zombie_outerarm_screendoor", &"Zombie_innerarm_screendoor_hand",
]
## 门掉了要放出来的普通手臂（原版 `ShowDoorArms(false)`）
const DOOR_NORMAL_ARMS: Array[StringName] = [
	&"Zombie_outerarm_hand", &"Zombie_outerarm_lower",
	&"Zombie_outerarm_upper", &"Anim_innerarm",
]
## 撑杆跳落地后要藏掉的杆（原版 post-vault 不再画 `mHasObject`）
const VAULT_POLE_TRACKS: Array[StringName] = [
	&"Zombie_polevaulter_pole", &"Zombie_polevaulter_pole2",
]
## 梯子架出去 / 梯盾被打碎后要藏掉的扛梯部件（节点名见 `Zombie_ladder.tscn`）
##
## `Zombie_ladder_1` 是整把梯子的合成贴图（`_2`~`_5` 只是同一条 track 的换图）；
## 锤子单独一根。藏前缀不会碰到 `Zombie_ladder_body` / `Zombie_ladder_outerarm_upper`。
const LADDER_VISUAL_PREFIXES: Array[StringName] = [
	&"Zombie_ladder_1", &"Zombie_ladder_2", &"Zombie_ladder_3",
	&"Zombie_ladder_4", &"Zombie_ladder_5", &"Zombie_ladder_hammer",
]
## 读报僵尸暴走后的疯脸（原版 `SetImageOverride("anim_head1", IMAGE_REANIM_ZOMBIE_PAPER_MADHEAD)`）
const MAD_HEAD_TEXTURE := "res://pak/reanim/Zombie_paper_madhead.png"
## 撑杆跳起跳动画倍率（原版 `ApplyAnimRate(24.0)` → 24 / 12 fps）
const JUMP_ANIM_SPEED := 2.0
## 潜水僵尸上浮动画倍率（原版 `PlayZombieReanim("anim_uptoeat", ..., 24.0f)`）
const SURFACE_ANIM_SPEED := 24.0 / REANIM_FPS
## 从墓碑里爬出来的时长（原版 `mPhaseCounter = 150`，1.5 秒）
const RISE_SECONDS := 1.5
## 爬出时的起始下沉量（原版 `mAltitude` 从 -200 线性抬到 0）
const RISE_DEPTH := 200.0
## 出土裁剪线：落点下方多少像素是「地面」（原版 `DrawReanim()` 折出来的 `113`，reanim 里的脚底线）
const RISE_CLIP_BOTTOM := 113.0
## 出土后半段多藏几像素（原版 `min(mPhaseCounter, 40)`：脚最后才露出来）
const RISE_CLIP_EXTRA := 40.0

## 烧死的阈值（原版 `Zombie::ApplyBurn()`）：**总血量**（本体 + 头盔 + 护盾 + 飞行）
## ≥ 1800 的僵尸只吃 1800 点伤害，其余无视剩余血量直接烧死
const BURN_DAMAGE := 1800
## 烧死后的炭黑尸体（原版 `Zombie::ApplyBurn()` 的 `REANIM_ZOMBIE_CHARRED*` 分支）
const CHARRED_SCENE := "res://assets/reanim/zombies/zombie_charred/Zombie_charred.tscn"
const CHARRED_SCENES := {
	&"pvz:imp": "res://assets/reanim/zombies/zombie_charred_imp/Zombie_charred_imp.tscn",
	&"pvz:digger": "res://assets/reanim/zombies/zombie_charred_digger/Zombie_charred_digger.tscn",
	&"pvz:zamboni": "res://assets/reanim/zombies/zombie_charred_zamboni/Zombie_charred_zamboni.tscn",
	&"pvz:catapult": "res://assets/reanim/zombies/zombie_charred_catapult/Zombie_charred_catapult.tscn",
	&"pvz:gargantuar": "res://assets/reanim/zombies/zombie_charred_gargantuar/Zombie_charred_gargantuar.tscn",
	&"pvz:redeye_gargantuar": "res://assets/reanim/zombies/zombie_charred_gargantuar/Zombie_charred_gargantuar.tscn",
}
## 炭黑尸体的基准落点（原版 `mPosX + 22, mPosY - 10`）与按类型的修正
const CHARRED_OFFSET := Vector2(22.0, -10.0)
const CHARRED_OFFSETS := {
	&"pvz:imp": Vector2(-6.0, 0.0),
	&"pvz:zamboni": Vector2(61.0, -16.0),
	&"pvz:catapult": Vector2(-36.0, -20.0),
	&"pvz:gargantuar": Vector2(-15.0, -10.0),
	&"pvz:redeye_gargantuar": Vector2(-15.0, -10.0),
}
## R2GA 场景里「整条 reanim 时间轴」的内联动画名（碎落 / 眨眼都在里面）
const CHARRED_ANIMATION := &"ALL_ANIMS"
## 炭黑尸体播完后的停留 / 淡出秒数：原版不主动淡出，这里避免残渣一直堆在草坪上
const CHARRED_HOLD_SECONDS := 1.2
const CHARRED_FADE_SECONDS := 0.5

## 原版 `ZOMBIE_MINDCONTROLLED_COLOR`（128,64,192）：被迷糊菇策反后的紫色
const MIND_CONTROL_TINT := Color(1.0, 0.62, 1.0)
## 被策反后的走速（原版 `StartMindControlled()` 的 `mVelX = 0.17`）
const MIND_CONTROL_SPEED := 0.17
## 策反僵尸走出棋盘右沿的余量（原版 `CheckForBoardEdge()`：`mPosX > BOARD_WIDTH + 40`）
const MIND_CONTROL_EXIT_X := 840.0
## 被吹走的速度（原版每 tick +10 px）与出界线（`mX > 850`）
const BLOWN_SPEED := 1000.0
const BLOWN_EXIT_X := 850.0

## 黄油定身时长（原版 `ApplyButter()` → `mButteredCounter = 400`）
const BUTTER_SECONDS := 4.0
## 黄油贴在头上的图（原版 `IMAGE_REANIM_CORNPULT_BUTTER_SPLAT`）
const BUTTER_TEXTURE := "res://pak/reanim/Cornpult_butter_splat.png"
## 黄油落头那一下（原版 `FOLEY_BUTTER`）
const BUTTER_FOLEY := "res://pak/sounds/butter.ogg"
## 黄油贴图相对头轨的偏移（原版按头部矩阵画，这里折成一个固定偏移）
const BUTTER_OFFSET := Vector2(6.0, -10.0)
## 大蒜的「恶心」三拍：0.7 秒停下 / 1.7 秒换行 / 2.7 秒清掉（原版 70 / 170 / 270 tick）
const GARLIC_STOP_SECONDS := 0.7
const GARLIC_SWITCH_SECONDS := 1.7
const GARLIC_TOTAL_SECONDS := 2.7
## 大蒜恶心音效（原版 `FOLEY_YUCK`）
const YUCK_FOLEY := "res://pak/sounds/yuck.ogg"

## 僵尸的当前行为状态（动画与互斥口径；位移 / 啃食由组件推进）
enum State {
	WALK,
	EAT,
	VAULT,
	MOWERED,
	DIE,
	## 定格（读报看傻 / 舞王指天召唤 / 伴舞从地里升起）：不走、不啃，等组件放行
	STUN,
	## 从墓碑里往上爬（原版 `PHASE_RISING_FROM_GRAVE`）：不走、不啃，画面整体按高度抬起
	RISE,
}

## 动画状态名（`Entity.anim_state` 的键）：与行为 `State` 同名，但维度不同 ——
## 这里只决定「画面播哪一段」，行为状态仍归上面的 `state`（红线 6）
const ANIM_WALK := &"walk"
const ANIM_EAT := &"eat"
const ANIM_VAULT := &"vault"
const ANIM_DIE := &"die"
## 原版 `PlayDeathAnim()` 的另两支倒地：`death2`（命中 51~99 且有大段动画）、
## `superlongdeath`（命中 99、已通关过冒险或关卡 > 5、没被冻、场上活僵尸 ≤ 5）
const ANIM_DIE_2 := &"die2"
const ANIM_DIE_LONG := &"die_long"
## 超长倒地的固定帧率（原版 `aDeathAnimRate = 14.0f`）
const SUPERLONG_DEATH_RATE := 14.0
## 「场上活僵尸 ≤ 5」的门槛（原版 `CountZombiesOnScreen() <= 5`）
const SUPERLONG_DEATH_MAX_ZOMBIES := 5
## 读报：看傻（once-and-hold）与暴走后的两套动作
const ANIM_GASP := &"gasp"
## 潜水僵尸上浮啃食（`uptoeat` 播完接 `eat`，见 `play_eat()`）
const ANIM_SURFACE := &"surface"
## 潜水僵尸跳水（`jumpinpool`，播一次停住；跳完由 `ZombiePoolComponent` 接泳姿）
const ANIM_JUMP_IN := &"jumpinpool"
## 海豚骑士：骑在海豚上（`ride` 循环）、海豚跃过一株（`dolphinjump` 播一次停住）
const ANIM_RIDE := &"ride"
const ANIM_DOLPHIN_JUMP := &"dolphinjump"
## 在水里淹死：普通系播 `waterdeath`（只往下沉，不做倒地那一套）
const ANIM_DIE_WATER := &"die_water"
## 舞王 / 伴舞：太空步入场、指天定格、举手循环
const ANIM_MOONWALK := &"moonwalk"
const ANIM_POINT := &"point"
const ANIM_ARMRAISE := &"armraise"
## 迷雾世界：小丑爆炸 / 气球炸开（`pop`）、矿工挖掘 / 钻出 / 落地 / 眩晕、跳跳高跷
const ANIM_POP := &"pop"
const ANIM_DIG := &"dig"
const ANIM_DRILL := &"drill"
const ANIM_LANDING := &"landing"
const ANIM_DIZZY := &"dizzy"
const ANIM_POGO := &"pogo"
## 蹦极：空降 / 落地待机 / 抓植物 / 升空（原版 `anim_drop` / `anim_idle` /
## `anim_grab` / `anim_raise`；没有 walk / idle / death，进场先播 `drop`）
const ANIM_BUNGEE_DROP := &"bungee_drop"
const ANIM_BUNGEE_IDLE := &"bungee_idle"
const ANIM_BUNGEE_GRAB := &"bungee_grab"
const ANIM_BUNGEE_RAISE := &"bungee_raise"
## 梯子僵尸架梯（原版 `anim_placeladder`，24fps、播一次停住）
const ANIM_LADDER_PLACE := &"ladder_place"
## 投石车：发射（shoot 播一次停住，24fps）与装填待机（idle 循环，12fps）
const ANIM_CATAPULT_SHOOT := &"catapult_shoot"
const ANIM_CATAPULT_IDLE := &"catapult_idle"
## 巨人 / 红眼：砸击（smash 播一次停住，16fps）与投掷（throw 播一次停住，24fps）
const ANIM_GARG_SMASH := &"garg_smash"
const ANIM_GARG_THROW := &"garg_throw"
## 小鬼：被扔出（thrown 播一次停住，18fps）与落地（land 播一次停住，24fps）
const ANIM_IMP_THROWN := &"imp_thrown"
const ANIM_IMP_LAND := &"imp_land"

## 本只在注册表里的定义（`setup()` 成功后才有）
var definition: ZombieDef = null
## 这只出自第几波（原版 `mFromWave`；1 起，0 = 非波次生成 / 未知）
##
## 原版拿它算「本波还剩多少血」（`Board::TotalZombiesHealthInWave()`），
## 波次提前发波的判据读这个数（见 `BattleFlow._apply_wave_skip()`）。
var from_wave: int = 0
## 当前行为状态
var state: State = State.WALK
## 行走组件（速度 / 进屋）
var walk: ZombieWalkComponent = null
## 啃食组件（找目标 / 咬 / 切动画）
var eat: ZombieEatComponent = null
## 撑杆跳组件（只有 `pvz:pole_vaulter` 会建）
var vault: ZombieVaultComponent = null
## 受击闪白 / 护甲回弹组件（三层计时器，状态只存组件里）
var hit_flash: ZombieHitFlashComponent = null
## 临界值组件（本体血量 < 1/3 掉头后的残血流失；阈值 / 进入状态只存组件里）
var critical: ZombieCriticalValueComponent = null
## 读报僵尸的报纸行为（只有 `pvz:newspaper` 会建）
var newspaper: ZombieNewspaperComponent = null
## 舞王 / 伴舞的循环（按类型建各自的组件）
var dancer: ZombieDancerComponent = null
var backup_dancer: ZombieBackupDancerComponent = null
## 泳池进出（原版 `CheckForPool()`）：挂鸭子圈 / 潜水僵尸入水，只有水道行会动
var pool: ZombiePoolComponent = null

## 冰车：碾植物 + 铺冰道（原版 `UpdateZamboni()` / `CheckSquish(ATTACKTYPE_DRIVE_OVER)`）
var zamboni: ZombieZamboniComponent = null
## 雪橇车：只在冰道上滑，滑完起跳下车（原版 `UpdateZombieBobsled()`）
var bobsled: ZombieBobsledComponent = null
## 海豚骑士：草地 / 入水 / 骑海豚 / 跃一株 / 水里走（原版 `UpdateZombieDolphinRider()`）
var dolphin: ZombieDolphinComponent = null

## 迷雾世界五种（按类型建各自的组件，见 `components/zombie_*_component.gd`）
var jackbox: ZombieJackboxComponent = null
var balloon: ZombieBalloonComponent = null
var digger: ZombieDiggerComponent = null
var pogo: ZombiePogoComponent = null
var yeti: ZombieYetiComponent = null
## 蹦极（屋顶）：选一格空降 → 抓走最上面的植物 → 升空消失
var bungee: ZombieBungeeComponent = null
## 屋顶三种：投石车（扔篮球）/ 巨人（砸击 + 投小鬼）/ 小鬼（抛物线落地）
var catapult: ZombieCatapultComponent = null
var gargantuar: ZombieGargantuarComponent = null
var imp: ZombieImpComponent = null
## 梯子僵尸：扛梯子找坚果 / 高坚果 / 南瓜头架梯（只有 `pvz:ladder` 会建）
var ladder: ZombieLadderComponent = null
## 爬梯：任何地面僵尸遇到已架好的梯子都从上面翻过去（全类型都挂）
var climb: ZombieClimbComponent = null
## 僵王博士（原版 `Zombie::UpdateBoss()`；只有 `pvz:boss` 会建）
var boss: ZombieBossComponent = null
## 植物僵尸的植物头（原版 `mSpecialHeadReanim`；迷你游戏 15 / 31 的六种头）
var zombotany: ZombieZombotanyComponent = null

## 是否处于「空中形态」（气球：受击框抬高 30 px、只吃 DAMAGES_FLYING）
var _airborne := false
## 是否倒着走（矿工出土 / 雪人逃跑：镜像身体、朝右走、攻击框镜像）
var _walking_backwards := false
## 梯子已经架出去（原版 `DetachShield()`）：之后不再播扛梯动作，改回普通 walk / eat
var _ladder_detached := false
## 被三叶草吹走（原版 `mBlowingAway`）：每 tick 往右 10 px，出 850 就死
var _blowing_away := false

## 定点召唤服务（由 `BattleManager` 注入；舞王召唤伴舞用，业务组件不反向引用战斗管理器）
var summon_service: Callable = Callable()
## 我是僵尸：这一只属于解谜关（咬植物掉阳光、到左沿不判负、只吃脑子）
var is_izombie_mode := false
## 我是僵尸：本行的脑子（由 `BattleManager` 在出生时接上；吃完 / 被换轮清掉后失效）
var brain_target: IzombieBrain = null
## 我是僵尸：向日葵掉阳光的出口（`BattleManager.drop_izombie_plant_sun`）
var plant_sun_drop_service: Callable = Callable()
## 蹦极的两个口子（同样由 `BattleManager` 注入）：选目标格 / 抓走一格最上面的植物
var bungee_target_service: Callable = Callable()
var bungee_steal_service: Callable = Callable()
## 梯子的两个口子：某格有没有梯子 / 在某格架一把梯子
var ladder_service: Callable = Callable()
var ladder_add_service: Callable = Callable()
## 投石车的两个口子：选目标植物 / 打一发篮球（篮球实体归子弹层）
var catapult_target_service: Callable = Callable()
var catapult_fire_service: Callable = Callable()
## 本关是不是屋顶（原版 `StageHasRoof()`）：巨人投小鬼的距离要按屋顶缩 180 px
var stage_has_roof := false
## 掉战利品的口子（`BattleManager` 注入 → 战斗界面真正生成金币）：掉头那一帧就该掉，
## 不等倒地（原版 `DropHead()` 里 `DropLoot()`）
var loot_service: Callable = Callable()
## 这次生命有没有掉过战利品（原版 `mDroppedLoot`）：掉头 / 魅惑 / 死亡三条路只掉一次
var _loot_dropped := false
## 下一次低吼的倒计时（原版 `mGroanCounter`，5~15 秒）
var _groan_left := -1.0
## 被迷糊菇策反（原版 `mMindControlled`）：阵营改成植物、朝右走、啃僵尸
var mind_controlled := false

## 头盔 / 护盾的血量与上限（原版 `mHelmHealth` / `mShieldHealth`；0 = 已经掉了或本来没有）
var helmet_health := 0
var helmet_max_health := 0
var shield_health := 0
var shield_max_health := 0

## 冰冻剩余秒数（原版 `mChilledCounter`；> 0 时走路 / 啃食 / 动画都砍半）
var _chill_left := 0.0
## 僵王残血闪灰的相位计时（见 `_advance_boss_flash()`）
var _boss_flash_time := 0.0
## 黄油定身剩余秒数（原版 `mButteredCounter`；> 0 时完全不动、动画也停）
var _butter_left := 0.0
## 黄油抄底：定身是它开的，结束时才由它放行
var _butter_hold := false
## 黄油贴图（挂在头轨上的 `Cornpult_butter_splat`）
var _butter_sprite: Sprite2D = null
## 大蒜恶心：剩余秒数 / 已经停手 / 已经换行
var _yuck_left := 0.0
var _yuck_stopped := false
var _yuck_switched := false
## 从墓碑升起的剩余秒数（原版 `PHASE_RISING_FROM_GRAVE` 的 `mPhaseCounter`）
var _rise_left := 0.0
## 从墓碑升起的总时长（算高度曲线用）
var _rise_total := 0.0
## 出土时画面下沉量（原版 `mAltitude` 的负值，即 `GetDrawPos().mBodyY`）：碰撞框跟着走
var _body_offset_y := 0.0
## 冰封剩余秒数（原版 `mIceTrapCounter`）：大于 0 时完全不动
var _freeze_left := 0.0

## 整只缩小倍率（原版 `mScaleZombie`）：1.0 = 原尺寸；小小大僵尸 = 0.5
##
## 只影响画面 / 血量 / 走路节奏，**不改碰撞框**（原版 `GetZombieRect()` 也不乘它），
## 所以子弹照样打得中、撑杆跳的宽框也不用另算。用 `set_body_scale()` 设。
var body_scale := 1.0
## 缩小时画面的额外偏移（原版 `GetDrawPos()`：橄榄球 `anOffsetY += 20 - 20 * s`）
var _scale_offset := Vector2.ZERO

## 是否已经进屋（信号只发一次）
var _house_reached := false
## 是否还留着胳膊 / 头（原版 `mHasArm` / `mHasHead`；掉过就不再掉）
var _has_arm := true
var _has_head := true
## 撑杆跳是否已跳过一次（原版 `PHASE_POLEVAULTER_POST_VAULT`）
var _vaulted := false
## 舞蹈 / 召唤定格时禁止行走组件推进（行为状态仍是 WALK，但这一拍不动）
var _motion_hold := false
## 读报僵尸：报纸已破、进入暴走（原版 `PHASE_NEWSPAPER_MAD`）
var _newspaper_mad := false
## 行走时读哪一支 `_ground`：太空步 / 舞蹈走步会临时覆盖（默认 `walk`）
var _walk_role_override := &""
## 暂时不许啃：雪橇车滑行段（原版 `CheckIfPreyCaught()` 只认 `PHASE_ZOMBIE_NORMAL`）
var _eat_blocked := false
## 是否已进入水道水面（原版 `mInPool`）：鸭子圈 / 水面波纹只在进水后显示，
## 潜水僵尸进水后改播 `swim`。进出判定在 `ZombiePoolComponent`
var _in_pool := false
## 潜水僵尸当前是不是「泳姿」（原版 `mInPool` 且不在出水那一段）：
## 出水 / 呆在岸上时仍是 `_in_pool`，但走路要换回 `walk`
var _swimming := false
## 是否已被推车碾到（状态单独存一份，避免同一帧多次 `mow_down()`）
var _mowed := false
## 是否已被缠绕水草抓住 / 正在被拖下水（原版 `HEIGHT_DRAGGED_UNDER`）
var _dragged_under := false
## 是否已经被烧过（原版 `mZombieBurnt`：同一只只烧一次，活下来的也不再变炭黑）
var _burned := false
## 倒地动画播完后的尸体淡出（原版 `mZombieFade`）：剩余 tick 数
var _death_fade_left := 0.0
## 淡出是否已经开始（`_dispose()` 只放行一次由 `Entity` 保证，这里只管别重复开）
var _death_fade_started := false
var _mow_elapsed := 0.0
var _mow_start_pos := Vector2.ZERO
var _mow_start_scale := Vector2.ONE
## 走路动作的 `_ground` 轨道数据缓存（角色 → `{distance, frames}`；空字典 = 没有这条轨道）
var _ground_metrics_cache: Dictionary = {}


## 装配：`ZombieDef` → 身份 / 血量（`ZombieDef.body_health`，不含头盔护盾）+ 动画
func setup(def: ZombieDef) -> bool:
	if def == null:
		Log.error("Zombie：僵尸定义为空，无法装配实体")
		return false
	if def.id == &"":
		Log.error("Zombie：僵尸定义缺 id（%s），装配被拒绝" % def.display_name)
		return false
	definition = def
	## 护盾 / 头盔是本体之外的两条血条（原版 `TakeDamage()` 的扣除顺序：盾 → 盔 → 本体）
	shield_health = def.shield_health
	shield_max_health = def.shield_health
	helmet_health = def.helmet_health
	helmet_max_health = def.helmet_health
	var ok := _setup_entity(def.id, def.display_name, def.body_health)
	if ok:
		set_faction(Entity.Faction.ZOMBIE)
		_setup_behavior()
		_apply_head_override(false)
		_groan_left = randf_range(GROAN_SECONDS_MIN, GROAN_SECONDS_MAX)
	return ok


## 改本体血量上限并回满（原版「只有 I, Zombie 把小鬼改成 70」一类的出生覆写）
##
## 必须在 `setup()` 之后、入树之前调；`set_body_scale()` 之后再调会被缩放覆盖。
func override_body_health(value: int) -> void:
	if health == null or value <= 0:
		return
	health.setup(value)


## 头部换图（原版 `SetImageOverride("anim_head1", ...)`）：红眼巨人借普通巨人 reanim，
## 只有头是红眼的；掉头后换成带伤口的 `..._HEAD2_REDEYE`
func _apply_head_override(damaged: bool) -> void:
	if definition == null:
		return
	var path := definition.head_override_damaged if damaged else definition.head_override
	if path == "":
		return
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator == null:
		return
	zombie_animator.set_texture_override(&"anim_head1", AssetRegistry.get_texture(path))


## 整只缩小（原版 `ZombieInitialize()` 的 `mScaleZombie = 0.5f` 一条龙）
##
##   · 画面：reanim 绕脚底 `(30,120)` 缩到 `s`（原版 `GetDrawPos()` 的 `30 - 30s` / `120 - 120s`），
##     橄榄球僵尸再让 `20 - 20s`；影子缩到 `s`、左让 `20 - 20s`；
##   · 血量：本体 / 头盔 / 护盾一起乘 `s*s`（原版三处 `/= 4`，正好是 `s = 0.5`）；
##   · 走路：位移按 `s` 缩、动画帧率按 `1/s` 放（`UpdateZombieWalking()` / `UpdateAnimSpeed()`），
##     世界速度不变、小腿倒得更快 —— 行走组件读 [member body_scale]。
##
## 必须在 `setup()` 之后、入树之前调；碰撞框 / 啃食框照原版**不缩**。
func set_body_scale(value: float) -> void:
	if value <= 0.0 or is_equal_approx(value, body_scale):
		return
	body_scale = value
	var factor := value * value
	if health != null and definition != null:
		health.setup(maxi(floori(float(definition.body_health) * factor), 1))
	if helmet_max_health > 0:
		helmet_max_health = maxi(floori(float(helmet_max_health) * factor), 1)
		helmet_health = helmet_max_health
	if shield_max_health > 0:
		shield_max_health = maxi(floori(float(shield_max_health) * factor), 1)
		shield_health = shield_max_health
	if animator != null:
		animator.set_draw_scale(value)
	## 原版 `GetDrawPos()`：橄榄球的大头小身要往上收一点，脚才踩在原位
	_scale_offset = Vector2.ZERO
	if definition != null and definition.id == &"pvz:football":
		_scale_offset.y = 20.0 * (1.0 - value)
	_apply_rise_offset(_body_offset_y)
	var profile := _shadow_profile()
	if shadow != null and profile != null:
		shadow.set_scale_factor(profile.scale_factor * value)
		shadow.set_shadow_offset(profile.offset + Vector2(20.0 * value - 20.0, 0.0))


## 当前缩放倍率（行走组件算位移 / 动画帧率用）
func get_body_scale() -> float:
	return body_scale


## 建行为组件（行走 / 啃食）：只创建、不入树由 `setup()` 的 `add_child()` 完成
##
## 状态仍只存本类（`state`）：组件负责推进与判定，动画切换走 `play_walk()` / `play_eat()`，
## 免得「宿主一套状态 + 组件一套状态」（红线 6）。
func _setup_behavior() -> void:
	walk = ZombieWalkComponent.new()
	walk.name = "WalkComponent"
	add_child(walk)
	walk.setup(self, definition)

	eat = ZombieEatComponent.new()
	eat.name = "EatComponent"
	add_child(eat)
	eat.setup(self)

	if definition.is_pole_vaulter():
		vault = ZombieVaultComponent.new()
		vault.name = "VaultComponent"
		add_child(vault)
		vault.setup(self)

	if definition.shield_kind == &"newspaper":
		newspaper = ZombieNewspaperComponent.new()
		newspaper.name = "NewspaperComponent"
		add_child(newspaper)
		newspaper.setup(self)

	if definition.is_dancer():
		dancer = ZombieDancerComponent.new()
		dancer.name = "DancerComponent"
		add_child(dancer)
		dancer.setup(self)
	elif definition.is_backup_dancer():
		backup_dancer = ZombieBackupDancerComponent.new()
		backup_dancer.name = "BackupDancerComponent"
		add_child(backup_dancer)
		backup_dancer.setup(self)

	## 泳池进出：每只都挂，组件自己判「本场是不是泳池 / 这一行是不是水道」后直接退场，
	## 这样前院 / 屋顶关没有额外分支，模组换地图也不用再改这里
	pool = ZombiePoolComponent.new()
	pool.name = "PoolComponent"
	add_child(pool)
	pool.setup(self)

	if definition.is_zamboni():
		zamboni = ZombieZamboniComponent.new()
		zamboni.name = "ZamboniComponent"
		add_child(zamboni)
		zamboni.setup(self)

	if definition.is_bobsled():
		bobsled = ZombieBobsledComponent.new()
		bobsled.name = "BobsledComponent"
		add_child(bobsled)
		bobsled.setup(self)

	if definition.is_dolphin_rider():
		dolphin = ZombieDolphinComponent.new()
		dolphin.name = "DolphinComponent"
		add_child(dolphin)
		dolphin.setup(self)

	if definition.is_jackbox():
		jackbox = ZombieJackboxComponent.new()
		jackbox.name = "JackboxComponent"
		add_child(jackbox)
		jackbox.setup(self)

	if definition.is_balloon():
		balloon = ZombieBalloonComponent.new()
		balloon.name = "BalloonComponent"
		add_child(balloon)
		balloon.setup(self)

	if definition.is_digger():
		digger = ZombieDiggerComponent.new()
		digger.name = "DiggerComponent"
		add_child(digger)
		digger.setup(self)

	if definition.is_pogo():
		pogo = ZombiePogoComponent.new()
		pogo.name = "PogoComponent"
		add_child(pogo)
		pogo.setup(self)

	if definition.is_yeti():
		yeti = ZombieYetiComponent.new()
		yeti.name = "YetiComponent"
		add_child(yeti)
		yeti.setup(self)

	if definition.is_bungee():
		bungee = ZombieBungeeComponent.new()
		bungee.name = "BungeeComponent"
		add_child(bungee)
		bungee.setup(self)

	## 爬梯全类型都挂：场上只要有梯子，地面僵尸走到那一格就不啃、改从梯子上翻过去
	climb = ZombieClimbComponent.new()
	climb.name = "ClimbComponent"
	add_child(climb)
	climb.setup(self)

	## 梯子僵尸自己扛梯 / 架梯（只有这一种建；普通僵尸只走上面的爬梯）
	if definition.is_ladder():
		ladder = ZombieLadderComponent.new()
		ladder.name = "LadderComponent"
		add_child(ladder)
		ladder.setup(self)

	## 屋顶三种：投石车 / 巨人 / 小鬼
	if definition.is_catapult():
		## 投石车不啃植物（原版 `CanTargetPlant()` 只认砸 / 吃两类），固定关掉啃食
		set_eat_blocked(true)
		catapult = ZombieCatapultComponent.new()
		catapult.name = "CatapultComponent"
		add_child(catapult)
		catapult.setup(self)

	if definition.is_gargantuar():
		## 巨人不啃任何植物，只砸（原版 `CanTargetPlant()`）：把啃食固定关掉
		set_eat_blocked(true)
		gargantuar = ZombieGargantuarComponent.new()
		gargantuar.name = "GargantuarComponent"
		add_child(gargantuar)
		gargantuar.setup(self)

	if definition.is_imp():
		imp = ZombieImpComponent.new()
		imp.name = "ImpComponent"
		add_child(imp)
		imp.setup(self)

	## 僵王：本体不走路不啃食，全部招式都在组件状态机里（见 `ZombieBossComponent`）
	if definition.is_boss():
		set_eat_blocked(true)
		boss = ZombieBossComponent.new()
		boss.name = "BossComponent"
		add_child(boss)
		boss.setup(self)

	## 植物僵尸：六种「头顶植物」按 `zombotany` 字段装配（原版 `mSpecialHeadReanim`）
	if definition.is_zombotany():
		zombotany = ZombieZombotanyComponent.new()
		zombotany.name = "ZombotanyComponent"
		add_child(zombotany)
		zombotany.setup(self, definition.zombotany_head)

	## 动画已经在 `_setup_entity()` 里挂好，这里只接计时器；它排在 Animator 之后，
	## 每帧由它的 `_process()` 在播放器推进完再写闪白 / 回弹参数
	hit_flash = ZombieHitFlashComponent.new()
	hit_flash.name = "HitFlashComponent"
	add_child(hit_flash)
	hit_flash.setup(self)

	## 临界值与掉头同一刻开始：组件只按血量判阈并推进残血流失，
	## 掉部件的贴图 / 粒子仍归 `_update_damage_states()`
	critical = ZombieCriticalValueComponent.new()
	critical.name = "CriticalValueComponent"
	add_child(critical)
	critical.setup(self)


## 登记僵尸动画状态：走 / 啃 / 跳 / 倒地（`Entity._setup_entity()` 调，此时播放器已就绪）
##
## 走路角色（撑杆跳 `run` → 落地 `walk`）与倍率（`_ground` 轨道 / 冰冻）都写 `Callable`：
## 状态机在每次真正切过去时现算。倒地是终态，播完停在末帧，不许普通切换盖掉。
func _setup_animation_states() -> void:
	if anim_state == null:
		return
	## 原版 `GetDrawPos()` 的按类型绘制偏移（撑杆跳 -6/-11）：只挪画面，不动逻辑坐标，
	## 影子是按 `mPos` 另算的，所以挪 Animator 这一个节点就够
	if animator != null:
		animator.position = ZombieDef.get_draw_offset(id) + _scale_offset
	anim_state.register(ANIM_WALK, Callable(self, "_state_walk_role"), true,
			Callable(self, "_walk_anim_speed"))
	anim_state.register(ANIM_EAT, Callable(self, "_state_eat_role"), true,
			Callable(self, "_eat_anim_speed"))
	anim_state.register(ANIM_VAULT, ZombieDef.ROLE_JUMP, false, JUMP_ANIM_SPEED)
	anim_state.register(ANIM_DIE, ZombieDef.ROLE_DIE, false,
			Callable(self, "_die_anim_speed"), &"", true)
	## 倒地另两支：只给真的转了这两段动画的僵尸登记（普通僵尸有，冰车 / 蹦极没有）
	if definition != null and definition.has_animation(ZombieDef.ROLE_DIE_2):
		anim_state.register(ANIM_DIE_2, ZombieDef.ROLE_DIE_2, false,
				Callable(self, "_die_anim_speed"), &"", true)
	if definition != null and definition.has_animation(ZombieDef.ROLE_DIE_LONG):
		anim_state.register(ANIM_DIE_LONG, ZombieDef.ROLE_DIE_LONG, false,
				SUPERLONG_DEATH_RATE / REANIM_FPS, &"", true)
	## 读报：看傻是「播一次停住」（原版 `REANIM_PLAY_ONCE_AND_HOLD`, rate 8）
	anim_state.register(ANIM_GASP, ZombieDef.ROLE_GASP, false, 8.0 / REANIM_FPS)
	## 舞王 / 伴舞：这三段 reanim 是 24fps 导出的（关键帧步长 1/24），
	## 按 `目标帧率 / 24` 播：太空步 24fps、指天 24fps、举手 18fps
	anim_state.register(ANIM_MOONWALK, ZombieDef.ROLE_MOONWALK, true, 24.0 / 24.0)
	anim_state.register(ANIM_POINT, ZombieDef.ROLE_POINT, false, 24.0 / 24.0)
	anim_state.register(ANIM_ARMRAISE, ZombieDef.ROLE_ARMRAISE, true, 18.0 / 24.0)
	## 潜水僵尸出水面啃食（原版 `PHASE_SNORKEL_UP_TO_EAT` 的 `anim_uptoeat`，rate 24）：
	## 播完在 `_on_animation_state_finished()` 里切 `eat`，所以这里不给 fallback
	if definition != null and definition.is_snorkel():
		anim_state.register(ANIM_SURFACE, ZombieDef.ROLE_SURFACE, false, SURFACE_ANIM_SPEED)
		## 跳水：原版 `PlayZombieReanim("anim_jumpinpool", PLAY_ONCE_AND_HOLD, 20, 16.0f)`
		anim_state.register(ANIM_JUMP_IN, ZombieDef.ROLE_JUMP_IN_POOL, false, 16.0 / REANIM_FPS)
		if not anim_state.state_finished.is_connected(_on_animation_state_finished):
			anim_state.state_finished.connect(_on_animation_state_finished)
	## 海豚骑士：入水跳水与潜水同一段 `jumpinpool`；骑海豚（`ride` 循环）与
	## 海豚跃一株（`dolphinjump` 播一次停住，落地由 `ZombieDolphinComponent` 接 `walk`）
	if definition != null and definition.is_dolphin_rider():
		anim_state.register(ANIM_JUMP_IN, ZombieDef.ROLE_JUMP_IN_POOL, false, 16.0 / REANIM_FPS)
		anim_state.register(ANIM_RIDE, ZombieDef.ROLE_RIDE, true,
				Callable(self, "_walk_anim_speed"))
		anim_state.register(ANIM_DOLPHIN_JUMP, ZombieDef.ROLE_DOLPHIN_JUMP, false, 10.0 / REANIM_FPS)
	## 迷雾世界五种：小丑 / 气球共用 `pop`；矿工四段；跳跳一段高跷
	if definition != null and definition.is_jackbox():
		anim_state.register(ANIM_POP, ZombieDef.ROLE_POP, false, 28.0 / REANIM_FPS)
	if definition != null and definition.is_balloon():
		anim_state.register(ANIM_POP, ZombieDef.ROLE_POP, false, 24.0 / REANIM_FPS)
	if definition != null and definition.is_digger():
		anim_state.register(ANIM_DIG, ZombieDef.ROLE_DIG, true, 1.0)
		anim_state.register(ANIM_DRILL, ZombieDef.ROLE_DRILL, true, 20.0 / REANIM_FPS)
		anim_state.register(ANIM_LANDING, ZombieDef.ROLE_LANDING, false, 1.0)
		anim_state.register(ANIM_DIZZY, ZombieDef.ROLE_DIZZY, true, 1.0)
	if definition != null and definition.is_pogo():
		anim_state.register(ANIM_POGO, ZombieDef.ROLE_POGO, true, 40.0 / REANIM_FPS)
	## 蹦极：drop 循环（原版出场就是 `StartWalkAnim` → 退 `drop`）、落地 idle @24、
	## 抓 / 升空各播一次停住（grab @24、raise @36）
	if definition != null and definition.is_bungee():
		anim_state.register(ANIM_BUNGEE_DROP, &"drop", true, 1.0)
		anim_state.register(ANIM_BUNGEE_IDLE, &"idle", true, 24.0 / REANIM_FPS)
		anim_state.register(ANIM_BUNGEE_GRAB, &"grab", false, 24.0 / REANIM_FPS)
		anim_state.register(ANIM_BUNGEE_RAISE, &"raise", false, 36.0 / REANIM_FPS)
	## 梯子僵尸架梯：`placeladder` 播一次停住，24fps（原版 `ApplyAnimRate(24.0)`）
	if definition != null and definition.is_ladder():
		anim_state.register(ANIM_LADDER_PLACE, ZombieDef.ROLE_LADDER_PLACE, false,
				24.0 / REANIM_FPS)
	## 投石车：shoot 24fps 播一次停住、idle 12fps 循环（原版 `ZombieInitialize()` 的覆盖值）
	if definition != null and definition.is_catapult():
		anim_state.register(ANIM_CATAPULT_SHOOT, ZombieDef.ROLE_CATAPULT_SHOOT, false,
				24.0 / REANIM_FPS)
		anim_state.register(ANIM_CATAPULT_IDLE, ZombieDef.ROLE_CATAPULT_IDLE, true,
				12.0 / REANIM_FPS)
	## 巨人 / 红眼：smash 16fps、throw 24fps，都是播一次停住（原版混 20 tick）
	if definition != null and definition.is_gargantuar():
		anim_state.register(ANIM_GARG_SMASH, ZombieDef.ROLE_GARG_SMASH, false,
				16.0 / REANIM_FPS)
		anim_state.register(ANIM_GARG_THROW, ZombieDef.ROLE_GARG_THROW, false,
				24.0 / REANIM_FPS)
	## 小鬼：thrown 18fps、land 24fps（都是原版 PLAY_ONCE_AND_HOLD）
	if definition != null and definition.is_imp():
		anim_state.register(ANIM_IMP_THROWN, ZombieDef.ROLE_IMP_THROWN, false,
				18.0 / REANIM_FPS)
		anim_state.register(ANIM_IMP_LAND, ZombieDef.ROLE_IMP_LAND, false,
				24.0 / REANIM_FPS)
	## 水里淹死：普通系播 `waterdeath`（潜水僵尸原版不播，仍是 `death`）
	if definition != null and not definition.is_snorkel() \
			and definition.has_animation(ZombieDef.ROLE_WATER_DEATH):
		anim_state.register(ANIM_DIE_WATER, ZombieDef.ROLE_WATER_DEATH, false,
				Callable(self, "_die_anim_speed"), &"", true)


## 状态机要的走路角色（撑杆跳过之前 `run`）
func _state_walk_role() -> StringName:
	return get_walk_role()


## 状态机要的啃食角色：读报暴走后用没有报纸的一支（原版 `anim_eat_nopaper`）；
## 梯子僵尸架梯前是扛着梯子的 `laddereat`，架出去后回到普通 `eat`
func _state_eat_role() -> StringName:
	if _newspaper_mad:
		return ZombieDef.ROLE_EAT_NOPAPER
	if definition != null and definition.is_ladder() and not _ladder_detached:
		return ZombieDef.ROLE_LADDER_EAT
	return ZombieDef.ROLE_EAT


## 僵尸播放器：`ZombieAnimator`（角色别名走 `ZombieDef` + 部件遮罩 + 手动推进）
func _create_animator() -> ReanimAnimator:
	var zombie_animator := ZombieAnimator.new()
	if not zombie_animator.setup(definition):
		zombie_animator.free()
		return null
	return zombie_animator


## 影子参数：原版 `Zombie::DrawShadow()` / `HasShadow()` 的偏移、缩放与无影子类型，
## 见 `ShadowProfile`；冰车 / 投石车 / 僵王本来就没有影子。
func _shadow_profile() -> ShadowProfile:
	return ShadowProfile.for_zombie(id)


## 僵尸原画朝左：`facing = -1` 时不镜像，掉头朝右才翻
func _native_facing() -> int:
	return -1


## 同一行内僵尸压在植物(10)之上、小推车(40)之下（Dream：`row * 50 + 30`）
func _z_index_offset() -> int:
	return 30


func _ready() -> void:
	super()
	set_facing(-1)
	if definition != null:
		## 僵王没有 walk 段：由行为组件直接播入场，不先播走路（原版 `BossSpawn()`）
		if boss == null:
			play_walk()
		else:
			boss.begin()
		_install_flag_pole()
		if dancer != null:
			dancer.begin()
		_start_special_components()


## 特殊品种进场：默认已经播了走路，这里接管各自的初始姿态（气球飘 / 矿工入地 / 跳跳踩高跷）
func _start_special_components() -> void:
	if jackbox != null:
		jackbox.start()
	if balloon != null:
		balloon.start()
	if digger != null:
		digger.start()
	if pogo != null:
		pogo.start()
	if bungee != null:
		bungee.start()
	## 植物头必须在 `play_walk()` 之后挂：`attach_to_track` 要拿走路首帧的头部姿势当基准
	if zombotany != null:
		zombotany.start()


## 旗帜僵尸：把旗杆场景挂到 `Zombie_flaghand` 上（原版 `AttachReanim`，偏移 0,0）
##
## 细节都在 `ZombieAnimator.install_flag_pole()`：旗杆的两张图全靠 `AnimLib` 上贴图 + 摆位置，
## 不播那条动画就只剩旗手一只「空握」的悬空手。必须在 `play_walk()` 之后挂，基准姿势才取对。
func _install_flag_pole() -> void:
	if not definition.has_flag_pole() or animator == null:
		return
	(animator as ZombieAnimator).install_flag_pole()


## 冰冻 / 冰封只做计时：速度 / 动画倍率由各组件与 `_walk_anim_speed()` / `_eat_anim_speed()` 现算
func _process(delta: float) -> void:
	if state == State.MOWERED:
		_advance_mowed(delta)
		return
	if state == State.DIE:
		_advance_death_fade(delta)
		return
	_advance_groan(delta)
	if boss != null:
		_advance_boss_flash(delta)
	if _blowing_away:
		_advance_blown(delta)
	if state == State.RISE:
		_advance_rise(delta)
		return
	if _yuck_left > 0.0:
		_advance_yuck(delta)
	if _butter_left > 0.0:
		_advance_butter(delta)
	if _freeze_left > 0.0:
		_freeze_left = maxf(_freeze_left - delta, 0.0)
		if _freeze_left <= 0.0:
			if animator != null:
				animator.set_frozen(false)
			_set_ice_tint(is_chilled())
			_refresh_anim_speed()
	if _chill_left <= 0.0:
		return
	_chill_left = maxf(_chill_left - delta, 0.0)
	if _chill_left <= 0.0:
		_set_ice_tint(is_frozen())
		if state != State.DIE:
			_refresh_anim_speed()


## 僵王残血闪灰（原版 `Zombie::Draw()` 的 `mBodyHealth < mBodyMaxHealth / BOSS_FLASH_HEALTH_FRACTION` 分支）：
## 每 40 帧（0.667 秒）灰度在 155~255 之间来回（`TodAnimateCurve(..., CURVE_BOUNCE)`）；
## 被冰冻 / 冰川菇时红绿压到 65~75，只剩蓝通道跟着涨落。
## 这一支压过普通的冰蓝染色（原版判定顺序就是这样），所以直接写 `set_body_tint()`。
func _advance_boss_flash(delta: float) -> void:
	if animator == null or not is_alive():
		return
	var maximum := maxi(get_max_health(), 1)
	if get_health() >= maximum / BOSS_FLASH_HEALTH_FRACTION:
		return
	_boss_flash_time = fmod(_boss_flash_time + delta, BOSS_FLASH_PERIOD)
	var phase := _boss_flash_time / BOSS_FLASH_PERIOD
	var bounce := 1.0 - absf(phase * 2.0 - 1.0)
	var gray := lerpf(155.0, 255.0, bounce) / 255.0
	if is_chilled() or is_frozen():
		var cold := lerpf(65.0, 75.0, bounce) / 255.0
		animator.set_body_tint(Color(cold, cold, gray))
	else:
		animator.set_body_tint(Color(gray, gray, gray))


## 被三叶草吹走：原版 `UpdateZombiePosition()` 的 `mBlowingAway` 分支（10 px/tick，>850 死亡掉钱）
func _advance_blown(delta: float) -> void:
	position.x += BLOWN_SPEED * delta
	if position.x > BLOWN_EXIT_X:
		die()


## 环境低吼：原版 `Zombie::UpdateGroan()` —— `mGroanCounter` 每 tick 减 1，
## 到期先 `mGroanCounter = RandRangeInt(500, 1500)`，再 `Rand(场上僵尸数) == 0` 才叫：
## 场上越多，同一只开口的概率越低（整体维持约每秒一次的密度）。
## 只有有头的、非僵王、僵尸还没「掉完颁奖」时才叫；巨人换 `FOLEY_LOW_GROAN`。
func _advance_groan(delta: float) -> void:
	if _groan_left < 0.0:
		_groan_left = randf_range(GROAN_SECONDS_MIN, GROAN_SECONDS_MAX)
	_groan_left -= delta
	if _groan_left > 0.0:
		return
	_groan_left = randf_range(GROAN_SECONDS_MIN, GROAN_SECONDS_MAX)
	if not is_alive() or not has_head() or is_boss() or _dragged_under:
		return
	var count := _count_zombies_on_screen() + 1
	if count <= 0 or randi() % count != 0:
		return
	var sounds := LOW_GROAN_SOUNDS if gargantuar != null else GROAN_SOUNDS
	SoundManager.play_foley(AssetRegistry.get_audio(sounds[randi() % sounds.size()]))


#region 动画 / 状态
## 行走（循环）：默认状态，出场就播；播放倍率按原版走路帧率换算
##
## 从吃 / 跳切回来时混 `TRANSITION_BLEND_SECONDS`（原版 `StartWalkAnim(20)`）：
## 啃食姿势到走路第 0 帧是一大跳，硬切会看到手脚一帧内平移十几像素。
## [param blend_seconds] 覆盖混合时长：撑杆跳落地原版传的是 0（`StartWalkAnim(0)`）。
func play_walk(blend_seconds: float = TRANSITION_BLEND_SECONDS) -> bool:
	if state == State.DIE:
		return false
	state = State.WALK
	_walk_role_override = &""
	return play_state(ANIM_WALK, false, false, AnimationStateMachine.NO_SPEED,
			blend_seconds)


## 换一支走路动作播（雪橇车滑行段播 `push`）：覆盖角色直到下一次 `play_walk()`
##
## `restart = true`：同一支 ANIM_WALK 已经在播时（出场默认就先播了 `walk`）也要按新角色重放
func play_walk_as(role: StringName, blend_seconds: float = TRANSITION_BLEND_SECONDS) -> bool:
	if state == State.DIE:
		return false
	state = State.WALK
	_walk_role_override = role
	return play_state(ANIM_WALK, false, true, AnimationStateMachine.NO_SPEED,
			blend_seconds)


## 现在走路该播哪个角色：撑杆跳过之前是 `run`（原版 `ZombieInitialize()` 的 `anim_run`），
## 落地后 `_vaulted = true`，改播不带杆的 `walk`
func get_walk_role() -> StringName:
	if _walk_role_override != &"":
		return _walk_role_override
	## 梯子僵尸架梯前扛着梯子走（`ladderwalk`）；架出去后梯子已从身上摘掉，改回 `walk`
	if definition != null and definition.is_ladder() and not _ladder_detached:
		return ZombieDef.ROLE_LADDER_WALK
	## 海豚骑士按相位换动作：草地 `walkdolphin`、骑海豚 `ride`、落水后 `walk`
	if dolphin != null:
		var dolphin_role := dolphin.get_walk_role()
		if dolphin_role != &"":
			return dolphin_role
	## 潜水僵尸在水里只露呼吸管（原版 `PHASE_SNORKEL_WALKING_IN_POOL` 播 `anim_swim`）
	if is_swimming():
		return ZombieDef.ROLE_SWIM
	if definition != null and definition.is_pole_vaulter() and not _vaulted:
		return ZombieDef.ROLE_RUN
	if _newspaper_mad:
		return ZombieDef.ROLE_WALK_NOPAPER
	return ZombieDef.ROLE_WALK


## 某个走路角色的 `_ground` 轨道数据：`{distance, frames}`，没有这条轨道时是空字典
##
## 原版 `Reanimation::GetTrackVelocity("_ground")` 与 `UpdateAnimSpeed()` 的 ground 分支
## 读的是同一条轨道：行走速度（`ZombieWalkComponent`）与走路动画帧率（`_walk_anim_speed()`）
## 必须用同一份数据，脚才踩得住草地。按角色缓存，动画资源是共享的、算一次就够。
func get_ground_metrics(role: StringName) -> Dictionary:
	if _ground_metrics_cache.has(role):
		return _ground_metrics_cache[role]
	var metrics: Dictionary = {}
	if animator != null and definition != null:
		metrics = animator.get_ground_metrics(definition.get_animation_name(role))
	_ground_metrics_cache[role] = metrics
	return metrics


## 啃食（循环）：啃植物时切过去；伤害结算由 `ZombieEatComponent` 每 4 tick 结一次
##
## 走路姿势 → 吃第 0 帧同样混 `TRANSITION_BLEND_SECONDS`（原版 `StartEating()` 的 20）。
## 潜水僵尸在水里要先上浮：先播一次 `uptoeat`（混 0.2 秒），播完由
## `_on_animation_state_finished()` 接 `eat`（原版 `PHASE_SNORKEL_UP_TO_EAT` → `EATING_IN_POOL`）。
func play_eat() -> bool:
	if state == State.DIE:
		return false
	var entering := state != State.EAT
	state = State.EAT
	if entering and is_swimming():
		if play_state(ANIM_SURFACE, false, false, AnimationStateMachine.NO_SPEED,
				TRANSITION_BLEND_SECONDS):
			return true
		## 没有 `uptoeat` 的品种（模组）直接出水啃：宁可少一段过渡也别站着不动
	return play_state(ANIM_EAT, false, false, AnimationStateMachine.NO_SPEED,
			TRANSITION_BLEND_SECONDS)


## 开始啃（已在啃或已死时忽略）
func start_eating() -> void:
	if state == State.WALK:
		play_eat()


## 暂时不许啃（雪橇车滑行段：原版 `mZombiePhase != PHASE_ZOMBIE_NORMAL` 时
## `CheckIfPreyCaught()` 直接返回，车没过完不会停下来吃）
func set_eat_blocked(value: bool) -> void:
	_eat_blocked = value
	if value and state == State.EAT:
		play_walk(0.0)


## 潜水僵尸跳水（原版 `PHASE_SNORKEL_INTO_POOL` 的 `anim_jumpinpool`，16fps、播一次停住）
##
## 返回这段动画按倍率算的秒数；没有这条动画（模组品种）返回 0，调用方直接接泳姿
func play_pool_jump() -> float:
	if state == State.DIE:
		return 0.0
	if not play_state(ANIM_JUMP_IN, false, false, AnimationStateMachine.NO_SPEED, 0.0):
		return 0.0
	if animator == null or definition == null:
		return 0.0
	var anim_name := definition.get_animation_name(ZombieDef.ROLE_JUMP_IN_POOL)
	var length := animator.get_animation_length(anim_name)
	return length / (16.0 / REANIM_FPS)


## 海豚骑士跃过一株（原版 `anim_dolphinjump`，`PLAY_ONCE_AND_HOLD`、10 fps）
##
## 返回动画按倍率算的秒数（0 = 没有这条动画）；落地由 `ZombieDolphinComponent` 接 `walk`
func play_dolphin_jump() -> float:
	if state == State.DIE:
		return 0.0
	if not play_state(ANIM_DOLPHIN_JUMP, false, false, AnimationStateMachine.NO_SPEED, 0.0):
		return 0.0
	if animator == null or definition == null:
		return 0.0
	var anim_name := definition.get_animation_name(ZombieDef.ROLE_DOLPHIN_JUMP)
	var length := animator.get_animation_length(anim_name)
	return length / (10.0 / REANIM_FPS)


#region 迷雾世界：小丑 / 气球 / 矿工 / 跳跳
## 小丑：匣子炸开前的那段 `anim_pop`（原版 `PlayZombieReanim("anim_pop", PLAY_ONCE_AND_HOLD, 20, 28.0f)`）
func play_jackbox_pop() -> bool:
	state = State.STUN
	set_motion_hold(true)
	return play_state(ANIM_POP, false, false, AnimationStateMachine.NO_SPEED,
			TRANSITION_BLEND_SECONDS)


## 气球：飞行段播 `idle`（原版 `PlayZombieReanim("anim_idle", LOOP, 0, mAnimRate)`）
func play_balloon_fly() -> bool:
	return play_walk_as(ZombieDef.ROLE_IDLE, 0.0)


## 气球被打爆的那一段 `anim_pop`（落地后由组件接回 `play_walk(0)`）
func play_balloon_pop() -> bool:
	return play_state(ANIM_POP, false, false, AnimationStateMachine.NO_SPEED, 0.0)


## 蹦极空降（`anim_drop` 循环）
func play_bungee_drop() -> bool:
	return play_state(ANIM_BUNGEE_DROP, false, false, AnimationStateMachine.NO_SPEED, 0.0)


## 蹦极落到地面待机（`anim_idle` 循环；原版还把它拨到 0.5 秒相位，这里从头播）
func play_bungee_idle() -> bool:
	return play_state(ANIM_BUNGEE_IDLE, false, false, AnimationStateMachine.NO_SPEED, 0.0)


## 蹦极抓植物（`anim_grab` 播一次停住）；返回这段按 24fps 算的秒数，0 = 没有该动作
func play_bungee_grab() -> float:
	play_state(ANIM_BUNGEE_GRAB, false, false, AnimationStateMachine.NO_SPEED,
			TRANSITION_BLEND_SECONDS)
	return _role_length_seconds(&"grab", 24.0)


## 蹦极升空（`anim_raise` 播一次停住）
func play_bungee_raise() -> bool:
	return play_state(ANIM_BUNGEE_RAISE, false, false, AnimationStateMachine.NO_SPEED, 0.0)


## 梯子僵尸架梯（`anim_placeladder` 播一次停住，24fps）：架梯期间站住不动
##
## 返回这段按 24fps 算的秒数；没有该动作返回 0（模组品种），调用方直接接爬梯
func play_ladder_place() -> float:
	if state == State.DIE:
		return 0.0
	set_motion_hold(true)
	if not play_state(ANIM_LADDER_PLACE, false, false, AnimationStateMachine.NO_SPEED,
			TRANSITION_BLEND_SECONDS):
		set_motion_hold(false)
		return 0.0
	return _role_length_seconds(ZombieDef.ROLE_LADDER_PLACE, 24.0)


## 投石车发射（`anim_shoot` 播一次停住，24fps）：返回这段按 24fps 算的秒数
func play_catapult_shoot() -> float:
	if state == State.DIE:
		return 0.0
	if not play_state(ANIM_CATAPULT_SHOOT, false, false, AnimationStateMachine.NO_SPEED,
			TRANSITION_BLEND_SECONDS):
		return 0.0
	return _role_length_seconds(ZombieDef.ROLE_CATAPULT_SHOOT, 24.0)


## 投石车装填（`anim_idle` 循环，12fps）
func play_catapult_idle() -> bool:
	return play_state(ANIM_CATAPULT_IDLE, false, false, AnimationStateMachine.NO_SPEED,
			TRANSITION_BLEND_SECONDS)


## 巨人砸击（`anim_smash` 播一次停住，16fps）：返回这段按 16fps 算的秒数
func play_gargantuar_smash() -> float:
	if state == State.DIE:
		return 0.0
	if not play_state(ANIM_GARG_SMASH, false, false, AnimationStateMachine.NO_SPEED,
			TRANSITION_BLEND_SECONDS):
		return 0.0
	return _role_length_seconds(ZombieDef.ROLE_GARG_SMASH, 16.0)


## 巨人投掷（`anim_throw` 播一次停住，24fps）：返回这段按 24fps 算的秒数
func play_gargantuar_throw() -> float:
	if state == State.DIE:
		return 0.0
	if not play_state(ANIM_GARG_THROW, false, false, AnimationStateMachine.NO_SPEED,
			TRANSITION_BLEND_SECONDS):
		return 0.0
	return _role_length_seconds(ZombieDef.ROLE_GARG_THROW, 24.0)


## 小鬼被扔出（`anim_thrown` 播一次停住，18fps）
func play_imp_thrown() -> bool:
	if state == State.DIE:
		return false
	return play_state(ANIM_IMP_THROWN, false, false, AnimationStateMachine.NO_SPEED, 0.0)


## 小鬼落地（`anim_land` 播一次停住，24fps）：返回这段按 24fps 算的秒数
func play_imp_land() -> float:
	if state == State.DIE:
		return 0.0
	if not play_state(ANIM_IMP_LAND, false, false, AnimationStateMachine.NO_SPEED, 0.0):
		return 0.0
	return _role_length_seconds(ZombieDef.ROLE_IMP_LAND, 24.0)


## 这一格有没有已经架好的梯子（走 `BattleManager` 注入的服务；没有服务 = 没有梯子）
func has_ladder_at(plant: Plant) -> bool:
	if plant == null or not ladder_service.is_valid():
		return false
	return bool(ladder_service.call(plant.lane, plant.col))


## 遇到梯子就翻过去（`ZombieClimbComponent.try_start()`）：成功返回 true，调用方别再咬
func try_climb_ladder(plant: Plant) -> bool:
	return climb != null and climb.try_start(plant)


## 正在爬梯（同帧连咬时提前收手）
func is_climbing() -> bool:
	return climb != null and climb.is_active()


## 把扛着的梯子架出去（原版 `DetachShield()`）：摘掉 500 梯盾、藏掉身上的梯子部件，
## 之后走路 / 啃食改回普通动作（原版 `mZombieHeight = HEIGHT_UP_LADDER`）
func detach_carried_ladder() -> void:
	_ladder_detached = true
	shield_health = 0
	shield_max_health = 0
	_hide_carried_ladder()
	play_walk(0.0)


## 藏掉扛梯部件（架梯 / 梯盾被打碎共用；梯子本身留在场上）
func _hide_carried_ladder() -> void:
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator != null:
		zombie_animator.add_hidden_prefixes(LADDER_VISUAL_PREFIXES)


## 矿工地下挖掘：`anim_dig` 循环
func play_digger_dig() -> bool:
	return play_state(ANIM_DIG, false, false, AnimationStateMachine.NO_SPEED, 0.0)


## 矿工钻出：`anim_drill` 循环
func play_digger_drill() -> bool:
	return play_state(ANIM_DRILL, false, false, AnimationStateMachine.NO_SPEED, 0.0)


## 矿工落地那一下：`anim_landing` 播一次停住
func play_digger_landing() -> bool:
	return play_state(ANIM_LANDING, false, false, AnimationStateMachine.NO_SPEED, 0.0)


## 矿工发呆：`anim_dizzy` 循环；返回一圈的秒数（组件按两圈起身，原版 `mLoopCount > 1`）
func play_digger_dizzy() -> float:
	state = State.STUN
	play_state(ANIM_DIZZY, false, false, AnimationStateMachine.NO_SPEED, 0.0)
	return _role_length_seconds(ZombieDef.ROLE_DIZZY, 12.0)


## 某个角色按给定 fps 播一遍要多少秒（没有动画时返回 0）
func _role_length_seconds(role: StringName, fps: float) -> float:
	if animator == null or definition == null:
		return 0.0
	var anim_name := definition.get_animation_name(role)
	if anim_name == &"":
		return 0.0
	return animator.get_animation_length(anim_name) * (REANIM_FPS / maxf(fps, 1.0))


## 矿工入地时把整只藏起来（原版挖掘段只画泥土粒子）
func set_animator_hidden(hidden: bool) -> void:
	if animator != null:
		animator.visible = not hidden


## 按脚底线裁剪画面（矿工出土时只露地面以上那截）
func set_ground_clip(extra: float) -> void:
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator == null:
		return
	zombie_animator.set_rise_clip(global_position.y + RISE_CLIP_BOTTOM - extra)


func clear_ground_clip() -> void:
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator != null:
		zombie_animator.clear_rise_clip()


## 空中形态（气球）：受击 / 啃食框换成 `air_*`，落地后回地面框
func set_airborne(value: bool) -> void:
	_airborne = value


func is_airborne() -> bool:
	return _airborne


## 倒着走（矿工出土 / 雪人逃跑）：镜像身体、朝右走，攻击框也跟着镜像
func set_walking_backwards(value: bool) -> void:
	if _walking_backwards == value:
		return
	_walking_backwards = value
	set_facing(1 if value else -1)


func is_walking_backwards() -> bool:
	return _walking_backwards or mind_controlled


## 直接消失、不掉战利品（原版 `DieNoLoot()`）：小丑炸完 / 雪人跑出右沿走这条
func disappear(cause: StringName) -> void:
	if not is_alive():
		return
	set_death_cause(cause)
	_dispose()


## 三叶草吹飞（原版 `Board::BlowAwayFliers()` 置 `mBlowingAway`）：整只往右 10 px/tick 飘走
func blow_away() -> void:
	if _blowing_away or not is_alive():
		return
	_blowing_away = true
	set_eat_blocked(true)
	if eat != null:
		eat.target = null
	if walk != null:
		walk.passive = true


func is_being_blown_away() -> bool:
	return _blowing_away
#endregion


#region 磁力菇：金属件剥离
## 身上还有可以吸走的金属件（铁桶 / 橄榄球头盔 / 铁网门；原版还有梯子 / 跳跳杆 / 镐，未移植）
func has_metal_item() -> bool:
	if not is_alive() or not has_head() or definition == null:
		return false
	if helmet_health > 0 and _is_metal_kind(definition.helmet_kind):
		return true
	return shield_health > 0 and definition.shield_kind == &"door"


## 被磁力菇吸走金属件：藏部件、清血量，返回给磁力菇演出用的
## `{kind, damage_index, position(global)}`（原版 `MagnetShroomAttactItem()`）
func strip_metal_item() -> Dictionary:
	if not has_metal_item():
		return {}
	var kind: StringName = &""
	var index := 0
	var track: StringName = &""
	if helmet_health > 0 and _is_metal_kind(definition.helmet_kind):
		kind = definition.helmet_kind
		index = _damage_index(helmet_health, helmet_max_health)
		track = StringName(GEAR_TRACKS.get(kind, &""))
		helmet_health = 0
		_strip_helm_visual(track)
	else:
		kind = &"door"
		index = _damage_index(shield_health, shield_max_health)
		track = &"Anim_screendoor"
		shield_health = 0
		_strip_shield_visual()
	var at := _gear_global_position(track)
	return {"kind": kind, "damage_index": index, "position": at}


## 金属类头盔：铁桶 / 橄榄球头盔 / 矿工安全帽（路障是塑料，不吸）
func _is_metal_kind(kind: StringName) -> bool:
	return kind == &"bucket" or kind == &"football" or kind == &"digger_hardhat"


## 静默摘头盔（不喷粒子）：藏 `Anim_bucket` / `Zombie_football_helmet`，露出头发
func _strip_helm_visual(track: StringName) -> void:
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator == null:
		return
	if track != &"":
		zombie_animator.remove_shown_prefix(track)
		var hidden: Array[StringName] = [track]
		zombie_animator.add_hidden_prefixes(hidden)
		zombie_animator.set_texture_override(track, null)
	zombie_animator.remove_hidden_prefix(&"Anim_hair")


## 静默摘铁网门（不喷粒子）：和 `_drop_shield()` 的 `door` 分支同一套显隐
func _strip_shield_visual() -> void:
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator == null:
		return
	zombie_animator.remove_shown_prefix(&"Anim_screendoor")
	zombie_animator.add_hidden_prefixes(DOOR_HIDDEN)
	for prefix: StringName in DOOR_NORMAL_ARMS:
		zombie_animator.remove_hidden_prefix(prefix)
	zombie_animator.set_texture_override(&"Anim_screendoor", null)


## 金属件当前的世界坐标（取部件的 track；取不到就退到身体中心上方）
func _gear_global_position(track: StringName) -> Vector2:
	if animator != null and track != &"":
		var sprite := animator.find_child(String(track), true, false) as Sprite2D
		if sprite != null:
			return sprite.global_position
	var rect := get_zombie_rect()
	return Vector2(rect.get_center().x, rect.position.y + 20.0)
#endregion


## 目标没了 / 走开：切回走路（已在走或已死时忽略）
func stop_eating() -> void:	if state == State.EAT:
		play_walk()


func is_eating() -> bool:
	return state == State.EAT


#region 水域：被缠绕水草抓住
## 被缠绕水草缠住（原版 `Zombie::DragUnder()` 之前的「定住」段）：不再走、不再啃
##
## 原版到 `mStateCountdown == 50` 才 `DragUnder()`；在那之前僵尸还会被拽着挪，
## 本作的藤蔓画在植物身上、不跟僵尸走，所以抓到的当下就把它钉住（差异记 `docs/模块/植物.md`）。
func begin_pool_grab() -> void:
	if not is_alive() or _dragged_under:
		return
	_dragged_under = true
	if state == State.EAT:
		state = State.WALK
		play_walk(0.0)
	state = State.STUN
	_motion_hold = true
	if walk != null:
		walk.passive = true
	if eat != null:
		eat.target = null
	if vault != null:
		vault.set_process(false)


## 往水里沉（原版 `Zombie::DragUnder()`）：整只往下挪一截、收影子、溅水
func drag_under() -> void:
	if not is_alive():
		return
	begin_pool_grab()
	if animator != null:
		animator.position.y += DRAG_UNDER_SINK
	if shadow != null:
		shadow.visible = false
	pool_splash()


## 正在被水草拖着（植物侧据此不重复抓同一只）
func is_being_dragged() -> bool:
	return _dragged_under


## 脚下炸开一朵水花（原版 `Zombie::PoolSplash()`）
func pool_splash() -> void:
	if not is_inside_tree():
		return
	var parent := get_parent()
	if parent == null:
		return
	OneShotEffect.spawn_splash(parent, position + Vector2(0.0, 10.0), z_index + 1)
#endregion


## 现在能不能被行走组件推进：活着、不啃、不在撑杆跳腾空、不在定格（原版 `ZombieNotWalking()`）
func can_walk() -> bool:
	return is_alive() and state != State.EAT and state != State.VAULT \
			and state != State.MOWERED and state != State.STUN \
			and state != State.RISE and not _motion_hold


## 现在能不能开始啃：定格（看傻 / 指天 / 从墓碑里爬出来）期间不找目标
func can_eat() -> bool:
	return not _eat_blocked and is_alive() and has_head() and state != State.VAULT \
			and state != State.MOWERED and state != State.STUN \
			and state != State.RISE


## 舞王 / 伴舞的「这一拍站住」：行为状态仍是 WALK，只是行走组件不推进
func set_motion_hold(value: bool) -> void:
	_motion_hold = value


## 临时指定走路角色（雪橇车滑行段播 `push`）；`play_walk()` 会把它清掉
func set_walk_role_override(role: StringName) -> void:
	_walk_role_override = role


func is_motion_held() -> bool:
	return _motion_hold


#region 墓碑升起
## 从墓碑里爬出来（原版 `Zombie::RiseFromGrave()` 的陆地分支）
##
## 落点由调用方给（原版 `mPosX = GridToPixelX(col, row) - 25`、`mPosY = GetPosYBasedOnRow(row)`）；
## 画面整体从地下 200 px 抬到原位（原版 `mAltitude` 从 -200 线性到 0），
## 期间播正常走路动画但**不推进位移 / 不啃**（`can_walk()` / `can_eat()` 都挡着）。
## 画面按「脚底那条线」裁掉地面以下半截，影子不画（原版 `HasShadow()` 对 `PHASE_RISING_FROM_GRAVE` 返回 false）。
## [param seconds] 出土时长；0 = 普通关的 1.5 秒。打僵尸原版是 0.5 秒（`mPhaseCounter = 50`）
func rise_from_grave(at: Vector2, seconds: float = 0.0) -> void:
	if state == State.DIE or not is_alive():
		return
	var duration := seconds if seconds > 0.0 else RISE_SECONDS
	position = at
	_rise_total = duration
	_rise_left = duration
	play_walk(0.0)
	state = State.RISE
	if shadow != null:
		shadow.visible = false
	_apply_rise_offset(RISE_DEPTH)
	_apply_rise_clip()


## 正在从墓碑里往上爬
func is_rising() -> bool:
	return state == State.RISE


## 推进升起：按剩余时间把画面往下压回去，爬完回走路
func _advance_rise(delta: float) -> void:
	_rise_left = maxf(_rise_left - delta, 0.0)
	var progress := _rise_left / maxf(_rise_total, 0.001)
	_apply_rise_offset(RISE_DEPTH * progress)
	_apply_rise_clip()
	if _rise_left <= 0.0:
		state = State.WALK
		_apply_rise_offset(0.0)
		if shadow != null and is_alive():
			shadow.visible = true


## 出土时裁掉地面以下那半截（原版 `DrawReanim()` 的 `g->SetClipRect()`）
##
## 原版：`clipHeight = mBodyY + min(mPhaseCounter, 40)`、`aDrawHeight = 191 - clipHeight`，
## 折到世界坐标就是「裁在落点下方 `RISE_CLIP_BOTTOM`（脚底线），再往上让 0~40 px」——
## 地面那条线不随 `mAltitude` 走，所以这里直接用**世界 y**，不碰动画轨道。
## 爬完（`_rise_left <= 0`）必须清掉，否则这只僵尸走进草坪也会一直缺一截脚。
func _apply_rise_clip() -> void:
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator == null:
		return
	if _rise_left <= 0.0 or state != State.RISE:
		zombie_animator.clear_rise_clip()
		return
	var extra := minf(_rise_left * LOGIC_TICKS_PER_SECOND, RISE_CLIP_EXTRA)
	zombie_animator.set_rise_clip(global_position.y + RISE_CLIP_BOTTOM - extra)


## 只挪画面（原版 `mAltitude` 影响 `GetDrawPos()`，不动逻辑坐标 / 影子）；
## 同一份下沉量写进 `_body_offset_y`，让碰撞框和画面一起走（原版 `mBodyY`）
func _apply_rise_offset(offset: float) -> void:
	_body_offset_y = offset
	if animator == null:
		return
	animator.position = ZombieDef.get_draw_offset(id) + _scale_offset + Vector2(0.0, offset)


## 泳池的沉浮量（原版 `mAltitude` 取负 = 画面往下沉多少）：
## `ZombiePoolComponent` 每帧把 0 / 40 / 90 这类值传进来，碰撞框跟着走
func set_visual_offset(offset: float) -> void:
	_apply_rise_offset(offset)
#endregion


## 撑杆跳起跳（由 `ZombieVaultComponent` 调）：宿主只切状态 + 播跳跃动画
##
## 原版 `PlayZombieReanim("anim_jump", ..., 20, 24.0f)` 也混 20；
## 腾空期间 `HasShadow()` 为 false（`PHASE_POLEVAULTER_IN_VAULT`），影子要藏起来。
func start_vault() -> void:
	if state == State.DIE or _vaulted:
		return
	state = State.VAULT
	if shadow != null:
		shadow.visible = false
	play_state(ANIM_VAULT, false, false, AnimationStateMachine.NO_SPEED,
			TRANSITION_BLEND_SECONDS)


## 撑杆跳落地：掉杆、藏杆、收回普通攻击框、重抽走路速度，回到走路
##
## 原版落地走 `StartWalkAnim(0)`，里面会再调一次 `PickRandomSpeed()`：此时 phase 已是
## POST_VAULT，走**默认分支** 0.23~0.37（不再是起跳前的 0.66~0.68），所以落地后要重抽。
## 混 0 秒（原版传的 blend 是 0），影子回到身上。
func finish_vault() -> void:
	if _vaulted:
		return
	_vaulted = true
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator != null:
		zombie_animator.add_hidden_prefixes(VAULT_POLE_TRACKS)
	ZombieParticles.drop_pole(self)
	if shadow != null:
		shadow.visible = true
	if walk != null:
		walk.roll_default_speed()
	play_walk(0.0)


func has_vaulted() -> bool:
	return _vaulted


#region 夜晚特殊动作
## 读报僵尸报纸破了：切暴走（走路 / 啃食换成 `*_nopaper`，头部换疯脸）
func set_newspaper_mad() -> void:
	_newspaper_mad = true
	if animator is ZombieAnimator:
		(animator as ZombieAnimator).set_texture_override(&"Anim_head1",
				AssetRegistry.get_texture(MAD_HEAD_TEXTURE))


func is_newspaper_mad() -> bool:
	return _newspaper_mad


## 读报看傻（原版 `PHASE_NEWSPAPER_MADDENING`）：播一次 `gasp` 停住，等组件看它播完
func play_gasp() -> bool:
	state = State.STUN
	_motion_hold = true
	return play_state(ANIM_GASP, false, false, AnimationStateMachine.NO_SPEED,
			TRANSITION_BLEND_SECONDS)


## 舞王 / 伴舞：太空步入场（24fps，原版 `anim_moonwalk`）
func play_moonwalk() -> bool:
	state = State.WALK
	_walk_role_override = ZombieDef.ROLE_MOONWALK
	return play_state(ANIM_MOONWALK, false, false, AnimationStateMachine.NO_SPEED,
			TRANSITION_BLEND_SECONDS)


## 舞王 / 伴舞：指天定格（原版 `anim_point`，播一次停住）
func play_point() -> bool:
	state = State.STUN
	_motion_hold = true
	return play_state(ANIM_POINT, false, false, AnimationStateMachine.NO_SPEED,
			TRANSITION_BLEND_SECONDS)


## 舞王 / 伴舞：舞蹈里的走步段（原版 `anim_walk`，18fps 再按 `_ground` 精算）
func play_dance_walk() -> bool:
	state = State.WALK
	_walk_role_override = ZombieDef.ROLE_WALK
	return play_state(ANIM_WALK, false, false, AnimationStateMachine.NO_SPEED, 0.1)


## 舞王 / 伴舞：舞蹈里的举手段（原版 `anim_armraise`，18fps）
func play_dance_raise() -> bool:
	state = State.WALK
	_walk_role_override = ZombieDef.ROLE_WALK
	return play_state(ANIM_ARMRAISE, false, false, AnimationStateMachine.NO_SPEED, 0.1)
#endregion


## 撑杆跳起跳前用宽框 `Rect(-29, 0, 70, 115)`，落地后与普通僵尸一样
##
## 照 `Zombie::GetZombieAttackRect()`：走回头时按 `mWidth` 镜像、再叠 `mBodyY`（出土时框跟着沉下去）。
## 返回的是**相对僵尸原点**的框，调用方自己加 `position`。
func get_attack_rect() -> Rect2:
	## 僵王没有攻击框（原版 `mZombieAttackRect` 留空）：踩踏 / 吐球都按自己的判定走
	if is_boss():
		return Rect2()
	var rect: Rect2
	if state == State.VAULT:
		## 原版 `PHASE_POLEVAULTER_IN_VAULT`：腾空整段统一 `(-40, 0, 100, 115)`
		rect = AIRBORNE_ATTACK_RECT
	elif definition != null and definition.is_pole_vaulter() and not _vaulted:
		rect = definition.vault_rect
	elif pool != null and pool.is_swimming_phase():
		## 原版 `PHASE_SNORKEL_WALKING_IN_POOL`：`mZombieAttackRect = Rect(-5, 0, 55, 115)`
		## （整只往前趴，嘴比站姿更靠左）
		rect = SNORKEL_POOL_ATTACK_RECT
	elif dolphin != null:
		## 原版 `UpdateZombieDolphinRider()` 按相位改框：草地 `(30,0,30,115)`、
		## 骑海豚 `(-29,0,70,115)`、跃起 `(-40,0,100,115)`、落水行走 `(30,0,30,115)`
		rect = AIRBORNE_ATTACK_RECT if dolphin.is_jumping() else dolphin.get_attack_rect()
	elif _airborne and definition != null and definition.air_attack_rect.size != Vector2.ZERO:
		## 气球飞行段整只抬高 30 px（原版 `mZombieAttackRect = Rect(20, 30, 50, 115)`）
		rect = definition.air_attack_rect
	elif definition != null and definition.attack_rect.size != Vector2.ZERO:
		rect = definition.attack_rect
	else:
		rect = ZombieEatComponent.ATTACK_RECT
	if is_walking_backwards():
		rect.position.x = _body_width() - rect.position.x - rect.size.x
	rect.position.y += _body_offset_y
	return rect


## 原版 `mWidth`：普通 120，巨人 / 红眼 180（镜像中线用）
func _body_width() -> float:
	if definition != null and definition.is_gargantuar():
		return GARGANTUAR_BODY_WIDTH
	return ZOMBIE_BODY_WIDTH


## 走路动画倍率：原版 `Zombie::UpdateAnimSpeed()`
##
## 走路动画带 `_ground` 轨道时（普通 / 旗帜 / 撑杆跳…全部都是），帧率由 `mVelX` 反算
## （`ZombieWalkComponent.get_anim_rate()`），和行走速度吃同一份轨道数据；没有轨道时才退回
## `mAnimTicksPerFrame`（数据表给了就用，没给走 `PickRandomSpeed()` 的默认分支：
## `mVelX < 0.3` 走 12 tick/帧，否则 15）。冰冻再砍半。
func _walk_anim_speed() -> float:
	var rate := walk.get_anim_rate() if walk != null else 0.0
	if rate <= 0.0:
		var mvelx := walk.speed if walk != null else ZombieDef.DEFAULT_WALK_SPEED_MIN
		var ticks_per_frame := WALK_TICKS_PER_FRAME_SLOW
		if definition != null and definition.ticks_per_frame > 0:
			ticks_per_frame = float(definition.ticks_per_frame)
		elif mvelx >= 0.3:
			ticks_per_frame = WALK_TICKS_PER_FRAME_FAST
		rate = LOGIC_TICKS_PER_SECOND / ticks_per_frame
	if is_chilled():
		rate *= 0.5
	return rate / REANIM_FPS


## 啃食动画倍率：原版普通僵尸吃的时候是固定 36 fps（冰冻减半）；
## 撑杆跳在 `UpdateAnimSpeed()` 里单独一条分支，是 20 fps（数据表 `eat_rate`）
func _eat_anim_speed() -> float:
	var rate := EAT_ANIM_RATE
	if definition != null and definition.eat_rate > 0.0:
		rate = definition.eat_rate
	return rate * (0.5 if is_chilled() else 1.0) / REANIM_FPS


## 啃食动画里的两个咬合时间点：默认 0.14 / 0.68，撑杆跳 0.38 / 0.80（数据表 `chew_phases`）
func get_chew_phases() -> Array[float]:
	if definition != null and not definition.chew_phases.is_empty():
		return definition.chew_phases
	return ZombieEatComponent.CHEW_EVENT_PHASES


## 倒地动画倍率：原版 `PlayDeathAnim()` 的 `aDeathAnimRate`（默认 24~30 fps）
func _die_anim_speed() -> float:
	return get_death_anim_rate() / REANIM_FPS


## 这次倒地该用多少 fps：数据表给了按类型，没给就照原版在 24~30 里随机抽
func get_death_anim_rate() -> float:
	if definition != null and definition.death_rate > 0.0:
		return definition.death_rate
	return randf_range(DEATH_ANIM_RATE_MIN, DEATH_ANIM_RATE_MAX)


## 动画倍率变了（冰冻开始 / 结束）：按当前状态重算倍率写进播放器，**不重播**
##
## 原版 `ApplyAnimRate()` 只换 `mAnimRate`，`mAnimTime` 原地继续：走路循环走到一半被冻住，
## 后面那半圈直接按半速走完。走 `replay()` 会把动画拉回第 0 帧（看着像「减速时闪了一下」），
## 还会把啃食的咬合相位打乱（`ZombieChewEffect` 那两声音效跟着相位走）。
## 只动走 / 吃两段：跳跃与倒地中途改倍率会打乱各自的计时。
func _refresh_anim_speed() -> void:
	if anim_state == null:
		return
	if not (anim_state.is_in_state(ANIM_WALK) or anim_state.is_in_state(ANIM_EAT)):
		return
	anim_state.refresh_speed()
#endregion


#region 被推车碾
## 被小推车碾到（原版 `Zombie::MowDown()`）—— **三条路**，每条都在原地掉战利品：
##
##   1. 投石车 / 冰车（`_mow_vehicle_explodes()`）：驾驶位压不到，炸掉载具直接 `DieWithLoot()`；
##   2. 不能翻滚的那一大串（`_mow_puffs_instead_of_rolling()`：巨人 / 蹦极 / 矿工 / 小鬼 / 雪人 /
##      海豚骑士 / 坐在雪橇上 / 飞行 / 池内 / 腾空 / 烧着 / 踩着弹簧棒）：一团 `REANIM_PUFF` 白烟 +
##      车后两团 `PARTICLE_MOWER_CLOUD` 灰云，甩掉部件直接消失；
##   3. 其余：打飞盾 / 盔 / 旗、崩掉弹簧棒，播完 8 帧翻滚再 `die()`。
##
## 原版把 `REANIM_LAWN_MOWERED_ZOMBIE` 的空 locator 轨道叠在本体动画上，
## 这里直接用同一组关键帧插值本体 transform（见文件头常量），演出口径一致、不改贴图。
##
## 影子不藏：原版 `HasShadow()` 没有排除 `PHASE_ZOMBIE_MOWERED`，影子要留在原地到
## `DieWithLoot()` 整只消失（`DrawShadow()` 只挡了 ZOMBIES_WON 与烧死）。
func mow_down() -> bool:
	if _death_started or _mowed or is_boss():
		return false
	set_death_cause(&"mower")
	if _mow_vehicle_explodes():
		return true
	if _mow_puffs_instead_of_rolling():
		_mow_with_puff()
		return true
	_begin_mow()
	return true


## 原版 `MowDown()` 头两支：投石车 / 冰车 —— 车炸了，驾驶位上的僵尸跟着 `DieWithLoot()`
func _mow_vehicle_explodes() -> bool:
	if definition == null:
		return false
	var zamboni := definition.is_zamboni()
	if not zamboni and not definition.is_catapult():
		return false
	_mowed = true
	state = State.MOWERED
	_stop_actions_for_mow()
	ZombieParticles.vehicle_explosion(self, zamboni)
	request_loot()
	die(DeathMethods.CRUSH)
	return true


## 原版 `MowDown()` 里那串「不能翻滚」的相位 / 类型（`PHASE_ZOMBIE_DYING` 与僵王在外层已经挡掉）
func _mow_puffs_instead_of_rolling() -> bool:
	if _burned or state == State.VAULT or state == State.RISE:
		return true
	if is_in_pool() or is_flying():
		return true
	if pogo != null and pogo.is_bouncing():
		return true
	if bungee != null:
		return true
	if bobsled != null and bobsled.has_sled():
		return true
	if definition == null:
		return false
	return definition.is_gargantuar() or definition.is_digger() or definition.is_imp() \
		or definition.is_yeti() or definition.is_dolphin_rider()


## 白烟支路：不翻滚，白烟 + 灰云 + 甩件，当帧就消失（原版 `DieWithLoot()`）
func _mow_with_puff() -> void:
	_mowed = true
	state = State.MOWERED
	_stop_actions_for_mow()
	_freeze_shadow_in_place()
	ZombieParticles.mow_puff(self)
	## 原版只对非泳池行掉件（池里的直接沉底）
	if not is_in_pool():
		_drop_gear_for_mow()
		_drop_mow_parts()
	request_loot()
	die(DeathMethods.CRUSH)


## 起翻滚（`mow_down()` 与直接 `die(DeathMethods.CRUSH)` 共用）：停行为 → 清黄油 → 打飞盾 / 盔 / 旗 → 计帧
func _begin_mow() -> void:
	_mowed = true
	state = State.MOWERED
	_stop_actions_for_mow()
	_clear_butter_for_mow()
	_drop_gear_for_mow()
	_freeze_shadow_in_place()
	_mow_elapsed = 0.0
	_mow_start_pos = position
	_mow_start_scale = scale
	## 原版 `MowDown()` 末尾 `DropLoot()`：翻滚刚开始就把钱甩出来，不等演完
	request_loot()


## 被碾时把所有还在走的组件停住（原版切相位后 `UpdateZombie*()` 全部分支都不再跑）
func _stop_actions_for_mow() -> void:
	if walk != null:
		walk.passive = true
	if eat != null:
		eat.set_process(false)
	if vault != null:
		vault.set_process(false)
	if hit_flash != null:
		hit_flash.set_process(false)
	for component: Node in [digger, bungee, balloon, bobsled, dolphin, pogo, imp]:
		if component != null:
			component.set_process(false)


## 原版 `MowDown()` 在起翻滚前先把身上的黄油摘掉（`mButteredCounter = 0`）
func _clear_butter_for_mow() -> void:
	if not is_buttered():
		return
	_butter_left = 0.0
	_butter_hold = false
	_show_butter(false)
	if animator != null:
		animator.set_frozen(false)


## 原版翻滚只改本体 reanim 的 overlay，`mPosX` 不动 —— 影子（`DrawShadow()` 按 `mPosX` 画）
## 留在被碾的位置，不跟着身体滚。本作翻滚改的是节点 transform，影子是子节点会被一起带走，
## 所以这里把它提到世界坐标定住（`top_level`：位置 / 旋转 / 缩放都不再跟父节点）。
func _freeze_shadow_in_place() -> void:
	if shadow == null:
		return
	var world := shadow.global_transform
	shadow.top_level = true
	shadow.global_transform = world


## 原版 `MowDown()` 在起翻滚前先 `DropShield(0)` / `DropHelm(0)` / `DropFlag()` / `PogoBreak(0)`：
## 盾和头盔带粒子飞出去落地，不跟身体一起翻。只对**真戴着**的那层调，`_drop_shield()` 会无条件改门手臂的显隐。
func _drop_gear_for_mow() -> void:
	if definition == null:
		return
	if shield_health > 0 and definition.shield_kind != &"":
		var shield_index := _damage_index(shield_health, shield_max_health)
		shield_health = 0
		_drop_shield(shield_index)
	if helmet_health > 0 and definition.helmet_kind != &"":
		var helm_index := _damage_index(helmet_health, helmet_max_health)
		helmet_health = 0
		_drop_helm(helm_index)
	_drop_flag_for_mow()
	_break_pogo_for_mow()


## 旗杆脱手（原版 `DropFlag()`）：旗子先甩出去，再把杆从手上摘掉
func _drop_flag_for_mow() -> void:
	if definition == null or not definition.has_flag_pole():
		return
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator == null or not zombie_animator.has_flag_pole():
		return
	ZombieParticles.drop_flag(self)
	zombie_animator.release_flag_pole()


## 弹簧棒崩断（原版 `PogoBreak(0)`）：被碾的跳跳不弹了，棒子脱脚飞出去
func _break_pogo_for_mow() -> void:
	if pogo == null or not pogo.is_bouncing():
		return
	pogo.set_process(false)
	ZombieParticles.pogo_break(self)


## 被碾掉的头 / 胳膊（原版 `DropHead()` / `DropArm()` 在 `PHASE_ZOMBIE_MOWERED` 时换成
## `PARTICLE_MOWERED_ZOMBIE_HEAD` / `_ARM`：往车后上方甩，落地再滚）
func _drop_mow_parts() -> void:
	if _has_head:
		_has_head = false
		_add_hidden_prefixes(LOST_HEAD_PREFIXES)
		ZombieParticles.mowered_head(self)
	ZombieParticles.mowered_arm(self)


func _advance_mowed(delta: float) -> void:
	_mow_elapsed += delta
	var progress := clampf(_mow_elapsed / MOW_FRAME_SECONDS, 0.0,
			float(MOW_OFFSETS.size() - 1))
	var index := floori(progress)
	var next_index := mini(index + 1, MOW_OFFSETS.size() - 1)
	var weight := progress - float(index)
	position = _mow_start_pos + MOW_OFFSETS[index].lerp(MOW_OFFSETS[next_index], weight)
	rotation = lerpf(MOW_ROTATIONS[index], MOW_ROTATIONS[next_index], weight)
	var from_scale := MOW_SCALES[index]
	var to_scale := MOW_SCALES[next_index]
	scale = Vector2(
		_mow_start_scale.x * lerpf(from_scale.x, to_scale.x, weight),
		_mow_start_scale.y * lerpf(from_scale.y, to_scale.y, weight),
	)
	## 原版是 `REANIM_PLAY_ONCE_AND_HOLD`：8 帧按 8 fps 走满 1.0 秒，末帧一直停到
	## `mLoopCount > 0` 才 `DieWithLoot()`（`UpdateMowered()`）。所以这里按**帧数**收尾，
	## 不是按「最后一帧的起点」——最后 1/8 秒是定格，别提前把僵尸抹掉。
	if _mow_elapsed >= MOW_FRAME_SECONDS * float(MOW_OFFSETS.size()):
		## 原版 `UpdateMowered()`：演完先把剩下的头 / 臂甩出去（`DropAllParticles(true)`），
		## 再 `DieWithLoot()`（池里的不甩，直接沉底）
		if not is_in_pool():
			_drop_mow_parts()
		## 推车那条路还没 `die()`，演完再死；直接 `die(CRUSH)` 进来的已经死过，收场即可
		if _death_started:
			_dispose()
		else:
			die(DeathMethods.CRUSH)


func is_mowed() -> bool:
	return _mowed
#endregion


#region 冰冻
## 冰冻（原版 `ApplyChill(true)`）：走路 / 啃食速度与动画都砍半，持续 10 秒，重复命中刷新时长
##
## 首次命中才做表现（原版只在 `mChilledCounter == 0` 那一支里播 `FOLEY_FROZEN`、
## 把三层受击计数写成 25）；还在冷状态里再挨一发只刷新时长，不重播音效 / 不重新闪白。
func apply_chill(seconds: float = CHILL_SECONDS) -> void:
	if seconds <= 0.0 or not can_be_chilled():
		return
	if is_chilled():
		_chill_left = maxf(_chill_left, seconds)
		return
	_chill_left = seconds
	SoundManager.play_foley(AssetRegistry.get_audio(FROZEN_FOLEY))
	if hit_flash != null:
		hit_flash.flash_all()
	_set_ice_tint(true)
	_refresh_anim_speed()


## 原版 `Zombie::CanBeChilled()`：倒下 / 被碾途中 / 冰车不吃减速。
##
## 原版还排除了矿工钻地 / 从墓地升起 / 舞者升起 / 被魅惑 / 僵王（除吐头三阶段）——
## 这些行为与状态本作还没移植的只剩舞者升起，僵王按 `is_vulnerable()` 判（只有低头三相位）。
func can_be_chilled() -> bool:
	if not is_alive() or state == State.MOWERED or mind_controlled:
		return false
	## 僵王：原版 `CanBeChilled()` 末尾 `mZombieType != ZOMBIE_BOSS || 三个低头相位`
	if boss != null:
		return boss.is_vulnerable()
	## 矿工钻地 / 出土、小丑炸匣、跳跳腾空：原版 `CanBeChilled()` 的排除表
	if digger != null and (digger.is_underground() or digger.is_rising_phase()):
		return false
	if jackbox != null and jackbox.is_popping():
		return false
	## 蹦极：原版 `CanBeChilled()` / `CanBeFrozen()` 只认落到目标格那一段（空中不吃冰冻）
	if bungee != null and not bungee.is_hittable():
		return false
	## 原版 `CanBeChilled()` 不排除跳跳腾空（被冻住的下落一跳照样减速）
	## 数据表的冰车 id 是 `pvz:zomboni`（`Zombie_zamboni` 那套动画）
	return definition == null or definition.id != &"pvz:zomboni"


## 被冰川菇冰封（原版 `Zombie::HitIceTrap()`）：减速 + 冻住 4~6 秒 + 20 伤害
##
## 原版：`ApplyChill(true)` → 已在减速中冻 300~400 tick，否则 400~600 tick；水里固定 300；
## 然后 `TakeDamage(20, 1U)`（不经护盾）。
func hit_ice_trap() -> void:
	if not is_alive():
		return
	var was_cold := is_chilled() or is_frozen()
	apply_chill()
	if not can_be_frozen():
		return
	var seconds := 0.0
	if _in_pool:
		## 原版：`mInPool` 固定 `mIceTrapCounter = 300`（水里没有「冷得更久」那套）
		seconds = 3.0
	elif was_cold:
		seconds = randf_range(3.0, 4.0)
	else:
		seconds = randf_range(4.0, 6.0)
	_freeze_left = maxf(_freeze_left, seconds)
	if animator != null:
		animator.set_frozen(true)
	_set_ice_tint(true)
	_refresh_anim_speed()
	take_damage(DamageKeys.create(20, null, Entity.DamageFlag.BYPASSES_SHIELD,
			DamageKeys.TYPE_NORMAL))


## 能不能被冻成冰块（原版 `CanBeFrozen()`：先过 `CanBeChilled()`；倒下 / 冰车不行；被策反的也不吃）
func can_be_frozen() -> bool:
	if mind_controlled or not is_alive() or state == State.MOWERED:
		return false
	## 僵王也走 `CanBeChilled()` 那道门：只有低头三相位会被冰川菇冻住（冻住时四个节拍器全停）
	if not can_be_chilled():
		return false
	if bungee != null and not bungee.is_hittable():
		return false
	return definition == null or definition.id != &"pvz:zomboni"


func is_frozen() -> bool:
	return _freeze_left > 0.0


## 被迷糊菇策反：换阵营、掉头朝右，慢慢走、开始啃僵尸（原版 `StartMindControlled()`）
func start_mind_controlled() -> void:
	if mind_controlled:
		return
	mind_controlled = true
	set_faction(Entity.Faction.PLANT)
	_chill_left = 0.0
	_freeze_left = 0.0
	if animator != null:
		animator.set_frozen(false)
		animator.set_body_tint(MIND_CONTROL_TINT)
	set_facing(1)
	if walk != null:
		walk.speed = MIND_CONTROL_SPEED
		walk.passive = false
	if state == State.EAT:
		stop_eating()
	if eat != null:
		eat.forget_target()
	## 原版 `StartMindControlled()`：雪人当场掉 4 颗钻石（`DropLoot()` 对已被魅惑的雪人直接
	## return，所以这是它唯一一次掉钻的机会）
	if definition != null and definition.id == &"pvz:yeti":
		request_loot(&"mind_control")
	_refresh_anim_speed()


func is_mind_controlled() -> bool:
	return mind_controlled


## 策反僵尸走出右沿：直接消失（原版 `DieNoLoot()`，不掉战利品）
func leave_field() -> void:
	set_death_cause(&"mind_control_exit")
	_dispose()


## 锤子命中（打僵尸；原版 `Challenge::WhackAZombieMouseDown()`）：
## 有头盔先吃 900（路障 370 / 铁桶 1100 都一下打掉，溢出不再伤本体），没有头盔直接死。
##
## 返回是否被打死；头盔碎了但还活着时由关卡脚本补金属 / 塑料命中音效。
func take_hammer_hit() -> bool:
	if not is_alive() or is_boss():
		return false
	if helmet_health > 0:
		## 只管头盔：`ARMOR_ONLY` 让余量不落本体（护甲碎了也还是这一下）
		take_damage(DamageKeys.create(mini(900, helmet_health), null,
				Entity.DamageFlag.ARMOR_ONLY))
		return false
	set_death_cause(&"hammer")
	die()
	return true


## 锤子判定用的框：就是 `GetZombieRect()`（出土期间 `mBodyY` 已经把框压到地下）
func get_hit_rect() -> Rect2:
	return get_zombie_rect()


## 锤僵尸里按波次改走路速度（原版 `mVelX = RandRangeFloat(0.5, maxSpeed)`；
## 动画帧率与位移共用 `walk.speed`，改完立刻重算）
func set_walk_speed(value: float) -> void:
	if walk == null:
		return
	walk.speed = value
	## 出土（`State.RISE`）时也播着走路动画，这里不能走 `_refresh_anim_speed()` 的
	## WALK/EAT 门槛，否则整波的速度覆盖要等下一次状态切换才生效
	if anim_state != null:
		anim_state.refresh_speed()


func is_chilled() -> bool:
	return _chill_left > 0.0


## 冰冻减速倍率（走路 / 啃食间隔都乘它）；冰封 = 0（完全不动）
func get_chill_speed_factor() -> float:
	if is_frozen():
		return 0.0
	return 0.5 if is_chilled() else 1.0


## 当前行走速度（px/s，已乘冰冻 / 黄油 / 定身）；投手算提前量用
##
## 用 `mVelX` 本体（`walk.speed`，px/tick）乘 100，不用动画轨推算的「平均速度」：
## 后者含 `0.47 × 帧数/(帧数-1)` 的摆动系数，拿来算落点会多提前一截。
func get_walk_speed_per_second() -> float:
	if walk == null or not can_walk():
		return 0.0
	return walk.speed * LOGIC_TICKS_PER_SECOND * get_chill_speed_factor()


## 从父链上找战斗地图（和大蒜换行 / 屋顶斜面对齐用；组件不反向引用战斗管理器）
func find_battle_map() -> BattleMap:
	var node: Node = get_parent()
	while node != null:
		if node is BattleMap:
			return node as BattleMap
		node = node.get_parent()
	return null


#region 黄油
## 黄油定身（原版 `Zombie::ApplyButter()`）：4 秒不动、不啃、动画定格，头顶贴一块黄油。
##
## 重复命中只续时长，不重播音效、不重新贴图；定身结束后恢复走路。
func apply_butter(seconds: float = BUTTER_SECONDS) -> void:
	if seconds <= 0.0 or not is_alive() or state == State.MOWERED or state == State.DIE:
		return
	## 原版 `Zombie::ApplyButter()`：僵王直接 return（机甲定不住）
	if boss != null:
		return
	_butter_left = maxf(_butter_left, seconds)
	if _butter_hold:
		return
	_butter_hold = true
	state = State.STUN
	_motion_hold = true
	if animator != null:
		animator.set_frozen(true)
	_show_butter(true)
	SoundManager.play_foley(AssetRegistry.get_audio(BUTTER_FOLEY))


func is_buttered() -> bool:
	return _butter_left > 0.0


## 定身计时：到点摘黄油、放行走路
func _advance_butter(delta: float) -> void:
	_butter_left = maxf(_butter_left - delta, 0.0)
	if _butter_left > 0.0:
		return
	_show_butter(false)
	if not _butter_hold:
		return
	_butter_hold = false
	if animator != null:
		animator.set_frozen(false)
	if state == State.STUN:
		_motion_hold = false
		state = State.WALK
		play_walk()


## 头顶黄油：优先挂到头轨（跟着低头 / 转头走），没有头轨就退回僵尸节点
func _show_butter(on: bool) -> void:
	if not on:
		if _butter_sprite != null and is_instance_valid(_butter_sprite):
			if animator is ZombieAnimator:
				(animator as ZombieAnimator).detach_from_track(_butter_sprite)
			_butter_sprite.queue_free()
		_butter_sprite = null
		return
	if _butter_sprite != null and is_instance_valid(_butter_sprite):
		return
	var texture := AssetRegistry.get_texture(BUTTER_TEXTURE)
	if texture == null:
		return
	var sprite := Sprite2D.new()
	sprite.name = "ButterSplat"
	sprite.texture = texture
	sprite.centered = true
	sprite.z_index = 2
	_butter_sprite = sprite
	if animator is ZombieAnimator:
		(animator as ZombieAnimator).attach_to_track(sprite, &"Anim_head1", BUTTER_OFFSET)
	else:
		add_child(sprite)
		sprite.position = Vector2(30.0, -70.0)
#endregion


#region 大蒜
## 咬到大蒜（原版 `Zombie::AnimateChewSound()` 的 `SEED_GARLIC` 分支）：
##
##   0.0 秒：停嘴、停走；
##   0.7 秒：定格、播 `FOLEY_YUCK`（原版 `mYuckyFaceCounter == 70`）；
##   1.7 秒：换到相邻一条能走的行道，恢复走路（原版 `SetRow()`）；
##   2.7 秒：恶心状态清掉。
func start_garlic_yuck() -> void:
	if _yuck_left > 0.0 or not is_alive() or state == State.DIE:
		return
	_yuck_left = GARLIC_TOTAL_SECONDS
	_yuck_stopped = false
	_yuck_switched = false
	state = State.STUN
	_motion_hold = true
	if eat != null:
		eat.forget_target()


func is_yucky() -> bool:
	return _yuck_left > 0.0


func _advance_yuck(delta: float) -> void:
	_yuck_left = maxf(_yuck_left - delta, 0.0)
	var elapsed := GARLIC_TOTAL_SECONDS - _yuck_left
	if not _yuck_stopped and elapsed >= GARLIC_STOP_SECONDS:
		_yuck_stopped = true
		if animator != null:
			animator.set_frozen(true)
		SoundManager.play_foley(AssetRegistry.get_audio(YUCK_FOLEY))
	if not _yuck_switched and elapsed >= GARLIC_SWITCH_SECONDS:
		_yuck_switched = true
		_switch_row_from_garlic()
		_motion_hold = false
		state = State.WALK
		if animator != null:
			animator.set_frozen(false)
		play_walk(0.0)
	if _yuck_left <= 0.0 and not _yuck_switched:
		## 兜底：计时结束还没换行（比如行全被占）也要放行
		_yuck_switched = true
		_motion_hold = false
		state = State.WALK
		if animator != null:
			animator.set_frozen(false)
		play_walk(0.0)


## 换到相邻一条「能走且地形同类」的行（原版 `RowCanHaveZombies()` + 水池同类判断）
func _switch_row_from_garlic() -> void:
	var map := find_battle_map()
	var up_ok := true
	var down_ok := true
	if map != null:
		var is_pool := map.is_pool_row(lane)
		up_ok = lane - 1 >= 0 and map.can_use_row(lane - 1) \
				and map.is_pool_row(lane - 1) == is_pool
		down_ok = lane + 1 < map.rows and map.can_use_row(lane + 1) \
				and map.is_pool_row(lane + 1) == is_pool
		if not up_ok and not down_ok:
			return
		var target := lane - 1 if up_ok and (not down_ok or randf() < 0.5) else lane + 1
		set_cell(target)
		position.y = map.get_zombie_y(position.x, target)
		return
	## 没有地图（探针）：按行数兜底
	if lane > 0 and (lane + 1 >= 6 or randf() < 0.5):
		set_cell(lane - 1)
	else:
		set_cell(lane + 1)
#endregion


## 冰冻 / 冰封染色开关（原版 `DrawReanim()` 的 `mChilledCounter > 0` 分支）
##
## 只改画面，不参与计时；`_chill_left` / `_freeze_left` 是唯一状态。
## 被策反的僵尸恢复紫色，不被寒冷染色盖掉。
func _set_ice_tint(on: bool) -> void:
	if animator == null:
		return
	if on:
		animator.set_body_tint(ICE_TINT)
	elif mind_controlled:
		animator.set_body_tint(MIND_CONTROL_TINT)
	else:
		animator.set_body_tint(Color.WHITE)


## 碰撞用的僵尸矩形（原版 `mZombieRect`）：圆心 / 矩形判定都问这里，别在组件里各写一份
##
## 照 `Zombie::GetZombieRect()` 的三处修正（本作只到前两处）：
##   · `IsWalkingBackwards()`（魅惑 / 掉头走）时 `x = mWidth - x - w` 水平镜像；
##   · 叠上 `mBodyY`（出土 / 腾空都是负海拔，框跟着画面一起走）；
##   · 原版还有 `mClipHeight > CLIP_HEIGHT_LIMIT` 时把 `mHeight` 减掉那一截（出土期间打不到）；
##     本作出土**只裁画面**（`_apply_rise_clip()`），框仍按全长算 —— `effected_by_damage()` 已经
##     把 `RISE` 归到「走 OFF_GROUND 才吃」，那一截漏判与否都不影响能不能被打。先不削。
func get_zombie_rect() -> Rect2:
	## 僵王：原版身体框硬编码 `Rect(700, 80, 90, 430)`，与 `mPos` 绑定，不吃缩放 / 沉地
	if is_boss():
		return Rect2(position + Vector2(700.0, 80.0), Vector2(90.0, 430.0))
	var rect := ZOMBIE_RECT
	if _airborne and definition != null and definition.air_zombie_rect.size != Vector2.ZERO:
		rect = definition.air_zombie_rect
	elif definition != null and definition.zombie_rect.size != Vector2.ZERO:
		rect = definition.zombie_rect
	if is_walking_backwards():
		rect.position.x = _body_width() - rect.position.x - rect.size.x
	return Rect2(position + rect.position + Vector2(0.0, _body_offset_y), rect.size)
#endregion


#region 燃烧
## 原版 `Zombie::ApplyBurn()`：樱桃炸弹 / 火爆辣椒 / 火焰豌豆的「烧死」口径
##
## 和普通扣血的差别（这是伤害语义，不是数值）：
##   · 总血量（本体 + 头盔 + 护盾）≥ 1800 → 只吃 1800 点（巨人剩 1200），不换尸体；
##   · 其余**无视剩余血量直接烧死**，先掉头盔 / 护盾，再以炭黑尸体替换本体。
## 返回是否「烧死」——少血的死法只可能是 `take_damage()` 打死，不算烧死（成就计数用）。
## [param source] 伤害来源（放火的植物），会进 `entity.damage` payload。
func apply_burn(source: Node = null) -> bool:
	if not is_alive() or _burned:
		return false
	var total := get_health() + helmet_health + shield_health
	## 原版这一支**不置** `mZombieBurnt`：巨人这类活下来的，下一颗樱桃照样再吃 1800
	if is_boss() or total >= BURN_DAMAGE:
		## 原版 `TakeDamage(1800, 18U)`：护盾与本体各吃满额；位 4（不留尸体）还没接
		return take_damage(DamageKeys.create(BURN_DAMAGE, source,
				Entity.DamageFlag.HITS_SHIELD_AND_BODY, DamageKeys.TYPE_BURN)) <= 0
	_burned = true
	## 原版先 `DropHelm(0)` / `DropShield(0)`：按「完好」贴图掉，炭黑尸体上不留盔甲
	if helmet_health > 0:
		helmet_health = 0
		_drop_helm(0)
	if shield_health > 0:
		shield_health = 0
		_drop_shield(0)
	## 烧死顺带清掉冰冻（原版 `RemoveIceTrap()` 一类）：炭黑尸体不该留着蓝色调
	_chill_left = 0.0
	_set_ice_tint(false)
	_refresh_anim_speed()
	## 换尸体 / 停行为 / 建炭黑全在 `_play_ash_death()` 里：死亡方法只管「演哪一套」
	die(DeathMethods.ASH)
	return true


## 原版 `AddReanimation(aCharredPosX, aCharredPosY, mRenderOrder, REANIM_ZOMBIE_CHARRED*)`
##
## 用 R2GA 场景里内联的 `ALL_ANIMS`（眨眼 + 碎落整条时间轴）：单独导出的
## `Zombie_charred_crumble.tres` 是坏的（R2GA 把 43 帧压成了 1 帧），别再引它。
func _spawn_charred() -> void:
	var parent := get_parent()
	if parent == null:
		return
	var scene_path := String(CHARRED_SCENES.get(id, CHARRED_SCENE))
	var body := AssetRegistry.instantiate(scene_path) as Node2D
	if body == null:
		Log.warn("Zombie：炭黑尸体 %s 建不起来，跳过" % scene_path)
		return
	body.name = "ZombieCharred"
	body.position = position + CHARRED_OFFSET + (CHARRED_OFFSETS.get(id, Vector2.ZERO) as Vector2)
	body.z_index = z_index
	parent.add_child(body)
	var player := _find_all_anims_player(body)
	if player == null:
		Log.warn("Zombie：炭黑尸体 %s 没有 %s 动画" % [scene_path, String(CHARRED_ANIMATION)])
		_schedule_charred_fade(body, CHARRED_HOLD_SECONDS)
		return
	## 原版 `mAnimRate *= RandRangeFloat(0.9, 1.1)`
	player.speed_scale = randf_range(0.9, 1.1)
	player.play(CHARRED_ANIMATION)
	var length := player.get_animation(CHARRED_ANIMATION).length / player.speed_scale
	_schedule_charred_fade(body, length + CHARRED_HOLD_SECONDS)


## R2GA 场景的整条时间轴挂在 `AnimLib` 上（动画名 `ALL_ANIMS`）
static func _find_all_anims_player(root: Node) -> AnimationPlayer:
	var direct := root.get_node_or_null("AnimLib") as AnimationPlayer
	if direct != null and direct.has_animation(CHARRED_ANIMATION):
		return direct
	for node in root.find_children("*", "AnimationPlayer", true, false):
		var player := node as AnimationPlayer
		if player != null and player.has_animation(CHARRED_ANIMATION):
			return player
	return null


## 炭黑尸体播完（停在碎渣末帧）等一会儿再淡出，别留一地节点
static func _schedule_charred_fade(body: Node2D, delay: float) -> void:
	var tree := body.get_tree()
	if tree == null:
		return
	tree.create_timer(maxf(delay, 0.0)).timeout.connect(_fade_charred.bind(body))


static func _fade_charred(body: Node2D) -> void:
	if not is_instance_valid(body) or not body.is_inside_tree():
		return
	var tween := body.create_tween()
	tween.set_parallel(true)
	for node in body.find_children("*", "Sprite2D", true, false):
		var sprite := node as Sprite2D
		if sprite != null:
			tween.tween_property(sprite, "modulate:a", 0.0, CHARRED_FADE_SECONDS)
	tween.set_parallel(false)
	tween.tween_callback(body.queue_free)
#endregion


#region 数据转发
## 原版 `mZombieValue`（出怪价值）
func get_value() -> int:
	return definition.value if definition != null else 0


## 本体血量上限（不含头盔 / 护盾）
func get_body_health() -> int:
	return definition.body_health if definition != null else 0


func is_boss() -> bool:
	return definition != null and definition.is_boss()


func is_aquatic() -> bool:
	return definition != null and definition.is_aquatic()


## 这一只在不在水里（原版 `mInPool`）
func is_in_pool() -> bool:
	return _in_pool


## 潜水僵尸在水里：走路播 `swim`（只露呼吸管），啃食先 `uptoeat` 再 `eat`
func is_swimming() -> bool:
	return _swimming and definition != null and definition.is_snorkel()


## 是不是潜在水里（原版 `EffectedByDamage()` 的 `submerged`）：
## 只有潜水僵尸在泳姿、没在啃（啃食要上浮）时才成立
func is_submerged() -> bool:
	return pool != null and pool.is_submerged()


## 潜水僵尸的泳姿开关（进出水那一段由 `ZombiePoolComponent` 切）
func set_swimming(value: bool) -> void:
	_swimming = value


## 进水（原版 `Zombie::CheckForPool()` 的 `mInPool = true` 分支）
##
## 非水生僵尸换上鸭子救生圈 + 水面波纹（原版 `ReanimShowPrefix("zombie_duckytube")` /
## `SetupWaterTrack()`，本作按部件前缀显示）；影子按原版 `HasShadow()` 藏掉。
## [param with_sound] 潜水僵尸跳水那一下有自己的定时水花，不走这里
func enter_pool(with_sound: bool = true) -> void:
	if _in_pool:
		return
	_in_pool = true
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator != null:
		zombie_animator.add_shown_prefix(&"Zombie_whitewater")
		zombie_animator.add_shown_prefix(&"Zombie_whitewater2")
		if not is_aquatic():
			zombie_animator.add_shown_prefix(&"Zombie_duckytube")
	if shadow != null:
		shadow.visible = false
	if with_sound:
		_play_pool_splash(POOL_SPLASH_SOUND)


## 在水道行出生就套上鸭子圈（原版 `LoadPlainZombieReanim()` 的 pool row 分支）
##
## 原版不等 `CheckForPool()`：僵尸一落在水道行，读动画时就把 `zombie_duckytube` 亮出来，
## 所以它从右侧走进来时已经套着救生圈；水波纹仍等真正入水再显示。
func show_pool_tube() -> void:
	if is_aquatic():
		return
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator != null:
		zombie_animator.add_shown_prefix(&"Zombie_duckytube")


## 从空中落进泳池（原版 `LandFlyer()` 的池子分支）：直接淹死，不套鸭子圈
##
## 气球僵尸是唯一能「飞过水、在半空被打爆」的种：原版落地那一刻 `IsOnPool()` 就
## `mZombieHeight = HEIGHT_IN_TO_POOL` + 水花 + `DieNoLoot()`，不会变成水面行走的普僵。
func drown(sink: float = 0.0) -> void:
	if not is_alive():
		return
	_in_pool = true
	_airborne = false
	set_visual_offset(sink)
	if shadow != null:
		shadow.visible = false
	pool_splash()
	_play_pool_splash(POOL_SPLASH_SOUND)
	die()


## 出水（原版 `CheckForPool()` 的 `mInPool = false` 分支）：摘掉鸭子圈 / 波纹，换回走路
func exit_pool(with_sound: bool = true) -> void:
	if not _in_pool:
		return
	_in_pool = false
	_swimming = false
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator != null:
		zombie_animator.remove_shown_prefix(&"Zombie_whitewater")
		zombie_animator.remove_shown_prefix(&"Zombie_whitewater2")
		zombie_animator.remove_shown_prefix(&"Zombie_duckytube")
	if shadow != null and is_alive():
		shadow.visible = true
	if with_sound:
		_play_pool_splash(WATER_EXIT_SOUND)
	if state == State.WALK:
		play_walk(0.0)


## 进出水那一拍的水花声：进水 `zombiesplash`、出水 `plant_water`（潜水跳水另有入水声）
func _play_pool_splash(stream_path: String) -> void:
	if not is_inside_tree():
		return
	var stream := AssetRegistry.get_audio(stream_path)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)


## 定点叫一只僵尸（舞王召唤伴舞）：由 `BattleManager` 注入的 `summon_service` 建，
## 这样召唤出来的伴舞也会进战斗管理器的存活表、参与清场判定
func request_summon(zombie_id: StringName, lane: int, at: Vector2) -> Zombie:
	if not summon_service.is_valid():
		Log.warn("Zombie：没有召唤服务，%s 叫不出 %s" % [String(id), String(zombie_id)])
		return null
	var summoned: Variant = summon_service.call(zombie_id, lane, at, from_wave)
	return summoned as Zombie


func is_flying() -> bool:
	## 气球落地后 `is_flying()` 要变 false（伤害位 / 三叶草 / 仙人掌都按这个判）；
	## 其余飞行种没有相位，直接看定义
	if balloon != null:
		return balloon.is_flying_phase()
	return definition != null and definition.is_flying()


#region 我是僵尸
## 本行还活着、还没被吃的脑子；没有返回 null
## 被地刺扎到（原版 `Plant::CheckSpikeRock` 的载具分支）：目前只有冰车有「爆胎」反应
func notify_spike_hit() -> void:
	if zamboni != null:
		zamboni.on_spike_hit()


func get_brain_target() -> IzombieBrain:
	if brain_target == null or not is_instance_valid(brain_target) or not brain_target.is_alive():
		return null
	return brain_target


## 脑子判定线（原版 `IZombieGetBrainTarget()` 的 `aZombieRect.mX <= 20`）
##
## 撑杆跳起跳前用 `x + 50`；气球 / 跳跳再 +25；其余用当前攻击框左沿。
func get_brain_attack_left() -> float:
	var left := position.x + get_attack_rect().position.x
	if definition != null and definition.is_pole_vaulter() and not _vaulted:
		left = position.x + 50.0
	elif definition != null and (definition.is_balloon() or definition.is_pogo()):
		left += 25.0
	return left


func is_brain_in_attack_range() -> bool:
	return get_brain_target() != null and get_brain_attack_left() <= 20.0


## 我是僵尸的蹦极：目标格由玩家点的格子决定（不走随机选格）
func set_izombie_bungee_target(cell: Vector2i) -> void:
	if bungee != null:
		bungee.target_cell = cell


## 我是僵尸的气球：飞到这条 x 线自动爆（原版固定 50）
func configure_izombie_balloon(pop_x: float) -> void:
	if balloon != null:
		balloon.izombie_pop_x = pop_x
#endregion
#endregion


#region 受伤 / 掉部件
## 本体血量是否低于临界值（满血的 1/3；状态由 `ZombieCriticalValueComponent` 维护）
func is_below_critical() -> bool:
	return critical != null and critical.is_below_critical()


## 是否还有头（原版 `mHasHead`）：掉头后 false —— 不触发待命推车、不判进屋负、开始残血流失
func has_head() -> bool:
	return _has_head


## 掉战利品（原版 `DropLoot()`）：掉头那一帧 / 魅惑雪人当场 / 倒地，三条路只掉一次
##
## [param reason] `head`（掉头提前掉）/ `mind_control`（雪人 4 钻）/ `death`（常规）
func request_loot(reason: StringName = &"death") -> bool:
	if _loot_dropped or not loot_service.is_valid():
		return false
	loot_service.call(self, reason)
	return true


func has_dropped_loot() -> bool:
	return _loot_dropped


## 由真正生成战利品的一方（战斗界面）回写：之后掉头 / 倒地都不再重复掉
func mark_loot_dropped() -> void:
	_loot_dropped = true


## 这一发伤害能不能落到它身上（原版 `Zombie::EffectedByDamage()`）
##
## 已对齐的判定：已死 / 正在倒地、魅惑（`ONLY_MINDCONTROLLED` 位）、撑杆腾空与墓碑升起（要求
## `OFF_GROUND` 位）、潜水僵尸跳水中（要求 `OFF_GROUND` 位）、潜水潜在水里（要求 `SUBMERGED` 位）、
## 气球飞行 / 炸开、矿工钻地 / 出土、小丑炸匣、场外（受击框左沿 > `WIDE_BOARD_WIDTH` 不吃伤害）。
## 蹦极、冰车等还没移植的相位，等对应僵尸接进来再补。
## 位表见 `DamageRangeFlags`，调用方传数据表里的 `damage_flags`。
func effected_by_damage(damage_flags: int) -> bool:
	if not (damage_flags & DamageRangeFlags.DYING) and not is_alive():
		return false
	## 原版：带 `ONLY_MINDCONTROLLED` 的伤害只打被策反的，**打中了还要继续走后面的相位判定**
	if damage_flags & DamageRangeFlags.ONLY_MINDCONTROLLED:
		if not mind_controlled:
			return false
	elif mind_controlled:
		return false
	## 僵王：只有低头的三个相位吃伤害（原版 `EffectedByDamage()` 按 `mBossPhase` 拦）
	if boss != null:
		return is_alive() and boss.is_vulnerable()
	## 原版：`PHASE_POLEVAULTER_IN_VAULT` / `PHASE_RISING_FROM_GRAVE` 要 `DAMAGES_OFF_GROUND` 才吃伤害
	if (state == State.VAULT or state == State.RISE) \
			and not (damage_flags & DamageRangeFlags.OFF_GROUND):
		return false
	## 原版：潜水僵尸跳水中（`PHASE_SNORKEL_INTO_POOL`）只吃 `DAMAGES_OFF_GROUND`
	if pool != null and pool.is_jump_phase() and not (damage_flags & DamageRangeFlags.OFF_GROUND):
		return false
	## 原版：潜水僵尸潜在水里（`submerged = mInPool && !mIsEating`）只吃 `DAMAGES_SUBMERGED`
	## 的伤害 —— 直飞豌豆从头顶飞过，投掷 / 地雷 / 爆炸才打得中
	if is_submerged() and not (damage_flags & DamageRangeFlags.SUBMERGED):
		return false
	## 气球：飞行段只吃 `DAMAGES_FLYING`；炸开那一段只吃 `DAMAGES_OFF_GROUND`（原版同一份相位表）
	if balloon != null:
		if balloon.is_flying_phase():
			return (damage_flags & DamageRangeFlags.FLYING) != 0
		if balloon.is_popping():
			return (damage_flags & DamageRangeFlags.OFF_GROUND) != 0
	## 矿工：地下只吃 `DAMAGES_UNDERGROUND`，钻出那 1.3 秒只吃 `DAMAGES_OFF_GROUND`
	if digger != null:
		if digger.is_underground():
			return (damage_flags & DamageRangeFlags.UNDERGROUND) != 0
		if digger.is_rising_phase():
			return (damage_flags & DamageRangeFlags.OFF_GROUND) != 0
	## 小丑：`POPPING` 段原版 `TakeDamage()` 直接 return（只放行 18 = OFF_GROUND | FLYING 的伤害）
	if jackbox != null and jackbox.is_popping():
		return (damage_flags & (DamageRangeFlags.OFF_GROUND
				| DamageRangeFlags.FLYING)) != 0
	## 蹦极：原版只有落到目标格（`AT_BOTTOM`）与抓取段吃伤害，其他相位整段免疫
	if bungee != null and not bungee.is_hittable():
		return false
	## 巨人扔出的小鬼：腾空段只吃 `DAMAGES_OFF_GROUND`（原版 `PHASE_IMP_GETTING_THROWN`）
	if imp != null and imp.is_thrown() and not (damage_flags & DamageRangeFlags.OFF_GROUND):
		return false
	## 原版：`mZombieType != ZOMBIE_BOBSLED && GetZombieRect().mX > WIDE_BOARD_WIDTH` → 场外不挨打
	if get_zombie_rect().position.x > BOARD_WIDTH:
		return false
	## 原版结尾两条：飞行伤害只认 `IsFlying()`，地面伤害只认「没飞、没潜、没钻地」
	if (damage_flags & DamageRangeFlags.FLYING) != 0 and is_flying():
		return true
	return (damage_flags & DamageRangeFlags.GROUND) != 0 and not is_flying() \
			and not is_submerged()


## 爆炸前把部件全打飞（原版 `Zombie::DropAllParticles(true)`）：只补手臂与头
##
## 盾 / 盔 / 杆 / 旗原版也在里面，但那些走各自的死亡流程（掉地演出），
## 已由 `die()` / `mow_down()` 负责；这里只处理还会留在身体上、炸完就被抹掉的部件。
func drop_all_particles(has_body: bool = true) -> void:
	if not has_body or not is_alive():
		return
	if definition != null and not definition.can_lose_body_parts():
		return
	if _has_arm:
		_drop_arm()
	if _has_head:
		_drop_head()


## 本体直伤（原版 `TakeDamage(..., 9)` = `DAMAGE_BYPASSES_SHIELD | DAMAGE_DOESNT_CAUSE_FLASH`）
##
## 残血流失 / 无头僵尸撞线走这条：不经护盾 / 头盔、不闪白；打完仍按 `UpdateDamageStates()` 判掉部件。
func take_body_damage(amount: int, damage_type: StringName = DamageKeys.TYPE_LOSS) -> int:
	return take_damage(DamageKeys.create(amount, null,
			Entity.DamageFlag.BYPASSES_SHIELD | Entity.DamageFlag.NO_FLASH, damage_type))


## 受伤修饰（继承钩子）：护盾 → 头盔 → 本体，返回真正打到本体血量的量
##
## 原版 `Zombie::TakeDamage()` 的扣除顺序；`BYPASSES_SHIELD` 直接打本体，
## `HITS_SHIELD_AND_BODY` 让护盾与本体各吃满额（铁网门 / 烧死的 18U），
## `ARMOR_ONLY` 让护甲吃完即止（保龄球打路障 / 铁桶，余量不落本体）。
## 气球在飞行段先吃 20 点飞行血，溢出才落到本体。
## 护甲把这一发吃干净（返回 0）时本体血量不动，也不会掉胳膊 / 掉头 —— 那在 `_on_damaged()` 里判。
func _modify_damage(damage: Dictionary) -> int:
	var amount := DamageKeys.amount(damage)
	## 僵王：血量封在 1，且只有易伤窗口吃伤害（原版 `BossModifyDamage()`）
	if boss != null:
		return boss.modify_damage(amount)
	## 气球：先吃气球血（原版 `TakeDamage()` 里 `if (IsFlying()) TakeFlyingDamage()` 排在最前）
	if balloon != null and balloon.is_flying_phase():
		var remaining_fly := balloon.take_flying_damage(amount)
		if remaining_fly < amount:
			DamageKeys.add_hit_layer(damage, &"balloon")
		amount = remaining_fly
		if amount <= 0:
			return 0
	if DamageKeys.has_flag(damage, Entity.DamageFlag.BYPASSES_SHIELD):
		return amount
	var remaining := amount
	var armor_hit := false
	if shield_health > 0:
		var shield_before := shield_health
		remaining = _take_shield_damage(remaining)
		if shield_health < shield_before:
			armor_hit = true
			DamageKeys.add_hit_layer(damage, &"shield")
		if DamageKeys.has_flag(damage, Entity.DamageFlag.HITS_SHIELD_AND_BODY):
			remaining = amount
	if remaining > 0 and helmet_health > 0:
		var helmet_before := helmet_health
		remaining = _take_helm_damage(remaining)
		if helmet_health < helmet_before:
			armor_hit = true
			DamageKeys.add_hit_layer(damage, &"helm")
	## 只吃护甲的一发（保龄球打路障 / 铁桶）：护甲吃完即止，余量不落到本体
	if armor_hit and DamageKeys.has_flag(damage, Entity.DamageFlag.ARMOR_ONLY):
		return 0
	return remaining


## 扣血后的宿主反应（继承钩子）：按实际吃伤害的层闪白、认领附加效果、本体掉血再判掉部件
##
## 顺序照原版：`TakeDamage()` 里先亮受击层，`Projectile::DoImpact()` 之后才 `ApplyChill()`
## （首次冰冻的 `flash_all()` 要压在我们的受击闪白之后）。
func _on_damaged(damage: Dictionary) -> void:
	var applied := int(damage.get(DamageKeys.APPLIED, 0))
	if not DamageKeys.has_flag(damage, Entity.DamageFlag.NO_FLASH):
		_play_hit_flash(DamageKeys.has_hit_layer(damage, &"shield"),
				DamageKeys.has_hit_layer(damage, &"helm"), applied > 0)
	if applied > 0 and boss == null:
		_update_damage_states()
	## 附加效果：减速骑在伤害上（寒冰豌豆），是字典的顶层键 `pvz:chill`；
	## 护甲吃干净也照样减速（原版 chill 与扣血分开结算）
	if damage.has(DamageKeys.CHILL):
		var seconds := DamageKeys.effect_seconds(damage, DamageKeys.CHILL)
		apply_chill(seconds if seconds > 0.0 else CHILL_SECONDS)
	if damage.has(DamageKeys.BUTTER):
		var butter_seconds := DamageKeys.effect_seconds(damage, DamageKeys.BUTTER)
		apply_butter(butter_seconds if butter_seconds > 0.0 else BUTTER_SECONDS)


## 坚果保龄球命中（原版 `Plant::UpdateBowling()` 的 `FindTargetZombie` 分支）：
##   · 铁网门（且坚果已在换行途中）→ 1800（直接穿门打本体，门和本体一起扣）；
##   · 其他护盾（报纸 / 梯子，或直着滚撞到的门）→ 只扣护盾 400（`ARMOR_ONLY`，余量不落本体）；
##   · 有头盔 → 只扣头盔 900（铁桶 1100 要撞两下才掉，第三次才死）；
##   · 都没有 → 本体 1800。
## 全部走 `take_damage()` 这一条管线：受击闪白 / 模组事件 / 伤害数字都照常，
## 不需要在这里补表现回调。
## [param source] 伤害来源（滚过来的坚果），会进 `entity.damage` payload。
## [param bounced] 这颗坚果是不是已经在换行途中（原版 `mState != STATE_NOTREADY`）：
##   铁网门只有在**换行之后**才吃 1800（直着滚的第一次撞门仍按「只扣护盾 400」算）。
func take_bowling_hit(source: Node = null, bounced: bool = false) -> void:
	if shield_health > 0:
		if definition != null and definition.shield_kind == &"door" and bounced:
			take_damage(DamageKeys.create(1800, source,
					Entity.DamageFlag.HITS_SHIELD_AND_BODY, DamageKeys.TYPE_EXPLOSION))
		else:
			## 数量按剩余护盾夹一下：数字与结算都只算真正打在护甲上的那一截
			take_damage(DamageKeys.create(mini(400, shield_health), source,
					Entity.DamageFlag.ARMOR_ONLY, DamageKeys.TYPE_EXPLOSION))
		return
	if helmet_health > 0:
		take_damage(DamageKeys.create(mini(900, helmet_health), source,
				Entity.DamageFlag.ARMOR_ONLY, DamageKeys.TYPE_EXPLOSION))
		return
	take_damage(DamageKeys.create(1800, source, 0, DamageKeys.TYPE_EXPLOSION))


## 巨型坚果碾过（原版 `Plant::UpdateBowling()` 的 `SEED_GIANT_WALLNUT` 分支）：
## 不吃「保龄球只扣一截护甲」那套规矩，就是 1800 一次性砸下来，
## 护盾 → 头盔 → 本体依次吃满（1800 够穿掉铁网门 1100 + 本体 270）
func take_bowling_crush(source: Node = null) -> void:
	take_damage(DamageKeys.create(1800, source, 0, DamageKeys.TYPE_EXPLOSION))


## 按实际吃伤害的那一层点亮受击反馈（护甲吃干净时本体不亮）
func _play_hit_flash(shield_hit: bool, helmet_hit: bool, body_hit: bool) -> void:
	if hit_flash == null:
		return
	if shield_hit:
		hit_flash.flash_shield()
	elif helmet_hit:
		hit_flash.flash_helmet()
	elif body_hit:
		hit_flash.flash_body()


## 护盾先挨打（铁网门 1100）：破损分档换贴图，归零藏盾和门手臂、露出普通手臂
func _take_shield_damage(amount: int) -> int:
	var before := _damage_index(shield_health, shield_max_health)
	var actual := mini(shield_health, amount)
	shield_health -= actual
	if shield_health == 0:
		var kind := definition.shield_kind if definition != null else &""
		_drop_shield(before)
		## 先掉盾再发信号：读报组件的「看傻」要在报纸已经消失之后开始
		shield_depleted.emit(kind, before)
	elif definition != null:
		var after := _damage_index(shield_health, shield_max_health)
		if after != before:
			_apply_gear_texture(StringName(GEAR_TRACKS.get(definition.shield_kind, &"")),
					ZombieParticles.get_gear_texture(definition.shield_kind, after))
	return amount - actual


## 头盔挨打（路障 370 / 铁桶 1100）：破损分档换贴图，归零藏头盔、把头发放出来
func _take_helm_damage(amount: int) -> int:
	var before := _damage_index(helmet_health, helmet_max_health)
	var actual := mini(helmet_health, amount)
	helmet_health -= actual
	if helmet_health == 0:
		_drop_helm(before)
	elif definition != null and definition.is_nut_helmet():
		## 坚果 / 高坚果：没有 `anim_cone` 换图轨道，裂纹由植物头自己按血量换（组件每帧轮询）
		pass
	elif definition != null:
		var after := _damage_index(helmet_health, helmet_max_health)
		if after != before:
			_apply_gear_texture(StringName(GEAR_TRACKS.get(definition.helmet_kind, &"")),
					ZombieParticles.get_gear_texture(definition.helmet_kind, after))
	return amount - actual


## 原版 `GetHelmDamageIndex()` / `GetShieldDamageIndex()`：血量 < 1/3 → 2、< 2/3 → 1
func _damage_index(current: int, maximum: int) -> int:
	if maximum <= 0:
		return 0
	if float(current) < float(maximum) / 3.0:
		return 2
	if float(current) < float(maximum) * 2.0 / 3.0:
		return 1
	return 0


## 头盔掉落（原版 `DropHelm()`）：藏 `Anim_cone` / `Anim_bucket`，露出 `Anim_hair`，喷掉落粒子
func _drop_helm(damage_index: int) -> void:
	if definition == null:
		return
	var kind := definition.helmet_kind
	## 坚果 / 高坚果头盔：植物头就是头盔，原版 `DropHelm()` 只把 `mSpecialHeadReanim` 摘掉，
	## 不藏 anim_cone、不露头发、也不喷掉落粒子
	if definition.is_nut_helmet():
		if zombotany != null:
			zombotany.break_head()
		return
	var track := StringName(GEAR_TRACKS.get(kind, &""))
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator != null:
		if track != &"":
			var hidden: Array[StringName] = [track]
			zombie_animator.remove_shown_prefix(track)
			zombie_animator.add_hidden_prefixes(hidden)
			zombie_animator.set_texture_override(track, null)
		zombie_animator.remove_hidden_prefix(&"Anim_hair")
	ZombieParticles.drop_gear(self, kind, damage_index)


## 护盾掉落（原版 `DetachShield()` + `DropShield()`）：按盾种恢复手臂、喷掉落粒子
func _drop_shield(damage_index: int) -> void:
	if definition == null:
		return
	var kind := definition.shield_kind
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator != null:
		if kind == &"newspaper":
			## 报纸 + 拿着报纸的手一起藏，露出被挡住的左小臂（`SetupReanimLayers()` 的默认隐藏）
			zombie_animator.remove_shown_prefix(&"Zombie_paper_paper")
			zombie_animator.remove_shown_prefix(&"Zombie_paper_hands")
			zombie_animator.add_hidden_prefixes(NEWSPAPER_HIDDEN)
			for prefix: StringName in NEWSPAPER_NORMAL_ARMS:
				zombie_animator.remove_hidden_prefix(prefix)
			zombie_animator.set_texture_override(&"Zombie_paper_paper", null)
		elif kind == &"door":
			zombie_animator.remove_shown_prefix(&"Anim_screendoor")
			zombie_animator.add_hidden_prefixes(DOOR_HIDDEN)
			for prefix: StringName in DOOR_NORMAL_ARMS:
				zombie_animator.remove_hidden_prefix(prefix)
			zombie_animator.set_texture_override(&"Anim_screendoor", null)
		elif kind == &"ladder":
			## 梯盾被打碎：梯子没了，藏掉扛梯部件，之后按普通僵尸走 / 啃
			## （原版 `DetachShield()`；不打掉落粒子，梯子直接消失）
			_ladder_detached = true
			_hide_carried_ladder()
	ZombieParticles.drop_gear(self, kind, damage_index)


## 破损贴图覆盖：走 `AssetRegistry`，每帧由 `ZombieAnimator` 按回 track
func _apply_gear_texture(track: StringName, path: String) -> void:
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator == null or track == &"":
		return
	zombie_animator.set_texture_override(track,
			AssetRegistry.get_texture(path) if path != "" else null)


func get_helmet_health() -> int:
	return helmet_health


func get_shield_health() -> int:
	return shield_health


func _update_damage_states() -> void:
	if health == null or not health.is_alive():
		return
	## 原版 `CanLoseBodyParts()`：冰车 / 蹦极 / 投石车 / 巨人 / 僵王 / 飞行 / 雪橇队不掉部件
	if definition != null and not definition.can_lose_body_parts():
		return
	if _has_arm and is_body_below(2, 3):
		_drop_arm()
	if _has_head and critical != null and critical.is_below_critical():
		_drop_head()


## 原版 `DropArm()`：门 / 报纸僵尸永远不许掉胳膊（盾型一直留着，哪怕盾已经掉了）
func can_drop_arm() -> bool:
	if definition == null:
		return false
	if definition.shield_kind == &"door" or definition.shield_kind == &"newspaper":
		return false
	return true


## 原版整数除法口径：`mBodyHealth < mBodyMaxHealth * 分子 / 分母`
## （`270 * 2 / 3 = 180` 时 180 不掉、179 才掉，与 `ratio < 2/3` 差一血的部分对齐）
func is_body_below(numerator: int, denominator: int) -> bool:
	if health == null or denominator <= 0:
		return false
	@warning_ignore("integer_division")
	var threshold := health.maximum * numerator / denominator
	return health.current < threshold


## 掉胳膊：藏**下臂 + 手**、大臂留着换断口贴图（原版 `SetupReanimForLostArm()`），
## 同时喷手臂粒子 + `limbs_pop`（原版同函数尾部 + `DropArm()` 的 `FOLEY_LIMBS_POP`）
func _drop_arm() -> void:
	if not can_drop_arm():
		return
	_has_arm = false
	var parts := _lost_arm_parts()
	var hidden: Array[StringName] = []
	for prefix: StringName in parts["hidden"]:
		hidden.append(prefix)
	_add_hidden_prefixes(hidden)
	## 大臂不藏，只把贴图换成断口（原版同函数的 `SetImageOverride`；舞王没有断口贴图）
	if StringName(parts["upper"]) != &"":
		_apply_gear_texture(StringName(parts["upper"]), String(parts["upper_broken"]))
	## 原版 `DropArm()`：水里不喷手臂粒子（`!mInPool`），只把胳膊从画面上摘掉
	if not is_in_pool():
		ZombieParticles.drop_arm(self, StringName(parts["particle"]))


## 本类型的掉胳膊部件表：原版 `SetupReanimForLostArm()` 的 switch；
## 目前只接共用 `Zombie.reanim` 的 default 分支与撑杆跳，其余特殊种等各自行为移植
func _lost_arm_parts() -> Dictionary:
	if definition != null and definition.is_pole_vaulter():
		return LOST_ARM_POLE_VAULTER
	if definition != null and definition.is_football():
		return LOST_ARM_FOOTBALL
	if definition != null and definition.is_dancer():
		return LOST_ARM_DANCER
	if definition != null and definition.is_backup_dancer():
		return LOST_ARM_BACKUP_DANCER
	return LOST_ARM_DEFAULT


## 掉头：藏 `anim_head` / `anim_hair` / `anim_tongue`（原版 `SetupReanimForLostHead()`），
## 同时喷头部粒子 + `limbs_pop`（原版 `DropHead()` 末尾）
##
## 原版 `DropHead()` 里还有三件：`StopZombieSound()`（停掉嘴里那声低吼）、
## `DropLoot()`（战利品当场掉，不等倒地）、换红眼「带伤口」的头贴图。
func _drop_head() -> void:
	_has_head = false
	_add_hidden_prefixes(LOST_HEAD_PREFIXES)
	## 植物僵尸（原版 `DropHead()` 的 `mSpecialHeadReanim != nullptr` 分支）：不喷僵尸头粒子，
	## 植物头留在头顶继续走（豌豆 / 机枪 / 辣椒 / 窝瓜的头都没了才停手，见组件）
	if zombotany != null:
		zombotany.on_head_lost()
		request_loot(&"head")
		return
	ZombieParticles.drop_head(self)
	_apply_head_override(true)
	request_loot(&"head")


## 给部件遮罩追加隐藏前缀（掉头 / 掉胳膊这类运行时变化；静态遮罩仍归 `ZombieDef`）
func _add_hidden_prefixes(prefixes: Array[StringName]) -> void:
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator == null:
		return
	zombie_animator.add_hidden_prefixes(prefixes)
#endregion


#region 进屋
## 走到棋盘边缘（原版 `CheckForBoardEdge()` → `Board::ZombiesWon()`）：信号只发一次
##
## 停掉行走与啃食组件，剩下的交给宿主（`BattleManager` 订阅 `reached_house` 判负）。
func on_reached_house() -> void:
	if _house_reached:
		return
	_house_reached = true
	if walk != null:
		walk.passive = true
	if eat != null:
		eat.set_process(false)
	if vault != null:
		vault.set_process(false)
	reached_house.emit()
#endregion


#region 收场
## 默认收场：按原版 `PlayDeathAnim()` 切 `death`（24~30 fps、混 0.2 秒），播完停在末帧，
## 再按 `UpdateDeath()` 让尸体停 0.9 秒、最后 0.1 秒淡出才移除
func _play_default_death() -> void:
	state = State.DIE
	## 被碾 / 被烧：原版 `DieWithLoot()` 是整只立刻消失（尸体已经换成炭黑的那具了）
	if _mowed or _burned:
		_dispose()
		return
	## 原版 `Zombie::Die()`：撑杆跳还在 PRE_VAULT 就被打死时，先 `DropZombiePole()` 把杆甩出去、
	## `DropPole()` 藏杆并回到普通攻击框，再按 `theBlendTime = 0` 进倒地
	var pole_dropped := false
	if definition != null and definition.is_pole_vaulter() and not _vaulted:
		_vaulted = true
		pole_dropped = true
		var pole_animator := animator as ZombieAnimator
		if pole_animator != null:
			pole_animator.add_hidden_prefixes(VAULT_POLE_TRACKS)
		ZombieParticles.drop_pole(self)
	## 原版 `Zombie::HasShadow()`：进入倒地阶段就不再画影子
	if shadow != null:
		shadow.visible = false
	## 在水里淹死：原版 `PlayDeathAnim()` 改播 `anim_waterdeath`（只有普通系有这条），
	## 沉下去后不留尸体（`mZombieFade = 10` → 0.1 秒就淡完）
	_swimming = false
	var drown := _in_pool and anim_state != null and anim_state.has_state(ANIM_DIE_WATER)
	var die_state := ANIM_DIE_WATER if drown else _pick_death_state()
	## 倒地是动画状态机的终态（`locked`）：播完停在末帧，普通切换打不动
	## 超长倒地不走 `get_death_anim_rate()`，原版写死 14 fps
	var rate := SUPERLONG_DEATH_RATE if die_state == ANIM_DIE_LONG else get_death_anim_rate()
	var speed := rate / REANIM_FPS
	var blend := 0.0 if pole_dropped else TRANSITION_BLEND_SECONDS
	if not play_state(die_state, false, false, speed, blend):
		_dispose()
		return
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator != null:
		zombie_animator.set_attachments_visible(false)
		## 水面波纹不跟着尸体走（原版倒地不再画 water tracks）
		if _in_pool:
			zombie_animator.remove_shown_prefix(&"Zombie_whitewater")
			zombie_animator.remove_shown_prefix(&"Zombie_whitewater2")
	if anim_state != null and not anim_state.state_finished.is_connected(_on_animation_state_finished):
		anim_state.state_finished.connect(_on_animation_state_finished)
	## 动画信号兜底：播放器停着 / 场景里没有 death 时不会来信号，到点直接清
	if is_inside_tree():
		get_tree().create_timer(_death_sequence_seconds(speed)).timeout.connect(_dispose)


## 倒地三选一（原版 `Zombie::PlayDeathAnim()` 的 `aDeathAnimHit`）：
## 先判超长倒地（命中 99 且门槛全过），再 `> 50` 换 `death2`，否则普通 `death`。
## 这两段不是每种僵尸都有（冰车 / 投石车 / 蹦极本来就没有 death），状态没登记就退回 `die`。
func _pick_death_state() -> StringName:
	var roll := randi() % 100
	if roll == 99 and _can_play_superlong_death():
		return ANIM_DIE_LONG
	if roll > 50 and anim_state != null and anim_state.has_state(ANIM_DIE_2):
		return ANIM_DIE_2
	return ANIM_DIE


## 原版 `aCanDoSuperLongDeath = HasFinishedAdventure() || mBoard->mLevel > 5`，
## 另要 `mChilledCounter == 0` 且 `CountZombiesOnScreen() <= 5`。
## 本作僵尸拿不到棋盘级 `mLevel`，用个人档关卡近似（二周目恒真）——差异见 `模块/僵尸.md` §6。
func _can_play_superlong_death() -> bool:
	if anim_state == null or not anim_state.has_state(ANIM_DIE_LONG):
		return false
	if is_chilled():
		return false
	if _count_zombies_on_screen() > SUPERLONG_DEATH_MAX_ZOMBIES:
		return false
	var profile := UserManager.get_current_profile()
	if profile == null:
		return false
	return profile.finished_adventure > 0 or profile.level > 5


## 原版 `Board::CountZombiesOnScreen()`：有头、没死 / 没在倒地、没被魅惑的场上僵尸
func _count_zombies_on_screen() -> int:
	var parent := get_parent()
	if parent == null:
		return 0
	var count := 0
	for child: Node in parent.get_children():
		var other := child as Zombie
		if other == null or other == self:
			continue
		if other.is_alive() and other.has_head() and not other.is_mind_controlled():
			count += 1
	return count


## 从切倒地到实体消失的秒数：倒地动画本身 + 尸体停留淡出 + 余量（兜底计时用）
func _death_sequence_seconds(speed: float) -> float:
	var length := 0.0
	if animator is ZombieAnimator:
		length = (animator as ZombieAnimator).get_current_animation_length()
	return length / maxf(speed, 0.01) + _death_fade_seconds() + DIE_FALLBACK_MARGIN


## 尸体停留 + 淡出的总时长：陆地 0.9 秒停留 + 0.1 秒淡出；
## 水里原版 `mZombieFade = 10`，整只 0.1 秒就化掉，只剩一圈水花
func _death_fade_seconds() -> float:
	return DEATH_FADE_ALPHA_SECONDS if _in_pool else DEATH_FADE_SECONDS


## 状态机报「一次性状态播完」：倒地收场；潜水僵尸上浮播完接啃食
func _on_animation_state_finished(finished_state: StringName) -> void:
	if finished_state == ANIM_DIE or finished_state == ANIM_DIE_WATER \
			or finished_state == ANIM_DIE_2 or finished_state == ANIM_DIE_LONG:
		_start_death_fade()
	elif finished_state == ANIM_SURFACE and state == State.EAT and is_alive():
		play_state(ANIM_EAT, false, false, AnimationStateMachine.NO_SPEED, 0.0)


## 原版 `UpdateDeath()` 的 `mZombieFade = 100`：尸体按倒地末帧停住，最后一小段才淡出
func _start_death_fade() -> void:
	if _death_fade_started:
		return
	_death_fade_started = true
	_death_fade_left = _death_fade_seconds()
	_apply_death_fade()


## 每帧递减尸体停留计数：1 秒 → 0，计数到 0 才 `DieNoLoot()`（= `_dispose()`）
func _advance_death_fade(delta: float) -> void:
	if not _death_fade_started or _death_fade_left <= 0.0:
		return
	_death_fade_left = maxf(_death_fade_left - delta, 0.0)
	_apply_death_fade()
	if _death_fade_left <= 0.0:
		_dispose()


## 原版 `DrawReanim()`：`alpha = ClampInt(255 * mZombieFade / 10, 0, 255)`
## → 前 0.9 秒整只不透明，最后 0.1 秒线性淡到 0
func _apply_death_fade() -> void:
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator == null:
		return
	zombie_animator.set_body_alpha(_death_fade_left / DEATH_FADE_ALPHA_SECONDS)


## 灰烬：本体与影子整只隐藏，换成炭黑尸体，然后立刻移除（原版 `ApplyBurn()` 的换尸体分支）
##
## 掉盔甲 / 清冰冻 / 置 `_burned` 在 `apply_burn()` 里（那是烧的结算）；
## 这里只管「画面怎么收」，别的来源也可以直接 `die(DeathMethods.ASH)`。
func _play_ash_death() -> void:
	state = State.DIE
	if shadow != null:
		shadow.visible = false
	if walk != null:
		walk.passive = true
	if eat != null:
		eat.set_process(false)
	if vault != null:
		vault.set_process(false)
	if hit_flash != null:
		hit_flash.set_process(false)
	if animator != null:
		animator.visible = false
	_spawn_charred()
	_dispose()


## 碾压：推车那条路（`mow_down()`）先演完翻滚，末尾才 `die(CRUSH)`，到这里只剩收场；
## 直接 `die(DeathMethods.CRUSH)` 时补一段翻滚再消失（原版 `Squish()` 的载具碾过）
func _play_crush_death() -> void:
	if _mowed or is_boss():
		_dispose()
		return
	_begin_mow()


func _log_tag() -> String:
	return "Zombie"
#endregion
