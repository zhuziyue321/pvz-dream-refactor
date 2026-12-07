extends RefCounted
class_name BulletRegistry
## `bullet` 注册表：子弹 id → `BulletDef`（静态数据 + 贴图 / 动画场景 + 运动参数）。
##
## 登记时机与植物 / 僵尸一致：`CoreBattleContent.register_all()`，
## 早于任何模组 `on_load()`。本类不引用 `ModLoader`（避免脚本环），取用方自己传
## `ModLoader.registries` 进来。

## 注册表名
const TABLE := &"bullet"


#region 登记
## 把 `BulletData.BULLETS` 全部登记进 `bullet` 表；返回成功条数
static func register_into(registries: ModRegistries) -> int:
	if registries == null:
		Log.error("BulletRegistry：注册表集合不可用，子弹登记被跳过")
		return 0
	var registered := 0
	for data: Dictionary in BulletData.BULLETS:
		var def := BulletDef.from_dict(data)
		if def.id == &"":
			Log.error("BulletRegistry：子弹数据缺 id，登记被跳过（%s）" % String(def.display_name))
			continue
		if def.scene_path == "":
			Log.error("BulletRegistry：子弹 %s 没有场景，登记被跳过" % String(def.id))
			continue
		if def.texture_path == "" and def.reanim_path == "":
			Log.error("BulletRegistry：子弹 %s 没有贴图也没有动画场景，登记被跳过" % String(def.id))
			continue
		if registries.register(TABLE, def.id, def):
			registered += 1
	return registered
#endregion


#region 取用
## 按 id 取子弹定义；表没建 / 没这条 / id 非法都返回 null（不记 error，查询是正常路径）
static func find(registries: ModRegistries, bullet_id: Variant) -> BulletDef:
	if registries == null:
		return null
	var table := registries.get_registry(TABLE)
	if table == null:
		Log.warn("BulletRegistry：`%s` 表还不存在（核心内容没登记？）" % String(TABLE))
		return null
	return table.get_entry(bullet_id) as BulletDef


## 已登记的子弹 id（登记顺序 = `BulletData.BULLETS`）
static func get_registered_ids(registries: ModRegistries) -> Array[StringName]:
	var ids: Array[StringName] = []
	if registries == null:
		return ids
	var table := registries.get_registry(TABLE)
	if table == null:
		return ids
	ids.assign(table.get_ids())
	return ids


## 建一颗子弹实体（**只创建、不入场景树**，调用方负责 `add_child` / `free`）
##
## 从 `BulletDef.scene_path` 实例化对应 `.tscn`；失败返回 null
## （未登记 / 场景坏 / 根节点不是 `Bullet`，已打日志）。
## [param faction_] 阵营；传 `NONE` 且给了 `source_` 时取发射者阵营
static func create(registries: ModRegistries, bullet_id: Variant,
		faction_: Entity.Faction = Entity.Faction.NONE,
		source_: Entity = null) -> Bullet:
	var def := find(registries, bullet_id)
	if def == null:
		Log.error("BulletRegistry：没有登记子弹 %s" % String(bullet_id))
		return null
	var instance := AssetRegistry.instantiate(def.scene_path)
	if instance == null:
		Log.error("BulletRegistry：子弹场景实例化失败（%s）" % def.scene_path)
		return null
	var bullet := instance as Bullet
	if bullet == null:
		Log.error("BulletRegistry：子弹场景根不是 Bullet（%s）" % def.scene_path)
		instance.free()
		return null
	bullet.name = "Bullet"
	if not bullet.setup(def, faction_, source_):
		bullet.free()
		return null
	return bullet


## 建并发射一颗（`direction_index` 给杨桃选方向，`target` 给追踪弹用）；不入树
static func spawn(registries: ModRegistries, bullet_id: Variant, from: Vector2,
		faction_: Entity.Faction = Entity.Faction.NONE, source_: Entity = null,
		direction_index: int = 0, target: Node2D = null,
		shadow_y_arg: float = NAN) -> Bullet:
	var bullet := create(registries, bullet_id, faction_, source_)
	if bullet == null:
		return null
	bullet.launch(from, direction_index, target, shadow_y_arg)
	return bullet


## 杨桃的 5 个发射角度（度）；非杨桃返回空
static func get_star_angles(registries: ModRegistries) -> PackedFloat32Array:
	var def := find(registries, &"pvz:star")
	return def.star_angles if def != null else PackedFloat32Array()


## 数据表里的子弹总数（不依赖注册表，用于日志 / 自检）
static func get_data_count() -> int:
	return BulletData.BULLETS.size()
#endregion
