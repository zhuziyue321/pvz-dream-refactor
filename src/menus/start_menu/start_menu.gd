extends Control
## 主菜单（原版 `SelectorScreen`，实现见 `Lawn/Widget/GameSelector.cpp`）
##
## 结构：天空底板 + 云 + 三块背景（左树 / 中房子 / 右墓碑板）+ 右侧木牌按钮 + 左上欢迎木牌。
## 三块背景的坐标取自原版 reanim 滑入后的最终位置（对照 `../Dream/src/menus/start_menu/start_menu.tscn`），
## 开场从屏幕下方滑上来对应原版 `anim_open`。
##
## 云和叶子在原版里是逐帧 reanim：这里没有搬帧数据，云改成按各自速度横向漂（到边回卷），
## 叶子改成小幅正弦摆动；差异记在 `docs/备忘.md`。
##
## 画面基准：16:9 的 1066x600（`canvas_items` + `keep_height`，窗口比例 16:9~4:3 任意）。
## 左树 / 右墓碑板锚在**屏幕左右边缘**（水平方向贴边自适应，含按钮组 / 花 / 选项），
## 中间房子 / 云在居中固定的 `Stage`（1066x600）里，窄窗口左右对称裁掉，
## 木牌贴屏幕左上；`Backdrop` 是窗口比 16:9 还宽时的黑底兜底。
##
## 状态：用户系统已接入（`UserManager` + `UserDialog`），木牌名字 / 冒险关卡号 /
## 模式解锁 / 道具入口都按当前用户档算 ——
##   · 没开打冒险模式：Start Adventure 木牌，不显示关卡号
##   · 迷你游戏 / 解谜 / 生存 未解锁 → 置灰，点击给解锁提示
##   · 花园 / 图鉴 / 商店 未获得 → 整块隐藏
##
## 二级界面接线（全部对标 `GameSelector::ButtonDepress`）：
##   · 冒险模式 → 僵尸手破土过场（`assets/reanim/Zombie_hand.tscn`，R2Ga 从原版 reanim 转出）
##   · 三个模式 → 选关界面（`challenge_screen.tscn`，按页号进）
##   · 选项     → 场景内模态面板（`options_dialog.tscn`）
##   · 帮助     → 僵尸笔记页（`help_screen.tscn`）
##   · 花园 / 图鉴 / 商店 → 各自的框架场景（棋盘 / 图鉴 / 商品数据都没移植）
##   · 成就墙 → 左树底部基座（原版 `_HAS_ACHIEVEMENTS` 版本的 `mAchievementsButton`）

#region 常量
## 三块背景滑入后的最终位置（原版 reanim 的末帧）
##
## 左树 / 右墓碑板**贴屏幕左右边缘**（.tscn 里锚左下 / 右下），宽度怎么变都贴边，
## 所以这里只记滑入终点的 y；中间房子锚在居中画布 `Stage` 的左下角（左沿 x=0
## 紧贴屏幕左沿，720 宽超出屏幕右侧的部分由正好盖在那里的墓碑板挡住），
## 坐标按 1066x600。
const STAGE_W := 1066.0
const STAGE_H := 600.0
const BG_RIGHT_HOME_Y := 41.0
const BG_LEFT_HOME_Y := -80.0
const BG_CENTER_HOME := Vector2(0.0, 250.0)
const WOOD_SIGN_HOME := Vector2(23.0, -8.0)
## 「换用户」小木牌在 WoodSign 里的本地坐标（与 .tscn 的偏移一致）
const CHANGE_USER_HOME := Vector2(2.5, 134.8)
## 背景滑入耗时；木牌在背景到位后再落下来（原版 anim_open 的时序，单位秒）
const SLIDE_TIME := 0.5
const SIGN_DROP_TIME := 0.43
const SIGN_BOUNCE_TIME := 0.13

## 未解锁的模式按钮 → 解锁提示（门槛取自原版：迷你游戏 3-2 / 解谜 4-6 / 生存 5-10）
## 换行是手写的：Godot 的自动换行按字符断行，中文会在词中间劈开（"迷你游/戏"）。
const MODE_UNLOCK_TIP := {
	"BG_Right/Menu/Button2": "通关冒险模式 3-2 后\n才能进入迷你游戏",
	"BG_Right/Menu/Button3": "通关冒险模式 4-6 后\n才能进入解谜模式",
	"BG_Right/Menu/Button4": "通关冒险模式 5-10 后\n才能进入生存模式",
}
## 未获得的道具入口（花园 5-4 / 图鉴 2-4 / 商店 3-4）：没解锁就整块隐藏
const ITEM_BUTTON_PATHS: Array[String] = [
	"BG_Right/Item/TextureButton",
	"BG_Right/Item/TextureButton2",
	"BG_Right/Item/TextureButton3",
]
## 关卡号三个 Sprite2D 的基准本地坐标（照原版 `GameSelector::DrawOverlay` 的 +486/+509/+518 换算到 LevelText 内）
const LEVEL_FIRST_HOME := Vector2(6.0, 8.0)
const LEVEL_SECOND_HOME := Vector2(29.0, 11.0)
const LEVEL_SECOND_LOW_HOME := Vector2(38.0, 12.0)

