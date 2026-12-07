class_name BattleExtras
extends Node
## 战斗里「原版没有」的键鼠扩展：滑动收集 / 卡槽 1~0 / 铲子 Q / 一键收集 A。
##
## 全部集中在这个外挂节点上：`BattleScreen` 只建一次，并把「现在能不能操作」「怎么激活卡槽 /
## 铲子」四个回调交进来；本体（`battle_screen.gd`）不再出现这些设置的判断。
## 开关本身仍在 `GameplaySettings`，键位在 `KeyBindings`（「快捷键」页可改）。
##
## 输入顺序：本节点是战斗场景的子节点，`_input` 早于 `BattleScreen._input`；
## 面板类模态（设置面板等）统一由 `GlobalUtils.is_modal_overlay_open()` 挡掉。

## 现在能不能滑动收集（没离场 / 操作已放开 / 手上没东西 / 没开暂停 / 没开图鉴）
var _can_slide: Callable = Callable()
## 现在能不能用战斗快捷键（没离场 / 操作已放开 / 没开选卡 / 暂停 / 图鉴）
var _can_hotkey: Callable = Callable()
## 激活第 N 槽（1 起）—— 宿主转到 HUD 的 `activate_packet(index - 1)`
var _activate_card: Callable = Callable()
## 拿 / 放铲子 —— 宿主转到 HUD 的 `toggle_shovel()`
var _toggle_shovel: Callable = Callable()


## 装配：四个回调都由宿主给（`Callable(self, "方法名")`）
func setup(can_slide: Callable, can_hotkey: Callable,
		activate_card: Callable, toggle_shovel: Callable) -> void:
	_can_slide = can_slide
	_can_hotkey = can_hotkey
	_activate_card = activate_card
	_toggle_shovel = toggle_shovel


func _ready() -> void:
	set_process_input(true)


func _input(event: InputEvent) -> void:
	if GlobalUtils.is_modal_overlay_open():
		return
	if event is InputEventMouseMotion:
		_try_slide_collect()
		return
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	_handle_hotkeys(event as InputEventKey)


#region 滑动收集
## 光标扫过掉落物即拾取（默认关），不吞事件 —— 该种 / 该铲的点击仍按原优先级走
##
## 掉落物各在自己的画布里（`SunLayer` 世界层 / `UILayer`），所以先按它自己的画布变换
## 把视口坐标换算过去，再走 `DropItem.accepts_click()`（与原点击同一套判定 + 宿主门禁）。
func _try_slide_collect() -> void:
	if not GameplaySettings.is_slide_collect() or not _can_slide.call():
		return
	var at := get_viewport().get_mouse_position()
	for node in get_tree().get_nodes_in_group(DropItem.GROUP):
		var item := node as DropItem
		if item == null or not is_instance_valid(item):
			continue
		if item.accepts_click(item.get_canvas_transform().affine_inverse() * at):
			item.request_collect()
#endregion


#region 快捷键
## 卡槽 1~0 / 铲子 Q / 一键收集 A：三个开关各自放行，键位本身仍可改
##
## 一键收集：手上拿着卡 / 铲子也照样能按（显式按键，不是点草坪那种误触）。
func _handle_hotkeys(event: InputEventKey) -> void:
	if not _can_hotkey.call():
		return
	if event.is_action_pressed(KeyBindings.ACTION_COLLECT):
		if GameplaySettings.is_hotkey_collect():
			get_viewport().set_input_as_handled()
			_collect_all_drops()
		return
	if GameplaySettings.is_hotkey_shovel() and event.is_action_pressed(KeyBindings.ACTION_SHOVEL):
		get_viewport().set_input_as_handled()
		if _toggle_shovel.is_valid():
			_toggle_shovel.call()
		return
	if not GameplaySettings.is_hotkey_card_slots():
		return
	for slot in range(1, KeyBindings.CARD_SLOT_COUNT + 1):
		if event.is_action_pressed(KeyBindings.card_slot_action(slot)):
			get_viewport().set_input_as_handled()
			if _activate_card.is_valid():
				_activate_card.call(slot)
			return


## 一键收集：把场上所有能捡的阳光 / 钱币一起收走，**明确跳过关卡战利品**
## （`LootDrop` 要玩家亲手点开，原版 `Coin::Collect()` 之后还有掉落 / 淡出 / 颁奖一整段演出）
func _collect_all_drops() -> void:
	var count := 0
	for node in get_tree().get_nodes_in_group(DropItem.GROUP):
		var item := node as DropItem
		if item == null or not is_instance_valid(item) or item is LootDrop:
			continue
		if not item.can_be_picked():
			continue
		item.request_collect()
		count += 1
	if count > 0:
		Log.info("战斗扩展：一键收集 %d 件掉落物" % count)
#endregion
