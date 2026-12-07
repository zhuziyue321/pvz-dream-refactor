class_name PlantTorchwoodComponent
extends PlantBehaviorComponent
## 火炬树桩：照原版 `Plant::UpdateTorchwood()`。
##
## 每帧看场上（与植物同层）的子弹：同一行、穿过火炬树桩右侧 `Rect(mX + 50, mY, 30, 100)`
## 且横轴重叠 ≥ 10 的
##   · 普通豌豆（`pvz:pea`）→ 火豌豆（`pvz:fireball`，伤害 40 + 同行 1/3 溅射）；
##   · 寒冰豌豆（`pvz:snowpea`）→ 普通豌豆（伤害 20，冰冻效果一起消失）；
## 换弹时把位置 / 行 / 存活时间原样接过去（原版 `ConvertToFireball()` / `ConvertToPea()`
## 改的是同一颗 `Projectile` 的 `mProjectileType`），旧的这颗静默收场、不播命中特效。

## 原版 `GetPlantAttackRect(WEAPON_PRIMARY)` 的 SEED_TORCHWOOD 分支
const ATTACK_LEFT := 50.0
const ATTACK_WIDTH := 30.0
## 原版 `GetRectOverlap(aAttackRect, aProjectile->GetProjectileRect()) >= 10`
const MIN_OVERLAP := 10.0
## 被转化的两种弹
const PEA := &"pvz:pea"
const SNOW_PEA := &"pvz:snowpea"
const FIREBALL := &"pvz:fireball"

var _attack_left := ATTACK_LEFT
var _attack_width := ATTACK_WIDTH


func setup(host: Plant, def: PlantDef) -> void:
	super.setup(host, def)
	_attack_left = float(param(&"attack_left", ATTACK_LEFT))
	_attack_width = float(param(&"attack_width", ATTACK_WIDTH))


func _process(_delta: float) -> void:
	if not is_active():
		return
	## 原版 `UpdateTorchwood()` 同一处调 `ClearFogAroundPlant(this, 1)`：只清自己这一格
	var map := plant.find_battle_map()
	if map != null:
		map.clear_fog_area(plant.col, plant.lane, 0, 0)
	var parent := plant.get_parent()
	if parent == null:
		return
	var zone := Rect2(plant.position + Vector2(_attack_left, 0.0),
			Vector2(_attack_width, CELL_HEIGHT))
	## 先收集再换：换弹会往同一层加新子弹、删旧子弹，边遍历边改子节点会漏弹
	var pending: Array[Bullet] = []
	for child: Node in parent.get_children():
		var bullet := child as Bullet
		if bullet == null or not bullet.is_alive() or bullet.definition == null:
			continue
		if bullet.lane != plant.lane:
			continue
		if bullet.definition.id != PEA and bullet.definition.id != SNOW_PEA:
			continue
		if rect_overlap(zone, bullet.get_collision_rect()) < MIN_OVERLAP:
			continue
		pending.append(bullet)
	for bullet: Bullet in pending:
		_convert(bullet)


## 换弹：旧弹静默消失，新弹接着旧弹的位置 / 行 / 年龄飞
func _convert(bullet: Bullet) -> void:
	if bullet == null or not is_instance_valid(bullet) or not bullet.is_alive():
		return
	var parent := plant.get_parent()
	if parent == null:
		return
	var target_id := FIREBALL if bullet.definition.id == PEA else PEA
	var converted := BulletRegistry.create(ModLoader.registries, target_id,
			Entity.Faction.PLANT, plant)
	if converted == null:
		Log.warn("火炬树桩：%s 换不成 %s" % [String(bullet.definition.id), String(target_id)])
		return
	converted.set_cell(bullet.lane)
	parent.add_child(converted)
	converted.launch(bullet.position, 0, null, bullet.shadow_y)
	converted.age = bullet.age
	bullet.die()