## 冒险模式木牌的两套贴图：没开打（Start Adventure）/ 已开打（Adventure + 关卡号）
## 原版 `GameSelector::SyncProfile` 的 `mShowStartButton` 决定用哪套。
const ADVENTURE_TEXTURE_PATH := "res://pak/reanim/SelectorScreen_Adventure_button.png"
const ADVENTURE_HIGHLIGHT_PATH := "res://pak/reanim/SelectorScreen_Adventure_highlight.png"
const START_ADVENTURE_TEXTURE_PATH := "res://pak/reanim/SelectorScreen_StartAdventure_Button1.png"
const START_ADVENTURE_HIGHLIGHT_PATH := "res://pak/reanim/SelectorScreen_StartAdventure_Highlight.png"

## 未解锁模式按钮的灰度（原版 `SetColor(Color(128,128,128))`）
const LOCKED_TINT := Color(0.5, 0.5, 0.5, 1.0)

## 没有任何用户时（首次启动的创建面板还没关掉）木牌上的兜底名字。
## 原版在 `GameSelector::Draw` 里画 `mPlayerInfo->mName + '!'`；有用户时一律读当前用户。
const PLACEHOLDER_PLAYER_NAME := "玩家"

## 木牌名字的落点，口径照抄 `GameSelector::Draw`：
##   `aOffsetMatrix.Translate(170.5f - (int)(aStringWidth * 0.5f), 102.5f)`
## 注意这两个数是**屏幕坐标**（原版把名字当 woodsign1 的附件挂在「基础姿态」空间里，
## 木牌落定后 overlay ≈ 单位阵，offset 就是画面绝对位置），不是相对贴图左上角：
## woodsign1 轨道自身在 (22, -8)（再叠 reanim 的 0.5 位置），而本项目里木牌 Control
## 的原点就是贴图左上角，所以这里减掉贴图那一截，得到相对木牌的落点。
const PLAYER_NAME_CENTER_X := 170.5 - 22.5
const PLAYER_NAME_BASELINE_Y := 102.5 + 7.5

## 用户面板场景（列表页；新建 / 删除确认两页由它自己按兄弟节点挂出来）
const USER_DIALOG_SCENE := "res://src/menus/start_menu/user_dialog.tscn"
## 二级界面（原版 `GameSelector::ButtonDepress` 各个分支的目标）
const CHALLENGE_SCREEN_SCENE := "res://src/menus/challenge_screen/challenge_screen.tscn"
const OPTIONS_DIALOG_SCENE := "res://src/menus/start_menu/options_dialog.tscn"
const HELP_SCREEN_SCENE := "res://src/menus/help_screen/help_screen.tscn"
const STORE_SCREEN_SCENE := "res://src/menus/store_screen/store_screen.tscn"
const ALMANAC_SCREEN_SCENE := "res://src/menus/almanac_screen/almanac_screen.tscn"
const ZEN_GARDEN_SCENE := "res://src/menus/zen_garden/zen_garden_screen.tscn"
const ACHIEVEMENTS_SCENE := "res://src/menus/achievements/achievements_screen.tscn"
## 道具入口 → 目标场景（顺序与 `ITEM_BUTTON_PATHS` 一致：花园 / 图鉴 / 商店）
const ITEM_SCENES := {
	"BG_Right/Item/TextureButton": ZEN_GARDEN_SCENE,
	"BG_Right/Item/TextureButton2": ALMANAC_SCREEN_SCENE,
	"BG_Right/Item/TextureButton3": STORE_SCREEN_SCENE,
}
## 模式按钮 → 选关界面的页号（原版 `GameSelector_MiniGame/Puzzle/Survival` 的 `ChallengePage`）
const MODE_PAGES := {
	"BG_Right/Menu/Button2": ChallengeDefs.PAGE_CHALLENGE,
	"BG_Right/Menu/Button3": ChallengeDefs.PAGE_PUZZLE,
	"BG_Right/Menu/Button4": ChallengeDefs.PAGE_SURVIVAL,
}

