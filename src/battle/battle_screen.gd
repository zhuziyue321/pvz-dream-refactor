extends Control
## 战斗场景：进关后的装配宿主。
##
## 职责只有三件（**战斗实体不在这里**）：
##   1. 按本关数据实例化**地图场景**（`scene.map_scene`，一图一个）并摆进 `MapSlot`；
##      装配交给 `BattleManager` —— 它调地图自己的 `BattleMap.activate()`
##      （见 `docs/模块/战斗.md` §2）；
##   2. 实例化**战斗 HUD**（`src/battle/hud/battle_hud.tscn`，原版那一圈 UI：卡槽 / 铲子 /
##      菜单 / 波次进度条 / 大字提示），把 `SeedBank` 交给它；暂停 / 失败结算这些
##      全屏面板挂在 `Overlay` 上（原版对应 NewOptionsDialog / 结算面板）；
##   3. 给关卡流程提供原子能力（选卡自动放行 / 结算 / 战斗段执行器），
##      再用 `BattleTimelineRunner` 跑 `BattleLevel.run_flow()`（流程写在关卡脚本里）。
##
## 天降阳光也是一个挂在场景里的节点：`SunLayer`（世界层，坐标 = 原版 800x600 棋盘坐标）
## + `SunLayer/SkySunSpawner`（节拍与生成，见 `docs/模块/阳光.md`）。
## 本脚本只负责把管理器 / 场景数据 / 阳光层交给它，并在窗口尺寸变化时跟着棋盘重新摆位。
##
## 层级照 Dream（`main_game_base.tscn` 的 `Suns` 4002 + `canvas_layer_card_slot.gd` 战斗期
## `layer = -1`）：世界层 `SunLayer`（阳光 4002）→ `HudLayer`（CanvasLayer -1：卡槽栏 / 铲子
## 按钮 / 菜单木牌 / 进度条）→ `UILayer`（CanvasLayer 10：手持物 4092 / 选卡 / 暂停 / 结算 4096）。
## 原版 `Coin` 走 `RENDER_LAYER_COIN_BANK`(600000)：在卡槽栏（`RENDER_LAYER_UI_BOTTOM` 100000）
## 之上、暂停类 `RENDER_LAYER_UI_TOP`(700000) 之下 —— 所以阳光必须盖住卡槽，但让给全屏面板。
## `z_index` 只在同一个 CanvasLayer 内比较，跨层只看 `layer`。
##
## 战斗画面上不挂自造文字：原版只有卡槽数字 / 菜单木牌字 / `APPROACHING` `FinalWave` 图片，
## 所以本脚本不再往 HUD 甩「已拿起」「第 N 波」这类提示。唯一的一段文字是原版进关时的
## `HOUSE_NAME` 档（「{用户名}的房子」，见 `_create_house_name_notice()`）。
##
## 出怪：`ZombieSpawner` 订阅管理器的 `wave_started`，按 `ZombieWaves` 算出的清单放僵尸；
## 清场判定归 `BattleManager`（最后一波发完 + 场上无存活僵尸 → `notify_battle_cleared()`）。
##
## 进关链路：主菜单冒险过场 → `BattleLauncher.enter(entry)` → 本场景 `_ready()` 里 `take()`。
## 退出：ESC / 右上菜单按钮 → 暂停面板 → 返回主菜单；
## 胜利 / 失败由流程末尾的 `gain` 事件收尾：胜利先掉**本关战利品**（`gain_level_loot()`，
## 见 `模块/战利品.md`），玩家点开、棋盘淡出完才 `finish_level()` 写进度。
## 写完进度交给 `BattleManager.end_battle()` 发「战斗结束」事件，**本场景只在这个事件的
## 回调 `_on_battle_ended()` 里切新场景**：颁奖屏（`AwardLauncher`）/ 下一关 / 主菜单。

## 回主菜单（与 `BattleLauncher.START_MENU_PATH` 同源）
const START_MENU_SCENE := "res://src/menus/start_menu/start_menu.tscn"
## 战斗 HUD 场景（原版 `Board` 上的常驻 UI）
const HUD_SCENE := "res://src/battle/hud/battle_hud.tscn"
## 图鉴场景（战斗暂停菜单里当覆盖层叠，原版是 `AlmanacDialog` 模态子对话框）
const ALMANAC_SCENE := "res://src/menus/almanac_screen/almanac_screen.tscn"
## 选卡界面场景（原版 `SeedChooserScreen`，流程走到 `choose_card()` 时叠在 Overlay 上）
const CHOOSER_SCENE := "res://src/battle/card/seed_chooser_screen.tscn"
## 戴夫推销卡槽的「是 / 否」框（原版 `DIALOG_STORE_PURCHASE`，见 `play_dave_sell()`）
const DAVE_SELL_DIALOG_SCENE := "res://src/battle/dave/dave_sell_dialog.tscn"
## 选卡确认 → 面板滑出 / 镜头左移开始之间的静止段（原版 `CutScene::EndSeedChooser()` 把过场时间
## 设到 `TimeSeedChoserSlideOnEnd + 10` = 4260 tick，而滑出（`TimeSeedChoserSlideOffStart` = 4500）
## 与左移（`TimePanLeftStart` = 4500）都要等到 4500 才起，差 240 tick = 0.24 秒）
const CHOOSER_CLOSE_DELAY := 0.24
## 生存模式守住一面旗后的停留（原版 `Board::FadeOutLevel()` 的 `mNextSurvivalStageCounter = 500`
## tick）：这段时间只有「更多僵尸即将到来！」，之后才重选卡、换下一阶
const SURVIVAL_INTERLUDE_SECONDS := 5.0
## HUD 刷新间隔（秒）：波次倒计时每帧变，但没必要每帧重排 Label
const HUD_REFRESH_INTERVAL := 0.1
## 出错时停留多久再回主菜单（让玩家看到原因）
const ABORT_HOLD_TIME := 2.0
## 波次音效（原版 `SOUND_AWOOGA` / `SOUND_SIREN` / `SOUND_HUGE_WAVE` / `SOUND_FINALWAVE`）
const SFX_AWOOGA := "res://pak/sounds/awooga.ogg"
const SFX_SIREN := "res://pak/sounds/siren.ogg"
const SFX_HUGE_WAVE := "res://pak/sounds/hugewave.ogg"
const SFX_FINAL_WAVE := "res://pak/sounds/finalwave.ogg"
## 失败过场音效（原版 `SOUND_LOSEMUSIC` / `SOUND_CHOMP` ×2 / `SOUND_SCREAM`）
const SFX_LOSE_MUSIC := "res://pak/sounds/losemusic.ogg"
const SFX_CHOMP := "res://pak/sounds/chomp.ogg"
const SFX_SCREAM := "res://pak/sounds/scream.ogg"
## 失败血字动画：原版 `REANIM_ZOMBIESWON`（`pak/reanim/ZombiesWon.reanim`，R2GA 烤成一条 1 秒整轴）
##
## pak 里是 `ZombiesWon.jpg` + 同名 `_` 灰度蒙版，运行时不拼：蒙版已烘进 alpha 放
## `assets/reanim/effects/zombies_won/ZombiesWon.png`（与泳池水面同一套做法）。
const ZOMBIES_WON_SCENE := "res://assets/reanim/effects/zombies_won/ZombiesWon.tscn"
const ZOMBIES_WON_ANIMATION := &"ALL_ANIMS"
## 原版 `mAnimRate = 12`，reanim 数据是 24fps → 半速（12 帧血字放大正好 1 秒）
const ZOMBIES_WON_ANIM_SPEED := 0.5
## 失败过场时间轴（原版 `CutScene.cpp` 的 `LostTime*`，单位秒 = tick / 1000）
const ZOMBIES_WON_PAN_START := 1.5          # LostTimePanRightStart
const ZOMBIES_WON_PAN_SECONDS := 2.0        # LostTimePanRightEnd - Start
const ZOMBIES_WON_CHOMP_FIRST := 5.1        # LostTimeBrainGraphicStart - 900
const ZOMBIES_WON_CHOMP_SECOND := 5.6       # LostTimeBrainGraphicStart - 400
const ZOMBIES_WON_SPLASH_AT := 6.0          # LostTimeBrainGraphicStart
const ZOMBIES_WON_SHAKE_START := 7.0        # LostTimeBrainGraphicShake
const ZOMBIES_WON_SHAKE_END := 8.0          # LostTimeBrainGraphicCancelShake
const ZOMBIES_WON_END := 11.0               # LostTimeEnd（= LostTimeBrainGraphicEnd）
## 全屏压暗：原版 `fullscreen` 轨道（alpha 0 → 0.5，12 帧 @12fps ≈ 0.92 秒）画一张满屏黑。
## 另一条 `fullscreen2` 名字不是 `fullscreen`，`Reanimation::DrawTrack()` 直接 return false，不参与合成。
const ZOMBIES_WON_FADE_ALPHA := 0.5
const ZOMBIES_WON_FADE_SECONDS := 0.9167
## 压暗在 `FADE_Z_INDEX`(4095 胜利白场) 之下、血字之上；都压在 HUD / 手持物之上
const ZOMBIES_WON_FADE_Z_INDEX := 4093
const ZOMBIES_WON_SPLASH_Z_INDEX := 4094
## 失败结算对话框右上角的「主菜单」石按钮：原版 `GameOverDialog` 构造里
## `mMenuButton->Resize(635 - mX + wideScreenOffsetX, -10 - mY + wideScreenOffsetY, 163, 46)`
## —— 对话框局部坐标换算回屏幕后就是棋盘原点 + (635, -10)
const GAME_OVER_MENU_OFFSET := Vector2(635.0, -10.0)
## 手持植物卡时，跟手预览相对鼠标的偏移（照原版 `CursorObject`）
##
## 原版 `CursorObject::Update()` 把光标框摆在鼠标 `(-25, -35)`，`Draw()` 里植物再落在框内
## `(-10, PlantDrawHeightOffset - 10 - 15)` —— 合计约 `(-35, -60)`（地面植物 heightOffset = 0）。
## 植物锚点 = 格子左上（R2GA 场景原点就是 reanim 原点），所以悬停格子中心时它正对格子。
## 缩放保持 1.0：跟手这株必须和种下去的**一样大**，原版也不缩。
const HAND_PREVIEW_OFFSET := Vector2(-35.0, -60.0)
## 教程提示条 / 箭头场景
const TUTORIAL_ADVICE_SCENE := "res://src/battle/tutorial/tutorial_advice.tscn"
## 进关「{用户名}的房子」白字（原版 `MessageWidget` 的 HOUSE_NAME 档）
const HOUSE_NAME_NOTICE_SCENE := "res://src/battle/hud/house_name_notice.tscn"
## 没有用户档时的兜底名字（与主菜单的同名常量同口径）
const PLACEHOLDER_PLAYER_NAME := "玩家"
## 「准备…安放…植物」：原版 `REANIM_READYSETPLANT`（`pak/reanim/StartReadySetPlant.reanim`），
## 由 R2GA 烤成一条整轴动画，三张字卡的出现 / 弹跳 / 缩放全在轨道里
## （转换口径见 `docs/模块/植物.md` §3，产物与其他一次性特效同放 `assets/reanim/effects/`）
const READY_SET_SCENE := "res://assets/reanim/effects/ready_set_plant/StartReadySetPlant.tscn"
## 坚果保龄球的红色发射线（原版 `IMAGE_WALLNUT_BOWLINGSTRIPE` 22x502 画在 (268, 77)）
const BOWLING_STRIPE_TEXTURE := "res://pak/images/Wallnut_bowlingstripe.png"
const BOWLING_STRIPE_POSITION := Vector2(268.0, 77.0)
## R2GA 产物里的动画名：这条 reanim 没有 `anim_*` 分段，整条时间轴就叫 `ALL_ANIMS`
const READY_SET_ANIMATION := &"ALL_ANIMS"
## 原版 `CutScene::Update()`：`AddReanimation(400, 324, RENDER_LAYER_SCREEN_FADE, REANIM_READYSETPLANT)`
## —— (400, 324) 是 reanim 自己的原点（三张字卡的偏移已烘在轨道里），按棋盘坐标量
const READY_SET_ORIGIN := Vector2(400.0, 324.0)
## 整条时间轴时长（`StartReadySetPlant.tscn` 21 帧 @12fps = 1.75 秒；原版该段 1830 tick）
const READY_SET_SECONDS := 1.75
## 原版 `SOUND_READYSETPLANT`，与字卡同时起
const READY_SET_SOUND := "res://pak/sounds/readysetplant.ogg"
## 关卡结束的战利品（原版 `Coin` 的关卡奖励那几支，见 `模块/战利品.md`）
const LOOT_SCENE := "res://src/battle/loot/loot_drop.tscn"
## 卡面场景：种子包类战利品直接掉整张卡（原版 `DrawSeedPacket()`，不套礼盒）
const PACKET_SCENE := "res://src/battle/card/seed_packet_ui.tscn"
## 砸罐子：罐子里崩出的可用种子包，落点相对罐子底边中点（卡面 50×70，左上角坐标）
const POT_PACKET_START_OFFSET := Vector2(-25.0, -215.0)
const POT_PACKET_REST_OFFSET := Vector2(-25.0, -178.0)
## 无尽砸罐子：一轮清完到下一轮罐子落下之间停多久（原版 `mNextSurvivalStageCounter = 500` 的一半，
## 本作没有那段 tick 计时，留 1 秒让「挑战更多花瓶」看得清）
const POT_ENDLESS_GAP_SECONDS := 1.0
## 压在植物 / 罐子 / 僵尸之上、HUD 之下（草坪层的道具，跟地图走）
const POT_PACKET_Z_INDEX := 3000
## 战利品掉在棋盘上的位置兜底（最后一只僵尸的位置取不到时 = 草坪中央）
const LOOT_FALLBACK_CELL := Vector2(400.0, 300.0)
## 「指植物」的箭头锚点：植物原点是脚下，往上抬到头顶（箭头悬在头顶、尖朝下）
const PLANT_ARROW_HEAD_OFFSET := Vector2(0.0, -46.0)
## 战利品在棋盘上的可落范围（点在屏幕外就点不到了）
const LOOT_BOARD_X_MIN := 80.0
const LOOT_BOARD_X_MAX := 720.0
const LOOT_BOARD_Y_MIN := 140.0
const LOOT_BOARD_Y_MAX := 540.0
## 种子包战利品落地时画多大（原版奖励就是 50x70 的整张卡，1 倍）
const LOOT_SEED_SCALE := 1.0
## 等玩家点开战利品的轮询间隔（原版奖励**不会自己消失**，这里也不设超时）
const LOOT_WAIT_STEP := 0.05
## 点开时飞散出来的币（原版 `Coin::FanOutCoins()`）：三种币各一个场景，按币种取
const COIN_SCENES := {
	&"gold": "res://src/battle/coin/gold_coin.tscn",
	&"silver": "res://src/battle/coin/silver_coin.tscn",
	&"diamond": "res://src/battle/coin/diamond_coin.tscn",
}
## 散开初速（原版 `mVelX = 5*sinθ` / `mVelY = 5*cosθ`，每 tick）
const COIN_FAN_SPEED := 5.0
## 钱袋在棋盘上的位置（原版 `UpdateCollected()` 里钱飞去的 `(49, 558)`，再补半个币的中心）
const COIN_BANK_BOARD_POS := Vector2(79.0, 580.0)
## 结算前最多等飞在路上的币多久（原版是每枚当场 `AddCoins`，这里补一个上限防卡死）
const COIN_SETTLE_MAX_WAIT := 3.0
## 小推车折的币从车头偏 (40, 40) 冒出来（原版 `Board::Update()` 的 `mScoreNextMowerCounter` 段）
const MOWER_COIN_OFFSET := Vector2(40.0, 40.0)
## 僵尸掉钱（原版 `Board::DropLootPiece()`）：`Rand(30000)` 落在按僵尸价值放大的区间里
const ZOMBIE_COIN_DROP_RANGE := 30000
## 累计概率阈值（原版 `aChocolateChance + 250` / `+ 2500`；本作没有禅境花园 / 巧克力 / 商店升级，
## 所以盆栽与巧克力两支恒为 0，「钻石」那一支退回金币）
const ZOMBIE_COIN_GOLD_CHANCE := 250
const ZOMBIE_COIN_SILVER_CHANCE := 2500
## 首周目第 11 关（2-1）第 6 波后的第一枚钱必掉（原版把 `aDropHit` 直接写 1000）
const ZOMBIE_COIN_FIRST_LEVEL := 11
const ZOMBIE_COIN_FIRST_WAVE := 5
const ZOMBIE_COIN_FIRST_HIT := 1000
## 雪人僵尸倒地必掉的钻石数（原版 `DropLoot()`：`COIN_DIAMOND` × 4）
const YETI_DIAMOND_COUNT := 4
## 2-1 第一次捡到金 / 银币时的底部小提示（原版 `Coin::Collect()` 里的
## `DisplayAdvice(_S("[ADVICE_CLICKED_ON_COIN]"), MESSAGE_STYLE_HINT_FAST)`；
## 中文取自 `../Dream/data/strings/lawn_strings.txt`）
const COIN_ADVICE_TEXT := "存钱来买更酷的道具吧！"
## 钱从僵尸胸前偏左冒出来（原版 `AddCoin(aCenterX - 40, aCenterY, ...)`）
const ZOMBIE_COIN_OFFSET := Vector2(-40.0, 0.0)
## 掉在草坪上时落点高度的上下限（原版 `mGroundY` 钳在 80~521）
const COIN_GROUND_Y_MIN := 80.0
const COIN_GROUND_Y_MAX := 521.0
## 落地高度 = 出生点 + 45 + Rand(20)（原版 `COIN_MOTION_COIN`）
const COIN_GROUND_DROP := 45.0
const COIN_GROUND_JITTER := 20
## 小烦恼关（原版 `IsLittleTroubleLevel()`：冒险第 25 关 / 挑战「小烦恼」）只有 1/4 掉
const LITTLE_TROUBLE_LEVEL := 25
## 点开后棋盘淡出的总时长（原版 `mBoardFadeOutCounter = 600` tick）
const LOOT_FADE_SECONDS := 6.0
## 淡出里「转白」的那一段（原版 `DrawFadeOut()` 只取 counter 200..0）
const LOOT_FADE_WHITE_SECONDS := 2.0
## 淡出中途补一口 `SOUND_LIGHTFILL`（原版 counter == 300 那一拍，纸条关不播）
const LOOT_LIGHTFILL_AT := 3.0
## 没用掉的小推车换金币：200 tick 后开换、每 40 tick 一辆（原版 `mScoreNextMowerCounter`）
const MOWER_COIN_FIRST_DELAY := 2.0
const MOWER_COIN_INTERVAL := 0.4
## 首周目这几关还不给推车换钱（原版 `CanDropLoot()`：冒险要到第 11 关）
const MOWER_COIN_MIN_LEVEL := 11
## 白场层号（压在战利品上面；颁奖屏已经是独立场景，不再叠在这一层）
const FADE_Z_INDEX := 4095
## 战利品落地那一拍的音效（原版 `FOLEY_SPAWN_SUN`，pak 没有对应 foley，用清脆的 chime）
const SFX_LOOT_SPAWN := "res://pak/sounds/chime.ogg"
## 胜利音效（原版 `Board::FadeOutLevel()` → `FOLEY_WINMUSIC`，玩家点开战利品后才响）
const SFX_WIN_MUSIC := "res://pak/sounds/winmusic.ogg"
## 淡出中途 / 推车换钱的音效（原版 `SOUND_LIGHTFILL` / `SOUND_POINTS`）
const SFX_LIGHTFILL := "res://pak/sounds/lightfill.ogg"
const SFX_POINTS := "res://pak/sounds/points.ogg"

@onready var _map_slot: Control = $MapSlot
@onready var _sun_layer: Control = $SunLayer
@onready var _sun_spawner: SkySunSpawner = $SunLayer/SkySunSpawner
@onready var _camera: BattleCamera = $BattleCamera
@onready var _hud_slot: Control = $HudLayer/HudSlot
@onready var _ui_layer: CanvasLayer = $UILayer
@onready var _overlay: Control = $UILayer/Overlay
@onready var _pause_dialog: OptionsDialog = $UILayer/Overlay/PauseDialog
## 暂停菜单里的「重新开始 / 主菜单」确认框（原版 `DIALOG_CONFIRM_RESTART` / `DIALOG_CONFIRM_BACK_TO_MAIN`）
@onready var _confirm_dialog: PvzConfirmDialog = $UILayer/Overlay/ConfirmDialog
@onready var _result_panel: PanelContainer = $UILayer/Overlay/ResultPanel
@onready var _result_label: Label = $UILayer/Overlay/ResultPanel/VBox/ResultLabel
@onready var _result_button: Button = $UILayer/Overlay/ResultPanel/VBox/ResultButton
## 失败结算（原版 `GameOverDialog`：石板对话框 + 右上角「主菜单」石按钮）
@onready var _game_over_dialog: Control = $UILayer/Overlay/GameOverDialog
@onready var _game_over_retry: PvzStoneButton = $UILayer/Overlay/GameOverDialog/Retry
@onready var _game_over_menu: PvzStoneButton = $UILayer/Overlay/GameOverMenu
@onready var _abort_label: Label = $UILayer/Overlay/AbortLabel

## 进关参数（`AdventureProgress.build_entry()` 的形状）
var _entry: Dictionary = {}
## 本关场景设置（地形 / 昼夜 / 底图 / 地图场景）
var _scene_setting: BattleSceneSetting = null
## 本关定义（参数 + run_flow + 钩子）
var _level_def: BattleLevel = null
## 本关地图（`scene.map_scene`；装配由战斗管理器调 `BattleMap.activate()` 完成）
var _map: BattleMap = null
## 战斗 HUD（原版那一圈常驻 UI）
var _hud: BattleHud = null
## 手持物系统（植物卡 / 铲子 / 以后的道具都从这里拿在鼠标上）
var _hand: HandSystem = null
## 玉米加农炮的防误点：点炮身那一拍的时间 / 位置（原版 `mCobCannonCursorDelayCounter = 30` tick、半径 100）
var _cob_aim_ms := 0
var _cob_aim_click := Vector2.ZERO
## 目标格子上的半透明幽灵（挂在草坪层里，随鼠标格子走）
var _placement_preview: PlantPlacementPreview = null
## 手持物可操作格子的四角框提示（挂地形层，见 `OperationHintOverlay`）
var _operation_hints: OperationHintOverlay = null
## 调试显示：植物 / 僵尸的碰撞箱与血量条（挂草坪层最上面，见 `EntityDebugOverlay`）
var _debug_overlay: EntityDebugOverlay = null
## 自动收集（阳光 / 钱币）：外挂节点，掉落物本体不认识这个设置（见 `AutoCollector`）
var _auto_collector: AutoCollector = null
## 「显示僵尸受伤」的伤害数字层：订阅 `entity.damaged`，僵尸本体不参与（见 `DamageNumberLayer`）
var _damage_numbers: DamageNumberLayer = null
## 原版没有的键鼠扩展（滑动收集 / 卡槽 / 铲子 / 一键收集，见 `BattleExtras`）
var _extra_input: BattleExtras = null
## 本场战斗的管理器（每场一个：流程 / 卡槽 / 地图 / 植物 / 僵尸 / 胜负都归它）
var _manager: BattleManager = null
## 出怪执行器（每场一个：订阅波次信号，把本波僵尸放进场）
var _spawner: ZombieSpawner = null
## 战斗段执行器（`battle_flow` 表里的流程实例；与 `_manager.get_flow()` 同一个对象）
var _flow: BattleFlow = null
## 出战卡槽的逻辑状态（阳光 / 冷却 / 拿起的是哪张）
var _seed_bank: SeedBank = null
## 流程驱动器
var _timeline: BattleTimelineRunner = null
## 是否已经开始切场景（防重复退出；流程协程据此自行退出）
var _leaving := false
## 是否已经结算过（`gain` 与驱动器兜底都调 `finish_level()`，这里保证只结算一次）
var _level_finished := false
## 本关掉出来的战利品（结算面板显示用；没掉 / 失败时是 null）
var _level_loot: LootDef = null
## 本关是不是重打（原版 `mIsReplay`）：掉奖励那一拍定格，结算 / 推车换钱都看它
var _level_is_replay := false
## 本关战利品入账的金币（写进通关记录；原版关卡奖励本身不给钱，模组战利品可以配）
var _level_coins := 0
## 还在飞向钱袋、尚未记账的币数（结算前要等它们落袋）
var _coins_in_flight := 0
## 本关已经掉过僵尸钱（原版 `mDroppedFirstCoin`：2-1 那枚「必掉」只给一次）
var _first_coin_dropped := false
## 本关已经弹过「存钱来买更酷的道具吧！」（原版 `mHelpDisplayed[ADVICE_CLICKED_ON_COIN]`，一局一次）
var _coin_advice_shown := false
## 最后一只僵尸倒下的位置（棋盘坐标；战利品就掉在那里，原版掉最后一只僵尸处）
var _last_zombie_death := Vector2.ZERO
## 场上还没被点开的战利品（退出关卡时要一起清掉）
var _loot_drop: LootDrop = null
## 点开战利品后的全屏白场（原版 `mBoardFadeOutCounter` 那段）
var _fade_rect: ColorRect = null
## HUD 累计时间
var _hud_accum := 0.0
## 暂停菜单里打开的图鉴覆盖层（原版 `AlmanacDialog` 的模态子对话框）
var _almanac: Control = null
## 图鉴关掉之后要不要把暂停菜单亮回来（从暂停菜单进 = 要；从选卡界面进 = 不要）
var _almanac_returns_to_pause := false
## 确认框点「是」之后要执行的动作（`restart` / `menu`；空 = 没开着）
var _confirm_action: StringName = &""
## 本场选卡界面（`choose_card()` 期间存在，确认后销毁）
var _chooser: SeedChooserScreen = null
## 教程提示条 + 箭头（1-1 首次游玩时由流程事件逐句驱动）
var _tutorial_advice: TutorialAdvice = null
## 展示僵尸阶段摆在街道上的预览群（相机归位时清掉）
var _zombie_preview: ZombiePreview = null
## 坚果保龄球发射红线（首周目 1-5 要等戴夫说到保龄球才显示）
var _bowling_stripe: TextureRect = null
## 打僵尸：墓碑放怪 / 锤子命中
var _whack: WhackAZombieDirector = null
## 打僵尸：锤子光标（UILayer，屏幕坐标）
var _hammer: HammerCursor = null
## 砸罐子：罐子层（批次 / 砸罐 / 内容放出；挂在本场景下，不占战斗管理器）
var _pots: ScaryPotDirector = null
## 砸罐子：草坪上还没捡的可用种子包（换批 / 退出时一起清）
var _pot_packets: Array[SeedPacketWidget] = []
## 我是僵尸：植物纸板盘 + 脑子导演
var _izombie: IzombieDirector = null
## 玩家是否已被允许操作草坪（教程排在开战之前，靠 `allow_operation()` 放开）
var _operation_allowed := false
## 教程等待条件用的计数：捡起的卡 / 收走的阳光
var _taken_cards: Dictionary = {}
var _sun_collect_count := 0
var _last_sun_value := -1
## 铲子教学的计数：拿起过几次铲子 / 铲掉过几株植物（累计，教程只看增量）
var _shovel_take_count := 0
var _dug_plant_count := 0
## 当前箭头指向（0 = 收起，1 = 卡，2 = 阳光，3 = 铲子）与目标
var _arrow_target := 0
var _arrow_plant_id: StringName = &""
var _arrow_sun: Sun = null
## 教程「种草」闪烁期是否已开（见 `set_tutorial_sod_flash()`）
var _sod_flash_phase := false

