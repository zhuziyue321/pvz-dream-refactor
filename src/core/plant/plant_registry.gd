extends RefCounted
class_name PlantRegistry
## `plant` 注册表：植物 id → `PlantDef`（静态数据 + R2GA 动画场景）。
##
## 登记时机：`CoreBattleContent.register_all()`，由 `ModLoader.prepare_install()` 在任何模组
## `on_load()` 之前调用 —— 模组在自己的关卡 / 卡片里能直接引用 `pvz:peashooter` 之类的 id。
## 本类刻意不引用 `ModLoader`（避免与 autoload 形成脚本环），取用方自己把 `ModLoader.registries`
## 传进来：
##   PlantRegistry.find(ModLoader.registries, &"pvz:sunflower")
##   PlantRegistry.create_animator(ModLoader.registries, &"pvz:sunflower")
##
## 动画走 `PlantAnimator`；贴图取自 `pak/reanim/`（`pak/` 只读，转换产物在 `assets/reanim/plants/`）。

## 注册表名（`ModId` 省略命名空间时补 `pvz:`）
const TABLE := &"plant"


#region 登记
## 把 `PlantData.PLANTS` 全部登记进 `plant` 表；返回成功条数
static func register_into(registries: ModRegistries) -> int:
	if registries == null:
		Log.error("PlantRegistry：注册表集合不可用，植物登记被跳过")
		return 0
	var registered := 0
	for data: Dictionary in PlantData.PLANTS:
		var def := PlantDef.from_dict(data)
		if def.id == &"":
			Log.error("PlantRegistry：植物数据缺 id，登记被跳过（%s）" % String(def.display_name))
			continue
		if def.scene_path == "":
			Log.error("PlantRegistry：植物 %s 没有动画场景，登记被跳过" % String(def.id))
			continue
		if registries.register(TABLE, def.id, def):
			registered += 1
	return registered
#endregion


#region 取用
## 按 id 取植物定义；表没建 / 没这条 / id 非法都返回 null（不记 error，查询是正常路径）
static func find(registries: ModRegistries, plant_id: Variant) -> PlantDef:
	if registries == null:
		return null
	var table := registries.get_registry(TABLE)
	if table == null:
		Log.warn("PlantRegistry：`%s` 表还不存在（核心内容没登记？）" % String(TABLE))
		return null
	return table.get_entry(plant_id) as PlantDef


## 已登记的植物 id（登记顺序 = `PlantData.PLANTS` 的顺序；表不存在返回空数组）
static func get_registered_ids(registries: ModRegistries) -> Array[StringName]:
	var ids: Array[StringName] = []
	if registries == null:
		return ids
	var table := registries.get_registry(TABLE)
	if table == null:
		return ids
	ids.assign(table.get_ids())
	return ids


## 建一个能直接玩的动画实例（**只创建、不入场景树**，调用方负责 `add_child` / `free`）
##
## 失败返回 null（未登记 / 场景坏 / 场景里没有 AnimationPlayer，已打日志）。
static func create_animator(registries: ModRegistries, plant_id: Variant) -> PlantAnimator:
	var def := find(registries, plant_id)
	if def == null:
		Log.error("PlantRegistry：没有登记植物 %s" % String(plant_id))
		return null
	var animator := PlantAnimator.new()
	animator.name = "PlantAnimator"
	if not animator.setup(def):
		animator.free()
		return null
	return animator


## 建一株**能上场的植物实体**（`Plant`：血量 + 动画 + 落位），仍不入树
##
## 与 `create_animator()` 的分工：只是看外观 / 动画预览用前者；要参与战斗（有血量、
## 会死亡、能落格子）用本方法。失败返回 null（未登记 / 定义坏 / 动画建不起来，已打日志）。
static func create_plant(registries: ModRegistries, plant_id: Variant) -> Plant:
	var def := find(registries, plant_id)
	if def == null:
		Log.error("PlantRegistry：没有登记植物 %s" % String(plant_id))
		return null
	var plant := Plant.new()
	plant.name = "Plant"
	if not plant.setup(def):
		plant.free()
		return null
	return plant


## 数据表里的植物总数（不依赖注册表，用于日志 / 自检）
static func get_data_count() -> int:
	return PlantData.PLANTS.size()
#endregion
