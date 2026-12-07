extends ModBase
## 自制关卡模组：把玩家目录（`user://custom_level`）与**各已装载模组目录下的 `levels/`**
## 里的 `extends BattleLevel` 关卡脚本登记成可玩的关卡，并在主菜单加一个入口
##
## 原版没有「玩家自制关卡」这个功能，所以整条链路都在模组里（与 Dream
## `mods_builtin/custom_level` 同构）：
##   · 扫描 / 识别 / 登记：`custom_level_catalog.gd` + 本文件 `on_all_loaded()`
##   · 选关页：`custom_choose_level.tscn`（分页网格，按钮上直接显示关卡名）
##   · 主菜单入口：本文件在主菜单场景进树时现场挂一个礼物盒按钮（本体场景里没有这一席）
##
## 本体只被用到两个现成的口子（都不为模组改分支）：
##   · `level` 注册表：关卡登记成 `custom_level:<id>`，`BattleLevels.create()` 照常取；
##   · 进关参数里的 `custom_level` / `return_scene` 两个键：见 `BattleLauncher` 与
##     `battle_screen.finish_level()` / `_return_to_menu()`（自制关卡不写冒险 / 挑战进度、
##     不掉战利品、打完回选关页）。
##
## 开关：`mod.json` 的 `enabled` 只当默认值，设置面板的开关写 `user://mods.cfg`，重启生效。
## 关掉它，主菜单入口、选关页与全部 `custom_level:*` 关卡一起消失。

const Catalog := preload("custom_level_catalog.gd")

## 注册表名（与 `BattleLevels.TABLE` 同一个）
const LEVEL_TABLE := &"level"
## 选关页场景（模组自己的场景，本体不引用）
const CHOOSE_SCENE := "res://mods/custom_level/custom_choose_level.tscn"
## 主菜单场景与挂载点
const START_MENU_SCENE := "res://src/menus/start_menu/start_menu.tscn"
const START_MENU_ANCHOR := "BG_Right"
const ENTRY_BUTTON_NAME := "CustomLevelEntry"
## 入口按钮贴图（原版礼物盒；`pak/` 只读，这里只引用不改）
const PRESENT_PATH := "res://pak/images/Present.png"
const PRESENT_OPEN_PATH := "res://pak/images/PresentOpen.png"
## 入口按钮在 `BG_Right` 内的位置（贴图 80x80，水平居中，避开下方商店按钮）
const ENTRY_OFFSET := Rect2(-40.0, 352.0, 80.0, 80.0)

## 最近一次挂上去的入口按钮（场景切走随之销毁；卸载时主动收）
var _entry_button: BaseButton = null
## 本次装上的自制关卡：`[{id, source, name, level}]`（详情页与统计用）
var _entries: Array[Dictionary] = []
## 已登记进 `level` 表的条数
var _registered_count := 0


func on_load() -> void:
	set_settings_builder(_build_settings)
	## 主菜单每次都是重新加载的场景：靠「场景切换完成」补入口按钮
	listen(CoreEvents.CORE_SCENE_CHANGED, _on_scene_changed)
	## 自制关卡打完不写冒险 / 挑战进度，通关记录落本模组自己的文件。
	## 听「分出胜负」那一刻（payload 自带 `level_id`），不听 `battle.level_finished`：
	## 后者的回调链里战斗场景会先发「退出关卡」再发「结算完成」，顺序不保证。
	listen(CoreEvents.BATTLE_FINISHED, _on_battle_finished)
	## 模组可能是在主菜单已经开着的时候装上的（比如设置面板里刚开、`reload_mods()`）
	_inject_entry_button()


func on_all_loaded() -> void:
	## 全部模组都装完了才扫：这时每个已装载模组的 `levels/` 才算数。
	## 这也是最后一个能登记注册表的窗口（随后 `ModLoader` 统一冻结）。
	_register_levels()


func on_unload() -> void:
	_remove_entry_button()
	_entries.clear()
	_registered_count = 0


#region 登记
## 扫描两类目录 → 逐关登记进 `level` 表；坏脚本 / 不合规的关卡跳过并留日志
func _register_levels() -> void:
	_entries = Catalog.scan()
	_registered_count = 0
	for entry: Dictionary in _entries:
		var level := entry["level"] as BattleLevel
		if level == null:
			continue
		var raw_id := String(entry["id"])
		if not level.is_valid():
			Log.error("自制关卡：「%s」的数据不完整（display_name=%s scene_id=%s wave=%d flow=%s），已跳过"
				% [raw_id, level.display_name, String(level.scene_id), level.wave_count,
				String(level.flow_id)])
			continue
		## 自制关卡不参与冒险 / 挑战进度：`adventure_level` 必须是 0，
		## 否则结算会去写冒险存档（那不是一关自制关卡该占的位置）
		if level.adventure_level != 0:
			Log.warn("自制关卡：「%s」写了 adventure_level=%d，自制关卡按 0 处理"
				% [raw_id, level.adventure_level])
		var definition := {
			"script": String(entry["source"]),
			"adventure_level": 0,
			"display_name": String(entry["name"]),
			"custom": true,
		}
		if register(LEVEL_TABLE, raw_id, definition):
			_registered_count += 1
	Log.info("自制关卡：扫到 %d 个关卡，登记 %d 个（玩家目录 %s；模组关卡目录 %d 个）"
		% [_entries.size(), _registered_count, Catalog.PLAYER_DIR,
		Catalog.get_mod_level_dirs().size()])