## 失败过场是否已经起过（`_on_battle_ended` 可能被补发，只起一次）
var _zombies_won_started := false
## 失败过场最后压在画面上的黑场（结算面板下面那层）
var _zombies_won_fade: ColorRect = null
## 教程教的是哪张卡：草皮闪烁判「手里拿的是不是它」（= 原版 `mTutorialState` 里那一步的对象）
var _tutorial_packet_plant_id: StringName = &""


func _ready() -> void:
	_result_button.pressed.connect(_return_to_menu)
	## 原版 `GameOverDialog`：页脚石按钮 = `[TRY_AGAIN]`（重开本关），
	## 右上角另挂一个 `[MAIN_MENU_BUTTON]` 石按钮（`ButtonDepress(1)` 回选关 / 主菜单）
	_game_over_retry.pressed.connect(_restart_level)
	_game_over_menu.pressed.connect(_return_to_menu)
	## 暂停菜单＝原版 `NewOptionsDialog`（战斗中那一支：图鉴 / 重开 / 主菜单 / 返回游戏）
	_pause_dialog.setup_in_game()
	## 暂停中树是停的，这块面板要自己认「暂停 / 游戏菜单」的当前绑定，改键后仍然关得掉
	_pause_dialog.close_actions.assign([KeyBindings.ACTION_PAUSE, KeyBindings.ACTION_MENU])
	_pause_dialog.closed.connect(_on_pause_closed)
	_pause_dialog.almanac_requested.connect(_open_almanac)
	_pause_dialog.restart_requested.connect(_request_restart)
	_pause_dialog.main_menu_requested.connect(_request_leave_to_menu)
	_confirm_dialog.confirmed.connect(_on_confirm_accepted)
	_confirm_dialog.canceled.connect(_on_confirm_canceled)
	_hide_overlay()
	_create_tutorial_ui()
	ModLoader.events.subscribe(CoreEvents.CARD_SELECTED, _on_card_taken_for_tutorial, 0, self)
	ModLoader.events.subscribe(CoreEvents.CARD_USED, _on_card_used_for_tutorial, 0, self)
	ModLoader.events.subscribe(CoreEvents.BATTLE_SUN_CHANGED, _on_sun_changed_for_tutorial, 0, self)

	_entry = BattleLauncher.take()
	if not _setup_level():
		return
	## 进关装配开始前：模组想换卡池 / 改出怪表 / 调参数，挂这里（level_entered 已经装配完）
	CoreEvents.emit(CoreEvents.BATTLE_PREPARING, {
		"level": int(_entry.get("level", 0)),
		"level_id": _level_def.level_id if _level_def != null else &"",
		"is_replay": bool(_entry.get("is_replay", false)),
	})
	_create_seed_bank()
	if not _create_hud():
		return
	## 能选卡的关（含首周目 1-1~1-7 —— 它们不弹选卡界面，但卡槽同样是过场里才出来）：
	## 从进关起卡槽卡片与铲子 / 菜单木牌先不画，选卡确认或 `set_seed_bank()` 时才撤
	if _level_def != null and _level_def.can_choose_cards:
		_hud.set_chooser_mode(true)
	if not _create_flow():
		return
	if not _create_manager():
		return
	## 开局预置植物要在流程起播前就摆好（过场第一帧就得看得见，见 `initial_plants`）
	_apply_initial_plants()
	_create_bowling_markers()
	_create_spawner()
	_create_sun_spawner()
	_create_bullet_collision()
	_connect_sun_requests()
	_create_hand()
	_create_whack_system()
	_create_pot_system()
	_create_izombie_system()
	_create_placement_preview()
	_create_operation_hints()
	_create_debug_overlay()
	_create_assists()
	_place_layers()
	get_viewport().size_changed.connect(_place_layers)
	_create_house_name_notice()
	_refresh_hud()
	set_process(true)
	CoreEvents.emit(CoreEvents.BATTLE_LEVEL_ENTERED, {
		"level": int(_entry.get("level", 0)),
		"level_id": _level_def.level_id if _level_def != null else &"",
		"scene_id": _scene_setting.id if _scene_setting != null else &"",
		"round": int(_entry.get("round", 1)),
		"wave_count": int(_entry.get("wave_count", 0)),
		"is_replay": bool(_entry.get("is_replay", false)),
	})
	_run_level_flow()


func _process(delta: float) -> void:
	_update_tutorial_arrow()
	_update_tutorial_sod_flash()
	if _flow == null or _leaving:
		return
	_hud_accum += delta
	if _hud_accum >= HUD_REFRESH_INTERVAL:
		_hud_accum = 0.0
		_refresh_hud()


## 键盘：`空格` = 暂停 / 继续，`Esc` = 游戏菜单（本工程里两者落到同一块暂停面板）。
##
## 原版 `Board::KeyDown()`：`RETURN` / `SPACE` → `DoPauseDialog()`（GAME PAUSED 弹窗），
## `ESCAPE` → `DoNewOptions(false)`（游戏菜单木牌面板）；本工程两种入口落到同一块暂停面板上。
## 卡槽 1~0 / 铲子 Q / 一键收集 A 这些**原版没有**的键，统一由 `BattleExtras` 自己收
## （见 `_create_assists()`），本函数只剩原版那两下。
##
## 用 `_input` 而不是 `_unhandled_input`：面板里的按钮会持有焦点，空格会被 GUI 先当成
## 「按下当前焦点按钮」吃掉，导致「空格呼出 / 恢复」时好时坏（`../Dream` 同款处理）。
func _input(event: InputEvent) -> void:
	## 图鉴覆盖层开着时 ESC 归它（它自己收起来），别再叠一层暂停菜单
	if _almanac != null:
		return
	## 有全屏模态面板叠在战斗上时按键全归它（关掉后战斗才重新收键）
	if GlobalUtils.is_modal_overlay_open():
		return
	if event.is_action_pressed(KeyBindings.ACTION_MENU):
		## 手上还拿着卡 / 铲子时 ESC 先归手持物（`HandSystem._unhandled_input` 负责放下），
		## 空手那一下才弹暂停（原版同序：`RefreshSeedPacketFromCursor()` 在前）
		if _hand != null and _hand.has_item():
			return
		accept_event()
		_toggle_pause_menu()
		return
	if event.is_action_pressed(KeyBindings.ACTION_PAUSE) and _can_pause_by_key():
		accept_event()
		_toggle_pause_menu()


## 空格只在**正式开打**后当暂停键
## （开场过场 / 选卡自动放行期间不弹暂停；原版过场里也归过场）
func _can_pause_by_key() -> bool:
	return _flow != null and _flow.phase == BattleFlow.Phase.BATTLE


#region 外挂辅助（`BattleExtras` 问的几个只读条件 / 转发）
## 滑动收集的放行条件：没在离场 / 操作已放开 / 手上没东西 / 没开暂停面板 / 没开图鉴
func _can_slide_collect() -> bool:
	if _leaving or not _operation_allowed or _almanac != null:
		return false
	if _hand != null and _hand.has_item():
		return false
	return _pause_dialog == null or not _pause_dialog.visible


## 战斗快捷键的放行条件：没在离场 / 操作已放开 / 没开选卡 / 暂停 / 图鉴
func _can_use_hotkeys() -> bool:
	if _leaving or not _operation_allowed or _almanac != null:
		return false
	return _chooser == null and (_pause_dialog == null or not _pause_dialog.visible)


## 卡槽快捷键：第 [param slot] 槽（1 起）→ HUD 的点卡同一条路
func _activate_card_slot(slot: int) -> void:
	if _hud != null:
		_hud.activate_packet(slot - 1)


## 铲子快捷键：→ HUD 的铲子按钮同一条路
func _toggle_shovel_hotkey() -> void:
	if _hud != null:
		_hud.toggle_shovel()
#endregion


#region 进关装配
## 校验进关参数、取场景 / 关卡定义、实例化地图；失败时提示并回主菜单
func _setup_level() -> bool:
	if _entry.is_empty():
		_abort("没有进关参数\n请从主菜单的冒险木牌进入")
		return false
	_scene_setting = BattleScenes.find(ModLoader.registries, _entry["scene_id"])
	if _scene_setting == null:
		_abort("场景没有登记：%s" % String(_entry["scene_id"]))
		return false
	_level_def = BattleLevels.create(ModLoader.registries,
		_entry.get("level_id", _entry.get("level", 0)))
	if _level_def == null:
		_abort("关卡定义取不到（%s）" % str(_entry.get("level_id", _entry.get("level", 0))))
		return false
	if not _create_map():
		return false
	return true


## 实例化本关地图场景并摆进 `MapSlot`（装配交给战斗管理器，保证层序：地图 < HUD < 手持物）
func _create_map() -> bool:
	if _scene_setting.map_scene.is_empty():
		_abort("场景 %s 没有地图场景" % String(_scene_setting.id))
		return false
	var instance := AssetRegistry.instantiate(_scene_setting.map_scene)
	_map = instance as BattleMap
	if _map == null:
		_abort("地图场景建不起来：%s" % _scene_setting.map_scene)
		if instance != null:
			instance.free()
		return false
	_map_slot.add_child(_map)
	return true


## 建出战卡槽：本关卡组（解锁进度 / 关卡固定卡组）+ 初始阳光
##
## 卡槽只做「显示 / 拿起 / 冷却」，种植由地图的 `Lawn` 层接（届时调 `SeedBank.try_use()`）。
func _create_seed_bank() -> void:
	var cards := _level_def.get_starting_cards(ModLoader.registries)
	if cards.is_empty():
		Log.error("战斗场景：本关没有可用卡片，卡槽只占位")
		return
	_seed_bank = SeedBank.new()
	if _level_def.conveyor_mode:
		var pool := _level_def.get_conveyor_cards(ModLoader.registries)
		var initial := _level_def.get_conveyor_initial_cards(ModLoader.registries)
		if not _seed_bank.setup_conveyor(pool, _level_def.conveyor_weights, initial,
				_level_def.conveyor_initial_delay):
			_seed_bank = null
			return
		## 僵王战：补卡翻倍 + 按场面调权重（规则写在关卡脚本 `conveyor_weight_for()`）
		_seed_bank.conveyor_interval_scale = _level_def.conveyor_interval_scale
		_seed_bank.conveyor_weight_rule = Callable(_level_def, "conveyor_weight_for")
		_seed_bank.conveyor_context = _manager
		Log.info("战斗场景：传送带卡槽就绪（卡池 %d 张 / 开局 %d 张）"
			% [pool.size(), initial.size()])
		return
	if not _seed_bank.setup(cards, _level_def.starting_sun):
		_seed_bank = null
		return
	Log.info("战斗场景：卡槽就绪（%d 张卡 / 初始阳光 %d）"
		% [cards.size(), _seed_bank.sun])


## 建战斗 HUD：卡槽 / 铲子 / 菜单 / 波次进度条 / 大字提示
func _create_hud() -> bool:
	var instance := AssetRegistry.instantiate(HUD_SCENE)
	_hud = instance as BattleHud
	if _hud == null:
		Log.error("战斗场景：HUD 场景实例化失败（%s）" % HUD_SCENE)
		if instance != null:
			instance.free()
		return false
	_hud_slot.add_child(_hud)
	_hud.setup(_seed_bank)
	## 卡槽栏的出场照原版过场：进关时整条藏在屏幕上方，选卡那一刻 / 固定卡组关的开打前才落下
	## （`CutScene::StartLevelIntro()` → `AnimateBoard()`，见 `模块/卡槽.md`）。
	## 铲子要通关 1-4 才解锁（原版 `CutScene`：`mPlayerLevelRef > 4 || mBoard->mLevel > 4` 才画）；
	## 本关本身就是 1-5 及以后时（调试直接跳关）按 `mBoard->mLevel > 4` 这一支照样画；
	## 非冒险模式（迷你游戏等）也照原版直接画
	_hud.set_shovel_enabled(_level_def.show_shovel and (_level_def.adventure_level <= 0 \
		or _level_def.adventure_level > 4 or AdventureProgress.is_shovel_unlocked()))
	_hud.packet_selected.connect(_on_packet_selected)
	_hud.packet_deselected.connect(_on_packet_deselected)
	_hud.packet_rejected.connect(_on_packet_rejected)
	_hud.menu_pressed.connect(_open_pause_menu)
	_hud.shovel_toggled.connect(_on_shovel_toggled)
	## 僵王关：进度条改画 boss 血条（常显、不画僵尸头与旗帜）
	if _level_def.is_final_boss:
		_hud.set_boss_mode(true)
	return true


## 把 HUD / 阳光层摆到棋盘位置（底图按原图比例居中，800x600 在 1066x600 视口里左沿是 133）
func _place_layers() -> void:
	if _manager == null:
		return
	var map := _manager.get_map()
	if map == null:
		return
	var origin := map.get_battle_origin()
	if _sun_layer != null:
		_sun_layer.position = origin
		_sun_layer.size = BattleMap.BOARD_SIZE
	if _hud != null:
		_hud.place_at(origin)
	_position_chooser(origin)


## 进关的「{用户名}的房子」白字：原版 `CutScene::StartLevelIntro()` 在过场一开始就
## `DisplayAdvice(aHouseMessage, MESSAGE_STYLE_HOUSE_NAME)`（2.5 秒后淡出，时长见 `HouseNameNotice`）。
##
## 原版对生存 / 挑战模式改显挑战名，那些模式还没移植，这里先只做冒险关卡。
func _create_house_name_notice() -> void:
	if _ui_layer == null:
		return
	if _level_def == null:
		return
	var is_challenge := _entry.has("challenge_index")
	if _level_def.adventure_level <= 0 and not is_challenge:
		return
	var instance := AssetRegistry.instantiate(HOUSE_NAME_NOTICE_SCENE)
	var notice := instance as HouseNameNotice
	if notice == null:
		Log.error("战斗场景：进关房屋名场景实例化失败（%s）" % HOUSE_NAME_NOTICE_SCENE)
		if instance != null:
			instance.free()
		return
	## 挂 `UILayer`（屏幕坐标）：原版 `aRect.x = -mBoard->mX` 正好抵掉棋盘平移，
	## 字钉在屏幕上，镜头右移看僵尸时不跟草坪跑（层级见 `HouseNameNotice.Z_INDEX`）
	_ui_layer.add_child(notice)
	notice.show_house_name(_level_def.display_name if is_challenge else _house_name_text())


## 进关房屋名 = 当前用户名 + 场地后缀
## （原版 `TodReplaceString(aHouseMessage, "{PLAYER}", mApp->mPlayerInfo->mName)`）
func _house_name_text() -> String:
	var profile := UserManager.get_current_profile()
	var user_name := profile.name if profile != null else PLACEHOLDER_PLAYER_NAME
	return user_name + _house_name_suffix()


## 场地后缀照原版 `CutScene::StartLevelIntro()` 按背景类型选：
## `[PLAYERS_HOUSE]`（前院）/ `[PLAYERS_BACKYARD]`（后院）/ `[PLAYERS_ROOF]`（屋顶）
func _house_name_suffix() -> String:
	if _scene_setting == null:
		return "的房子"
	match _scene_setting.stage:
		BattleSceneSetting.Stage.POOL:
			return "的后院"
		BattleSceneSetting.Stage.ROOF:
			return "的屋顶"
		_:
			return "的房子"


## 造战斗段执行器并套参数；开打由流程事件决定，这里只准备实例
##
## 波次的「什么时候发生什么」全在 `BattleFlow` 里（原版 `Board::UpdateZombieSpawning()`），
## 本脚本只把它的提示信号接到 HUD / 音效上：大波预告、首波 / 旗帜波警报、最后一波大字与音效。
func _create_flow() -> bool:
	_flow = BattleFlows.create(ModLoader.registries, _entry["flow_id"])
	if _flow == null:
		_abort("战斗流程取不到：%s" % String(_entry["flow_id"]))
		return false
	_level_def.configure_flow(_flow, _scene_setting, int(_entry.get("round", 1)))
	_flow.huge_wave_incoming.connect(_on_huge_wave_incoming)
	_flow.huge_wave_sound.connect(_on_huge_wave_sound)
	_flow.next_wave_coming.connect(_on_next_wave_coming)
	_flow.final_wave_incoming.connect(_on_final_wave_incoming)
	_flow.final_wave_sound.connect(_on_final_wave_sound)
	_flow.phase_changed.connect(_on_flow_phase_changed)
	var survival := _flow as BattleFlowSurvival
	if survival != null:
		## 生存换阶：出怪计划按新一阶的允许表重生成，进度条归零
		survival.next_stage_started.connect(_on_survival_next_stage)
	_level_def.on_flow_started(_flow)
	return true


## 建本场战斗的管理器：把已经装配好的流程 / 卡槽 / 地图交给它，事件从它转发
##
## 管理器每场一个、挂在战斗场景下（随场景销毁），是战斗状态的唯一出口：
## 植物 / 僵尸、阳光、波次、胜负都从它的信号走，本脚本只把事件接到 HUD。
func _create_manager() -> bool:
	_manager = BattleManager.new()
	_manager.name = "BattleManager"
	add_child(_manager)
	if not _manager.setup(_level_def, _scene_setting, int(_entry.get("round", 1)),
			ModLoader.registries, _flow, _seed_bank, _map):
		_abort("战斗管理器初始化失败")
		return false
	## 传送带权重钩子要读场面（空花盆数），管理器这时才建好
	if _seed_bank != null and _seed_bank.is_conveyor:
		_seed_bank.conveyor_context = _manager
	## 泳池行要不要换成清洁车、屋顶关摆不摆车，由当前用户档的商店购买记录决定
	## （车是惰性建的，这时写还来得及）
	var profile := UserManager.get_current_profile()
	_manager.pool_cleaner_owned = profile != null and profile.owns_pool_cleaner()
	_manager.roof_cleaner_owned = profile != null and profile.owns_roof_cleaner()
	## 坚果愈合术：买过之后裂开的坚果 / 高坚果 / 南瓜头可以再种一次（判定在管理器里）
	_manager.wall_nut_first_aid_owned = profile != null and profile.owns_wall_nut_first_aid()
	## 买过钉耙：每关开始摆一把，摆成功才扣库存并落盘（原版 `Board::PlaceRake()`）
	if profile != null and profile.rake_stock > 0 and _manager.place_rake():
		profile.consume_rake()
		UserManager.save_users()
	_manager.battle_started.connect(_on_battle_started)
	_manager.wave_started.connect(_on_wave_started)
	_manager.all_waves_spawned.connect(_on_all_waves_spawned)
	## 战利品动画播完、进度写完才发：回调里唯一负责切新场景的地方
	_manager.battle_ended.connect(_on_battle_ended)
	## 战利品落在最后一只僵尸倒下的地方（原版 `last_battle_finish_glo_pos`）
	_manager.zombie_died.connect(_on_zombie_died_for_loot)
	_manager.zombie_loot_requested.connect(_on_zombie_loot_requested)
	## 铲子教学的「铲掉一株 / 铲光」按实际拔掉的植物计数
	_manager.plant_removed.connect(_on_plant_removed_for_tutorial)
	## 地图此时已 relayout（棋盘原点确定），镜头停靠点才能按底图算准。
	## 进关默认落在原版过场起点（底图最左侧的房子）；关卡 `camera_init_x` 配了值就停在那儿
	if _camera != null:
		var start_x := NAN
		if _level_def != null and _level_def.has_camera_init_x():
			start_x = _level_def.camera_init_x
		_camera.bind(_map, start_x)
	return true


## 坚果保龄球的发射红线（原版 `Challenge::Draw()`：`IMAGE_WALLNUT_BOWLINGSTRIPE` 画在 (268, 77)）
##
## 只做视觉提示，不参与判定；判定用 `BattleManager.BOWLING_MAX_COL = 2`。
## 首周目 1-5 的红线要等戴夫在惊喜台词里说到「我们去玩保龄球！」才出现
## （原版 `mShowBowlingLine` 由那句台词的 on_talk_event 打开）；重打 / 迷你游戏一进关就有。
func _create_bowling_markers() -> void:
	if _level_def == null or not _level_def.is_bowling or _map == null:
		return
	var texture := AssetRegistry.get_texture(BOWLING_STRIPE_TEXTURE)
	if texture == null:
		Log.error("战斗场景：坚果保龄球红线贴图缺失（%s）" % BOWLING_STRIPE_TEXTURE)
		return
	var stripe := TextureRect.new()
	stripe.name = "BowlingStripe"
	stripe.texture = texture
	stripe.position = BOWLING_STRIPE_POSITION
	stripe.size = texture.get_size()
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stripe.z_index = -1
	stripe.visible = not (_level_def.adventure_level == 5 and not is_level_cleared())
	_bowling_stripe = stripe
	var lawn := _map.get_lawn()
	lawn.add_child(stripe)
	lawn.move_child(stripe, 0)


## 显示 / 隐藏保龄球红线（1-5 戴夫台词「我们去玩保龄球！」念到时显示；幂等）
func show_bowling_stripe(visible: bool = true) -> void:
	if _bowling_stripe != null and is_instance_valid(_bowling_stripe):
		_bowling_stripe.visible = visible


## 建出怪执行器：本关允许种类取 `_level_def.allowed_zombies`，每波由关卡的
## `on_wave_started()` 先跑（本脚本的回调连在它前面），再由它放僵尸。
##
## 失败只告警不中断：没有出怪时 `BattleManager` 的清场判定会卡在「本场没出过怪」，
## 表现为打不完，但地图 / 卡槽仍可用，比直接退出关卡好排查。
func _create_spawner() -> void:
	_spawner = ZombieSpawner.new()
	_spawner.name = "ZombieSpawner"
	add_child(_spawner)
	if not _spawner.setup(_manager, ModLoader.registries):
		Log.warn("战斗场景：出怪系统没有就绪，本场不会出僵尸")
		_spawner.queue_free()
		_spawner = null


