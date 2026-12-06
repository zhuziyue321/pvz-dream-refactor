class_name EntityDebugOverlay
extends Node2D
## 战斗调试显示：植物 / 僵尸的**碰撞箱**与**血量条**（设置页「调试显示」四项开关，默认全关）。
##
## 目的：对代码时看得见判定范围与血量，不靠猜。**只读**场上实体 —— 不改位置、不改血量、
## 不碰任何战斗状态（与 `OperationHintOverlay` 同一个口径）。
##
## 挂在 `BattleMap.get_lawn()`（实体父节点）上，坐标与实体同一套 800x600 棋盘坐标；
## `z_index` 抬到 [constant Z_INDEX] 压在所有行之上（实体按 `lane * 50 + 偏移` 排到 295 以内）。
##
## 画什么：
##   · 碰撞箱：白色 1px 方框。植物框 = `Plant.get_collision_rect()`（吃 / 撑杆跳判定用的
##     80x80），僵尸框 = `Zombie.get_zombie_rect()`（子弹 / 推车 / 攻击框判定的那一份）；
##   · 血量：两段橙色半透明横向胶囊**叠在同一个位置**（都在碰撞箱正中，y 完全一样），
##     长度 = 框宽 × [constant BAR_WIDTH_RATIO]（比框短一截）—— 下面那段整条 = 血量上限，
##     上面那段从左边起、长度按比例 = 当前血量，后画所以压在下面那段之上（透明度也拉开，
##     免得串色看成一条）；
##   · 血量数字：只写**当前血量**（不带上限），字号偏大、加粗、带黑描边，**压在胶囊之上**
##     （后画 = z 序在上），与胶囊同一竖直中线，水平与框同中线。
##
## 每帧读一次 `GameplaySettings`：四个开关全关时连 `_process` 的重画都不做（`visible = false`）。

## 压在所有实体之上的层级（实体最高 = 5 行 * 50 + 45）
const Z_INDEX := 4096
## 碰撞箱：白线 1px
const BOX_COLOR := Color(1.0, 1.0, 1.0, 1.0)
const BOX_WIDTH := 1.0
## 血量条（棋盘 800x600 口径）：条高 / 长度占框宽的比例 / 算完再收的长度
const BAR_HEIGHT := 14.0
const BAR_WIDTH_RATIO := 0.7
## 窄框（僵尸 42 宽）别缩得太短，数字压不住条
const BAR_MIN_WIDTH := 40.0
const BAR_SHORTEN := 6.0
## 橙色半透明：上限（底下一段）调淡当底，当前（上面一段）调实 —— 两段都是半透明，
## 颜色太接近时叠在一起会「串色」看成一条；拉开透明度差，第二段压在第一段上才看得出来
const BAR_TRACK_COLOR := Color(1.0, 0.55, 0.12, 0.3)
const BAR_FILL_COLOR := Color(1.0, 0.55, 0.12, 0.92)
## 血量数字：白色加粗，压在两段胶囊上（只写当前血量，不带上限）
const TEXT_COLOR := Color(1.0, 1.0, 1.0, 1.0)
const TEXT_OUTLINE_COLOR := Color(0.0, 0.0, 0.0, 0.7)
const TEXT_OUTLINE_SIZE := 3
const TEXT_SIZE := 16
## 加粗量（`FontVariation.variation_embolden`，0 = 原字形）
const TEXT_EMBOLDEN := 0.9

## 本场战斗的管理器（场上植物 / 僵尸都问它要）
var _manager: BattleManager = null
## 血量文字用的字体（`UiStyle` 那一份加粗；取不到退回引擎兜底字体）
var _text_font: FontVariation = null


## 装配：接上管理器；失败返回 false（已打日志）
func setup(manager: BattleManager) -> bool:
	if manager == null:
		Log.error("调试显示：管理器为空，碰撞箱 / 血量不可用")
		return false
	_manager = manager
	z_index = Z_INDEX
	## 空场时不跑重画；开关打开后自己会恢复
	visible = false
	set_process(true)
	return true


func _process(_delta: float) -> void:
	var any := GameplaySettings.is_any_debug_show()
	if visible != any:
		visible = any
	if any:
		queue_redraw()