## 僵尸手破土过场（R2Ga 从 `pak/reanim/Zombie_hand.reanim` 转出的场景，动画名 `ALL_ANIMS`）
const ZOMBIE_HAND_SCENE := "res://assets/reanim/Zombie_hand.tscn"
const ZOMBIE_HAND_ANIM := "ALL_ANIMS"
## 原版 `AddReanimation(-70, 10)` 是**屏幕坐标**；本项目把右墓碑板贴到屏幕右边缘
## （原版 800 画面里它在 x=71、y=41），所以手挂到 `BG_Right` 下并减掉这一截：
## (-70 - 71, 10 - 41)。这样手随墓碑板贴边，永远落在右半边。
const ZOMBIE_HAND_OFFSET := Vector2(-141.0, -31.0)
## 原版 `mStartCounter`：125 tick 播 evil laugh、450 tick 进关（100 tick/秒）
const ADVENTURE_LAUGH_TIME := 1.25
const ADVENTURE_HOLD_TIME := 4.5
## 起程时冒险木牌每 20 tick 闪一次（原版 `mStartButton->SetColor(Color(128,128,128))` 的开关）
const ADVENTURE_BLINK_INTERVAL := 0.2

## 原版音效对应关系（`pak/sounds/` 文件名即原版资源名）
const SFX_BLEEP := "res://pak/sounds/bleep.ogg"            ## 悬停：FOLEY_BLEEP
const SFX_TAP := "res://pak/sounds/tap.ogg"                ## 普通按钮：SOUND_TAP
const SFX_GRAVEBUTTON := "res://pak/sounds/gravebutton.ogg" ## 模式木牌：SOUND_GRAVEBUTTON
const SFX_ROLL_IN := "res://pak/sounds/roll_in.ogg"        ## 开场滚动：SOUND_ROLL_IN
const SFX_LIMBS_POP := "res://pak/sounds/limbs_pop.ogg"    ## 点花：FOLEY_LIMBS_POP
const SFX_DIRT_RISE := "res://pak/sounds/dirt_rise.ogg"    ## 僵尸手破土：FOLEY_DIRT_RISE
const SFX_EVILLAUGH := "res://pak/sounds/evillaugh.ogg"    ## 起程奸笑：SOUND_EVIL_LAUGH
const SFX_LOSEMUSIC := "res://pak/sounds/losemusic.ogg"    ## 起程停乐：SOUND_LOSEMUSIC

## 每朵云横向漂移的速度（像素/秒），顺序与场景里 `Cloud` 下的子节点一致
const CLOUD_SPEEDS: Array[float] = [6.0, 9.0, 4.5, 7.5, 5.0, 3.0]
#endregion

#region 节点
## 16:9 固定画布：窗口比例变窄时左右对称裁掉，画布内的坐标永远按 1066x600 算
@onready var _stage: Control = $Stage
@onready var _bg_right: TextureRect = $BG_Right
@onready var _bg_left: TextureRect = $BG_Left
@onready var _bg_center: TextureRect = $Stage/BG_Center
@onready var _cloud_layer: Control = $Stage/Cloud
@onready var _wood_sign: Control = $WoodSign
@onready var _wood_sign_board: TextureRect = $WoodSign/TextureRect
@onready var _change_user_button: TextureButton = $WoodSign/ChangeUserButton
@onready var _player_name_label: Label = $WoodSign/TextureRect/Label
@onready var _flower_group: Control = $BG_Right/Flower
@onready var _leaf_group: Control = $BG_Right/Leaf

@onready var _adventure_button: TextureButton = $BG_Right/Menu/Button1
@onready var _level_text: Control = $BG_Right/Menu/Button1/LevelText
@onready var _level_first: Sprite2D = $BG_Right/Menu/Button1/LevelText/FirstNumber
@onready var _level_second: Sprite2D = $BG_Right/Menu/Button1/LevelText/SecondNumber
@onready var _level_second_low: Sprite2D = $BG_Right/Menu/Button1/LevelText/SecondNumberLow

@onready var _message_box: Control = $MessageBox
@onready var _message_label: Label = $MessageBox/Frame/Body
@onready var _message_ok: TextureButton = $MessageBox/Frame/Ok
@onready var _message_yes: TextureButton = $MessageBox/Frame/Yes
@onready var _message_no: TextureButton = $MessageBox/Frame/No
#endregion