## 天降阳光：节点本身在 `battle_screen.tscn` 的 `SunLayer` 下，这里把这一场的
## 管理器 / 场景数据 / 阳光层 / 「本关掉不掉天降」交给它，再注入点击优先级策略
##
## `drop_sky_sun == false`（夜晚关 / 传送带关）只是不掉**天空**阳光，
## 向日葵产的照样要落 —— 所以不能像以前那样连 `setup()` 都跳过。
func _create_sun_spawner() -> void:
	if _sun_spawner == null:
		Log.warn("战斗场景：场景里没有 SkySunSpawner 节点，本关不掉阳光")
		return
	var drop_sky := _level_def == null or _level_def.drop_sky_sun
	_sun_spawner.setup(_manager, _scene_setting, _sun_layer, drop_sky)
	_sun_spawner.set_pick_gate(_can_pick_sun)


## 阳光这一下能不能吃左键（原版 `Board::MouseHitTest()` 的先后：手持物 → 卡槽条 → 阳光）
##
## 拿卡 / 铲子时不归阳光：事件落空后由 `HandSystem._unhandled_input` 接走，这一下是种 / 铲
## （原版 Coin 那时根本不在命中列表里）。点在卡槽条整条木条上也归卡槽（原版先问
## `mSeedBank->MouseHitTest()`），否则阳光飘到卡槽上方那一小会儿会把选卡点掉。
##
## [param at_world] 是 800x600 世界画布（相机之前）里的点，卡槽矩形是屏幕坐标，先换过去。
func _can_pick_sun(at_world: Vector2) -> bool:
	if _hand != null and _hand.has_item():
		return false
	## 用「草坪操作已放开」而不是阶段：1-1 的教程排在开战之前，那时候玩家就得能收阳光；
	## 过关后 `_lock_after_win()` 会把它关掉，正好对应原版淡出期间 Coin 不再进命中列表
	if not _operation_allowed:
		return false
	if _hud == null or _sun_layer == null:
		return true
	var screen := _sun_layer.get_global_transform_with_canvas() * at_world
	return not _hud.get_seed_bank_rect().has_point(screen)


## 子弹 × 僵尸的碰撞层（原版 `Projectile::CheckForCollision()`）：每帧在战斗场景里跑一遍
##
## 子弹自己只管飞，命中判定收在这一层，见 `BulletCollision` 的说明。
func _create_bullet_collision() -> void:
	var collision := BulletCollision.new()
	collision.name = "BulletCollision"
	add_child(collision)
	collision.setup(_manager)


## 植物产阳光：植物发事件（位置 / 面值 / 宿主），这里交给阳光生成器落一颗
##
## 走事件而不是让植物直接找阳光层：植物不认识 UI 层，阳光层也不认识植物（红线 6）。
func _connect_sun_requests() -> void:
	ModLoader.events.subscribe(CoreEvents.BATTLE_SUN_SPAWN_REQUESTED, _on_sun_spawn_requested, 0, self)
	ModLoader.events.subscribe(CoreEvents.BATTLE_COIN_SPAWN_REQUESTED, _on_coin_spawn_requested, 0, self)
	ModLoader.events.subscribe(CoreEvents.BATTLE_COIN_MAGNET_REQUESTED, _on_coin_magnet_requested, 0, self)
	ModLoader.events.subscribe(CoreEvents.BATTLE_PLANT_MORPH_REQUESTED, _on_plant_morph_requested, 0, self)


func _on_sun_spawn_requested(payload: Dictionary) -> void:
	if _sun_spawner == null:
		return
	var raw_position: Variant = payload.get("position", Vector2.ZERO)
	var at: Vector2 = raw_position if raw_position is Vector2 else Vector2.ZERO
	_sun_spawner.spawn_from_plant(at, int(payload.get("value", Sun.DEFAULT_VALUE)),
		float(payload.get("scale", Sun.DEFAULT_SCALE)))


## 金盏花产钱：板坐标 → 屏幕坐标，落一枚会弹跳的 `COIN_MOTION_COIN` 钱
##
## 与僵尸掉钱同一套落地 / 撞边 / 淡出（`CoinBase.setup_ground()`）；区别只是出生点来自植物。
func _on_coin_spawn_requested(payload: Dictionary) -> void:
	if _ui_layer == null or _manager == null:
		return
	var plant: Plant = payload.get("plant") as Plant
	if plant != null and (not is_instance_valid(plant) or not plant.is_alive()):
		return
	var kind: StringName = StringName(payload.get("kind", &"silver"))
	var scene := String(COIN_SCENES.get(kind, COIN_SCENES[&"silver"]))
	var coin := AssetRegistry.instantiate(scene) as CoinBase
	if coin == null:
		Log.error("战斗场景：金盏花产钱场景实例化失败（%s）" % scene)
		return
	var raw_position: Variant = payload.get("position", Vector2.ZERO)
	var board_at: Vector2 = raw_position if raw_position is Vector2 else Vector2.ZERO
	var origin := Vector2.ZERO
	if _manager.get_map() != null:
		origin = _manager.get_map().get_battle_origin()
	var ground := clampf(board_at.y + COIN_GROUND_DROP + float(randi() % COIN_GROUND_JITTER),
		COIN_GROUND_Y_MIN, COIN_GROUND_Y_MAX)
	var half := 30.0
	coin.setup_ground(origin.y + ground,
		Rect2(origin.x + half, 0.0, BattleMap.BOARD_SIZE.x - half * 2.0, 1.0), false)
	coin.scored.connect(_on_coin_scored)
	coin.expired.connect(_on_coin_expired)
	_ui_layer.add_child(coin)
	coin.position = origin + board_at
	_coins_in_flight += 1
	Log.info("战斗场景：金盏花冒钱（%s）" % coin.get_label())


## 吸金菇：挑离它最近的一枚「已经能捡」的钱，让它飞进钱袋
##
## 原版 `FindGoldMagnetTarget()`：全场找 `mCoinAge >= 50`、还没被收、值钱的最近一枚。
## 本作的币挂在 `UILayer`（屏幕坐标，节点原点 = 币心），盘面坐标要减掉棋盘原点再比距离。
## 吸到就回填 `found = true`，让植物那边播 `anim_attract`。
func _on_coin_magnet_requested(payload: Dictionary) -> void:
	if _ui_layer == null:
		return
	var plant: Plant = payload.get("plant") as Plant
	if plant == null or not is_instance_valid(plant) or not plant.is_alive():
		return
	var origin := Vector2.ZERO
	if _manager != null and _manager.get_map() != null:
		origin = _manager.get_map().get_battle_origin()
	var center := origin + plant.position + Vector2(40.0, 40.0)
	var best: CoinBase = null
	var best_distance := INF
	for child: Node in _ui_layer.get_children():
		var coin := child as CoinBase
		if coin == null or not coin.can_be_picked():
			continue
		var distance := center.distance_to(coin.position)
		if distance < best_distance:
			best_distance = distance
			best = coin
	if best == null:
		return
	best.request_collect()
	CoreEvents.set_flag(payload, CoreEvents.KEY_FOUND)


## 模仿者变身：植物只发事件，换株的记账（占格 / z 序 / 事件）由管理器做
func _on_plant_morph_requested(payload: Dictionary) -> void:
	if _manager == null:
		return
	var plant := payload.get("plant") as Plant
	if plant == null:
		return
	_manager.morph_plant(plant, StringName(payload.get("target_id", &"")))


func _exit_tree() -> void:
	## 本场景注册的监听都挂了 owner = self，一条就能退干净
	ModLoader.events.unsubscribe_owner(self)


## 建手持物系统：挂进 `UILayer`（CanvasLayer 10），z 只跟同层的全屏面板比较
##
## 层级照原版 `Board::Draw()`：`mSeedBank->Draw()`（Board.cpp 8771）之后才画
## `mCursorObject->Draw()`（9583），所以跟手的植物要**盖住卡槽 / 铲子 / 菜单**。
## 卡槽栏在 `HudLayer`（CanvasLayer -1），层号已经低于本层，跟手的植物自然压在它上面；
## 同层里 `Overlay` 的 4096 仍压住手持物（`HandSystem` 自己取 4092）。
## 手持物本身是屏幕坐标的东西（原版 `CursorObject` 只减宽屏偏移、不跟镜头），
## 挂进 `UILayer` 正好免掉相机变换；落格幽灵 `PlantPlacementPreview` 仍留在草坪层跟着地图走。
## 卡 / 铲子的「拿起 → 点草坪 → 触发」都走这里；具体做什么由 `HeldItem.callback` 决定。
func _create_hand() -> bool:
	_hand = HandSystem.new()
	_hand.name = "HandSystem"
	_ui_layer.add_child(_hand)
	_hand.item_taken.connect(_on_hand_item_taken)
	_hand.item_cleared.connect(_on_hand_item_cleared)
	_hand.item_triggered.connect(_on_hand_item_triggered)
	return true


## 打僵尸：墓碑放怪机关 + 锤子光标
##
## 机关挂在本场景下（只跑逻辑，不画东西）；光标挂 `UILayer`，与手持物同一套屏幕坐标。
## 光标显示条件每帧现问 `_can_show_hammer()`：拿着卡片 / 铲子时让位，空手才露锤子。
func _create_whack_system() -> void:
	if _manager == null or _level_def == null or not _level_def.is_whack_a_zombie:
		return
	_whack = WhackAZombieDirector.new()
	_whack.name = "WhackAZombieDirector"
	add_child(_whack)
	if not _whack.setup(_manager, self):
		_whack.queue_free()
		_whack = null
		return
	_hammer = HammerCursor.new()
	_hammer.name = "HammerCursor"
	_ui_layer.add_child(_hammer)
	_hammer.setup(_can_show_hammer)
	_whack.cursor = _hammer


## 建砸罐子的罐子层（原版 `Challenge` 的 `ScaryPotterPopulate` / 开罐那套）
##
## 挂在本场景下（不是 `UILayer`）：罐子是棋盘坐标的东西，跟着地图走。
## 真正摆罐要等流程的 `spawn_pots()`；这里只装好、接上信号。
func _create_pot_system() -> void:
	if _manager == null or _level_def == null or not _level_def.is_pot_mode:
		return
	_pots = ScaryPotDirector.new()
	_pots.name = "ScaryPotDirector"
	add_child(_pots)
	if not _pots.setup(_manager, self, _level_def.pot_batches):
		_pots.queue_free()
		_pots = null
		return
	_pots.seed_packet_dropped.connect(_on_pot_seed_packet_dropped)
	_pots.sun_pot_dropped.connect(_on_pot_sun_dropped)


## 建我是僵尸的导演（纸板植物盘 / 脑子 / 一轮吃完判定）
##
## 与砸罐子同一分工：逻辑挂在场景下，场上东西由导演摆；不再画额外 UI。
func _create_izombie_system() -> void:
	if _manager == null or _level_def == null or not _level_def.is_izombie:
		return
	_izombie = IzombieDirector.new()
	_izombie.name = "IzombieDirector"
	add_child(_izombie)
	if not _izombie.setup(_manager, self, _level_def):
		_izombie.queue_free()
		_izombie = null


## 我是僵尸整关：摆盘 → 放 5 颗脑子 → 玩家放僵尸吃脑 → 普通关吃完判胜 / 无尽关换轮
##
## 原版解谜没有波次、没有小推车：僵尸走进房子不判负，只从场上消失（见
## `BattleManager._on_zombie_reached_house()`），输只有一种可能——阳光花光且一只僵尸都放不出。
func run_izombie_battle(endless: bool = false) -> void:
	if _izombie == null:
		Log.warn("战斗场景：不是我是僵尸关，流程被跳过")
		return
	if _flow != null and _flow.phase == BattleFlow.Phase.IDLE:
		_flow.start_battle()
	var stage := 0
	while true:
		if _leaving or _level_finished or not is_instance_valid(self):
			return
		if not _izombie.start_round(stage):
			return
		if endless and stage > 0:
			show_tutorial_hint_fast("第 %d 轮" % (stage + 1))
		else:
			show_tutorial_hint_fast("我是僵尸：吃掉所有脑子！")
		await _wait_izombie_round()
		if _leaving or _level_finished or not is_instance_valid(self):
			return
		if _flow != null and _flow.phase == BattleFlow.Phase.LOSE:
			return
		if not endless:
			if _flow != null:
				_flow.finish_battle()
			return
		stage += 1
		if _level_def != null:
			_level_def.on_izombie_round_cleared(stage)
		show_tutorial_hint_fast("第 %d 轮完成！" % stage)
		await get_tree().create_timer(POT_ENDLESS_GAP_SECONDS, false).timeout


## 等这一轮 5 颗脑子吃完；输 / 退出也立刻返回，别把流程挂死
##
## 死局兜底：场上没有僵尸、阳光又买不起最便宜的一张卡，且持续 4 秒（留时间捡场上
## 已经掉的太阳），按「僵尸进屋」判负。原版解谜也是这样收场，不然会一直干等。
func _wait_izombie_round() -> void:
	var stuck_since := -1
	while true:
		if _leaving or _level_finished or not is_instance_valid(self):
			return
		if _izombie == null or _izombie.is_round_cleared():
			return
		if _flow != null and _flow.phase == BattleFlow.Phase.LOSE:
			return
		if _flow != null and _flow.phase == BattleFlow.Phase.BATTLE \
				and _is_izombie_stuck():
			if stuck_since < 0:
				stuck_since = Time.get_ticks_msec()
			elif Time.get_ticks_msec() - stuck_since >= 4000:
				show_tutorial_hint_fast("没有阳光了……")
				_flow.notify_house_reached()
				return
		else:
			stuck_since = -1
		await get_tree().process_frame


## 我是僵尸死局：没有活僵尸，阳光又买不起卡槽里最便宜的一张
func _is_izombie_stuck() -> bool:
	if _manager == null or _manager.seed_bank == null:
		return false
	if not _manager.get_zombies().is_empty():
		return false
	var cheapest := 1 << 30
	for index in _manager.seed_bank.get_count():
		var card := _manager.seed_bank.get_card(index)
		if card != null:
			cheapest = mini(cheapest, card.sun_cost)
	if cheapest == 1 << 30:
		return true
	return _manager.seed_bank.sun < cheapest


## 摆第 [param index] 批罐子（流程 `spawn_pots()` 调；第一批在戴夫开场前就摆）
##
## [param batches] 非空时先换一份配置（无尽关每轮按 `BattleLevel.get_pot_stage()` 递新盘）。
func spawn_pot_batch(index: int, batches: Array = []) -> void:
	if _pots == null:
		Log.warn("战斗场景：不是砸罐子关，摆罐被跳过")
		return
	if not batches.is_empty():
		_pots.set_batches(batches)
	_pots.spawn_batch(index)


## 砸罐子整关：开打 → 一批批清 → 批间清场 / 戴夫台词 / 摆下一批 → 判胜
##
## 原版时序（`Challenge::Update()` 2700 / 2800 那两段）：
##   第 1 批清完 → 戴夫进场念「更多花瓶」→ 念到某句时摆第 2 批；
##   第 2 批清完 → 戴夫念「最后一批」→ 摆第 3 批；
##   第 3 批清完 → `SpawnLevelAward()`（4-5 的玉米卷已在 4-4 拿过，这里是分裂豌豆）。
## 本作把「摆下一批」放在台词念完之后（延时差一次对话，其余一致）。
##
## [param endless] = true 走无尽（益智「花瓶终结者(无限)」）：一轮清完不判胜，
## 清场、记轮数、喊一句「挑战更多花瓶」再摆下一轮，只有被僵尸进屋才结束。
func run_pot_battle(_batches: Array = [], dialogs: Array = [], endless: bool = false) -> void:
	if _pots == null:
		Log.warn("战斗场景：不是砸罐子关，砸罐子流程被跳过")
		return
	if _flow != null and _flow.phase == BattleFlow.Phase.IDLE:
		_flow.start_battle()
	if endless:
		await _run_pot_endless()
		return
	var configs: Array = _level_def.pot_batches
	for index in configs.size():
		if index > 0:
			_pots.clear_field()
			_clear_pot_packets()
			var dialog_index := index - 1
			if dialog_index < dialogs.size():
				await play_dave_dialog(dialogs[dialog_index])
				if _leaving or not is_instance_valid(self):
					return
			_pots.spawn_batch(index)
		await _wait_pot_batch_cleared()
		if _leaving or not is_instance_valid(self):
			return
	if _flow != null:
		_flow.finish_battle()


## 无尽砸罐子：一轮一轮打（原版 `FadeOutLevel()` → `mNextSurvivalStageCounter` 那段）
##
## 每轮清完：记轮数（`BattleLevel.on_pot_round_cleared()`）→ 清场（植物 / 僵尸 / 地上种子包）
## → 喊「挑战更多花瓶！N」→ 按 `BattleLevel.get_pot_stage()` 摆下一轮。
## 无尽关永远不判胜，只有僵尸进屋才结束；轮数每轮都落盘，输了也不丢。
func _run_pot_endless() -> void:
	var round := 0
	while true:
		await _wait_pot_batch_cleared()
		if _leaving or _level_finished or not is_instance_valid(self):
			return
		if _flow != null and _flow.phase == BattleFlow.Phase.LOSE:
			return
		round += 1
		if _level_def != null:
			_level_def.on_pot_round_cleared(round)
		_pots.clear_field()
		_clear_pot_packets()
		var config: Dictionary = _level_def.get_pot_stage(round) if _level_def != null else {}
		if config.is_empty():
			Log.error("砸罐子无尽：第 %d 轮没有罐子配置，流程停住" % (round + 1))
			return
		_pots.set_batches([config])
		show_tutorial_hint_fast("挑战更多花瓶！%d" % (round + 1))
		await get_tree().create_timer(POT_ENDLESS_GAP_SECONDS, false).timeout
		if _leaving or _level_finished or not is_instance_valid(self):
			return
		if _flow != null and _flow.phase == BattleFlow.Phase.LOSE:
			return
		_pots.spawn_batch(0)


## 等这一批清完；失败 / 退出时也立刻返回，别把流程挂死
func _wait_pot_batch_cleared() -> void:
	while true:
		if _leaving or _level_finished or not is_instance_valid(self):
			return
		if _pots == null:
			return
		if _flow != null and _flow.phase == BattleFlow.Phase.LOSE:
			return
		if _pots.is_batch_cleared():
			return
		await get_tree().process_frame


## 锤子光标现在该不该露：操作已放开、空手、没被选卡 / 暂停 / 图鉴 / 设置挡着
func _can_show_hammer() -> bool:
	if not _operation_allowed or _leaving or _level_finished:
		return false
	if _hand != null and _hand.has_item():
		return false
	return _chooser == null and not _pause_dialog.visible and _almanac == null \
		and not GlobalUtils.is_modal_overlay_open()


## 空手点草坪：
##   · 打僵尸 → 挥锤砸僵尸（原版 `CURSOR_TYPE_HAMMER` 分支）；
##   · 砸罐子 → 抡锤砸罐子（原版 `Board::MouseDown()` 的 `GRIDITEM_SCARY_POT` 分支）；
##   · 其它关 → 不接（种植物 / 铲子走手持物的回调）。
##
## 用 `_unhandled_input`：卡槽 / 阳光 / 面板 / 草坪上的种子包先吃掉的点击不会落到这里。
func _unhandled_input(event: InputEvent) -> void:
	if not _operation_allowed or _leaving or _level_finished:
		return
	var button := event as InputEventMouseButton
	if button == null or button.button_index != MOUSE_BUTTON_LEFT or not button.pressed:
		return
	if _hand != null and _hand.has_item():
		return
	if _chooser != null or _pause_dialog.visible or _almanac != null \
			or GlobalUtils.is_modal_overlay_open():
		return
	var map := _manager.get_map() if _manager != null else null
	if map == null:
		return
	var point := get_viewport().get_mouse_position()
	if not map.get_board_rect().has_point(point):
		return
	var board_point := point - map.get_battle_origin()
	if _pots != null:
		## 罐子关：点到罐子才出手；空地点草坪没有别的动作（原版砸罐子关也点不出东西）
		if _pots.try_break_at(board_point):
			accept_event()
		return
	if _whack != null:
		if _hammer != null:
			_hammer.play_swing()
		_whack.whack_at(board_point)
		accept_event()
		return
	## 玉米加农炮：空手点就绪的炮身 = 进入选目标（原版 `Board::MouseDown` 的 `mCobCannonPlant` 分支）
	var cannon := _find_ready_cob_cannon(board_point)
	if cannon != null and _begin_cob_aim(cannon, board_point):
		accept_event()


## 找落点处「已经就绪」的玉米加农炮（占两格，按 140 宽的碰撞框判，不按格找）
func _find_ready_cob_cannon(board_point: Vector2) -> Plant:
	if _manager == null:
		return null
	for plant in _manager.get_plants():
		if plant == null or not is_instance_valid(plant) or not plant.is_alive():
			continue
		var behavior := plant.behavior as PlantCobCannonComponent
		if behavior == null or not behavior.is_ready_to_fire():
			continue
		if plant.get_collision_rect().has_point(board_point):
			return plant
	return null


## 把一株就绪的玉米加农炮端进手里：手持物换成「瞄准光标」，下一次点草坪就开炮
func _begin_cob_aim(cannon: Plant, click_point: Vector2) -> bool:
	var behavior := cannon.behavior as PlantCobCannonComponent
	if behavior == null or not behavior.try_begin_aim():
		return false
	if _hand == null:
		return false
	## 原版 `mCobCannonCursorDelayCounter = 30` + 100 px 半径：这 0.3 秒内的近点点击算误点
	_cob_aim_ms = Time.get_ticks_msec()
	_cob_aim_click = click_point
	if _seed_bank != null:
		_seed_bank.clear_selection()
	var item := HeldItem.new()
	item.setup(&"cob_cannon_target", "玉米加农炮", _on_hand_fire_cob)
	item.payload = cannon
	item.preview_node = _make_cob_target_preview()
	return _hand.take(item)


## 玉米炮的瞄准光标：原版 `IMAGE_COBCANNON_TARGET`（`CobCannon_target.png`）
func _make_cob_target_preview() -> CanvasItem:
	var sprite := Sprite2D.new()
	sprite.texture = AssetRegistry.get_texture("res://pak/images/CobCannon_target.png")
	sprite.centered = true
	return sprite


## 瞄准光标点草坪：按点中的位置开炮（落点取鼠标点，不吸附格心）
func _on_hand_fire_cob(item: HeldItem, at: Vector2) -> bool:
	if _manager == null or item == null or not _operation_allowed:
		return false
	## 原版 `MouseDownCobcannonFire()`：点炮身 30 tick（0.3 秒）内、离原点击位置 < 100 px 的点击
	## 判为误点，不发射（保持瞄准状态）
	if Time.get_ticks_msec() - _cob_aim_ms < 300 and at.distance_to(_cob_aim_click) < 100.0:
		return false
	var cannon := item.payload as Plant
	if cannon == null or not is_instance_valid(cannon):
		return false
	var behavior := cannon.behavior as PlantCobCannonComponent
	if behavior == null:
		return false
	var map := _manager.get_map()
	if map == null:
		return false
	var cell := map.get_cell_at(at)
	if cell.x < 0:
		return false
	var target := (at - map.get_battle_origin()).clamp(
			Vector2(0.0, 0.0), BattleMap.BOARD_SIZE)
	return behavior.fire_at(target, cell.y)


## 建「目标格子半透明幽灵」：挂进草坪层（与植物同一套 800x600 坐标），换卡 / 收起由卡的回调驱动
##
## 没有地图（装配失败）时没有格子可算，直接不建。
func _create_placement_preview() -> void:
	if _manager == null or _manager.get_map() == null:
		return
	_placement_preview = PlantPlacementPreview.new()
	_placement_preview.name = "PlantPlacementPreview"
	_manager.get_battlefield().add_child(_placement_preview)
	if not _placement_preview.setup(_manager):
		_placement_preview.queue_free()
		_placement_preview = null


## 收起目标格子幽灵（放下卡 / 换铲子 / 种下之后）
func _clear_placement_preview() -> void:
	if _placement_preview != null:
		_placement_preview.clear()