func _draw() -> void:
	if _manager == null:
		return
	var plant_box := GameplaySettings.is_show_plant_box()
	var plant_health := GameplaySettings.is_show_plant_health()
	if plant_box or plant_health:
		for plant: Plant in _manager.get_plants():
			if not is_instance_valid(plant) or not plant.is_alive() or plant.health == null:
				continue
			_draw_entity(plant.get_collision_rect(), plant, plant_box, plant_health)
	var zombie_box := GameplaySettings.is_show_zombie_box()
	var zombie_health := GameplaySettings.is_show_zombie_health()
	if zombie_box or zombie_health:
		for zombie: Zombie in _manager.get_zombies():
			if not is_instance_valid(zombie) or not zombie.is_alive() or zombie.health == null:
				continue
			_draw_entity(zombie.get_zombie_rect(), zombie, zombie_box, zombie_health)


## 一个实体：框 + 条（各自按开关画，互不依赖）
func _draw_entity(rect: Rect2, entity: Entity, draw_box: bool, draw_health: bool) -> void:
	if draw_box:
		draw_rect(rect, BOX_COLOR, false, BOX_WIDTH)
	if draw_health:
		_draw_health_bars(rect, entity.get_health(), entity.get_max_health())


## 两段胶囊 + 加粗白字：两段同一位置（都在框中心），长度 = 框宽 × [constant BAR_WIDTH_RATIO]
##
## 竖向排法：两段 y 完全一样（都以框中心为中线），先画上限、再画当前把它盖住；
## 数字最后画（= z 序压在胶囊之上），与胶囊同一竖直中线、水平按框宽居中。
func _draw_health_bars(rect: Rect2, current: int, maximum: int) -> void:
	var width := maxf(rect.size.x * BAR_WIDTH_RATIO, BAR_MIN_WIDTH) - BAR_SHORTEN
	var left := rect.position.x + (rect.size.x - width) * 0.5
	## 两段共用一条带子：顶边 = 框中心往上半个条高
	var bar_top := rect.get_center().y - BAR_HEIGHT * 0.5
	## 上限：整条（底）
	_draw_capsule(Rect2(left, bar_top, width, BAR_HEIGHT), BAR_TRACK_COLOR)
	## 当前：同一位置，从左边起长（至少留一个圆头的宽度，短血也看得见），后画压在上限之上
	var ratio := 0.0
	if maximum > 0:
		ratio = clampf(float(current) / float(maximum), 0.0, 1.0)
	if ratio > 0.0:
		_draw_capsule(Rect2(left, bar_top, maxf(width * ratio, BAR_HEIGHT), BAR_HEIGHT),
				BAR_FILL_COLOR)
	## 数字：压在胶囊之上（后画），竖直居中于胶囊（先描黑边再压白字）
	var font := _get_text_font()
	if font == null:
		return
	var text := str(current)
	var baseline := bar_top + BAR_HEIGHT * 0.5 \
			+ (font.get_ascent(TEXT_SIZE) - font.get_descent(TEXT_SIZE)) * 0.5
	var text_pos := Vector2(left, baseline)
	draw_string_outline(font, text_pos, text, HORIZONTAL_ALIGNMENT_CENTER, width,
			TEXT_SIZE, TEXT_OUTLINE_SIZE, TEXT_OUTLINE_COLOR)
	draw_string(font, text_pos, text, HORIZONTAL_ALIGNMENT_CENTER, width, TEXT_SIZE, TEXT_COLOR)


## 横向胶囊：中间一段矩形 + 左右两个圆头（比圆角矩形更像胶囊，宽度不足时退化成圆点）
func _draw_capsule(rect: Rect2, color: Color) -> void:
	var radius := minf(rect.size.y * 0.5, rect.size.x * 0.5)
	if rect.size.x <= rect.size.y:
		draw_circle(rect.get_center(), radius, color, true, -1.0, true)
		return
	draw_rect(Rect2(rect.position.x + radius, rect.position.y,
			rect.size.x - radius * 2.0, rect.size.y), color)
	draw_circle(Vector2(rect.position.x + radius, rect.position.y + radius), radius,
			color, true, -1.0, true)
	draw_circle(Vector2(rect.end.x - radius, rect.position.y + radius), radius,
			color, true, -1.0, true)


## 加粗字体：`UiStyle` 的基础字体套一层 `FontVariation`（只建一次，之后每帧复用）
func _get_text_font() -> FontVariation:
	if _text_font == null:
		var base := UiStyle.font()
		if base == null:
			base = ThemeDB.fallback_font
		_text_font = FontVariation.new()
		_text_font.base_font = base
		_text_font.variation_embolden = TEXT_EMBOLDEN
	return _text_font
