class_name HeldItem
extends RefCounted
## 手持物：一件「拿在鼠标上」的东西 —— 植物卡、铲子、模组道具都走这一份数据。
##
## **谁建谁负责**：调用方 `new()` 一份、填好字段后交给 `HandSystem.take()`；
## 之后这件东西的生命周期归手持系统（放下时释放预览节点）。手持物本身不碰节点、
## 不碰输入、不认识卡槽 / 植物，只在被点击时把自己的回调交出去。
##
## 用法：
##   var item := HeldItem.new()
##   item.setup(&"plant_card", "豌豆射手", _on_card_clicked)
##   item.payload = slot_index          ## 回调里原样取（卡槽下标 / 道具数量 …）
##   item.preview_node = animator       ## 可选：跟随鼠标的外观（交给系统释放）
##   hand.take(item)
##
## 回调签名：`func(item: HeldItem, at: Vector2) -> bool`
##   · `at` 是点击时的全局鼠标位置（与地图格子同一套画布坐标）；
##   · 返回 `true` = 这次点击把手持物用掉了，系统自动放下；`false` / 无返回 = 继续拿着。

## 带命名空间的标识（`pvz:peashooter` / `shovel` / 模组自己的道具 id）
var id: StringName = &""
## 界面显示名（提示 / 日志用）
var display_name: String = ""
## 业务参数：回调里原样取（植物卡放卡槽下标，道具放数量 / 目标等）
var payload: Variant = null
## 点击回调：`(item, at) -> bool`，见类注释
var callback: Callable = Callable()
## 跟随鼠标的外观节点（已经建好的，交给手持系统入树 / 跟随 / 释放）
var preview_node: CanvasItem = null
## 跟随鼠标的静态贴图路径（`res://`；没有 `preview_node` 时用）
var preview_texture_path: String = ""
## 预览整体缩放
var preview_scale: float = 1.0
## 预览相对鼠标的偏移（单位与画布坐标一致）
var cursor_offset: Vector2 = Vector2.ZERO
## 预览染色（默认原色不透明：原版跟手的那株就是原色，半透明的是格子上的幽灵）
var preview_tint: Color = Color.WHITE
## 可操作格判定：`(cell: Vector2i) -> bool`；返回 true 的格子由操作提示
## （`OperationHintOverlay`）画绿色四角框。留空 = 这件东西不画提示；
## 模组道具想提示就自己给一个，别去改 `HandSystem`。
var hint_filter: Callable = Callable()


## 装配：id + 显示名 + 点击回调；返回自己方便链式写
func setup(item_id: StringName, name_text: String, on_trigger: Callable) -> HeldItem:
	id = item_id
	display_name = name_text
	callback = on_trigger
	return self


## 数据是否可用（手持系统只收带有效回调的）
func is_valid() -> bool:
	return id != &"" and callback.is_valid()