#endregion


#region 设置面板详情
## 「模组」页右侧详情：目录在哪、现在扫到多少关、入口从哪进
func _build_settings(page: SettingsPage) -> void:
	page.add_hint("玩家目录：%s" % Catalog.get_player_dir_display())
	page.add_hint("模组关卡目录：各已装载模组目录下的 %s/（现在 %d 个）"
		% [Catalog.MOD_LEVEL_DIR, Catalog.get_mod_level_dirs().size()])
	page.add_hint("本次登记了 %d 关（扫到 %d 个）。新放进来的关卡要重启游戏才会进 `level` 表。"
		% [_registered_count, _entries.size()])
	page.add_hint("主菜单右下角（礼物盒）→「自制关卡」选关；打完回选关页，通关次数记在本模组自己的文件里。")
#endregion


#region 主菜单入口
## 场景切换完成：进的是主菜单就补入口按钮
func _on_scene_changed(payload: Dictionary) -> void:
	if String(payload.get("path", "")) != START_MENU_SCENE:
		return
	_inject_entry_button()


## 现场挂按钮：主菜单场景里没有它的一席之地，全靠这里加
func _inject_entry_button() -> void:
	var scene := _current_scene()
	if scene == null or scene.scene_file_path != START_MENU_SCENE:
		return
	var parent := scene.get_node_or_null(START_MENU_ANCHOR) as Control
	if parent == null:
		Log.error("自制关卡：主菜单缺少挂载点 %s，入口按钮不装" % START_MENU_ANCHOR)
		return
	if parent.get_node_or_null(ENTRY_BUTTON_NAME) != null:
		return
	var button := _make_entry_button()
	parent.add_child(button)
	_entry_button = button


func _make_entry_button() -> TextureButton:
	var button := TextureButton.new()
	button.name = ENTRY_BUTTON_NAME
	button.texture_normal = AssetRegistry.get_texture(PRESENT_PATH)
	button.texture_hover = AssetRegistry.get_texture(PRESENT_OPEN_PATH)
	button.texture_pressed = AssetRegistry.get_texture(PRESENT_OPEN_PATH)
	button.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.tooltip_text = "自制关卡（user://custom_level 与模组 levels/）"
	button.anchor_left = 0.5
	button.anchor_right = 0.5
	button.offset_left = ENTRY_OFFSET.position.x
	button.offset_top = ENTRY_OFFSET.position.y
	button.offset_right = ENTRY_OFFSET.end.x
	button.offset_bottom = ENTRY_OFFSET.end.y
	button.pressed.connect(_on_entry_pressed)

	var label := UiStyle.label("自制关卡", UiStyle.FONT_SIZE_SMALL)
	label.name = "Label"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.8))
	label.add_theme_constant_override("outline_size", 4)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.position = Vector2(0.0, 74.0)
	label.size = Vector2(ENTRY_OFFSET.size.x, 20.0)
	button.add_child(label)
	return button


func _remove_entry_button() -> void:
	if _entry_button != null and is_instance_valid(_entry_button):
		_entry_button.queue_free()
	_entry_button = null


func _on_entry_pressed() -> void:
	GlobalUtils.change_scene(CHOOSE_SCENE)


## 当前主场景（模组是 `RefCounted`，没有 `get_tree()`，走主循环取）
func _current_scene() -> Node:
	var loop := Engine.get_main_loop() as SceneTree
	if loop == null:
		return null
	var scene := loop.current_scene
	if scene == null or not is_instance_valid(scene):
		return null
	return scene
#endregion


#region 通关记录
## 分出胜负那一刻：赢了且是本模组的关卡 → 通关次数 +1（输了 / 重开 / 中途退出都不记）
##
## payload 就带 `level_id`（`battle.finished` 的形状），所以不用自己记「当前在打哪一关」。
func _on_battle_finished(payload: Dictionary) -> void:
	if not bool(payload.get("won", false)):
		return
	var level_id := String(payload.get("level_id", ""))
	var own_prefix := String(namespace_name) + ModId.SEPARATOR
	if not level_id.begins_with(own_prefix):
		return
	var count := Catalog.add_clear(level_id)
	Log.info("自制关卡：「%s」通关（第 %d 次）" % [level_id, count])
#endregion