## 建「可操作格子」四角框提示：挂地形层（泳池水面之后、植物之下），坐标与地图同一套
##
## 开关在 `GameplaySettings` 里（默认关）；拿 / 放由它自己订阅 `HandSystem` 的信号驱动，
## 宿主不用在每个入口再喊一遍。
func _create_operation_hints() -> void:
	if _manager == null or _manager.get_map() == null:
		return
	_operation_hints = OperationHintOverlay.new()
	_operation_hints.name = "OperationHintOverlay"
	_manager.get_map().get_terrain().add_child(_operation_hints)
	if not _operation_hints.setup(_manager, _hand):
		_operation_hints.queue_free()
		_operation_hints = null


## 建「碰撞箱 / 血量条」调试显示：挂草坪层末尾、`z_index` 压在实体之上
##
## 开关在 `GameplaySettings`（默认全关，设置页「调试显示」分组）；全关时不重画。
## 放在 `_create_operation_hints()` 之后建，子节点顺序也在植物 / 僵尸之后，双保险压得住。
func _create_debug_overlay() -> void:
	if _manager == null or _manager.get_map() == null:
		return
	_debug_overlay = EntityDebugOverlay.new()
	_debug_overlay.name = "EntityDebugOverlay"
	_manager.get_map().get_lawn().add_child(_debug_overlay)
	if not _debug_overlay.setup(_manager):
		_debug_overlay.queue_free()
		_debug_overlay = null


## 建「原版没有」的战斗辅助：自动收集 / 伤害数字 / 额外键鼠
##
## 三件都是外挂节点：设置的读取、计时、判定都在各自文件里，本体不出现设置分支。
## `BattleExtras` 只拿宿主给的四个回调（能不能滑动 / 能不能用快捷键 / 激活卡槽 / 拿铲子），
## 走的是和点卡 / 点按钮完全相同的 HUD 方法，所以音效、蜂鸣、阳光红闪这些表现都不另写。
func _create_assists() -> void:
	_auto_collector = AutoCollector.new()
	_auto_collector.name = "AutoCollector"
	add_child(_auto_collector)

	if _manager != null and _manager.get_map() != null:
		_damage_numbers = DamageNumberLayer.new()
		_damage_numbers.name = "DamageNumberLayer"
		add_child(_damage_numbers)
		## 僵尸的父节点就是管理器的战场层（`map.get_lawn()`，见 `BattleManager.setup()`）
		if not _damage_numbers.setup(_manager.get_battlefield()):
			_damage_numbers.queue_free()
			_damage_numbers = null

	_extra_input = BattleExtras.new()
	_extra_input.name = "BattleExtras"
	_extra_input.setup(Callable(self, "_can_slide_collect"), Callable(self, "_can_use_hotkeys"),
			Callable(self, "_activate_card_slot"), Callable(self, "_toggle_shovel_hotkey"))
	add_child(_extra_input)


## 跑关卡流程（后台协程；`run_flow()` 自己 await 每一步，不阻塞 _ready）
func _run_level_flow() -> void:
	_timeline = BattleTimelineRunner.new()
	await _timeline.run(_level_def, self)
#endregion


#region 调试 / 模组用的宿主能力
## 本场战斗的管理器（模组没有场景引用，靠它拿 `get_zombies()` 这类公开接口）
##
## 玩法代码仍走各自注入的引用，不从这里取；`_manager` 建好之前返回 null。
func get_battle_manager() -> BattleManager:
	return _manager
#endregion


#region 流程事件用的宿主能力（`BattleLevel` 与 `timeline/` 只认这几个方法）
## 当前战斗段执行器
func get_battle_flow() -> BattleFlow:
	return _flow


## 流程是否已被取消（退出关卡 / 切场景）；事件与关卡脚本在每个 await 后都该问一次
func is_flow_cancelled() -> bool:
	return _leaving


## 展示僵尸：把本关整关出怪表摆到街道上（原版 `CutScene::PlaceStreetZombies()`）
##
## 出怪表取 `ZombieSpawner` 开场预生成的整关清单；清单取不到（出怪系统没起来 /
## 关卡是手写事件）才退回事件传入的 `zombie_ids`。镜头右移由流程事件接着调。
func show_zombie_preview(zombie_ids: Array[StringName]) -> void:
	_clear_zombie_preview()
	if _manager == null or _manager.get_battlefield() == null:
		return
	var ids := zombie_ids.duplicate()
	if _spawner != null:
		var plan_ids := _spawner.get_preview_zombie_ids()
		if not plan_ids.is_empty():
			ids = plan_ids
	var preview := ZombiePreview.new()
	preview.name = "ZombiePreview"
	if not preview.setup(_manager, _camera, get_viewport_rect().size):
		preview.free()
		return
	_manager.get_battlefield().add_child(preview)
	var count := preview.build(ids)
	if count <= 0:
		preview.clear()
		preview.queue_free()
		return
	_zombie_preview = preview
	Log.info("战斗场景：展示僵尸预览（%d 只 / 出怪表 %d 只）" % [count, ids.size()])


## 镜头右移看预览僵尸（事件在摆好僵尸并停留后调，对齐 Dream `move_look_zombie`）
func move_camera_look_zombie() -> void:
	if _leaving or _camera == null:
		return
	await _camera.move_look_zombie()


func _clear_zombie_preview() -> void:
	if _zombie_preview != null and is_instance_valid(_zombie_preview):
		_zombie_preview.clear()
		_zombie_preview.queue_free()
	_zombie_preview = null


## 立本关的墓碑（`BattleEventSpawnGraves`）：交给管理器摆，升起动画自己走，不阻塞流程
func spawn_graves(entries: Array[Dictionary]) -> void:
	if _leaving or _manager == null:
		return
	_manager.spawn_graves(entries)


## 选卡：弹原版 `SeedChooserScreen`，等玩家把卡槽填满后确认（`Let's Rock!`）
##
## 选完把卡组重填进 `SeedBank`（冷却从这里重新起算，与原版 `CloseSeedChooser()` 同口径），
## 再对齐原版 `CutScene` 的收尾节奏：确认后画面再停 0.24 秒，然后**面板滑出与镜头左移并行**
## （都是 `TimeSeedChoserSlideOffStart` = 4500 tick 起）—— 面板 0.25 秒滑完，镜头 1.5 秒停稳。
##
## [param preselect] 非空 = 这次用这份预选（生存旗间重选卡时传当前卡组；
## 原版 `InitSurvivalStage()` 每次重开选卡界面都保留上一阶选的卡）。
func begin_choose_card(preselect: Array[CardDef] = []) -> void:
	if _leaving:
		return
	## 原版卡槽栏与选卡界面在同一拍从下方 / 上方进场（`TimeSeedBankOnStart` 与
	## `TimeSeedChoserSlideOnStart` 都是 4000 tick）：卡槽补一次落位，选卡面板自己播 `play_open()`
	_reveal_seed_bank()
	var chosen: Array = await _run_seed_chooser(preselect)
	if _leaving:
		return
	if chosen.is_empty():
		Log.warn("战斗场景：选卡没有结果，沿用按解锁进度自动填好的卡组")
	else:
		_apply_chosen_cards(chosen)
	var card_ids: Array[StringName] = []
	for card: Variant in chosen:
		if card is CardDef:
			card_ids.append((card as CardDef).id)
	CoreEvents.emit(CoreEvents.CARD_CHOOSE_CONFIRMED, {
		"count": card_ids.size(),
		"card_ids": card_ids,
	})
	if _chooser != null:
		## 原版 `EndSeedChooser()` 只把过场时间设到 4260 tick，滑出要等 4500 —— 中间静止
		await get_tree().create_timer(CHOOSER_CLOSE_DELAY, false).timeout
		if _leaving:
			return
	else:
		## 没弹面板（没有可选卡）：只保留一帧的事件边界，别让后续演出挤在同一帧
		await get_tree().process_frame
		if _leaving:
			return
	var closing := _close_seed_chooser()
	await play_camera_back()
	if _leaving:
		return
	await _await_tween(closing)
	_free_chooser()


## 弹选卡界面并等确认；返回按卡槽顺序排好的卡（空数组 = 没选出东西 / 界面起不来）
##
## 确认之后**不销毁面板**：滑出要等 0.24 秒才起、而且与镜头左移并行，
## 收尾统一交给 `begin_choose_card()` 的 `_close_seed_chooser()` / `_free_chooser()`。
func _run_seed_chooser(preselect: Array[CardDef] = []) -> Array:
	if _level_def == null:
		return []
	var candidates := _level_def.get_chooser_cards(ModLoader.registries)
	if candidates.is_empty():
		Log.warn("战斗场景：没有可选的卡，跳过选卡界面")
		return []
	var instance := AssetRegistry.instantiate(CHOOSER_SCENE)
	_chooser = instance as SeedChooserScreen
	if _chooser == null:
		Log.error("战斗场景：选卡界面实例化失败（%s）" % CHOOSER_SCENE)
		if instance != null:
			instance.free()
		return []
	_overlay.add_child(_chooser)
	## 排到 Overlay 最底层：暂停菜单 / 图鉴 / 结算是后加的兄弟节点，要盖在选卡界面之上
	_overlay.move_child(_chooser, 0)
	_position_chooser()
	var slots := mini(maxi(_level_def.get_card_slot_count(), 1), candidates.size())
	var preselected := preselect if not preselect.is_empty() \
		else _level_def.get_preselected_cards(ModLoader.registries)
	if not _chooser.setup(candidates, slots, preselected):
		_chooser.queue_free()
		_chooser = null
		return []
	CoreEvents.emit(CoreEvents.BATTLE_CARD_CHOOSE_OPENED, {
		"level_id": _level_def.level_id,
		"slots": slots,
		"candidate_count": candidates.size(),
	})
	_chooser.menu_requested.connect(_open_pause_menu)
	_chooser.almanac_requested.connect(_open_chooser_almanac)
	if _hud != null:
		_hud.set_chooser_mode(true)
	_set_modal(true)
	## 面板从屏幕下方滑上来、菜单木牌从上方落下（原版 `TimeSeedChoserSlideOnStart/End` 4000 → 4250）
	await _chooser.play_open()
	if _leaving:
		return []
	var chosen: Array = await _chooser.confirmed
	return chosen


## 起选卡面板滑出，立刻返回「滑完」的信号（面板不在时给一个立刻完成的计时器信号）
##
## 原版滑出与镜头左移同拍起、并行播，所以这里不能自己 await 完再让宿主起左移。
func _close_seed_chooser() -> Tween:
	if _chooser != null and is_instance_valid(_chooser):
		return _chooser.play_close()
	return null


## 等一条「可能早就跑完」的补间：`Tween` 结束即被场景树回收，直接 `await tween.finished`
## 会对已回收对象 connect（`Parameter "obj" is null`），或者等一个已经发射过的信号而永久挂住。
## 所以先看 `is_valid() / is_running()`，跑完（或本来就没有）就只让一帧。
func _await_tween(tween: Tween) -> void:
	if tween != null and tween.is_valid() and tween.is_running():
		await tween.finished
		return
	await get_tree().process_frame


## 收掉选卡界面：卡片 / 铲子还给 HUD，Overlay 放开点击（面板滑完才调）
func _free_chooser() -> void:
	if _chooser != null and is_instance_valid(_chooser):
		_chooser.queue_free()
	_chooser = null
	if _hud != null:
		_hud.set_chooser_mode(false)
	_set_modal(false)


## 把玩家选出的卡组写回 `SeedBank` 并重建 HUD 卡槽栏
##
## 阳光沿用当前余额（选卡期间天降阳光 / 植物产阳光都不会走，与开打前一致）。
func _apply_chosen_cards(chosen: Array) -> void:
	if _seed_bank == null:
		Log.warn("战斗场景：卡槽不可用，选卡结果没有写回")
		return
	var cards: Array[CardDef] = []
	for card: Variant in chosen:
		if card is CardDef:
			cards.append(card as CardDef)
	if cards.is_empty():
		return
	var sun := _seed_bank.sun
	if not _seed_bank.setup(cards, sun):
		Log.error("战斗场景：选卡结果写回卡槽失败")
		return
	if _hud != null:
		_hud.setup(_seed_bank)
	Log.info("战斗场景：选卡完成（%d 张：%s）"
		% [cards.size(), ", ".join(cards.map(func(c: CardDef) -> String: return String(c.id)))])


## 选卡界面摆到棋盘原点（800x600 坐标；16:9 下是 (133,0)）
func _position_chooser(origin: Vector2 = Vector2(-1.0, -1.0)) -> void:
	if _chooser == null or not is_instance_valid(_chooser):
		return
	if origin.x < 0.0:
		if _manager == null or _manager.get_map() == null:
			return
		origin = _manager.get_map().get_battle_origin()
	_chooser.position = origin


## 本关是否已经失败（结算事件据此跳过胜利收尾）
func is_level_failed() -> bool:
	return _flow != null and _flow.phase == BattleFlow.Phase.LOSE


#region 关卡战利品
## 胜利后的战利品：把本关奖励掉在草坪上，等玩家点开、棋盘淡出完才返回（`BattleEventGain` 调）
##
## 顺序照原版：僵尸倒地那一拍就掉（`Zombie::DropLoot()`）→ 玩家点开（`Coin::Collect()`）
## → `FadeOutLevel()` 播胜利音乐、逐辆把没用的小推车换成金币 → 600 tick 白场 → 颁奖屏。
func gain_level_loot(loot: String) -> void:
	if _leaving or _level_finished:
		return
	## 生存没有「掉在地上的战利品」：奖杯直接记在挑战页（原版 `CheckForGameEnd()` →
	## `ShowChallengeScreen(SURVIVAL)`），所以只锁定操作 + 播完白场就交给 `finish_level()`
	## 自制关卡同理：奖励 / 进度都不归它，赢了直接收尾（回选关页由 `_return_to_menu()` 决定）
	if _is_survival_level() or _is_custom_level():
		_lock_after_win()
		await _fade_out_level()
		return
	var loot_def := _pick_level_loot(loot)
	if loot_def == null:
		Log.warn("战斗场景：本关战利品「%s」取不到，跳过掉落直接结算" % loot)
		return
	_level_loot = loot_def
	## 胜利后玩家不能再种 / 拿卡（原版 `FadeOutLevel()` 只留下点战利品这类拾取）
	_lock_after_win()
	## 原版掉奖励那一拍播 `FOLEY_SPAWN_SUN`；胜利音乐要等玩家点开才响
	_play_sfx(SFX_LOOT_SPAWN)
	var drop := _spawn_loot_drop(loot_def)
	if drop == null:
		return
	await _wait_loot_picked(drop)
	if not is_instance_valid(self) or _leaving:
		return
	var picked_at := drop.position if is_instance_valid(drop) else _loot_spawn_position()
	## 点开那一拍：星爆 + 飞散的币（原版 `Coin::Collect()` 里那两发），然后才开始淡出
	_spawn_loot_collect_fx(loot_def, picked_at, drop)
	Log.info("战斗场景：战利品已收（%s / %s / 面值 %d）"
		% [String(loot_def.id), loot_def.display_name, loot_def.coins])
	await _fade_out_level()


## 点开战利品那一拍的特效（原版 `Coin::Collect()` 里连着发的两样）
##
##   · `PARTICLE_STARBURST`：在战利品位置炸一圈星（见 [LootEffects]）；
##   · `FanOutCoins()`：钱袋 5 金币 / 奖杯 1 钻石 / 第 50 关银向日葵 3 钻石 / 金向日葵 5 钻石，
##     向上扇开 80 tick 后飞向钱袋角落（`(49, 558)`）收掉。
##
## 每一枚飞进钱袋都会 [signal Coin.scored]，宿主在 [method _add_coins] 里记账并点亮左下角钱库 ——
## 所以这里的币是**真钱**，`LootDef.coins` 只是给日志 / 文档看的合计值，不再单独入账。
##
## [param drop] 这件战利品：它点开后自己会飞向棋盘中心并放大到 2 倍，
## 光芒要挂在它中心一起走（原版 `AttachParticle(mAttachmentID, ..., w/2, h/2)`）。
func _spawn_loot_collect_fx(def: LootDef, at: Vector2, drop: Node2D = null) -> void:
	if def == null or _ui_layer == null:
		return
	LootEffects.burst(_ui_layer, at, LootDrop.Z_INDEX + 1)
	## 纸条在星爆之外再补一层「拆礼物」的大星（原版 `if (mType == COIN_NOTE)`）
	if def.award == LootDef.Award.NOTE or def.award == LootDef.Award.CREDITS_NOTE:
		LootEffects.present_pickup(_ui_layer, at, LootDrop.Z_INDEX + 1)
	else:
		## 其余奖励（钱袋 / 奖杯 / 向日葵 / 铁铲 / 种子包…）从中心漾开一团光，
		## 原版挂在奖励中心、`renderOrder - 1`，所以压在奖励下面
		LootEffects.seed_packet_pickup(_ui_layer, at, LootDrop.Z_INDEX - 1,
			_follow_anchor(at, drop))
	var plan := LootAwards.fan_out(def.award)
	if plan.is_empty():
		return
	var bank := _coin_bank_target()
	for entry: Dictionary in plan:
		var kind := StringName(entry.get("kind", "gold"))
		var count := maxi(int(entry.get("count", 1)), 1)
		for index in count:
			var coin := _spawn_coin(kind, at, bank)
			if coin == null:
				return
			## 原版角度 = PI/2 + PI*(i+1)/(n+1)：从右上方扇到左上方
			var angle := PI * 0.5 + PI * float(index + 1) / float(count + 1)
			coin.launch(Vector2(sin(angle), cos(angle)) * COIN_FAN_SPEED)


## 光芒的跟随着：战利品还活着就每帧读它的中心（原版 `AttachParticle()`），
## 飞完被释放后就停在最后一个位置（不要弹回点击点）
##
## 捕获 `WeakRef` 而不是 `drop` 本身：战利品释放后捕获值会变成 null，
## GDScript 会每帧报 `Lambda capture ... was freed`，直接捕获节点的写法一律走这条。
func _follow_anchor(at: Vector2, drop: Node2D) -> Callable:
	if not is_instance_valid(drop):
		return Callable()
	var last: Array[Vector2] = [at]
	var anchor: WeakRef = weakref(drop)
	return func() -> Vector2:
		var node: Node2D = anchor.get_ref() as Node2D
		if node != null and not node.is_queued_for_deletion():
			last[0] = node.position
		return last[0]


## 造一枚钱挂到 `UILayer`（屏幕坐标）：[param kind] 币种（`gold` / `silver` / `diamond`），
## [param at] 出生点，[param bank] 钱袋落点
func _spawn_coin(kind: StringName, at: Vector2, bank: Vector2) -> CoinBase:
	var scene := String(COIN_SCENES.get(kind, COIN_SCENES[&"gold"]))
	var coin := AssetRegistry.instantiate(scene) as CoinBase
	if coin == null:
		Log.error("战斗场景：金币场景实例化失败（%s / %s）" % [String(kind), scene])
		return null
	coin.setup(bank)
	coin.scored.connect(_on_coin_scored)
	_ui_layer.add_child(coin)
	coin.position = at
	_coins_in_flight += 1
	return coin


## 钱袋落点（屏幕坐标）：棋盘 `(49, 558)` 再补半个币的中心
func _coin_bank_target() -> Vector2:
	var origin := Vector2.ZERO
	if _manager != null and _manager.get_map() != null:
		origin = _manager.get_map().get_battle_origin()
	return origin + COIN_BANK_BOARD_POS


## 记一笔钱：本关合计 + 左下角钱库（原版 `Coin::ScoreCoin()` → `AddCoins` + `ShowCoinBank()`）
##
## 真正进钱包在通关结算那一步（`AdventureProgress.complete_level(level, _level_coins)`），
## 这里只累计本关；钱库显示的是「钱包 + 本关已拾取」，与结算后的总额一致。
func _add_coins(value: int) -> void:
	if value <= 0:
		return
	_level_coins += value
	if _hud == null or not is_instance_valid(_hud):
		return
	_hud.set_coins(_wallet_coins() + _level_coins)


## 一枚币落袋（[signal Coin.scored]）：先销在途计数，再记账
func _on_coin_scored(value: int) -> void:
	_coins_in_flight = maxi(_coins_in_flight - 1, 0)
	_add_coins(value)


## 一枚币没人点、自己淡掉了（[signal Coin.expired]）：销在途计数，不记账
func _on_coin_expired() -> void:
	_coins_in_flight = maxi(_coins_in_flight - 1, 0)


## 2-1 第一次捡到僵尸掉的钱：底部弹一次「存钱来买更酷的道具吧！」
##
## 原版这条提示在 `Coin::Collect()` 末尾（`DisplayAdvice(..., ADVICE_CLICKED_ON_COIN)`）：
## 条件 = 冒险首周目（`IsFirstTimeAdventureMode()` = 冒险模式且还没通关过）+ 第 11 关 +
## 金 / 银币；`mHelpDisplayed[ADVICE_CLICKED_ON_COIN]` 保证一局只弹一次。
## 所以它不是「钱一落地就弹」，而是「第一次把钱收进钱袋」才弹 —— 玩家没点那枚必掉的钱，
## 后面捡别的金 / 银币也会补上；钻石不算。
func _on_coin_advice_check(_value: int, coin: CoinBase) -> void:
	if _coin_advice_shown or coin == null or not is_instance_valid(coin):
		return
	if coin.get_kind() != &"gold" and coin.get_kind() != &"silver":
		return
	if not _can_show_coin_advice():
		return
	_coin_advice_shown = true
	show_tutorial_hint_fast(COIN_ADVICE_TEXT)
	Log.info("战斗场景：2-1 第一次捡钱，弹教学提示")


## 这条提示的关卡 / 周目门槛（见 `_on_coin_advice_check()`；原版 `IsFirstTimeAdventureMode()`）
func _can_show_coin_advice() -> bool:
	if _entry.has("challenge_index"):
		return false
	if int(_entry.get("level", 0)) != ZOMBIE_COIN_FIRST_LEVEL:
		return false
	return int(_entry.get("round", 1)) <= 1


## 等飞向钱袋的币全部落袋（结算前调，免得这几枚记在本关合计之外）
func _wait_coins_settled() -> void:
	if _coins_in_flight <= 0:
		return
	var waited := 0.0
	while _coins_in_flight > 0 and waited < COIN_SETTLE_MAX_WAIT:
		if not is_instance_valid(self) or _leaving:
			return
		await _wait(LOOT_WAIT_STEP)
		waited += LOOT_WAIT_STEP


## 钱包里已有的钱（当前用户档的 `coins`）
func _wallet_coins() -> int:
	var profile := UserManager.get_current_profile()
	return profile.coins if profile != null else 0


## 本关该掉哪件战利品（原版 `Zombie::TrySpawnLevelAward()` 的三支）
##
##   · 迷你游戏：已通关过 → 钱袋；正好凑齐第 48 座奖杯 → 金向日葵；其余 → 奖杯；
##   · 冒险重打（二周目之后 / 这关早就通了）→ 钱袋；
##   · 冒险首通 → 关卡脚本显式指定，没写就按 `LootAwards` 的关卡表算（种子包 / 里程碑 / 纸条 / 银向日葵）。
func _pick_level_loot(loot: String) -> LootDef:
	if _entry.has("challenge_index"):
		var index := int(_entry["challenge_index"])
		if ChallengeProgress.is_cleared(index):
			return LootRegistry.find(ModLoader.registries, LootRegistry.MONEY_BAG)
		if ChallengeProgress.trophies_needed() == 1:
			return LootRegistry.find(ModLoader.registries, LootRegistry.GOLD_SUNFLOWER)
		return LootRegistry.find(ModLoader.registries, LootRegistry.TROPHY)
	## 奖励是「掉的那一拍」定的（原版 `TrySpawnLevelAward()`），进度还没写：重打 / 周目在这里定格
	var level := int(_entry.get("level", 0))
	_level_is_replay = AdventureProgress.is_replay(level)
	var profile := UserManager.get_current_profile()
	var finished := profile != null and profile.finished_adventure > 0
	## 关卡脚本写的 `complete_loot` 只当显式覆盖（模组 / 特殊关），重打一律钱袋（原版第一支）
	if _level_is_replay:
		return LootRegistry.find(ModLoader.registries, LootRegistry.MONEY_BAG)
	var explicit := loot.strip_edges()
	if not explicit.is_empty():
		var loot_def := LootRegistry.find(ModLoader.registries, explicit)
		if loot_def != null:
			return loot_def
		Log.warn("战斗场景：战利品「%s」没登记，改按关卡表算" % explicit)
	return LootRegistry.find(ModLoader.registries,
		LootAwards.adventure_reward(level, _level_is_replay, finished))


## 胜利后锁住草坪操作：手上拿着的卡 / 铲子放下，目标格幽灵与 HUD 铲子一起收回
func _lock_after_win() -> void:
	set_operation_allowed(false)
	if _whack != null:
		_whack.stop()
	if _hand != null:
		_hand.clear()
	_clear_placement_preview()
	if _hud != null:
		_hud.clear_shovel()