## 当前弹窗「是」按钮要做的事（普通提示时为空）
var _confirm_action := Callable()
## Cloud 下的云朵贴图（场景顺序即漂移顺序）
var _clouds: Array[TextureRect] = []
## 用户切换列表（从 `user_dialog.tscn` 实例化，常驻本场景；新建 / 删除确认页是它的兄弟节点）
var _user_dialog: UserDialog
## 选项面板（同样是场景内模态，常驻本场景）
var _options_dialog: OptionsDialog
## 僵尸手过场是否正在播（进行中整屏按钮不可点，对应原版 `DisableButtons(true)`）
var _starting_game := false
## 过场已播时长（秒，对应原版 `mStartCounter`）
var _adventure_elapsed := 0.0
## 奸笑是否已播（原版只在 counter == 125 时播一次）
var _adventure_laugh_played := false
## 木牌闪烁的累计时间
var _adventure_blink := 0.0
## 过场里的僵尸手节点
var _adventure_hand: Node2D


func _ready() -> void:
	_collect_clouds()
	_user_dialog = AssetRegistry.instantiate(USER_DIALOG_SCENE) as UserDialog
	if _user_dialog != null:
		_user_dialog.name = "UserDialog"
		add_child(_user_dialog)
	else:
		Log.error("主菜单：用户面板场景加载失败（%s）" % USER_DIALOG_SCENE)
	_options_dialog = AssetRegistry.instantiate(OPTIONS_DIALOG_SCENE) as OptionsDialog
	if _options_dialog != null:
		_options_dialog.name = "OptionsDialog"
		add_child(_options_dialog)
	else:
		Log.error("主菜单：选项面板场景加载失败（%s）" % OPTIONS_DIALOG_SCENE)
	UserManager.current_user_changed.connect(_on_current_user_changed)
	_apply_player_state()
	_wire_buttons()
	_start_leaf_sway()
	var open_tween := _play_open_animation()
	_play_sfx(SFX_ROLL_IN)
	## 原版在选关界面打开后没有档案就弹「NEW USER」；headless / 探针没有观看者，
	## 直接建面板（顺带让门禁跑到这段 UI 代码），窗口里等入场动画结束再弹。
	if UserManager.get_current_profile() == null and _user_dialog != null:
		if DisplayServer.get_name() == "headless":
			_user_dialog.open_create()
		else:
			open_tween.finished.connect(_user_dialog.open_create, CONNECT_ONE_SHOT)
	Log.info("主菜单：已进入（用户系统 + 全部二级界面入口已接入）")


func _process(delta: float) -> void:
	_drift_clouds(delta)
	if _starting_game:
		_update_adventure_transition(delta)


#region 状态（当前用户）
## 按当前用户档摆主菜单状态（原版 `GameSelector::SyncProfile`）：
## 木牌名字 / 冒险木牌与关卡号 / 三个模式是否置灰 / 花园图鉴商店入口是否显示。
## 切换用户后 `UserManager.current_user_changed` 会再调一次。
func _apply_player_state() -> void:
	var profile := UserManager.get_current_profile()

	_player_name_label.text = (profile.name if profile != null else PLACEHOLDER_PLAYER_NAME) + "!"
	_layout_player_name()
	_apply_adventure_state(profile)
	_apply_mode_lock_state()
	_apply_item_lock_state(profile)


## 木牌名字按原版基线定位（`GameSelector::Draw` 的 170.5 / 102.5）。
## 原版是按字符串实测宽度居中后直接画在基线上，Label 没有「基线对齐」，所以这里
## 用同一套度量把绘制矩形反推出来：左端 = 中心 - 宽度/2，上端 = 基线 - ascent，
## 竖直 TOP 对齐下 Label 的基线正好落在框顶 + ascent。
func _layout_player_name() -> void:
	var font := _player_name_label.get_theme_font("font")
	if font == null:
		return
	var font_size := _player_name_label.get_theme_font_size("font_size")
	var text := _player_name_label.text
	var text_width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var ascent := font.get_ascent(font_size)
	_player_name_label.size = Vector2(text_width, ascent + font.get_descent(font_size))
	_player_name_label.position = Vector2(
		PLAYER_NAME_CENTER_X - text_width * 0.5,
		PLAYER_NAME_BASELINE_Y - ascent)


