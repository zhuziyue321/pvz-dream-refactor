class_name HandSystem
extends Control
## 手持物系统：一场战斗一个（`battle_screen` 建在 `UILayer` 里：卡槽栏之上、全屏面板之下）。
##
## 层级是刻意的：跟手预览属于「鼠标上的东西」，原版也是最后才画
## （`Board::Draw()`：`mSeedBank->Draw()` 在 Board.cpp 8771、`mCursorObject->Draw()` 在 9583），
## 所以它盖住卡槽 / 铲子 / 菜单，但仍让给 `Overlay` 上的暂停菜单 / 图鉴 / 结算。
## 也正因为挂在 CanvasLayer 上、不跟相机，预览用的是屏幕坐标（原版 `CursorObject` 同样只减
## 宽屏偏移、不跟镜头）；落格幽灵 `PlantPlacementPreview` 才是跟着地图走的那一份。
##
## 只做三件事：
##   1. `take(item)` 把手持物拿到鼠标上；同一时间只拿一件，换手直接覆盖；
##   2. 手持物不为空时，左键点击触发它自己的回调（`HeldItem.callback`）；
##      回调返回 `true` 自动放下，返回 `false` 继续拿着；
##   3. ESC 主动放下；右键不响应（原版 `Board` 只处理左键，右键在草坪上没有任何效果）；
##      `item_taken` / `item_cleared` / `item_triggered` 给表现层订阅。
##
## 输入走 `_unhandled_input`：点 HUD 按钮（卡槽 / 铲子 / 菜单）时事件已被按钮吃掉，
## 不会误触；只有点在草坪这类没人消费的地方才触发。全屏面板（`Overlay`）打开时
## 它把点击吃掉，手持物自然也不响应（宿主另可调 `set_click_enabled()` 再收一道）。
## **宿主根 Control 必须是 `MOUSE_FILTER_IGNORE`**：铺满屏的 `STOP` 控件会把草坪上的
## 点击全部吃掉，`_unhandled_input` 就再也收不到了（`battle_screen.tscn` 根节点因此是 IGNORE）。
##
## 边界：只认 [HeldItem] 里的回调，不认识任何具体道具 / 植物，也不碰 SeedBank / BattleManager；
## 想拿植物卡就由宿主建 `HeldItem` 并在回调里种。

## 拿起一件手持物（换手时旧的那件静默丢掉，不发 `item_cleared`）
signal item_taken(item: HeldItem)
## 放下（ESC / 触发返回 true / 换手不触发）
signal item_cleared(previous: HeldItem)
## 点击触发了一次回调（不管回调返回什么都会发；`at` 是点击位置）
signal item_triggered(item: HeldItem, at: Vector2)

## 手持物 / 预览节点
var _item: HeldItem = null
## 跟随鼠标的预览根（子节点是 `HeldItem.preview_node` 或静态贴图）
var _preview: Node2D = null
## 左键是否触发（宿主在全屏面板期间可关掉）
var _click_enabled := true


func _ready() -> void:
	## 跟前预览压住卡槽栏（`HudLayer` 是 CanvasLayer -1，本节点在 `UILayer` 10，层号已经赢了），
	## 同层里仍让给全屏面板（`Overlay` 4096）
	## （原版 `Board::Draw()`：`mCursorObject->Draw()` 排在 `mSeedBank->Draw()` 之后）
	z_index = 4092
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)


func _process(_delta: float) -> void:
	if _item != null:
		_update_preview()


#region 取用
## 把手持物拿到鼠标上；失败返回 false（空 / 没有回调，已打日志）
func take(item: HeldItem) -> bool:
	if item == null:
		Log.warn("手持物：要拿的东西为空")
		return false
	if not item.callback.is_valid():
		Log.error("手持物：%s 没有有效回调，不能拿在手上" % String(item.id))
		return false
	_release_preview()
	_item = item
	_build_preview(item)
	_update_preview()
	item_taken.emit(item)
	return true


## 放下手持物；空手时是空操作
func clear() -> void:
	if _item == null:
		return
	var previous := _item
	_item = null
	_release_preview()
	item_cleared.emit(previous)


## 手上有没有东西
func has_item() -> bool:
	return _item != null


## 当前手持物（空手返回 null）
func get_item() -> HeldItem:
	return _item


## 关掉 / 打开手持物的输入（左键触发、ESC 放下；全屏面板期间宿主调 false）
func set_click_enabled(value: bool) -> void:
	_click_enabled = value
#endregion


#region 输入
func _unhandled_input(event: InputEvent) -> void:
	if _item == null or not _click_enabled:
		return
	## ESC：先放下手持物，再轮到宿主弹暂停（本节点比战斗场景先收到）
	if event.is_action_pressed("ui_cancel"):
		clear()
		accept_event()
		return
	var button := event as InputEventMouseButton
	if button == null or not button.pressed:
		return
	## 只有左键算「用一次」；右键在原版里对草坪没有任何效果，这里也不接
	if button.button_index != MOUSE_BUTTON_LEFT:
		return
	accept_event()
	## 用事件坐标而不是实时鼠标位置：点到哪儿就是哪儿（触屏 / 测试也一致）
	_trigger(button.position)
#endregion


#region 内部
## 触发一次：回调返回 true 表示用掉了，自动放下
func _trigger(at: Vector2) -> void:
	var item := _item
	if item == null:
		return
	var consumed: Variant = item.callback.call(item, at)
	item_triggered.emit(item, at)
	if consumed is bool and bool(consumed):
		clear()


## 建预览：优先用调用方给的节点，其次用静态贴图；都没有就不画
func _build_preview(item: HeldItem) -> void:
	if item.preview_node != null and not is_instance_valid(item.preview_node):
		item.preview_node = null
	if item.preview_node == null and item.preview_texture_path.is_empty():
		return
	_preview = Node2D.new()
	_preview.name = "Preview"
	_preview.scale = Vector2.ONE * maxf(item.preview_scale, 0.01)
	_preview.modulate = item.preview_tint
	add_child(_preview)
	if item.preview_node != null:
		_preview.add_child(item.preview_node)
		_place_visual(item.preview_node, item.cursor_offset)
		return
	var texture := AssetRegistry.get_texture(item.preview_texture_path)
	if texture == null:
		_release_preview()
		return
	var sprite := Sprite2D.new()
	sprite.texture = texture
	sprite.centered = true
	_preview.add_child(sprite)
	_place_visual(sprite, item.cursor_offset)


## 预览子节点的落点：Node2D / Control 都有 position，其它类型保持原样
func _place_visual(node: CanvasItem, offset: Vector2) -> void:
	if node is Node2D:
		(node as Node2D).position = offset
	elif node is Control:
		(node as Control).position = offset


## 预览跟着鼠标走（本节点铺满屏又挂在 `UILayer` 上，局部坐标 = 屏幕坐标，与相机无关）
func _update_preview() -> void:
	if _preview == null or not is_instance_valid(_preview):
		return
	_preview.position = get_local_mouse_position()


## 释放预览（连同调用方给的 preview_node 一起）
func _release_preview() -> void:
	if _preview != null and is_instance_valid(_preview):
		_preview.queue_free()
	_preview = null
#endregion