## 掉出一件战利品：贴图类自己建图标，种子包类用整张卡面（与原版一样直接落地，不套礼盒）
##
## 挂 `UILayer`（屏幕坐标，不跟相机）：点开后飞向棋盘中心，飞行不受镜头位置影响。
func _spawn_loot_drop(def: LootDef) -> LootDrop:
	var instance := AssetRegistry.instantiate(LOOT_SCENE)
	var drop := instance as LootDrop
	if drop == null:
		Log.error("战斗场景：战利品场景实例化失败（%s）" % LOOT_SCENE)
		if instance != null:
			instance.free()
		return null
	var board_rect := Rect2(Vector2.ZERO, Vector2(800.0, 600.0))
	if _manager != null and _manager.get_map() != null:
		board_rect.position = _manager.get_map().get_battle_origin()
	var icon := _make_loot_icon(def)
	if not drop.setup(def, icon, board_rect):
		if icon != null and is_instance_valid(icon):
			icon.free()
		drop.free()
		return null
	_ui_layer.add_child(drop)
	## 入树之后才装配卡面 / 定格首帧：`@onready` 与 `AnimationPlayer` 都要在树里
	_play_loot_icon_static(icon)
	_loot_drop = drop
	drop.begin_drop(_loot_spawn_position())
	Log.info("战斗场景：掉落战利品 %s（%s）" % [String(def.id), def.display_name])
	return drop


## 战利品图标：贴图类返回 null（`LootDrop` 自己建 `Sprite2D`），种子包类返回整张卡面
func _make_loot_icon(def: LootDef) -> CanvasItem:
	if def == null or def.kind != LootDef.Kind.SEED_PACKET:
		return null
	var plant := PlantRegistry.find(ModLoader.registries, def.plant_id)
	if plant == null:
		return null
	var packet := AssetRegistry.instantiate(PACKET_SCENE) as SeedPacketWidget
	if packet == null:
		Log.error("战斗场景：卡面场景实例化失败（%s）" % PACKET_SCENE)
		return null
	## 50x70 的卡按原点居中，缩放照 `LOOT_SEED_SCALE`
	packet.position = Vector2(-25.0, -35.0) * LOOT_SEED_SCALE
	packet.scale = Vector2.ONE * LOOT_SEED_SCALE
	packet.set_meta(&"loot_card", CardDef.from_plant_def(plant))
	return packet


## 种子包图标入树后装配卡面（与选卡界面同一张：底板 + 植物 idle 首帧 + 价格）
func _play_loot_icon_static(icon: CanvasItem) -> void:
	if icon is SeedPacketWidget:
		var packet := icon as SeedPacketWidget
		var card := packet.get_meta(&"loot_card", null) as CardDef
		if card != null:
			packet.setup(0, card)
			packet.set_chooser_mode()
		var button := packet.get_node_or_null(^"Button") as Button
		if button != null:
			button.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return
	if icon is PlantAnimator:
		var anim_name: StringName = icon.get_meta(&"loot_animation", &"")
		if anim_name == &"":
			return
		(icon as PlantAnimator).play_static(anim_name)


## 战利品掉在哪：最后一只僵尸倒下处（屏幕坐标），越界就收回草坪范围
func _loot_spawn_position() -> Vector2:
	var board_pos := LOOT_FALLBACK_CELL
	if _last_zombie_death != Vector2.ZERO:
		board_pos = _last_zombie_death
	board_pos.x = clampf(board_pos.x, LOOT_BOARD_X_MIN, LOOT_BOARD_X_MAX)
	board_pos.y = clampf(board_pos.y, LOOT_BOARD_Y_MIN, LOOT_BOARD_Y_MAX)
	var origin := Vector2.ZERO
	if _manager != null and _manager.get_map() != null:
		origin = _manager.get_map().get_battle_origin()
	return origin + board_pos


## 等玩家点开战利品：原版奖励**不会自己消失**，所以这里也不设超时
## （只有离开关卡 / 节点被清掉才结束等待，避免少看一次表演把玩家卡住的是「点了就继续」）
func _wait_loot_picked(drop: LootDrop) -> void:
	while is_instance_valid(drop) and not drop.is_clicked():
		if not is_instance_valid(self) or _leaving:
			return
		await _wait(LOOT_WAIT_STEP)
	if _loot_drop == drop:
		_loot_drop = null


## 记下最后一只僵尸的位置（战利品就掉在那里），顺手判一次「僵尸掉钱」
func _on_zombie_died_for_loot(zombie: Zombie) -> void:
	if zombie == null or not is_instance_valid(zombie):
		return
	_last_zombie_death = zombie.position
	_drop_zombie_coin(zombie, &"death")


## 僵尸自己请求掉战利品（掉头那一帧 / 魅惑雪人当场）：不等倒地，当拍就掉
func _on_zombie_loot_requested(zombie: Zombie, reason: StringName) -> void:
	if zombie == null or not is_instance_valid(zombie):
		return
	_drop_zombie_coin(zombie, reason)


#region 僵尸掉钱
## 僵尸倒地掉钱（原版 `Zombie::DropLoot()` → `Board::DropLootPiece()`）
##
##   · 被小推车碾的不掉（原版陆地车走 `MowDown()`，只有水池车吃钱）；
##   · 战利品已经掉出来了就不再掉（原版 `HasLevelAwardDropped()`）；
##   · 首周目前 10 关不掉（`CanDropLoot()`：冒险要打到第 11 关 / 已经通关过）；
##   · 「小烦恼」关只有 1/4（`IsLittleTroubleLevel() && Rand(4) != 0`），坚果保龄球整关不掉；
##   · `Rand(30000)` 的落点按僵尸价值 `mZombieValue` 放大：金色 250、银色 2500；
##   · 首周目 2-1 第 6 波后掉的第一枚固定成 1000（必出银子）。
##
## 掉出来的钱先抛上草坪再落下，落地后停 7.5 秒（钻石 15 秒）没人点就自己淡掉。
func _drop_zombie_coin(zombie: Zombie, reason: StringName = &"death") -> void:
	if _leaving or zombie.is_mowed():
		return
	## 这只已经掉过战利品（原版 `mDroppedLoot`）：掉头提前掉过的，倒地不再掉第二份
	if zombie.has_dropped_loot():
		return
	## 雪人僵尸必掉 4 颗钻石（原版 `DropLoot()` 的 `ZOMBIE_YETI` 分支在 `CanDropLoot()` 之前）；
	## 已经被魅惑的雪人在魅惑那一刻就掉过（见 `reason == &"mind_control"`），原版对魅惑雪人直接 return
	if zombie.definition != null and zombie.definition.is_yeti():
		if reason == &"mind_control" or not zombie.is_mind_controlled():
			_drop_yeti_diamonds(zombie)
			zombie.mark_loot_dropped()
		return
	if _level_loot != null or _level_finished:
		return
	if not _can_drop_loot():
		return
	var level := int(_entry.get("level", 0))
	if _is_little_trouble_level() and randi() % 4 != 0:
		return
	if _manager != null and _manager.is_bowling_level():
		return
	## 原版 `DropLoot()` 一进来就置 `mDroppedLoot`：这次没掷中也不会在倒地时再掷一次
	zombie.mark_loot_dropped()
	## 原版 `aDropHit` 按 `theDropFactor`（僵尸价值）放大阈值
	var value := maxi(zombie.get_value(), 1)
	var first := _is_first_zombie_coin(level)
	var hit := ZOMBIE_COIN_FIRST_HIT if first else randi() % ZOMBIE_COIN_DROP_RANGE
	var kind: StringName = &"gold"
	if hit < ZOMBIE_COIN_GOLD_CHANCE * value:
		kind = &"gold"
	elif hit < ZOMBIE_COIN_SILVER_CHANCE * value:
		kind = &"silver"
	else:
		return
	var rect := zombie.get_zombie_rect()
	var center := rect.position + Vector2(rect.size.x * 0.5, rect.size.y * 0.25)
	var board_at := center + ZOMBIE_COIN_OFFSET
	var origin := Vector2.ZERO
	if _manager != null and _manager.get_map() != null:
		origin = _manager.get_map().get_battle_origin()
	var ground := clampf(board_at.y + COIN_GROUND_DROP
		+ float(randi() % COIN_GROUND_JITTER),
		COIN_GROUND_Y_MIN, COIN_GROUND_Y_MAX)
	## 原版撞边是拿「60x60 的钱框」算的（`mPosX > BOARD_WIDTH - mWidth`），所以中心留 30
	var half := 30.0
	var scene := String(COIN_SCENES.get(kind, COIN_SCENES[&"gold"]))
	var coin := AssetRegistry.instantiate(scene) as CoinBase
	if coin == null:
		Log.error("战斗场景：金币场景实例化失败（%s / %s）" % [String(kind), scene])
		return
	coin.setup_ground(origin.y + ground,
		Rect2(origin.x + half, 0.0, BattleMap.BOARD_SIZE.x - half * 2.0, 1.0), first)
	coin.scored.connect(_on_coin_scored)
	coin.scored.connect(_on_coin_advice_check.bind(coin))
	coin.expired.connect(_on_coin_expired)
	_ui_layer.add_child(coin)
	coin.position = origin + board_at
	_coins_in_flight += 1
	_first_coin_dropped = true
	Log.info("战斗场景：僵尸掉钱（%s / 价值 %d / 判定 %d）"
		% [coin.get_label(), value, hit])


## 雪人掉钻石：4 颗从倒地位置各自散开下落（原版 `DropLootPiece(COIN_DIAMOND, ...)` × 4）
func _drop_yeti_diamonds(zombie: Zombie) -> void:
	if _ui_layer == null:
		return
	var origin := Vector2.ZERO
	if _manager != null and _manager.get_map() != null:
		origin = _manager.get_map().get_battle_origin()
	var rect := zombie.get_zombie_rect()
	var center := rect.position + Vector2(rect.size.x * 0.5, rect.size.y * 0.25)
	var board_at := center + ZOMBIE_COIN_OFFSET
	var scene := String(COIN_SCENES[&"diamond"])
	for index in YETI_DIAMOND_COUNT:
		var coin := AssetRegistry.instantiate(scene) as CoinBase
		if coin == null:
			Log.error("战斗场景：钻石场景实例化失败（%s）" % scene)
			return
		var spawn := board_at + Vector2(float(index - 1) * 18.0, -float(index) * 8.0)
		var ground := clampf(spawn.y + COIN_GROUND_DROP + float(randi() % COIN_GROUND_JITTER),
			COIN_GROUND_Y_MIN, COIN_GROUND_Y_MAX)
		coin.setup_ground(origin.y + ground,
			Rect2(origin.x + 30.0, 0.0, BattleMap.BOARD_SIZE.x - 60.0, 1.0), false)
		coin.scored.connect(_on_coin_scored)
		coin.expired.connect(_on_coin_expired)
		_ui_layer.add_child(coin)
		coin.position = origin + spawn
		_coins_in_flight += 1
	Log.info("战斗场景：雪人掉钻石 ×%d" % YETI_DIAMOND_COUNT)


## 2-1 那枚「必掉」的资格：首周目、正在打的第 11 关、第 6 波之后、还没掉过
func _is_first_zombie_coin(level: int) -> bool:
	if _first_coin_dropped or _entry.has("challenge_index"):
		return false
	if level != ZOMBIE_COIN_FIRST_LEVEL or _flow == null:
		return false
	if _flow.wave <= ZOMBIE_COIN_FIRST_WAVE:
		return false
	var profile := UserManager.get_current_profile()
	if profile != null and profile.finished_adventure > 0:
		return false
	return not AdventureProgress.is_replay(level)
#endregion


#region 淡出与推车换钱
## 等一会儿（`process_always = false`：暂停菜单打开时这段流程跟着停）
func _wait(seconds: float) -> void:
	if seconds <= 0.0:
		return
	await get_tree().create_timer(seconds, false).timeout


## 棋盘淡出（原版 `Board::FadeOutLevel()` + `Board::Update()` 的 `mBoardFadeOutCounter`）
##
## 600 tick：整段播胜利音乐；300 tick 补一口 `SOUND_LIGHTFILL`（纸条关不播）；
## 200 tick 后转白；同时 200 tick 起每 40 tick 把一辆没用的小推车换成金币。
func _fade_out_level() -> void:
	var level := int(_entry.get("level", 0))
	var fade := _ensure_fade_rect()
	fade.visible = true
	fade.color = Color(1.0, 1.0, 1.0, 0.0)
	_play_sfx(SFX_WIN_MUSIC)
	_convert_mowers_to_coins()
	await _wait(LOOT_LIGHTFILL_AT)
	if not is_instance_valid(self) or _leaving:
		return
	if not (level in [9, 19, 29, 39, 49]):
		_play_sfx(SFX_LIGHTFILL)
	await _wait(LOOT_FADE_SECONDS - LOOT_FADE_WHITE_SECONDS - LOOT_LIGHTFILL_AT)
	if not is_instance_valid(self) or _leaving:
		return
	var tween := create_tween()
	tween.tween_property(fade, "color:a", 1.0, LOOT_FADE_WHITE_SECONDS)
	await tween.finished


## 没用掉的小推车逐辆折金币（原版 `Board::Update()` 里 `mScoreNextMowerCounter` 那段）
##
## 200 tick 后开换、每 40 tick 一辆；首周目 1~10 关不换（`CanDropLoot()` 卡第 11 关）；
## 重打给银币（1），首通给金币（5）。币从车头 `+(40, 40)` 冒出来，直接进收集飞向钱袋。
func _convert_mowers_to_coins() -> void:
	if _manager == null or not _can_drop_loot():
		return
	var kind: StringName = &"silver" if _level_is_replay else &"gold"
	var bank := _coin_bank_target()
	await _wait(MOWER_COIN_FIRST_DELAY)
	while is_instance_valid(self) and not _leaving:
		var mower := _manager.get_bottom_mower()
		if mower == null:
			return
		var origin := Vector2.ZERO
		if _manager != null and _manager.get_map() != null:
			origin = _manager.get_map().get_battle_origin()
		var at := origin + mower.position + MOWER_COIN_OFFSET
		mower.die()
		var coin := _spawn_coin(kind, at, bank)
		if coin != null:
			coin.collect_now()
		_play_sfx(SFX_POINTS)
		await _wait(MOWER_COIN_INTERVAL)


## 这一关给不给掉钱（原版 `CanDropLoot()`：冒险要打过第 11 关 / 已经通关过）
func _can_drop_loot() -> bool:
	if _entry.has("challenge_index"):
		return true
	var profile := UserManager.get_current_profile()
	if profile != null and profile.finished_adventure > 0:
		return true
	return int(_entry.get("level", 0)) >= MOWER_COIN_MIN_LEVEL


## 是不是「小烦恼」关（原版 `IsLittleTroubleLevel()`）：冒险 3-5 / 迷你游戏「小小大僵尸」。
## 关卡脚本写了 `is_little_trouble` 就算；冒险 3-5 也写了标记，关卡号兜底留给旧存档。
func _is_little_trouble_level() -> bool:
	if _level_def != null and _level_def.is_little_trouble:
		return true
	return not _entry.has("challenge_index") and int(_entry.get("level", 0)) == LITTLE_TROUBLE_LEVEL


## 全屏白场（点开后棋盘被它盖住，颁奖屏再盖上来）
func _ensure_fade_rect() -> ColorRect:
	if _fade_rect != null and is_instance_valid(_fade_rect):
		return _fade_rect
	_fade_rect = ColorRect.new()
	_fade_rect.name = "FadeOut"
	_fade_rect.z_index = FADE_Z_INDEX
	_fade_rect.color = Color(1.0, 1.0, 1.0, 0.0)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui_layer.add_child(_fade_rect)
	return _fade_rect
#endregion


#region 颁奖屏
## 这一关要不要进颁奖屏（原版 `LawnApp::CheckForGameEnd()` 冒险那一段，顺序照抄）
##
##   1. 重打 → 不进（`DoBackToMain()`）；
##   2. 首周目 1~49 关 → 进（`AWARD_FORLEVEL`）；
##   3. 第 50 关（此时进度已写，`mFinishedAdventure` 正好是 1）→ 进，走制作名单纸条；
##   4. 9/19/29/39/49 → 进（二周目也进）；
##   5. 其余（二周目普通关）→ 不进，直接进下一关（`PreNewGame()`）。
##
## 迷你游戏：只有首次解锁新内容的通关才进。
func _should_show_award(result: Dictionary) -> bool:
	## 生存没有战利品 / 颁奖屏：原版直接回挑战页（奖杯在卡片上出现）
	if _is_survival_level():
		return false
	if _level_loot == null:
		return false
	if _entry.has("challenge_index"):
		return bool(result.get("first_clear", false))
	if _level_is_replay:
		return false
	var profile := UserManager.get_current_profile()
	var finished := profile.finished_adventure if profile != null else 0
	var level := int(_entry.get("level", 0))
	if finished == 0 and level < 50:
		return true
	if level == 50:
		return finished == 1
	return LootAwards.note_index(level) > 0


## 进颁奖屏：交给 `AwardLauncher` 切到独立场景（原版 `LawnApp::ShowAwardScreen()` 也是整屏换过去）
##
## 终关的第二屏（制作名单纸条）由颁奖场景自己接着盖，本场景不再参与。
func _enter_award_scene(result: Dictionary) -> void:
	var payload := {
		"loot_id": String(_level_loot.id),
		"level": int(_entry.get("level", 0)),
		"adventure": not _entry.has("challenge_index"),
		"award_override": -1,
		"next_level": int(result.get("next_level", 0)),
	}
	if not AwardLauncher.prepare(payload):
		Log.error("战斗场景：颁奖屏参数不可用，直接回主菜单")
		_return_to_menu()
		return
	_stop_battle()
	Log.info("战斗场景：进入颁奖屏（%s）" % _level_loot.display_name)
	AwardLauncher.launch()


## 直接进下一关（原版颁奖屏的「下一关」= `PreNewGame(adv, false)`）
func _enter_next_level(next_level: int) -> void:
	var entry := AdventureProgress.build_entry(next_level)
	if entry.is_empty() or not BattleLauncher.enter(entry):
		Log.error("战斗场景：下一关（第 %d 关）进不去，回主菜单" % next_level)
		_return_to_menu()
#endregion


## 收尾：通关推进，然后把「战斗结束」交给管理器（流程的 `gain` 与驱动器都会调，幂等）
##
## 原版 `CheckForGameEnd()`：先写进度，再按「重打 / 首通 / 纸条关 / 终关」决定去向。
## 这里只写到进度为止 —— 战利品动画已经播完，接下来由 `BattleManager.end_battle()`
## 发战斗结束事件，`_on_battle_ended()` 回调再切场景（颁奖屏 / 下一关 / 主菜单）。
func finish_level() -> void:
	if _level_finished or _flow == null:
		return
	_level_finished = true
	## 先等还在飞的币落袋，否则推车那几枚会落在本关合计之外（原版每枚当场 `AddCoins`）
	await _wait_coins_settled()
	if not is_instance_valid(self):
		return
	var won := _flow.phase == BattleFlow.Phase.WIN
	var result: Dictionary = {}
	if won:
		_level_def.on_level_won(_flow)
		if _is_custom_level():
			## 自制关卡（模组）：没有冒险序号 / 挑战下标可写，也不该改别人的进度。
			## 只回一个「赢 + 没有下一关」的结果：`_on_battle_ended()` 走不到颁奖屏，
			## 直接 `_return_to_menu()`（进关参数带 `return_scene` 就回选关页）。
			## 本关捡到的阳光照旧记在 `_level_coins` 里，但**不入钱包**（钱归进度结算那一支）。
			result = {"ok": true, "next_level": 0, "round": 0, "coins": _level_coins}
		elif _entry.has("challenge_index"):
			var challenge_index := int(_entry["challenge_index"])
			if _is_survival_level():
				var survival := _flow as BattleFlowSurvival
				result = ChallengeProgress.complete_survival(challenge_index,
					survival.get_flags_completed() if survival != null else 0,
					_level_coins, _level_def.display_name)
			else:
				result = ChallengeProgress.complete(challenge_index,
					_level_coins, _level_def.display_name)
		else:
			result = AdventureProgress.complete_level(int(_entry.get("level", 0)), _level_coins)
	else:
		_level_def.on_level_lost(_flow)
		## 生存打到一半输了也要落盘（原版 `SurvivalSaveScore()`：记到第几面旗）
		if _is_survival_level() and _entry.has("challenge_index"):
			var survival := _flow as BattleFlowSurvival
			SurvivalProgress.save_score(int(_entry["challenge_index"]),
				survival.get_flags_completed() if survival != null else 0)
	var payload := {
		"won": won,
		"level": int(_entry.get("level", 0)),
		"next_level": int(result.get("next_level", 0)),
		"round": int(result.get("round", 0)),
		"unlocked": result.get("unlocked", []),
		"coins": int(result.get("coins", 0)),
		"result": result,
	}
	if _manager != null:
		_manager.end_battle(payload)
	else:
		## 管理器没建起来（异常路径）：至少把事件与路由补上，别把玩家卡在战斗场景里
		CoreEvents.emit(CoreEvents.BATTLE_LEVEL_FINISHED, payload)
		_on_battle_ended(payload)


## 战斗结束回调（`BattleManager.battle_ended`；战利品动画播完之后的唯一出口）
##
## 这里只回答「进哪个新场景」：颁奖屏（独立场景）/ 下一关 / 主菜单；
## 输的那一路先播 11 秒失败过场再弹石板结算对话框（原版 `DoGameOver()` + `GameOverDialog`，
## 见 `模块/失败过场.md`），不切场景。
func _on_battle_ended(payload: Dictionary) -> void:
	if _leaving:
		return
	if not bool(payload.get("won", false)):
		_play_zombies_won_cutscene()
		return
	var result: Dictionary = payload.get("result", {})
	if not bool(result.get("ok", false)):
		_show_result("通关结算失败\n详见日志")
		return
	if _should_show_award(result):
		_enter_award_scene(result)
		return
	var next_level := int(result.get("next_level", 0))
	if _level_is_replay or next_level <= 0:
		## 重打：原版 `DoBackToMain()`，不给颁奖屏也不连着打
		_return_to_menu()
		return
	## 二周目普通关：原版 `PreNewGame()`，直接进下一关，同样没有颁奖屏
	_enter_next_level(next_level)
#endregion


#region 流程回调
## 开打：正式战斗段开始后放开草坪操作
##
## 只放开「手」：卡槽 / 传送带什么时候落下由流程的 `show_seed_bank()` 显式决定
## （选卡关在 `choose_card()` 里落、传送带关在自己排的那一拍落），这里不再替它们做决定。
## 1-1 / 1-5 的教程排在开战前，已经自己 `allow_operation()` 过。
func _on_battle_started() -> void:
	_operation_allowed = true
	Log.info("战斗场景：玩家操作已放开（开战）")


## 阶段变了：胜利那一拍把场上剩下的阳光自动收走
##
## 原版 `Board::FadeOutLevel()` 对所有 Coin 调 `TryAutoCollectAfterLevelAward()`
## （出收集音、照样飞进卡槽）；失败那一边原版没有这一拍，直接掉结算。
func _on_flow_phase_changed(phase: int, _previous: int) -> void:
	if phase == BattleFlow.Phase.WIN and _sun_spawner != null:
		_sun_spawner.auto_collect_all()


## 发波：更新进度条，再让关卡脚本跑本关的波次钩子。
##
## 「最后一波」大字不在这里出 —— 原版是发波前 5 tick 由 `Board::NextWaveComing()` 插的，
## 走 `BattleFlow.final_wave_incoming`（见 `_on_final_wave_incoming()`）。
## 出怪由 `ZombieSpawner` 订阅同一个信号放（它的连接排在本方法之后），
## 所以关卡钩子里做的调整对**这一波**已经生效。
func _on_wave_started(wave: int, total: int, is_flag: bool) -> void:
	if _hud != null:
		_hud.set_wave(wave, total)
	if _level_def != null and _flow != null:
		_level_def.on_wave_started(_flow, wave, is_flag)


## 一大群僵尸即将来袭（原版 `mHugeWaveCountDown = 750` → 显示 7.5 秒）
func _on_huge_wave_incoming(_wave: int) -> void:
	if _hud != null:
		_hud.show_huge_wave_warning()


## 大波警报音（原版大波倒计时 725 tick 处）
func _on_huge_wave_sound() -> void:
	_play_sfx(SFX_HUGE_WAVE)