## 冒险木牌：没开打用 Start Adventure（不显示关卡号）；开打后换成 Adventure 木牌并填本周目关卡号。
## 关卡号的分页口径与原版一致：大关 = (level-1)/10+1，小关 = (level-1)%10+1；
## 小关是 10 时右边要画「10」两个数字（原版 aSub == 10 的分支）。
func _apply_adventure_state(profile: PlayerProfile) -> void:
	var started := profile != null and profile.is_adventure_started()
	_adventure_button.texture_normal = AssetRegistry.get_texture(
		ADVENTURE_TEXTURE_PATH if started else START_ADVENTURE_TEXTURE_PATH)
	var highlight := AssetRegistry.get_texture(
		ADVENTURE_HIGHLIGHT_PATH if started else START_ADVENTURE_HIGHLIGHT_PATH)
	_adventure_button.texture_hover = highlight
	_adventure_button.texture_pressed = highlight

	_level_text.visible = started
	if not started:
		return
	var stage := profile.get_adventure_stage()
	var sub_level := profile.get_adventure_sub_level()

	## 原版的 1px 微调：大关 1 往下 1px、大关 4 往左 1px；小关 3 往左 1px（只动小关数字）
	var area_offset := Vector2.ZERO
	if stage == 1:
		area_offset.y += 1.0
	elif stage == 4:
		area_offset.x -= 1.0
	var sub_offset := Vector2.ZERO
	if sub_level == 3:
		sub_offset.x -= 1.0

	_level_first.position = LEVEL_FIRST_HOME + area_offset
	_level_first.frame = clampi(stage, 0, 9)
	_level_second.position = LEVEL_SECOND_HOME + sub_offset
	_level_second_low.position = LEVEL_SECOND_LOW_HOME + sub_offset
	if sub_level >= 10:
		_level_second.frame = 1
		_level_second_low.visible = true
		_level_second_low.frame = 0
	else:
		_level_second.frame = sub_level
		_level_second_low.visible = false


## 三个模式按钮：解锁 = 原版存档里的 `mHasUnlocked*` 标记，或已通关过冒险模式
func _apply_mode_lock_state() -> void:
	for path: Variant in MODE_UNLOCK_TIP.keys():
		var button := get_node_or_null(NodePath(String(path))) as TextureButton
		if button == null:
			continue
		button.modulate = LOCKED_TINT if not _is_mode_unlocked(String(path)) else Color.WHITE


## 花园 / 图鉴 / 商店：没拿到就整块隐藏（原版 CanShowZenGarden / CanShowAlmanac / CanShowStore）
func _apply_item_lock_state(profile: PlayerProfile) -> void:
	var garden := profile != null and profile.is_garden_unlocked()
	var almanac := profile != null and profile.is_almanac_unlocked()
	var shop := profile != null and profile.is_shop_unlocked()
	_set_item_visible(String(ITEM_BUTTON_PATHS[0]), garden)
	_set_item_visible(String(ITEM_BUTTON_PATHS[1]), almanac)
	_set_item_visible(String(ITEM_BUTTON_PATHS[2]), shop)


func _set_item_visible(path: String, visible_state: bool) -> void:
	var item := get_node_or_null(NodePath(path)) as Control
	if item != null:
		item.visible = visible_state


## 模式是否已解锁：原版看冒险模式进度标记（3-2 / 4-6 / 5-10 的礼物），
## 或已经通关过冒险模式（`GameSelector::SyncProfile` 的 HasFinishedAdventure 分支）。
func _is_mode_unlocked(button_path: String) -> bool:
	var profile := UserManager.get_current_profile()
	if profile == null:
		return false
	match button_path:
		"BG_Right/Menu/Button2":
			return profile.is_minigames_unlocked()
		"BG_Right/Menu/Button3":
			return profile.is_puzzle_mode_unlocked()
		"BG_Right/Menu/Button4":
			return profile.is_survival_mode_unlocked()
	return false
#endregion


