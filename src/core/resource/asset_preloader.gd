extends RefCounted
class_name AssetPreloader
## 启动阶段的一次性资源预热清单
##
## 移植自 Dream 的 `src/core/resource/asset_preloader.gd`，但清单按本项目**已移植的内容**重写：
## Dream 版收集的是子弹场景 / 角色场景 / 音效表等（那些表还没移植），这里只列加载界面自己
## 要读的音效；已由 `.tscn` 的 `ext_resource` 绑定的图片 / 字体不在清单里（场景加载本身负责）。
##
## 阶段划分口径：耗时量级相近的一批。标题画面按阶段加权算进度，段内按完成条数取比例。

## 阶段名：标题画面音效
const STAGE_TITLE_SFX := "标题音效"
## 阶段名：主菜单音效
const STAGE_START_MENU_SFX := "主菜单音效"


## 汇总本次启动要预热的**分阶段**路径清单：`[{ "name": String, "paths": Array[String] }]`
static func collect_stages() -> Array[Dictionary]:
	var stages: Array[Dictionary] = []
	_add_stage(stages, STAGE_TITLE_SFX, _title_sfx_paths())
	_add_stage(stages, STAGE_START_MENU_SFX, _start_menu_sfx_paths())
	return stages


## 汇总本次启动要预热的全部资源路径（已去重，顺序即加载顺序）
static func collect_paths() -> Array[String]:
	var paths: Array[String] = []
	for stage: Dictionary in collect_stages():
		for path: String in (stage["paths"] as Array[String]):
			paths.append(path)
	return paths


static func _add_stage(stages: Array[Dictionary], name: String, paths: Array[String]) -> void:
	if paths.is_empty():
		return
	stages.append({"name": name, "paths": paths})


## 标题画面的三张音效（图片 / 字体由场景 ext_resource 加载）
static func _title_sfx_paths() -> Array[String]:
	var paths: Array[String] = []
	paths.append("res://pak/sounds/loadingbar_flower.ogg")
	paths.append("res://pak/sounds/loadingbar_zombie.ogg")
	paths.append("res://pak/sounds/buttonclick.ogg")
	return paths


## 主菜单要用的音效：悬停 / 普通按钮 / 模式木牌 / 开场滚动 / 点花
static func _start_menu_sfx_paths() -> Array[String]:
	var paths: Array[String] = []
	paths.append("res://pak/sounds/bleep.ogg")
	paths.append("res://pak/sounds/tap.ogg")
	paths.append("res://pak/sounds/gravebutton.ogg")
	paths.append("res://pak/sounds/roll_in.ogg")
	paths.append("res://pak/sounds/limbs_pop.ogg")
	return paths


## 把一条路径灌进 `AssetRegistry` 缓存（取不到时 AssetRegistry 自己会 Log.error）
static func warm_up(path: String) -> void:
	AssetRegistry.get_resource(path)