## 一波即将到来（原版 `Board::NextWaveComing()`）：首波 AWOOGA、旗帜波 SIREN
func _on_next_wave_coming(wave: int, is_flag: bool) -> void:
	if wave <= 1:
		_play_sfx(SFX_AWOOGA)
	elif is_flag:
		_play_sfx(SFX_SIREN)


## 最后一波大字（原版 `REANIM_FINAL_WAVE`，发波前 5 tick 就出）
func _on_final_wave_incoming() -> void:
	if _hud != null:
		_hud.show_final_wave()


## 最后一波音效（原版大字出现后 60 tick）
func _on_final_wave_sound() -> void:
	_play_sfx(SFX_FINAL_WAVE)


## 最后一波已经发完：清场判定归管理器（场上僵尸清光后判胜）
func _on_all_waves_spawned() -> void:
	pass


#region 生存模式（旗间接续）
## 本关是不是生存模式（5 场地 × 3 难度那 15 关）
func _is_survival_level() -> bool:
	return _level_def != null and _level_def.is_survival


## 这一关是不是模组自制关卡（`mods/custom_level` 一类）：进关参数带 `custom_level`
##
## 自制关卡不占冒险序号、不写任何进度：结算只发「战斗结束」事件，不碰 `AdventureProgress` /
## `ChallengeProgress`，也不掉战利品（见 `finish_level()` / `gain_level_loot()`）。
func _is_custom_level() -> bool:
	return bool(_entry.get("custom_level", false))


## 守住一面旗后的过场（`BattleEventStartBattle` 在 `flow.is_waiting_next_stage()` 时 await）
##
## 原版 `Board::FadeOutLevel()` 的生存分支 + `InitSurvivalStage()`：
##   · 5 秒「更多僵尸即将到来！」+ `SOUND_HUGE_WAVE`，**不放**胜利音乐、不淡出棋盘；
##   · 5 秒后清掉手上的卡 / 铲子，重开选卡界面（预选保留上一阶的卡组），
##     再重播「准备…安放…植物」；
## 草坪 / 阳光 / 小推车 / 卡槽余额一律不动 —— 所以这里只做表现，不碰管理器的实体。
##
## 与原版的差异：原版这段整个棋盘是冻住的（`GamePause` / `FreezeEffectsForCutscene`），
## 本作没冻，天降阳光 / 植物产阳光在过场里照走（写进 `模块/生存模式.md`）。
func run_survival_stage_interlude(_flow: BattleFlow) -> void:
	if _leaving or _flow == null:
		return
	## 原版 `RefreshSeedPacketFromCursor()`：手里拿着的卡 / 铲子先放下
	if _hand != null:
		_hand.clear()
	if _hud != null:
		_hud.clear_shovel()
	_operation_allowed = false
	show_tutorial_hint("更多僵尸即将到来！")
	_play_sfx(SFX_HUGE_WAVE)
	Log.info("战斗场景：生存守住一面旗，%s 秒后换下一阶" % str(SURVIVAL_INTERLUDE_SECONDS))
	await _wait(SURVIVAL_INTERLUDE_SECONDS)
	if not is_instance_valid(self) or _leaving:
		return
	show_tutorial_hint("")
	## 重选卡：原版 `ShowSeedChooserScreen()` 会把上一阶选的卡留在界面上
	await begin_choose_card(_current_bank_cards())
	if not is_instance_valid(self) or _leaving:
		return
	_operation_allowed = true
	if _level_def != null and _level_def.can_play_ready_set_plant():
		await play_ready_set_plant()


## 下一阶开表：出怪计划按新一阶的允许表重生成，进度条从 0 重新画
func _on_survival_next_stage(stage: int, _flags_completed: int) -> void:
	if _spawner != null:
		_spawner.rebuild_survival_stage(stage)
	if _manager != null:
		_manager.reset_mower_wave_history()
	if _hud != null and _flow != null:
		_hud.set_wave(0, _flow.wave_count)
	Log.info("战斗场景：生存进入第 %d 阶" % (stage + 1))


## 当前卡槽里的卡（生存重选卡时原样预选回去）
func _current_bank_cards() -> Array[CardDef]:
	var cards: Array[CardDef] = []
	if _seed_bank == null:
		return cards
	for index in _seed_bank.get_count():
		var card := _seed_bank.get_card(index)
		if card != null:
			cards.append(card)
	return cards
#endregion


## 拿起一张卡：做成手持物拿在鼠标上，点草坪种下（ESC 放下；右键不响应）
func _on_packet_selected(index: int, card: CardDef) -> void:
	if card == null or not _operation_allowed:
		return
	if _hud != null:
		_hud.clear_shovel()
	var item := HeldItem.new()
	item.setup(card.id, card.display_name, _on_hand_place_plant)
	item.payload = index
	item.preview_node = _make_plant_preview(card)
	item.cursor_offset = HAND_PREVIEW_OFFSET
	item.hint_filter = _can_plant_hint.bind(index)
	if _hand == null or not _hand.take(item):
		if item.preview_node != null and is_instance_valid(item.preview_node):
			item.preview_node.free()
		return
	## 入树后把跟手那株定格在 idle 首帧：原版画的是静态缓存图，不播动画（卡面同一套口径）
	if item.preview_node is PlantAnimator:
		(item.preview_node as PlantAnimator).play_static(card.thumbnail_animation)
	if _placement_preview != null:
		_placement_preview.show_card(index, card)


## 再点一次同一张卡：把手持物放下（卡槽选中态由 `SeedBank` 自己清）
func _on_packet_deselected() -> void:
	if _hand != null:
		_hand.clear()


## 点了现在不能用的卡：冷却中 / 阳光不足
##
## 音效与阳光数红闪由卡槽栏自己出（`SeedBankWidget._on_packet_clicked`：蜂鸣 +
## 原版 `mOutOfMoneyCounter` 那 70 tick 的红字），原版不出文字，所以这里只转发事件。
func _on_packet_rejected(index: int, reason: String) -> void:
	CoreEvents.emit(CoreEvents.CARD_REJECTED, {"index": index, "reason": reason})


## 铲子拿起 / 放下：拿起时把手持物换成铲子（光标由 HUD 画），放下时清掉
func _on_shovel_toggled(held: bool) -> void:
	if held and not _operation_allowed:
		## 过场里铲子已经画出来、但操作还锁着（1-5 进关那一刻）：
		## HUD 先把「拿在手上」切了，这里回滚，别留一个拿不起来的光标
		if _hud != null:
			_hud.clear_shovel()
		return
	if held:
		_shovel_take_count += 1
	CoreEvents.emit(CoreEvents.HAND_SHOVEL_TOGGLED, {"held": held})
	if held:
		if _seed_bank != null:
			_seed_bank.clear_selection()
		## 手上要是还拿着植物卡，换手不经过 `item_cleared`，幽灵得自己收
		_clear_placement_preview()
		if _hand != null:
			var item := HeldItem.new()
			item.setup(&"shovel", "铲子", _on_hand_dig)
			item.hint_filter = _can_dig_hint
			_hand.take(item)
	else:
		if _hand != null and _hand.get_item() != null and _hand.get_item().id == &"shovel":
			_hand.clear()


#endregion


#region 手持物
## 植物卡的跟手预览：建一个只定格待机的植物动画实例（拿在手上时才建）
##
## 只有外观，不参与战斗；姿势由拿起来之后补的 `play_static()` 定在 idle 首帧。
func _make_plant_preview(card: CardDef) -> CanvasItem:
	if card.is_zombie():
		var zombie_animator := ZombieRegistry.create_animator(
			ModLoader.registries, card.zombie_id)
		if zombie_animator == null:
			return null
		## 跟手画整只僵尸（原版 `CursorObject` 直接画僵尸本体，不缩成卡面大小）
		zombie_animator.play_static(card.thumbnail_animation)
		return zombie_animator
	if card.plant_id == &"":
		return null
	var animator := PlantRegistry.create_animator(ModLoader.registries, card.plant_id)
	if animator == null:
		return null
	## 模仿者的复制卡：跟手预览也照原版洗淡（小喷菇 / 窝瓜 / 土豆雷 / 大蒜 / 莲叶轻一档）
	if card.is_imitater_copy:
		animator.modulate = Plant.IMITATER_WASHED_TINT
		if card.plant_id in Plant.IMITATER_LESS_WASHED_IDS:
			animator.modulate = Plant.IMITATER_LESS_WASHED_TINT
	return animator


## 手持植物卡点草坪：换算格子 → 管理器校验（阳光 / 冷却 / 占用 / 水面）→ 种下
##
## 返回 true = 这次点击把卡用掉了（手持系统自动放下）；点在场外 / 不能种时返回 false 继续拿着。
func _on_hand_place_plant(item: HeldItem, at: Vector2) -> bool:
	if _manager == null or item == null or not _operation_allowed:
		return false
	var map := _manager.get_map()
	if map == null:
		return false
	var cell := map.get_cell_at(at)
	if cell.x < 0:
		return false
	var index := int(item.payload)
	## 坚果保龄球：手持卡点草坪 = 沿点击的行发射一颗坚果，不种进格子
	if _manager.is_bowling_level():
		if not _manager.get_bowling_launch_reject_reason(index, cell.y, cell.x).is_empty():
			return false
		return _manager.launch_bowling(index, cell.y, cell.x) != null
	## 我是僵尸：点草坪 = 放一只僵尸（红线右侧；蹦极投到植物区）
	if _manager.is_izombie_level():
		if not _manager.get_izombie_place_reject_reason(index, cell.y, cell.x).is_empty():
			return false
		return _manager.place_izombie(index, cell.y, cell.x) != null
	var reason := _manager.get_place_reject_reason(index, cell.y, cell.x)
	if not reason.is_empty():
		## 原版 `Board::MouseDownWithPlant`：不能种时弹一句快速字幕 —— 但只有**关卡自己**的
		## 限种才弹（观星「你只能把星星果种子种在这里」），系统原因原版也不出字幕
		var advice := _manager.get_place_advice(index, cell.y, cell.x)
		if not advice.is_empty():
			show_tutorial_hint_fast(advice)
		return false
	return _manager.place_plant(index, cell.y, cell.x) != null


## 罐子里开出一株植物：在罐口上方崩一张**可用种子包**（原版 `COIN_USABLE_SEED_PACKET`）
##
## 原版这是一枚 `COIN_MOTION_FROM_PLANT` 的钱币，点开变成手持的种子包、随便找格子种；
## 本作直接用卡面控件（传送带模式：不画价格、不看阳光），点一下就拿在手上。
func _on_pot_seed_packet_dropped(plant_id: StringName, board_position: Vector2) -> void:
	if _leaving or _level_finished or _manager == null:
		return
	var battlefield := _manager.get_battlefield()
	if battlefield == null:
		return
	var card := CardRegistry.find(ModLoader.registries, plant_id)
	if card == null:
		Log.error("砸罐子：植物 %s 没有登记卡片，种子包没有崩出来" % String(plant_id))
		return
	var scene := load(PACKET_SCENE) as PackedScene
	var packet := scene.instantiate() as SeedPacketWidget if scene != null else null
	if packet == null:
		Log.error("砸罐子：卡面场景取不到，种子包没有崩出来")
		return
	packet.name = "PotSeedPacket_%s" % String(plant_id)
	packet.z_index = POT_PACKET_Z_INDEX
	packet.position = board_position + POT_PACKET_START_OFFSET
	battlefield.add_child(packet)
	if not packet.setup(0, card):
		packet.queue_free()
		return
	## 传送带卡面口径：不画价格（这是免费卡），也没有「刚能点」的白闪
	packet.set_conveyor_mode()
	packet.clicked.connect(_on_pot_packet_clicked.bind(packet))
	_pot_packets.append(packet)
	## 从罐口弹上来一点：原版钱币先往上抛 30~50 px 再停住
	var tween := create_tween()
	tween.tween_property(packet, "position", board_position + POT_PACKET_REST_OFFSET, 0.32) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


## 阳光罐砸开：按原版 `AddCoin(aXPos + 15*i, aYPos, COIN_SUN, COIN_MOTION_FROM_PLANT)` 冒阳光
##
## [param top_left] 是格子左上角（`ScaryPotDirector` 已经换算好），太阳根节点是 60x60 的中心。
func _on_pot_sun_dropped(top_left: Vector2, count: int) -> void:
	if _sun_spawner == null or _leaving or _level_finished:
		return
	for i in count:
		_sun_spawner.spawn_from_plant(
			top_left + Vector2(15.0 * i, 0.0) + Sun.CENTER_OFFSET, Sun.DEFAULT_VALUE)


## 点草坪上的可用种子包：拿在手上（原版 `Board::MouseDown()` 的 `COIN_USABLE_SEED_PACKET` 分支）
func _on_pot_packet_clicked(_index: int, packet: SeedPacketWidget) -> void:
	if not _operation_allowed or _leaving or _level_finished:
		return
	if packet == null or not is_instance_valid(packet) or _hand == null:
		return
	var card := packet.card
	if card == null or _hand.has_item():
		return
	var item := HeldItem.new()
	item.setup(card.id, card.display_name, _on_hand_place_pot_plant)
	## 字典标记「这是罐子里崩出来的」：换批清场时要把它收回（原版 `RefreshSeedPacketFromCursor()`）
	item.payload = {"plant_id": card.plant_id, "pot_packet": true}
	item.preview_node = _make_plant_preview(card)
	item.cursor_offset = HAND_PREVIEW_OFFSET
	item.hint_filter = _can_pot_plant_hint
	if not _hand.take(item):
		if item.preview_node != null and is_instance_valid(item.preview_node):
			item.preview_node.free()
		return
	if item.preview_node is PlantAnimator:
		(item.preview_node as PlantAnimator).play_static(card.thumbnail_animation)
	_pot_packets.erase(packet)
	packet.queue_free()


## 手持「可用种子包」点草坪：空格就能种，不扣阳光、不进冷却（原版 `Plant::PlantInitialize` 直接种）
func _on_hand_place_pot_plant(item: HeldItem, at: Vector2) -> bool:
	if _manager == null or item == null or not _operation_allowed:
		return false
	if not (item.payload is Dictionary):
		return false
	var payload: Dictionary = item.payload
	var plant_id := StringName(payload.get("plant_id", &""))
	var map := _manager.get_map()
	if map == null:
		return false
	var cell := map.get_cell_at(at)
	if cell.x < 0:
		return false
	if _pots != null and _pots.pot_at_cell(cell.y, cell.x) != null:
		return false
	var plant := _manager.spawn_plant_at(plant_id, cell.y, cell.x)
	if plant == null:
		return false
	PlantingEffect.spawn(_manager.get_battlefield(), plant.position, plant_id,
		map.is_pool_cell(cell.x, cell.y), map.needs_flower_pot())
	return true


## 操作提示：手里这张可用种子包能种在哪（空格、没罐子、行已铺草皮）
func _can_pot_plant_hint(cell: Vector2i) -> bool:
	if _manager == null or not _operation_allowed or cell.x < 0:
		return false
	if _pots != null and _pots.pot_at_cell(cell.y, cell.x) != null:
		return false
	var map := _manager.get_map()
	if map == null or not map.can_use_row(cell.y):
		return false
	return _manager.get_plant_at(cell.y, cell.x) == null


## 换批 / 退出时清掉草坪上还没捡的种子包，手里拿的那张也一起收回
func _clear_pot_packets() -> void:
	for packet: SeedPacketWidget in _pot_packets:
		if packet != null and is_instance_valid(packet):
			packet.queue_free()
	_pot_packets.clear()
	if _hand != null and _hand.has_item():
		var item := _hand.get_item()
		if item != null and item.payload is Dictionary \
				and bool((item.payload as Dictionary).get("pot_packet", false)):
			_hand.clear()


## 手持铲子点草坪：这一格有植物就拔掉（铲子一次一株，用完自动放下）
func _on_hand_dig(_item: HeldItem, at: Vector2) -> bool:
	if _manager == null:
		return false
	var map := _manager.get_map()
	if map == null:
		return false
	var cell := map.get_cell_at(at)
	if cell.x < 0:
		return false
	## 砸罐子关：铲子也能砸罐子（原版 `ADVICE_USE_SHOVEL_ON_POTS`）
	if _pots != null and _pots.break_at_cell(cell.y, cell.x):
		return true
	var plant := _manager.get_plant_at(cell.y, cell.x)
	if plant == null:
		return false
	_manager.remove_plant(plant)
	return true


## 操作提示：这一格现在能不能种下手里这张卡（与 `_on_hand_place_plant` 同一套只读校验）
##
## `card_index` 由 `HeldItem.hint_filter = _can_plant_hint.bind(index)` 补在参数末尾。
func _can_plant_hint(cell: Vector2i, card_index: int) -> bool:
	if _manager == null or not _operation_allowed or cell.x < 0:
		return false
	## 坚果保龄球：能点的是「前三列里任意一行」，框照点击判定画，不按格子占用算
	if _manager.is_bowling_level():
		return _manager.get_bowling_launch_reject_reason(card_index, cell.y, cell.x).is_empty()
	if _manager.is_izombie_level():
		return _manager.get_izombie_place_reject_reason(card_index, cell.y, cell.x).is_empty()
	return _manager.get_place_reject_reason(card_index, cell.y, cell.x).is_empty()


## 操作提示：这一格有没有能铲的东西（与 `_on_hand_dig` 同一口径）
func _can_dig_hint(cell: Vector2i) -> bool:
	if _manager == null or not _operation_allowed or cell.x < 0:
		return false
	## 砸罐子关：罐子也能铲（原版 `ADVICE_USE_SHOVEL_ON_POTS`）
	if _pots != null and _pots.pot_at_cell(cell.y, cell.x) != null:
		return true
	return _manager.get_plant_at(cell.y, cell.x) != null


func _on_hand_item_taken(item: HeldItem) -> void:
	if item == null:
		return
	Log.info("战斗场景：拿起手持物 %s（%s）" % [item.display_name, String(item.id)])
	CoreEvents.emit(CoreEvents.HAND_TAKEN, {
		"item_id": item.id,
		"display_name": item.display_name,
	})


## 手持物点击触发（`HandSystem` 发，不管回调返回什么都会到）
func _on_hand_item_triggered(item: HeldItem, at: Vector2) -> void:
	if item == null:
		return
	CoreEvents.emit(CoreEvents.HAND_TRIGGERED, {
		"item_id": item.id,
		"at": at,
	})


## 放下手持物：卡槽 / 铲子 / 目标格子幽灵 / HUD 提示跟着收回
func _on_hand_item_cleared(previous: HeldItem) -> void:
	if previous == null:
		return
	CoreEvents.emit(CoreEvents.HAND_CLEARED, {
		"item_id": previous.id,
		"display_name": previous.display_name,
	})
	if previous.id == &"shovel":
		if _hud != null:
			_hud.clear_shovel()
	elif previous.id == &"cob_cannon_target":
		## 取消瞄准（右键 / ESC / 换手）：把炮身上的提亮收回，炮回到待机
		var cannon := previous.payload as Plant
		if cannon != null and is_instance_valid(cannon):
			var behavior := cannon.behavior as PlantCobCannonComponent
			if behavior != null:
				behavior.cancel_aim()
	elif _seed_bank != null:
		_seed_bank.clear_selection()
	_clear_placement_preview()
#endregion


#region HUD
func _refresh_hud() -> void:
	if _flow == null or _hud == null:
		return
	_hud.set_wave(_flow.wave, _flow.wave_count)
	## 原版 `HasProgressMeter()`：`mProgressMeterWidth` 为 0（第一波没出来）时整条不画
	_hud.set_progress_visible(_flow.wave_count > 0 and _flow.wave > 0)
	## 僵王战：没有波次，进度条改画僵王血条
	if _level_def != null and _level_def.is_final_boss and _manager != null:
		_hud.set_boss_health(_manager.get_boss_health(), _manager.get_boss_max_health())


## 播一条音效（走 `AssetRegistry` 缓存 + 音效池）
func _play_sfx(path: String) -> void:
	var stream := AssetRegistry.get_audio(path)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)


func _show_result(text: String) -> void:
	_result_label.text = text
	_result_panel.show()
	_set_modal(true)
	_result_button.grab_focus()


## 失败结算对话框（照 `stabledecompile-master/Lawn/Widget/LawnDialog.cpp` 的 `GameOverDialog`）：
##
##   `LawnDialog(app, DIALOG_GAME_OVER, modal, "[GAME_OVER]", "", "", BUTTONS_FOOTER)`
##   头字「游戏结束」用 `FONT_DWARVENTODCRAFT24` / `#E0BB62`；
##   `mLawnYesButton->SetLabel("[TRY_AGAIN]")` → 页脚一颗石按钮「再次尝试」；
##   另有 `mMenuButton = MakeButton(1, ..., "[MAIN_MENU_BUTTON]")` 固定在屏幕 (635,-10) 163x46。
##
## 尺寸走 `CalcSize(0,0)`：宽 = 左 107 + 中 93 + 右 120 = 320（不足一张 `dialog_topmiddle` 就补满）；
## 高 = `DIALOG_HEADER_OFFSET` 45 + `dialog_top*` 97 + `dialog_bottom*` 112 = 254（正文为空，没有中间行）。
## 页脚按钮按 `Resize()` 的算式：x 31 + (246-209)/2 = 49、y 254-36-46+2 = 174、209x46。
## 空正文时 `mContentInsets.mTop += 15`，头字基线落在 95，正好在深色内芯里。
func _show_game_over() -> void:
	_game_over_dialog.show()
	## 右上角「主菜单」：原版是屏幕坐标，跟着棋盘原点走（超宽屏棋盘居中，不能贴视口右缘）
	var origin := Vector2.ZERO
	if _map != null:
		origin = _map.get_battle_origin()
	_game_over_menu.position = origin + GAME_OVER_MENU_OFFSET
	_game_over_menu.show()
	_set_modal(true)
	_game_over_retry.grab_focus()
#endregion


#region 失败过场（僵尸吃掉了你的脑子）
## 整段照 `stabledecompile-master/Lawn/CutScene.cpp`：
##
##   `StartZombiesWon()` 停音乐换 `losemusic`、收菜单木牌与铲子、把手放下、开门内景；
##   `UpdateZombiesWon()` 用 `LostTime*` 排时间轴 —— 1.5s 镜头右移拍房子（2s）、
##   5.1s / 5.6s 两口啃食、6s 血字从中心爆到满屏 + 压暗 + 尖叫、7~8s 抖、
##   11s 收字并弹 `GameOverDialog`（本作对应 `_show_game_over()` 的石板对话框）。
##
## 原版过场里 `CutScene::Update()` 不碰 `Board`，棋盘与僵尸全部冻住：
## 这里用整棵树暂停等价处理，过场自己的节点挂 `PROCESS_MODE_ALWAYS` 照跑；
## 对话框上的「再次尝试」/「主菜单」分别走 `_restart_level()` / `_stop_battle()`（都会解除暂停）。
func _play_zombies_won_cutscene() -> void:
	if _leaving or _zombies_won_started:
		return
	_zombies_won_started = true
	_play_sfx(SFX_LOSE_MUSIC)
	if _hud != null:
		_hud.set_zombies_won_mode(true)
		_hud.clear_shovel()
	if _hand != null:
		_hand.clear()
	## 教程箭头 / 提示条收掉：原版 `TutorialArrowRemove()` 那段在 `Zombie::WalkIntoHouse()` 里是
	## 注释掉的（`StartZombiesWon()` 也没收），但本作的提示条挂在 `Overlay`(4096) 上，会压在血字
	## (4094) 之上，冻结后一直挡着 —— 这里按「过场里不留教程 UI」处理（差异见 `模块/失败过场.md`）
	if _tutorial_advice != null and is_instance_valid(_tutorial_advice):
		show_tutorial_hint("")
		point_tutorial_arrow(0, &"")
	## 原版 `DrawHouseDoorBottom()` / `DrawHouseDoorTop()`：只在 `SCENE_ZOMBIES_WON` 里画
	if _map != null:
		_map.set_house_door_open(true)
	get_tree().paused = true

	await _wait_unpaused(ZOMBIES_WON_PAN_START)
	if not is_instance_valid(self) or _leaving:
		return
	## 1500 → 3500 tick：棋盘被推到 `BOARD_OFFSET`，镜头右移拍房子。
	## 镜头默认随树暂停，这段补间要自己跑完，临时改成 ALWAYS。
	_camera.process_mode = Node.PROCESS_MODE_ALWAYS
	_camera.move_entry()
	await _wait_unpaused(ZOMBIES_WON_PAN_SECONDS)
	if not is_instance_valid(self) or _leaving:
		return
	## 补间与计时器同帧起跑，落地那一帧可能差一点：直接写死终点再恢复跟随暂停
	_camera.global_position = _camera.get_entry_position()
	_camera.process_mode = Node.PROCESS_MODE_INHERIT

	await _wait_unpaused(ZOMBIES_WON_CHOMP_FIRST - ZOMBIES_WON_PAN_START - ZOMBIES_WON_PAN_SECONDS)
	if not is_instance_valid(self) or _leaving:
		return
	_play_sfx(SFX_CHOMP)
	await _wait_unpaused(ZOMBIES_WON_CHOMP_SECOND - ZOMBIES_WON_CHOMP_FIRST)
	if not is_instance_valid(self) or _leaving:
		return
	_play_sfx(SFX_CHOMP)
	await _wait_unpaused(ZOMBIES_WON_SPLASH_AT - ZOMBIES_WON_CHOMP_SECOND)
	if not is_instance_valid(self) or _leaving:
		return

	var splash := _spawn_zombies_won_splash()
	_start_zombies_won_darken()
	_play_sfx(SFX_SCREAM)
	await _wait_unpaused(ZOMBIES_WON_SHAKE_START - ZOMBIES_WON_SPLASH_AT)
	if not is_instance_valid(self) or _leaving:
		return
	## 放大走完就定格（原版 `PLAY_ONCE_AND_HOLD`）：血字满屏停住，只留抖动
	if splash != null and is_instance_valid(splash):
		splash.set_frozen(true)
	await _shake_zombies_won(splash, ZOMBIES_WON_SHAKE_END - ZOMBIES_WON_SHAKE_START)
	if not is_instance_valid(self) or _leaving:
		return

	await _wait_unpaused(ZOMBIES_WON_END - ZOMBIES_WON_SHAKE_END)
	if not is_instance_valid(self) or _leaving:
		return
	## 原版 `SetFramesForLayer("anim_screen")`：把血字那一层切空，露出结算对话框
	if splash != null and is_instance_valid(splash):
		splash.queue_free()
	_show_game_over()