#region 入场动画
## 开场：三块背景从屏幕下沿滑上来，木牌随后从上方砸下来并弹一下（原版 anim_open）
## 返回这条 Tween：首次启动要等它播完再弹「建立新用户」。
func _play_open_animation() -> Tween:
	## 左树 / 右墓碑板的 x 由锚点负责贴边，这里只动 y（"position:y" 不会碰 x 的锚点值）
	_bg_right.position.y = _screen_height()
	_bg_left.position.y = BG_LEFT_HOME_Y + 80.0
	_bg_center.position = BG_CENTER_HOME + Vector2(0.0, 60.0)
	# 木牌先藏在屏幕上沿外，等三块背景到位再落下来
	_wood_sign.position = Vector2(WOOD_SIGN_HOME.x, WOOD_SIGN_HOME.y - 173.0)

	var tween := create_tween().set_parallel(true)
	tween.tween_property(_bg_right, "position:y", BG_RIGHT_HOME_Y, SLIDE_TIME)
	tween.tween_property(_bg_left, "position:y", BG_LEFT_HOME_Y, SLIDE_TIME)
	tween.tween_property(_bg_center, "position", BG_CENTER_HOME, SLIDE_TIME)
	tween.tween_property(_wood_sign, "position", WOOD_SIGN_HOME, SIGN_DROP_TIME).set_delay(SLIDE_TIME)
	tween.tween_property(_wood_sign_board, "position", Vector2(0.0, -7.0), SIGN_BOUNCE_TIME) \
		.set_delay(SLIDE_TIME + SIGN_DROP_TIME)
	tween.tween_property(_change_user_button, "position", CHANGE_USER_HOME + Vector2(0.0, -7.0),
		SIGN_BOUNCE_TIME).set_delay(SLIDE_TIME + SIGN_DROP_TIME)
	tween.tween_property(_wood_sign_board, "position", Vector2.ZERO, SIGN_BOUNCE_TIME) \
		.set_delay(SLIDE_TIME + SIGN_DROP_TIME + SIGN_BOUNCE_TIME)
	tween.tween_property(_change_user_button, "position", CHANGE_USER_HOME, SIGN_BOUNCE_TIME) \
		.set_delay(SLIDE_TIME + SIGN_DROP_TIME + SIGN_BOUNCE_TIME)
	return tween


## 画布高（原版 `mApp->mHeight` = 600）：Stage 固定 1066x600，取不到就回落到常量
func _screen_height() -> float:
	if _stage.size.y > 0.0:
		return _stage.size.y
	return STAGE_H


## 云：各自按固定速度往左漂，漂出左边界就从右边界外回卷
func _collect_clouds() -> void:
	for child: Node in _cloud_layer.get_children():
		if child is TextureRect:
			_clouds.append(child as TextureRect)


func _drift_clouds(delta: float) -> void:
	var stage_w := _stage.size.x if _stage.size.x > 0.0 else STAGE_W
	for i in _clouds.size():
		var cloud := _clouds[i]
		cloud.position.x -= CLOUD_SPEEDS[i % CLOUD_SPEEDS.size()] * delta
		if cloud.position.x + cloud.size.x < 0.0:
			cloud.position.x = stage_w


## 叶子：每片绕自己的 pivot 小幅摆动（原版是 anim_grass 的 reanim，这里用正弦近似）
func _start_leaf_sway() -> void:
	for child: Node in _leaf_group.get_children():
		if child is TextureRect and (child as TextureRect).pivot_offset != Vector2.ZERO:
			_sway_leaf(child as TextureRect)


func _sway_leaf(leaf: TextureRect) -> void:
	var base_rotation := leaf.rotation
	var amplitude := randf_range(0.02, 0.05)
	var duration := randf_range(1.6, 3.2)
	var tween := leaf.create_tween().set_loops()
	tween.tween_property(leaf, "rotation", base_rotation + amplitude, duration) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(leaf, "rotation", base_rotation - amplitude, duration) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
#endregion


#region 按钮接线
func _wire_buttons() -> void:
	_wire_menu_button("BG_Right/Menu/Button1", _on_adventure_pressed)
	for path: Variant in MODE_UNLOCK_TIP.keys():
		_wire_menu_button(String(path), _on_mode_pressed.bind(String(path)))
	_wire_menu_button("BG_Right/Option/TextureButton", _on_options_pressed)
	_wire_menu_button("BG_Right/Option/TextureButton2", _on_help_pressed)
	_wire_menu_button("BG_Right/Option/TextureButton3", _on_quit_pressed)
	_wire_menu_button("WoodSign/ChangeUserButton", _on_change_user_pressed)
	_wire_menu_button("BG_Left/AchievementsButton", _on_achievements_pressed)
	for path: String in ITEM_BUTTON_PATHS:
		_wire_menu_button(path, _on_item_pressed.bind(path))

	for flower: Node in _flower_group.get_children():
		if flower is TextureButton:
			(flower as TextureButton).pressed.connect(_play_sfx.bind(SFX_LIMBS_POP))

	_message_ok.pressed.connect(_on_message_ok_pressed)
	_message_yes.pressed.connect(_on_message_yes_pressed)
	_message_no.pressed.connect(_on_message_no_pressed)
	_message_box.visible = false