## 过场里的等待：`process_always = true`，整棵树暂停时照走
func _wait_unpaused(seconds: float) -> void:
	if seconds <= 0.0:
		return
	await get_tree().create_timer(seconds, true).timeout


## 血字 `REANIM_ZOMBIESWON`：摆在棋盘原点（原版 `AddReanimation(-BOARD_OFFSET, 0, ...)`，
## 棋盘同时被推到 +BOARD_OFFSET，两者抵消 = 屏幕左上角）；`z_index` 走屏幕演出层
func _spawn_zombies_won_splash() -> ReanimAnimator:
	var animator := ReanimAnimator.new()
	animator.name = "ZombiesWon"
	if not animator.setup_scene(ZOMBIES_WON_SCENE, "ZombiesWon"):
		animator.free()
		Log.warn("战斗场景：失败血字动画取不到（%s）" % ZOMBIES_WON_SCENE)
		return null
	animator.z_index = ZOMBIES_WON_SPLASH_Z_INDEX
	animator.process_mode = Node.PROCESS_MODE_ALWAYS
	var origin := Vector2.ZERO
	if _map != null:
		origin = _map.get_battle_origin()
	animator.position = origin
	_ui_layer.add_child(animator)
	animator.play(ZOMBIES_WON_ANIMATION, false, ZOMBIES_WON_ANIM_SPEED)
	return animator


## 全屏压暗（原版 `fullscreen` 轨道 alpha 0 → 0.5；`fullscreen2` 名字不匹配，原版不画）
func _start_zombies_won_darken() -> void:
	if _zombies_won_fade != null and is_instance_valid(_zombies_won_fade):
		return
	var rect := ColorRect.new()
	rect.name = "ZombiesWonFade"
	rect.z_index = ZOMBIES_WON_FADE_Z_INDEX
	rect.color = Color(0.0, 0.0, 0.0, 0.0)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.process_mode = Node.PROCESS_MODE_ALWAYS
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui_layer.add_child(rect)
	_zombies_won_fade = rect
	var tween := rect.create_tween()
	tween.tween_property(rect, "color:a", ZOMBIES_WON_FADE_ALPHA, ZOMBIES_WON_FADE_SECONDS)


## 原版 `SetShakeOverride("ZombiesWon", 1)`：每逻辑帧把血字在 ±1px 里抖
## （`mShakeX/Y = RandRangeFloat(-1, 1)`，7s 起抖、8s 停回原位）
func _shake_zombies_won(splash: Node2D, seconds: float) -> void:
	if splash == null or not is_instance_valid(splash) or seconds <= 0.0:
		await _wait_unpaused(seconds)
		return
	var base := splash.position
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if not is_instance_valid(splash):
			return
		splash.position = base + Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0))
		## 整棵树暂停时 `process_frame` 照发（暂停只停节点 `_process`）
		await get_tree().process_frame
	if is_instance_valid(splash):
		splash.position = base
#endregion


#region 1-1 教程 / 演出宿主能力（关卡脚本只认这几个方法）
## 建教程提示条：挂在 Overlay 上（HUD 之上），内部自己吃 IGNORE，不会挡草坪点击
func _create_tutorial_ui() -> void:
	var instance := AssetRegistry.instantiate(TUTORIAL_ADVICE_SCENE)
	_tutorial_advice = instance as TutorialAdvice
	if _tutorial_advice == null:
		Log.error("战斗场景：教程提示条场景实例化失败（%s）" % TUTORIAL_ADVICE_SCENE)
		if instance != null:
			instance.free()
		return
	_overlay.add_child(_tutorial_advice)


## 提示条显示一句台词（空串 = 收起）
func show_tutorial_hint(text: String) -> void:
	if _tutorial_advice != null:
		_tutorial_advice.show_advice(text)


## 底部小提示条（原版 `MESSAGE_STYLE_HINT_FAST`）：5 秒后自己收起，不占流程
func show_tutorial_hint_fast(text: String) -> void:
	if _tutorial_advice != null and is_instance_valid(_tutorial_advice):
		_tutorial_advice.show_fast_hint(text)


## 箭头指向：0 = 收起，1 = 卡槽里的植物卡，2 = 场上的阳光，3 = 卡槽右边的铲子，
## 4 = 一块能种 `plant_id` 的草地（格心），5 = 草坪上第一株活着的植物
##
## 指向某张卡时同时让那张卡按原版 `SeedPacket::Draw()` 的 PICK_UP 状态闪
## （`GetFlashingColor(mMainCounter, 75)`）；箭头移开 / 收起即停 —— 与原版
## `TUTORIAL_LEVEL_1_PICK_UP_PEASHOOTER` 的状态进出同拍。
func point_tutorial_arrow(target: int, plant_id: StringName) -> void:
	_arrow_target = target
	_arrow_plant_id = plant_id
	if target == 0:
		_arrow_sun = null
		if _tutorial_advice != null:
			_tutorial_advice.hide_pointer()
	if target == 1:
		## 记住教程教的是哪张卡：草皮闪烁判「手里拿的是不是它」
		_tutorial_packet_plant_id = plant_id
	if _hud != null:
		_hud.set_tutorial_flash(plant_id if target == 1 else &"")
	if target != 0:
		_update_tutorial_arrow()


## 教程专属：按关卡给的落点掉一颗阳光，顺便记下箭头要跟的那颗
func spawn_tutorial_sun(position: Vector2, value: int) -> void:
	if _sun_spawner == null:
		return
	_arrow_sun = _sun_spawner.spawn_tutorial(position, value)


## 摆上本关的「开局预置植物」（`BattleLevel.initial_plants`）：装配完管理器就调，流程起播前
##
## 每项 `{plant, cells, first_time}`；`first_time = true` 的只在「本关从未通关过」时摆
## （1-5 铲子教学那 3 株豌豆射手：重打是保龄球正赛，草坪不能再被堵住）。
## 入树 / 占格仍走 `spawn_system_plants()` → `BattleManager.spawn_plant_at()`，这里只做筛选。
func _apply_initial_plants() -> void:
	if _level_def == null or _level_def.initial_plants.is_empty():
		return
	var cleared := is_level_cleared()
	var placed := 0
	for entry: Dictionary in _level_def.initial_plants:
		if bool(entry.get("first_time", false)) and cleared:
			continue
		var plant_id := StringName(entry.get("plant", &""))
		var raw_cells: Variant = entry.get("cells", [])
		if plant_id == &"" or not (raw_cells is Array) or (raw_cells as Array).is_empty():
			Log.error("战斗场景：initial_plants 里有一条缺少 plant / cells，已跳过")
			continue
		var cells: Array[Vector2i] = []
		cells.assign(raw_cells)
		spawn_system_plants(plant_id, cells)
		placed += cells.size()
	Log.info("战斗场景：开局预置植物 %d 株" % placed)


## 开局摆植物（原版 `Board::NewPlant()`）：关卡脚本给植物 id 与格子，这里转给管理器
func spawn_system_plants(plant_id: StringName, cells: Array[Vector2i]) -> void:
	if _manager == null:
		return
	for cell: Vector2i in cells:
		_manager.spawn_plant_at(plant_id, cell.y, cell.x)


## 教程「种草」闪烁期开 / 关：这一段里**只要手里拿着教程那张卡**，草皮就一明一暗
##
## 对应原版 `SeedPacket::MouseDown` → `SetTutorialState(TUTORIAL_LEVEL_1_PLANT_PEASHOOTER)`
## 进这个状态（`Board::DrawBackdrop()` 开始把草皮按 `GetFlashingColor()` 再画一遍），
## 种下 / 把卡放回 / 教程结束离开这个状态就停。所以是「跟着手里那张卡」，不是「跟着流程走了几步」——
## 玩家拿起第二株豌豆射手、或者 4 秒窗口里提前拿卡，草皮照样要闪。
func set_tutorial_sod_flash(active: bool) -> void:
	_sod_flash_phase = active
	_update_tutorial_sod_flash()


## 每帧（`_process`）与开关时都调一次：手里拿着教程那张卡 → 草皮闪
func _update_tutorial_sod_flash() -> void:
	if _map == null or not is_instance_valid(_map):
		return
	_map.set_sod_flash(_sod_flash_phase and _is_holding_tutorial_card())


## 手里拿着的卡是不是教程教的那张
func _is_holding_tutorial_card() -> bool:
	if _tutorial_packet_plant_id == &"" or _seed_bank == null:
		return false
	var card := _seed_bank.get_card(_seed_bank.selected_index)
	return card != null and card.plant_id == _tutorial_packet_plant_id


## 教程等待条件的唯一数据源：kind 与 `BattleEventWaitAction.Kind` 同序
## 0 = 捡卡，1 = 种植物，2 = 收阳光，3 = 阳光余额，4 = 拿铲子，5 = 铲植物，6 = 铲光草坪，
## 7 = 场上有没有僵尸（第一只僵尸出现）
func get_tutorial_progress(kind: int, plant_id: StringName) -> Dictionary:
	match kind:
		0:
			var taken := 0
			if plant_id == &"":
				for value: int in _taken_cards.values():
					taken += value
			else:
				taken = int(_taken_cards.get(plant_id, 0))
			## 玩家手快「拿卡 → 种下」连着点完时，种下也算捡过卡（Dream `_wait_select_plant` 同口径）
			return {"count": maxi(taken, _count_plants(plant_id))}
		1:
			return {"count": _count_plants(plant_id)}
		2:
			return {"count": _sun_collect_count}
		3:
			return {"value": _seed_bank.sun if _seed_bank != null else 0}
		4:
			return {"count": _shovel_take_count}
		5:
			return {"count": _dug_plant_count}
		6:
			return {"count": 1 if _count_all_plants() == 0 else 0}
		7:
			## 场上还站着几只僵尸（`wait_zombie_appear()` 只看「有没有」，见事件脚本的 `_satisfied`）
			return {"count": _count_zombies()}
	return {}


func _count_plants(plant_id: StringName) -> int:
	if _manager == null or plant_id == &"":
		return 0
	var count := 0
	for plant: Plant in _manager.get_plants():
		if plant != null and is_instance_valid(plant) and plant.id == plant_id:
			count += 1
	return count


## 草坪上还剩几株植物（铲子教学「铲光」用；不分种类）
func _count_all_plants() -> int:
	if _manager == null:
		return 0
	var count := 0
	for plant: Plant in _manager.get_plants():
		if plant != null and is_instance_valid(plant):
			count += 1
	return count


## 场上还站着几只僵尸（`wait_zombie_appear()` 的「第一只僵尸出现」判据）
func _count_zombies() -> int:
	if _manager == null:
		return 0
	var count := 0
	for zombie: Zombie in _manager.get_zombies():
		if zombie != null and is_instance_valid(zombie):
			count += 1
	return count


## 铲子教学计数：只有「被铲掉」的植物才算（被吃 / 被炸不算，原版也只看铲子那一路）
func _on_plant_removed_for_tutorial(plant: Plant) -> void:
	if plant != null and plant.death_cause == &"shovel":
		_dug_plant_count += 1


## 放开玩家操作（教程排在开战之前，靠这一步把草坪打开）
##
## 卡槽栏落下**不归这里管**：首周目 1-1~1-7 由流程的 `set_seed_bank()` 在铺草皮之后落，
## 传送带关由自己的 `show_seed_bank()` 落；这里默认顺手补一次只是为了兜底
## （`_reveal_seed_bank()` 幂等，已经落过就不再动）。
##
## [param reveal_seed_bank] 1-5 首周目铲子教学传 false：只放开手（能拿铲子 / 铲植物），
## 传送带整条继续藏在屏幕上方 —— 原版教学期间卡槽不出现，铲子单独画。
## 这种情况下 HUD 只把铲子放出来（`set_shovel_independent(true)`），开战那一拍再整条放下。
func set_operation_allowed(allowed: bool, reveal_seed_bank: bool = true) -> void:
	_operation_allowed = allowed
	if allowed:
		if _hud != null:
			_hud.set_shovel_independent(not reveal_seed_bank)
		if reveal_seed_bank:
			_reveal_seed_bank()
	Log.info("战斗场景：玩家操作已%s" % ("放开" if allowed else "锁住"))


## 卡槽栏落下（幂等；已经落过就不再动）
func _reveal_seed_bank() -> void:
	if _hud != null:
		_hud.introduce_seed_bank()


## 流程 `show_seed_bank()` 的入口：卡槽 / 传送带从屏幕上方落下
##
## 返回「还要等多久才落到位」（秒）：流程事件拿它决定要不要停一下再走下一步
## （原版 `TimeSeedBankOnEnd` 之后才发小推车）。已经落过的返回 0。
func show_seed_bank() -> float:
	if _hud == null:
		return 0.0
	var already := _hud.is_seed_bank_revealed()
	_reveal_seed_bank()
	return 0.0 if already else BattleHud.SEED_BANK_SLIDE_TIME


## 流程 `set_seed_bank()` 的入口：**不弹选卡界面**，按关卡卡组直接把卡槽填好再落下来
##
## 原版 `Board::InitLevel()` 的「卡槽错误的关卡」分支：`!ChooseSeedsOnCurrentLevel()` 时
## 按 `GetNumSeedsInBank()`（= min(卡槽上限, 已解锁植物数)）依次填前 N 种植物，全程没有选卡界面；
## 卡槽条则整体后移到 `CutScene` 的 `aTimePrepareEnd` 那一拍才落下（首周目 1-1~1-7）。
##
## [param card_ids] 空 = 关卡 `starting_cards` / 解锁进度（`BattleLevel.get_starting_cards()`）；
## 非空 = 本步显式指定的卡组（模组关卡中途换卡用）。
## 返回卡槽落下还要多久（秒），流程事件据此停到落位（与小推车那一步对齐）。
func set_seed_bank(card_ids: Array[StringName] = []) -> float:
	if _leaving or _level_def == null:
		return 0.0
	if _seed_bank == null:
		Log.warn("战斗场景：没有卡槽，设置卡槽被跳过")
		return 0.0
	if _seed_bank.is_conveyor:
		Log.warn("战斗场景：本关是传送带，设置卡槽请改用 setup_conveyor()")
		return 0.0
	var cards := _resolve_cards(card_ids) if not card_ids.is_empty() \
		else _level_def.get_starting_cards(ModLoader.registries)
	if cards.is_empty():
		Log.error("战斗场景：设置卡槽时没有可用卡片")
		return 0.0
	## 进关时 `_create_seed_bank()` 已经按同一份卡组装配好了：这时只把卡槽放下来，
	## 不再重设——重设会把这期间已经走掉的冷却打回起点，也和阳光余额无关
	var rebuilt := false
	if not _bank_has_cards(cards):
		## 只换卡组，不动阳光：传当前余额（原版固定卡组关种的也是关卡开局那笔钱）
		if not _seed_bank.setup(cards, _seed_bank.sun):
			Log.error("战斗场景：设置卡槽失败（卡组为空）")
			return 0.0
		rebuilt = true
	if _hud != null:
		## 选卡界面那套「卡片 / 铲子 / 菜单木牌先藏」要撤掉：它们跟卡槽一起回到画面
		_hud.set_chooser_mode(false)
		if rebuilt:
			_hud.setup(_seed_bank)
	Log.info("战斗场景：设置卡槽（%d 张卡%s）"
		% [cards.size(), "" if rebuilt else "，沿用进关时那份"])
	return show_seed_bank()


## 卡槽里现在是不是正好是这组卡（按 id 与顺序比）
func _bank_has_cards(cards: Array[CardDef]) -> bool:
	if _seed_bank == null or _seed_bank.packets.size() != cards.size():
		return false
	for i in cards.size():
		var packet := _seed_bank.packets[i]
		if packet == null or packet.card == null or packet.card.id != cards[i].id:
			return false
	return true


## 流程 `setup_conveyor()` 的入口：装配 / 重配传送带卡槽
##
## 各参数留空（延迟传 -1）= 用关卡 `_init()` 的 `conveyor_*`（与进关时 `_create_seed_bank()` 同一口径）。
## 重配后皮带仍是停着的，由流程的 `start_conveyor()` 放行。
func setup_conveyor(cards: Array[StringName] = [], weights: Array[Dictionary] = [],
		initial_cards: Array[StringName] = [], initial_delay: float = -1.0) -> void:
	if _seed_bank == null or _level_def == null:
		Log.warn("战斗场景：没有卡槽，装配传送带被跳过")
		return
	var pool := _resolve_cards(cards) if not cards.is_empty() \
		else _level_def.get_conveyor_cards(ModLoader.registries)
	var initial := _resolve_cards(initial_cards) if not initial_cards.is_empty() \
		else _level_def.get_conveyor_initial_cards(ModLoader.registries)
	var use_weights := weights if not weights.is_empty() else _level_def.conveyor_weights
	var delay := initial_delay if initial_delay >= 0.0 else _level_def.conveyor_initial_delay
	if not _seed_bank.setup_conveyor(pool, use_weights, initial, delay):
		Log.error("战斗场景：传送带装配失败（卡池为空）")
		return
	_seed_bank.conveyor_interval_scale = _level_def.conveyor_interval_scale
	_seed_bank.conveyor_weight_rule = Callable(_level_def, "conveyor_weight_for")
	_seed_bank.conveyor_context = _manager
	## 卡槽栏按新内容重建（`BattleHud.setup()` 会先摘掉旧的那一份）
	if _hud != null:
		_hud.setup(_seed_bank)
	Log.info("战斗场景：传送带装配完成（卡池 %d 张 / 开局 %d 张）"
		% [pool.size(), initial.size()])


## 流程 `start_conveyor()` 的入口：皮带开始滑动 + 定时补卡
func start_conveyor() -> void:
	if _seed_bank == null or not _seed_bank.is_conveyor:
		Log.warn("战斗场景：本关不是传送带，start_conveyor 被跳过")
		return
	_seed_bank.set_conveyor_paused(false)


## 开战事件调：僵王关让 boss 登场（非 boss 关什么都不做）
func spawn_final_boss() -> void:
	if _manager == null or _level_def == null or not _level_def.is_final_boss:
		return
	_manager.spawn_final_boss()


## 起本关的暴雨夜（4-10）：雨 + 黑幕/闪电，原版 `Challenge::UpdateStormyNight()`
##
## 进关第一步就起（黑场从过场一直持续到打完），状态机全在 `StormWeather` 里。
## 黑幕要挖空卡槽条 / 铲子 / 菜单，矩形由 HUD 现给（窗口缩放后自动跟上）。
func start_storm_weather() -> void:
	if _leaving or _map == null or not is_instance_valid(_map):
		return
	var holes := Callable()
	if _hud != null and is_instance_valid(_hud):
		holes = _hud.get_storm_blackout_rects
	_map.start_storm_weather(holes)


## 卡 id → 卡定义（没登记的跳过并记一条错误）
func _resolve_cards(card_ids: Array[StringName]) -> Array[CardDef]:
	var cards: Array[CardDef] = []
	for card_id: StringName in card_ids:
		var card := CardRegistry.find(ModLoader.registries, card_id)
		if card == null:
			Log.error("战斗场景：卡片 %s 没有登记，已跳过" % String(card_id))
			continue
		cards.append(card)
	return cards


## 开战覆盖（流程 `start_battle(wave_count, allowed_zombies)` 显式传数时由开战事件调）
##
## 开打前一刻才生效：`BattleFlow` 重新 `setup()`（波数 / 首波），出怪计划按新波数重生成。
## `-1` / 空数组 = 维持进关时配好的那一份。
func apply_battle_overrides(wave_count: int, allowed_zombies: Array[StringName]) -> void:
	var round_index := int(_entry.get("round", 1))
	if wave_count > 0 and _flow != null and _level_def != null:
		_level_def.configure_flow(_flow, _scene_setting, round_index, wave_count)
	if _spawner != null:
		_spawner.set_battle_overrides(wave_count, allowed_zombies)
	Log.info("战斗场景：开战覆盖（波数 %s / 允许出怪 %d 种）"
		% ["关卡字段" if wave_count <= 0 else str(wave_count), allowed_zombies.size()])


## 只把铲子单独画出来（卡槽继续藏着、玩家操作照旧锁着）
##
## 原版 1-5 一进关 HUD 上就有铲子（`Board::DrawShovel()` 只看关卡 unlocked），
## 但过场里板子是锁的、卡槽也还没落下；所以这一步只动 HUD 的「独立显示」开关，
## 真正放玩家动手仍然走 `set_operation_allowed(true, false)`。幂等。
func reveal_shovel() -> void:
	if _hud != null:
		_hud.set_shovel_independent(true)


## 小推车入场（车由 BattleManager 建好，这里只发「滚进来」指令）
func play_lawn_mower_intro() -> void:
	if _manager != null:
		_manager.play_lawn_mower_intro()


## 「准备…安放…植物」：整条 reanim 播一次（Ready → Set → Plant 由轨道自己排，共 1.75 秒）
##
## 原版把整个 `REANIM_READYSETPLANT` 加在 `RENDER_LAYER_SCREEN_FADE`（画在棋盘 / 卡槽 / 手持物之上），
## 所以这里挂 `Overlay` 而不是地图层；播完节点自毁，流程继续去开战。
## 资源缺了（场景 / 动画名对不上）只等同样时长，不让一次演出卡住流程。
func play_ready_set_plant() -> void:
	if _leaving:
		return
	var animator := ReanimAnimator.new()
	animator.name = "ReadySetPlant"
	if not animator.setup_scene(READY_SET_SCENE, "ReadySetPlant"):
		animator.free()
		await get_tree().create_timer(READY_SET_SECONDS, false).timeout
		return
	var origin := Vector2.ZERO
	if _manager != null and _manager.get_map() != null:
		origin = _manager.get_map().get_battle_origin()
	animator.position = origin + READY_SET_ORIGIN
	_overlay.add_child(animator)
	if not animator.play(READY_SET_ANIMATION, false):
		animator.queue_free()
		await get_tree().create_timer(READY_SET_SECONDS, false).timeout
		return
	var stream := AssetRegistry.get_audio(READY_SET_SOUND)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)
	## `process_always = false`：暂停菜单打开时这段演出跟着一起冻住
	await get_tree().create_timer(READY_SET_SECONDS, false).timeout
	if is_instance_valid(animator):
		animator.queue_free()


## 播一段戴夫对话：挂到 UI 层，等他离场才返回（关卡流程 `await` 这段）
##
## 台词每项 `{"text": String, "event": StringName}`；`event` 在念到那一句时发回本类，
## 由 `_on_dave_talk_event()` 解释（1-5 的 `show_bowling_stripe`）。
## 对话期间 `BattleCrazyDave` 自己铺一块全屏点击板，挡住草坪 / 卡槽的点击。
func play_dave_dialog(lines: Array) -> void:
	if _leaving or _ui_layer == null:
		return
	var dave := _spawn_dave(lines)
	await dave.finished
	if is_instance_valid(dave):
		dave.queue_free()