## 接一个菜单按钮：按下音效 + 悬停音效（未解锁的模式按钮悬停不响，原版 ButtonMouseEnter 同口径）
func _wire_menu_button(path: String, action: Callable) -> void:
	var button := get_node_or_null(NodePath(path)) as TextureButton
	if button == null:
		Log.warn("主菜单：找不到按钮 %s" % path)
		return
	button.pressed.connect(action)
	# 未解锁的模式按钮悬停不响（原版 ButtonMouseEnter 提前 return）。
	# 模式按钮的状态会随切换用户变化，所以这里绑一个每次现判的回调，不把结果焊死在接线时。
	if MODE_UNLOCK_TIP.has(path):
		button.mouse_entered.connect(_on_mode_hover.bind(path))
	else:
		button.mouse_entered.connect(_play_sfx.bind(SFX_BLEEP))


func _on_mode_hover(button_path: String) -> void:
	if _is_mode_unlocked(button_path):
		_play_sfx(SFX_BLEEP)


func _play_sfx(path: String) -> void:
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(path))
#endregion


#region 入口
## 冒险模式（原版 `ClickedAdventure`）：停乐 → 僵尸手破土 → 木牌闪烁 → 进关。
## 关卡玩法没移植，所以过场播完（原版该进关的那一刻）收手回到菜单并给提示。
func _on_adventure_pressed() -> void:
	if _starting_game:
		return
	_play_sfx(SFX_GRAVEBUTTON)
	_start_adventure()


## 三个模式：进对应的选关页（原版 `GameSelector_MiniGame/Puzzle/Survival`）
func _on_mode_pressed(button_path: String) -> void:
	_play_sfx(SFX_GRAVEBUTTON)
	if not _is_mode_unlocked(button_path):
		_show_tip(String(MODE_UNLOCK_TIP.get(button_path, "")))
		return
	ChallengeScreen.requested_page = int(MODE_PAGES.get(button_path, ChallengeDefs.PAGE_CHALLENGE))
	GlobalUtils.change_scene(CHALLENGE_SCREEN_SCENE)


## 选项（原版 `GameSelector_Options` → `DoNewOptions`，是场景内弹窗不是切场景）
func _on_options_pressed() -> void:
	_play_sfx(SFX_TAP)
	if _options_dialog != null:
		_options_dialog.open()


## 帮助（原版 `GameSelector_Help` → 僵尸笔记页）
func _on_help_pressed() -> void:
	_play_sfx(SFX_TAP)
	GlobalUtils.change_scene(HELP_SCREEN_SCENE)


func _on_quit_pressed() -> void:
	_play_sfx(SFX_TAP)
	_show_confirm("你确定要退出游戏吗？", _quit_game)


## 木牌上的「换用户」：打开用户面板（列表由面板自己按当前用户重建）
func _on_change_user_pressed() -> void:
	_play_sfx(SFX_TAP)
	if _user_dialog != null:
		_user_dialog.open_list()


## 左侧底座（原版 `_HAS_ACHIEVEMENTS` 的 `mAchievementsButton`）→ 成就墙
func _on_achievements_pressed() -> void:
	_play_sfx(SFX_TAP)
	GlobalUtils.change_scene(ACHIEVEMENTS_SCENE)


## 当前用户切换 / 改名 / 删除后重算整屏状态（原版 `GameSelector::SyncProfile`）
func _on_current_user_changed(_user_name: String) -> void:
	_apply_player_state()


## 花园 / 图鉴 / 商店（原版 `GameSelector_Store / Almanac / ZenGarden`）
func _on_item_pressed(button_path: String) -> void:
	_play_sfx(SFX_TAP)
	var scene_path := String(ITEM_SCENES.get(button_path, ""))
	if scene_path.is_empty():
		Log.warn("主菜单：道具入口 %s 没有配场景" % button_path)
		return
	GlobalUtils.change_scene(scene_path)
#endregion


#region 僵尸手过场
## 原版 `ClickedAdventure`：`AddReanimation(-70, 10, REANIM_ZOMBIE_HAND)` + `PlayFoley(FOLEY_DIRT_RISE)`
func _start_adventure() -> void:
	_starting_game = true
	_adventure_elapsed = 0.0
	_adventure_laugh_played = false
	_adventure_blink = 0.0
	_set_buttons_disabled(true)
	_message_box.visible = false
	_play_sfx(SFX_LOSEMUSIC)
	_play_sfx(SFX_DIRT_RISE)

	_adventure_hand = AssetRegistry.instantiate(ZOMBIE_HAND_SCENE) as Node2D
	if _adventure_hand == null:
		Log.error("主菜单：僵尸手场景加载失败（%s）" % ZOMBIE_HAND_SCENE)
		_finish_adventure()
		return
	_adventure_hand.position = ZOMBIE_HAND_OFFSET
	_bg_right.add_child(_adventure_hand)
	var player := _adventure_hand.get_node_or_null("AnimLib") as AnimationPlayer
	if player != null:
		player.play(ZOMBIE_HAND_ANIM)
	else:
		Log.warn("主菜单：僵尸手场景里没有 AnimLib")