## 把戴夫摆到 UI 层（棋盘原点）并开始念 [param lines]；调用方负责 await / 释放
func _spawn_dave(lines: Array) -> BattleCrazyDave:
	var dave := BattleCrazyDave.new()
	dave.name = "CrazyDave"
	## 戴夫的身子和气泡都用原版 800x600 棋盘坐标，挂到棋盘原点去（宽屏居中后左右有黑边）
	var origin := Vector2.ZERO
	if _manager != null and _manager.get_map() != null:
		origin = _manager.get_map().get_battle_origin()
	dave.position = origin
	_ui_layer.add_child(dave)
	dave.talk_event.connect(_on_dave_talk_event)
	dave.start(lines)
	return dave


## 戴夫推销卡槽（原版 `CutScene` 1501~1570 + `DIALOG_PURCHASE_PACKET_SLOT`）
##
## 钱够：报价两句 → 停下弹「是 / 否」（`hold`）→ 按选择扣钱扩容 / 记一次拒绝 → 念结果。
## 钱不够：只有 2-2（[param money_hint_level]）念「攒到 $750 我就卖你点实用的」；
## 其余关静默跳过，原版同口径。
func play_dave_sell(money_hint_level: bool) -> void:
	if _leaving or _ui_layer == null:
		return
	var profile := UserManager.get_current_profile()
	if profile == null:
		return
	var price := profile.get_card_slot_upgrade_price()
	if price <= 0:
		return
	var coins := _wallet_coins()
	if coins < price:
		if not money_hint_level:
			return
		await play_dave_dialog(_dave_money_lines(price, coins))
		return
	var dave := _spawn_dave(_dave_offer_lines(profile, price))
	if _hud != null:
		## 原版报价那一拍会亮钱库（`Board::ShowCoinBank(100)`），这里亮到买家作完答
		_hud.set_coins(coins + _level_coins)
	## `hold_reached` 与 `finished` 谁先来听谁：角色资源缺失时戴夫会直接 `finished`，
	## 只 await hold 会把整段流程挂死
	var state := {"hold": false, "finished": false}
	dave.hold_reached.connect(func(_index: int) -> void: state["hold"] = true)
	dave.finished.connect(func() -> void: state["finished"] = true)
	while not state["hold"] and not state["finished"] and not _leaving:
		await get_tree().process_frame
	if not state["hold"]:
		if is_instance_valid(dave):
			dave.queue_free()
		return
	var accepted := await _ask_card_slot_purchase(profile, price)
	if _leaving or not is_instance_valid(dave):
		if is_instance_valid(dave):
			dave.queue_free()
		return
	var bought := false
	if accepted:
		bought = _buy_card_slot_upgrade(price)
	else:
		## 原版 `mDidntPurchasePacketUpgrade++`：拒绝两次后戴夫不再提
		profile.card_slot_declines += 1
		UserManager.save_users()
	dave.resume_after_hold(_dave_result_lines(bought))
	await dave.finished
	if is_instance_valid(dave):
		dave.queue_free()


## 报价台词：第一档照 `CRAZY_DAVE_1501`，第二档照 `1551`（只有这两档归戴夫卖）
func _dave_offer_lines(profile: PlayerProfile, price: int) -> Array:
	var slots := profile.get_card_slot_num()
	var cost := BattleHud.format_money(price)
	var first := profile.card_slot_upgrades == 0
	var intro := "嘿！想再增加一个卡片槽吗？" if first else "嘿！想多加一个卡片槽吗？"
	## 原版 1502 在「你」和价格之间有个空格，1552 没有；两句分开搬
	var cost_text := "这将花费你%s，之后你每关能选%d种植物而不是%d种！"
	if first:
		cost_text = "这将花费你 %s，之后你每关能选%d种植物而不是%d种！"
	return [
		{"text": intro},
		{"text": cost_text % [cost, slots + 1, slots]},
		## `{NO_CLICK}` + `hold`：这一句不画「点击继续」，等报价框答完再往下
		{"text": "{NO_CLICK}听起来怎么样？", "hold": true},
	]


## 钱不够的提示（原版 `CRAZY_DAVE_1401` / `1402`；0 块钱不念第一条）
func _dave_money_lines(price: int, coins: int) -> Array:
	var lines: Array = []
	if coins > 0:
		lines.append({"text": "嘿，你目前已经收集了 %s 枚金币！"
			% BattleHud.format_money(coins)})
	lines.append({"text": "当你收集到%s时， 我会卖给你一些实用的东西！"
		% BattleHud.format_money(price)})
	return lines


## 买完 / 不买之后的结果台词（原版 `1510/1511`、`1560`、`1520/1570`）
func _dave_result_lines(bought: bool) -> Array:
	if not bought:
		return [{"text": "真扫兴啊!"}]
	var profile := UserManager.get_current_profile()
	if profile == null:
		return [{"text": "好的！"}]
	var price := profile.get_card_slot_upgrade_price()
	## 第一档买完还会预告第二档（原版 1510），第二档买完只剩一句 1560
	if profile.card_slot_upgrades < BattleLevel.DAVE_SELL_MAX_UPGRADES and price > 0:
		return [
			{"text": "太好了！然后当你攒到%s，我将给你升级到%d个卡片槽！"
				% [BattleHud.format_money(price), profile.get_card_slot_num() + 1]},
			{"text": "回见！"},
		]
	return [{"text": "好的！"}]


## 弹「升级到 N 个卡片槽？」的是 / 否框；返回玩家选择（界面起不来按不买处理）
func _ask_card_slot_purchase(profile: PlayerProfile, price: int) -> bool:
	if _overlay == null:
		return false
	var instance := AssetRegistry.instantiate(DAVE_SELL_DIALOG_SCENE)
	var dialog := instance as DaveSellDialog
	if dialog == null:
		Log.error("战斗场景：戴夫报价框实例化失败（%s）" % DAVE_SELL_DIALOG_SCENE)
		if instance != null:
			instance.free()
		return false
	_overlay.add_child(dialog)
	_set_modal(true)
	dialog.open(profile.get_card_slot_num() + 1, BattleHud.format_money(price))
	var accepted: bool = await dialog.answered
	if is_instance_valid(dialog):
		dialog.queue_free()
	_set_modal(false)
	return accepted


## 扣钱 + 记一档卡槽扩充 + 落盘；本关立刻按新格数走（选卡界面读 `get_card_slot_count()`）
func _buy_card_slot_upgrade(price: int) -> bool:
	var profile := UserManager.get_current_profile()
	if profile == null or price <= 0:
		return false
	if profile.coins < price or profile.is_card_slot_upgrade_max():
		return false
	if not profile.add_card_slot_upgrade():
		return false
	profile.add_coins(-price)
	UserManager.save_users()
	## 本关的卡槽格数跟着涨：选卡面板的槽位、卡槽栏的排布都读这一个数
	if _level_def != null:
		_level_def.card_slot_count = profile.get_card_slot_num()
	if _hud != null:
		_hud.set_coins(profile.coins + _level_coins)
	Log.info("战斗场景：买下第 %d 档卡槽扩充（-%s，现 %d 格，余额 %s）" % [
		profile.card_slot_upgrades, BattleHud.format_money(price),
		profile.get_card_slot_num(), BattleHud.format_money(profile.coins),
	])
	return true


## 戴夫台词里的触发事件（只认 1-5 用到的这一条，别的一律告警）
func _on_dave_talk_event(event_name: StringName) -> void:
	match event_name:
		&"show_bowling_stripe":
			show_bowling_stripe(true)
		_:
			Log.warn("战斗场景：戴夫台词事件未处理（%s）" % String(event_name))


## 相机归位：先 2 秒移回归位点（棋盘居中），镜头停稳后再收掉预览僵尸；已在归位点就直接返回
## 顺序照原版 `CutScene::Update()`：`RemoveCutsceneZombies()` 排在整段过场结束
## （`TimePanLeftEnd` 之后的草皮 / 推车 / 准备演出都播完）才调，镜头左移期间预览僵尸一直站在
## 街上跟着画面走。先清再移会让玩家在右侧画面里看着整排僵尸凭空消失。
func play_camera_back() -> void:
	if not _leaving and _camera != null:
		await _camera.move_back_ori()
	_clear_zombie_preview()


## 关卡级地图三步（流程开头逐个调）：能用的行 / 底图 / 草皮层
##
## 分别对应 `BattleLevel.set_playable_rows()` / `set_background()` / `set_sod_layers()`，
## 三步各自可省。二周目整份忽略：原版只有首周目前四关是未铺草皮地图
## （`IsFirstTimeAdventureMode()`），二周目起满 5 行草皮、底图也不换。
func set_playable_rows(rows: Array) -> void:
	if not _can_apply_level_map():
		return
	_map.set_playable_rows(rows)


## 换成本关的底图（原版 `IMAGE_BACKGROUND1UNSODDED`）
func set_unsodded_background(path: String) -> void:
	if not _can_apply_level_map():
		return
	_map.set_unsodded_background(path)


## 搭本关的草皮层（固定层满宽 / 揭示层宽 0 等 `roll_sod()` 起播）
func set_sod_layers(layers: Array, rolls: Array = []) -> void:
	if not _can_apply_level_map():
		return
	_map.set_sod_layers(layers, rolls)


## 关卡级地图能不能改：没在离场、首周目、地图还在
func _can_apply_level_map() -> bool:
	if _leaving or _map == null or not is_instance_valid(_map):
		return false
	return int(_entry.get("round", 1)) <= 1


## 铺草皮（1-1 首周目）：草皮从左往右滚开，2 秒铺完（草皮卷 / 泥点 / digger 音由地图起）
##
## 排在相机归位之后（原版 `TimePanLeftEnd == TimeRollSodStart`）；没有草皮层的关直接返回。
func play_sod_reveal() -> void:
	if _leaving or _map == null or not is_instance_valid(_map):
		return
	await _map.play_sod_reveal()


## 本关是否**曾经**通关过（教程只播一次）
##
## 口径取 round = 1（不是当前周目）：二周目重打 1-1 / 1-2 时记录里还是首周目的，
## 传当前周目会让 `is_cleared()` 永远为 false，教程每轮重播（原版只给首次冒险播教程）。
func is_level_cleared() -> bool:
	var dir := UserManager.get_current_user_dir()
	if dir.is_empty():
		return false
	var level := int(_entry.get("level", 0))
	if level <= 0:
		return false
	var save := AdventureSave.load_from_dir(dir)
	return save.is_cleared(level, 1)


## 每帧重算箭头落点：卡槽栏会滑入 / 窗口会改尺寸、阳光会掉下来，所以要跟着走
func _update_tutorial_arrow() -> void:
	if _tutorial_advice == null:
		return
	if _arrow_target == 1:
		var rect := _tutorial_card_rect(_arrow_plant_id)
		if rect.size.x <= 0.0:
			return
		## 原版箭头系统原点 = 种子包左上角（`TutorialArrowShow(mSeedBank->mX + packet.mX, ...)`）
		_tutorial_advice.point_at_seed_packet(_arrow_local(rect.position))
	elif _arrow_target == 2 and _arrow_sun != null and is_instance_valid(_arrow_sun):
		## 阳光在世界画布上（受相机平移），先换成屏幕位置再进提示条
		_tutorial_advice.point_at_sun(
				_arrow_local(_arrow_sun.get_global_transform_with_canvas().origin))
	elif _arrow_target == 3 and _hud != null:
		## 铲子：原版 `TutorialArrowShow(shovelRect.x + w/2 - 25, shovelRect.y + h - 65)`
		## （`Board::SetTutorialState` 的 TUTORIAL_SHOVEL_PICKUP 分支）
		var rect := _hud.get_shovel_rect()
		if rect.size.x <= 0.0:
			return
		var origin := Vector2(rect.position.x + rect.size.x * 0.5 - 25.0,
			rect.position.y + rect.size.y - 65.0)
		_tutorial_advice.point_at_shovel(_arrow_local(origin))
	elif _arrow_target == 4:
		## 草地上能种这一格：每帧重找（玩家把格子占了就自动换一块）
		var screen_point := _tutorial_lawn_screen_point(_arrow_plant_id)
		if screen_point.x < 0.0:
			return
		_tutorial_advice.point_at_point(_arrow_local(screen_point))
	elif _arrow_target == 5:
		var plant := _tutorial_first_plant()
		if plant == null or not is_instance_valid(plant):
			return
		_tutorial_advice.point_at_point(_arrow_local(
			plant.get_global_transform_with_canvas().origin + PLANT_ARROW_HEAD_OFFSET))


## 「指草地」这一支：找一块能种下 [param plant_id] 的格子，返回格心的屏幕坐标；
## 找不到返回 (-1, -1)。挑格顺序照原版教程的观感：先中间几行、再从第 3 列往两边铺。
func _tutorial_lawn_screen_point(plant_id: StringName) -> Vector2:
	if _manager == null:
		return Vector2(-1.0, -1.0)
	var map := _manager.get_map()
	if map == null:
		return Vector2(-1.0, -1.0)
	var rows := _manager.get_row_count()
	for lane: int in [2, 1, 3, 0, 4]:
		if lane < 0 or lane >= rows or not map.can_use_row(lane):
			continue
		for col: int in [2, 1, 3, 0, 4, 5, 6, 7, 8]:
			if col < 0 or col >= BattleManager.PLANT_COLUMNS:
				continue
			if _manager.get_plant_at(lane, col) != null:
				continue
			if not _is_lawn_cell_plantable(lane, col, plant_id):
				continue
			return map.get_global_transform_with_canvas() * map.get_cell_center(col, lane)
	return Vector2(-1.0, -1.0)


## 这一格能不能种下这种植物（「指草地」用；只判地形能不能容它，不判阳光 / 冷却）
##
## [param plant_id] 空 = 只要是个空草地就算。
func _is_lawn_cell_plantable(lane: int, _col: int, plant_id: StringName) -> bool:
	if plant_id == &"" or _manager == null:
		return true
	var def := PlantRegistry.find(ModLoader.registries, plant_id)
	if def == null:
		return true
	var map := _manager.get_map()
	if map == null:
		return true
	## 水生植物只有泳池行放得下
	if def.is_aquatic() and not map.is_pool_row(lane):
		return false
	return true


## 草坪上第一株还活着的植物（「指植物」用；没有返回 null）
func _tutorial_first_plant() -> Plant:
	if _manager == null:
		return null
	for plant: Plant in _manager.get_plants():
		if plant != null and is_instance_valid(plant):
			return plant
	return null


## 屏幕坐标 → 提示条控件的局部坐标
##
## `Control` 没有 `Node2D` 的 `to_local()`；卡槽在 `HudLayer`、提示条在 `UILayer`、阳光在
## 默认画布（带相机变换），三者坐标系互不相干。调用方各自先换成屏幕坐标（卡槽层没有变换，
## `get_global_rect()` 就是屏幕坐标），这里再用「含画布变换的全局变换」求逆落进提示条自己那儿。
func _arrow_local(screen_point: Vector2) -> Vector2:
	if _tutorial_advice == null or not is_instance_valid(_tutorial_advice):
		return screen_point
	return _tutorial_advice.get_global_transform_with_canvas().affine_inverse() * screen_point


## 某张植物卡在屏幕上的矩形；卡槽栏还没建 / 没有这张卡返回空矩形
func _tutorial_card_rect(plant_id: StringName) -> Rect2:
	if _hud == null:
		return Rect2()
	return _hud.get_card_rect(plant_id)


func _on_card_taken_for_tutorial(payload: Dictionary) -> void:
	var id := StringName(payload.get("card_id", &""))
	_taken_cards[id] = int(_taken_cards.get(id, 0)) + 1
	## 原版拿起种子包就离开 PICK_UP 状态（`SeedPacket::MouseDown` →
	## `SetTutorialState(TUTORIAL_LEVEL_1_PLANT_PEASHOOTER)` → `TutorialArrowRemove()`）：
	## 指着这张卡的箭头与卡面闪烁同拍收掉，别跟着手一直指
	if _arrow_target == 1 and id == _arrow_plant_id:
		point_tutorial_arrow(0, &"")


func _on_card_used_for_tutorial(payload: Dictionary) -> void:
	var id := StringName(payload.get("card_id", &""))
	_taken_cards[id] = maxi(int(_taken_cards.get(id, 0)), 1)


func _on_sun_changed_for_tutorial(payload: Dictionary) -> void:
	var value := int(payload.get("value", 0))
	if _last_sun_value >= 0 and value > _last_sun_value:
		_sun_collect_count += 1
	_last_sun_value = value
#endregion


#region 暂停面板
## 遮罩层是否吃点击：有全屏面板打开时必须吃掉，否则会点到下面的地图 / 卡槽
func _set_modal(active: bool) -> void:
	_overlay.mouse_filter = (Control.MOUSE_FILTER_STOP if active
		else Control.MOUSE_FILTER_IGNORE)
	if _hand != null:
		_hand.set_click_enabled(not active)


func _hide_overlay() -> void:
	_pause_dialog.visible = false
	if _confirm_dialog != null:
		_confirm_dialog.close()
		_confirm_action = &""
	_result_panel.hide()
	_game_over_dialog.hide()
	_game_over_menu.hide()
	_abort_label.hide()
	_set_modal(false)


func _toggle_pause_menu() -> void:
	if _leaving or _result_panel.visible or _game_over_dialog.visible:
		return
	if _pause_dialog.visible:
		_close_pause_menu()
	else:
		_open_pause_menu()


## 打开暂停菜单（原版 ESC / 右上菜单按钮 → `LawnApp::DoNewOptions(false)`）：
## 面板是 `NewOptionsDialog` 的战斗分支；原版 Board 也停，所以整棵树暂停
func _open_pause_menu() -> void:
	if _leaving or _result_panel.visible or _game_over_dialog.visible or _pause_dialog.visible:
		return
	if _hud != null:
		_hud.clear_shovel()
	_pause_dialog.open()
	get_tree().paused = true
	CoreEvents.emit(CoreEvents.BATTLE_PAUSED, {"paused": true})


func _close_pause_menu() -> void:
	_pause_dialog.close()


## 暂停面板关闭（「返回游戏」/ `Esc`）：解除树暂停
func _on_pause_closed() -> void:
	get_tree().paused = false
	CoreEvents.emit(CoreEvents.BATTLE_PAUSED, {"paused": false})


## 暂停菜单的「重新开始关卡」：原版 `NewOptionsDialog` 先按模式取文案，
## 再弹 `DIALOG_CONFIRM_RESTART`（`BUTTONS_YES_NO`，是 = `[RESTART_LABEL]`）
func _request_restart() -> void:
	var texts := _restart_confirm_texts()
	_confirm_action = &"restart"
	_confirm_dialog.open(texts[0], texts[1], "重新开始", "取消")


## 暂停菜单的「主菜单」：原版 `LawnApp::DoConfirmBackToMain()` 的 `DIALOG_CONFIRM_BACK_TO_MAIN`
##
## 原版正文写「你的游戏已储存」；本作不做关卡内续玩（退出即放弃本关），
## 文案改成「本关进度不会保存」，差异见 `docs/模块/选项面板.md`。
func _request_leave_to_menu() -> void:
	_confirm_action = &"menu"
	_confirm_dialog.open("离开游戏？", "你想要回到\n主菜单吗？\n\n本关进度不会保存。", "离开", "取消")


## 重开确认框的标题 / 正文（原版按谜题 / 挑战 / 生存 / 普通四种分支取串）
func _restart_confirm_texts() -> PackedStringArray:
	if _level_def != null and _level_def.is_survival:
		return PackedStringArray(["重新开始生存挑战？", "你想要再次从头\n进行这次生存挑战么？"])
	if _level_def != null and (_level_def.is_pot_mode or _level_def.is_izombie):
		return PackedStringArray(["重新开始？", "你想要再次从头\n进行这个益智游戏么？"])
	if _level_def != null and _level_def.adventure_level > 0:
		return PackedStringArray(["重新开始本关？", "你想要再次从头\n进行这一关卡么？"])
	return PackedStringArray(["重新开始挑战？", "你想要再次从头\n进行这次挑战么？"])


func _on_confirm_accepted() -> void:
	var action := _confirm_action
	_confirm_action = &""
	match action:
		&"restart":
			_restart_level()
		&"menu":
			_return_to_menu()


## 取消：确认框自己已经隐藏，暂停面板照旧亮着
func _on_confirm_canceled() -> void:
	_confirm_action = &""


## 暂停菜单的「查看图鉴」：原版是模态子对话框，这里把图鉴场景当覆盖层叠在暂停菜单上
func _open_almanac() -> void:
	_open_almanac_overlay(true)


## 选卡界面的「图鉴」按钮：关掉之后回到选卡界面（没有暂停菜单要还原）
func _open_chooser_almanac() -> void:
	_open_almanac_overlay(false)


func _open_almanac_overlay(return_to_pause: bool) -> void:
	if _almanac != null or _leaving:
		return
	var instance := AssetRegistry.instantiate(ALMANAC_SCENE)
	_almanac = instance as Control
	if _almanac == null:
		Log.error("战斗场景：图鉴场景实例化失败（%s）" % ALMANAC_SCENE)
		if instance != null:
			instance.free()
		return
	_almanac_returns_to_pause = return_to_pause
	_almanac.set("overlay_mode", true)
	## 暂停中也要能点：跟着暂停菜单一起 ALWAYS
	_almanac.process_mode = Node.PROCESS_MODE_ALWAYS
	_almanac.tree_exited.connect(_on_almanac_closed)
	if return_to_pause:
		_pause_dialog.visible = false
	_overlay.add_child(_almanac)


func _on_almanac_closed() -> void:
	_almanac = null
	if _leaving or _result_panel.visible or _game_over_dialog.visible:
		return
	if _almanac_returns_to_pause:
		_pause_dialog.visible = true
#endregion


#region 退出
## 回主菜单
func _return_to_menu() -> void:
	if not _stop_battle():
		return
	## 进关参数指定了回程场景（模组关卡：打完 / 中途退出回它自己的选关页）就回那里
	var return_scene := String(_entry.get("return_scene", ""))
	if not return_scene.is_empty():
		GlobalUtils.change_scene(return_scene)
		return
	## 生存（含输了以后的结算框「主菜单」）回生存页，原版 `ShowChallengeScreen(SURVIVAL)`
	if _is_survival_level():
		ChallengeScreen.requested_page = ChallengeDefs.PAGE_SURVIVAL
		GlobalUtils.change_scene(BattleLauncher.CHALLENGE_SCREEN_PATH)
		return
	BattleLauncher.leave_to_start_menu()


## 收尾本场战斗：停流程 / 停管理器 / 发「退出关卡」；返回是否这一次真的收了尾
##
## 去颁奖场景与回主菜单都先走这里（区别只在最后切哪个场景）。
func _stop_battle() -> bool:
	if _leaving:
		return false
	_release_pause()
	_leaving = true
	if _whack != null:
		_whack.stop()
	if _hammer != null:
		_hammer.visible = false
	if _timeline != null:
		_timeline.stop()
	if _manager != null:
		_manager.shutdown()
	CoreEvents.emit(CoreEvents.BATTLE_LEVEL_EXITED, {
		"level": int(_entry.get("level", 0)),
	})
	return true


## 暂停菜单的「重新开始关卡」（原版 `BOARDRESULT_RESTART` + `PreNewGame`）：
## 从头打同一关
func _restart_level() -> void:
	if _leaving:
		return
	_release_pause()
	_leaving = true
	if _timeline != null:
		_timeline.stop()
	if _manager != null:
		_manager.shutdown()
	var entry := _entry.duplicate(true)
	Log.info("战斗场景：重新开始第 %d 关" % int(entry.get("level", 0)))
	if not BattleLauncher.enter(entry):
		_abort("重新开始关卡失败：进关参数无效")


## 离开战斗前把暂停状态收干净（切场景 / 重开时不能带着 `paused` 走）
func _release_pause() -> void:
	get_tree().paused = false
	if _pause_dialog != null:
		_pause_dialog.visible = false
	if _confirm_dialog != null:
		_confirm_dialog.close()
	_confirm_action = &""
	if _almanac != null and is_instance_valid(_almanac):
		_almanac.queue_free()
	_almanac = null


## 进关参数 / 资源有问题：提示一下再回主菜单，不留死在战斗场景里
func _abort(message: String) -> void:
	Log.error("战斗场景：%s" % message.replace("\n", " "))
	_release_pause()
	_leaving = true
	if _timeline != null:
		_timeline.stop()
	_abort_label.text = message
	_abort_label.show()
	_set_modal(true)
	set_process(false)
	await get_tree().create_timer(ABORT_HOLD_TIME).timeout
	GlobalUtils.change_scene(START_MENU_SCENE)
#endregion