## 过场推进：奸笑 → 木牌闪烁 → 到点收尾（原版 `Update` 里 `mStartCounter` 的那段）
func _update_adventure_transition(delta: float) -> void:
	_adventure_elapsed += delta
	if not _adventure_laugh_played and _adventure_elapsed >= ADVENTURE_LAUGH_TIME:
		_adventure_laugh_played = true
		_play_sfx(SFX_EVILLAUGH)
	_adventure_blink += delta
	if _adventure_blink >= ADVENTURE_BLINK_INTERVAL:
		_adventure_blink = 0.0
		var dark := _adventure_button.modulate == LOCKED_TINT
		_adventure_button.modulate = Color.WHITE if dark else LOCKED_TINT
	if _adventure_elapsed >= ADVENTURE_HOLD_TIME:
		_finish_adventure()


## 过场播完（原版这一刻 `PreNewGame` 进关）：先按注册表取一次进关参数。
## 战斗场景本体还没实现，所以取完参数先留在主菜单提示；接上战斗后这里换成
## `GlobalUtils.change_scene(战斗场景路径)` 并把 entry 带过去。
func _finish_adventure() -> void:
	_starting_game = false
	if is_instance_valid(_adventure_hand):
		_adventure_hand.queue_free()
		_adventure_hand = null
	_adventure_button.modulate = Color.WHITE
	_set_buttons_disabled(false)
	_show_adventure_entry_tip()


## 取冒险进关参数（走 `battle_scene` / `battle_flow` 注册表）并提示本关配置
func _show_adventure_entry_tip() -> void:
	var entry := AdventureProgress.build_entry()
	if entry.is_empty():
		_show_tip("没有可用的冒险存档\n（先建立一位用户）")
		return
	var scene_name := String(entry["scene_id"])
	var scene := BattleScenes.find(ModLoader.registries, entry["scene_id"])
	if scene != null:
		scene_name = scene.display_name
	var flow := BattleFlows.find_definition(ModLoader.registries, entry["flow_id"])
	var flow_name := String(flow.get("display_name", String(entry["flow_id"])))
	Log.info("主菜单：冒险进关参数 → 第 %d 关 / 周目 %d / %s / %d 波 / 首波 %.0f 秒 / 流程 %s"
		% [int(entry["level"]), int(entry["round"]), scene_name, int(entry["wave_count"]),
		float(entry["first_wave_delay"]), flow_name])
	_show_tip("战斗场景尚未实现\n本关：%s · %d 波" % [scene_name, int(entry["wave_count"])])


## 过场期间整屏按钮不可点（原版 `DisableButtons(true)`）
func _set_buttons_disabled(disabled: bool) -> void:
	for node: Node in find_children("*", "TextureButton", true, false):
		(node as TextureButton).disabled = disabled
#endregion


func _quit_game() -> void:
	Log.info("主菜单：玩家确认退出游戏")
	get_tree().quit()
#endregion


#region 提示弹窗
## 单按钮提示
func _show_tip(text: String) -> void:
	_confirm_action = Callable()
	_message_label.text = text
	_message_ok.visible = true
	_message_yes.visible = false
	_message_no.visible = false
	_message_box.visible = true


## 双按钮确认（「是」执行 [param on_yes]）
func _show_confirm(text: String, on_yes: Callable) -> void:
	_confirm_action = on_yes
	_message_label.text = text
	_message_ok.visible = false
	_message_yes.visible = true
	_message_no.visible = true
	_message_box.visible = true


func _on_message_ok_pressed() -> void:
	_play_sfx(SFX_TAP)
	_message_box.visible = false


func _on_message_yes_pressed() -> void:
	_play_sfx(SFX_TAP)
	_message_box.visible = false
	var action := _confirm_action
	_confirm_action = Callable()
	if action.is_valid():
		action.call()


func _on_message_no_pressed() -> void:
	_play_sfx(SFX_TAP)
	_confirm_action = Callable()
	_message_box.visible = false
#endregion
