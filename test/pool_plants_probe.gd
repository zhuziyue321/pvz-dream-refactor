extends Node2D
## 泳池植物冒烟探针（临时）：建七株新植物跑 2 秒，顺带验火炬换弹 / 辣椒烧行 / 高坚果裂纹。
##
##   godot --headless --path . res://test/pool_plants_probe.tscn

const IDS: Array[StringName] = [
	&"pvz:threepeater", &"pvz:tangle_kelp", &"pvz:jalapeno", &"pvz:spikeweed",
	&"pvz:torchwood", &"pvz:tall_nut", &"pvz:sea_shroom",
]

var _lawn: Node2D = null
var _plants: Dictionary = {}


func _ready() -> void:
	_lawn = Node2D.new()
	add_child(_lawn)
	_lawn.position = Vector2(100.0, 100.0)
	var registries := ModLoader.registries
	for index in IDS.size():
		var id: StringName = IDS[index]
		var plant := PlantRegistry.create_plant(registries, id)
		if plant == null:
			Log.error("PROBE 建不起来 %s" % String(id))
			continue
		plant.position = Vector2(index * 90.0, 100.0)
		plant.lane = 2
		plant.col = index
		_lawn.add_child(plant)
		_plants[id] = plant
	## 三重射手：三个头都挂上了吗
	var three: Plant = _plants.get(&"pvz:threepeater")
	if three != null:
		var animator := three.animator as PlantAnimator
		if animator != null:
			Log.info("PROBE threepeater layers=%d" % animator.get_child_count())
			three.play_shoot(20.0 / 12.0, Plant.TRANSITION_BLEND_SECONDS)
	## 高坚果：打到半血，裂纹轨要换成 Tallnut_cracked1
	var tall: Plant = _plants.get(&"pvz:tall_nut")
	if tall != null and tall.health != null:
		tall.health.current = tall.health.maximum / 2
	## 火炬：在它身上放一颗豌豆过去
	var torch: Plant = _plants.get(&"pvz:torchwood")
	if torch != null:
		var pea := BulletRegistry.spawn(registries, &"pvz:pea",
			torch.position + Vector2(10.0, 10.0), Entity.Faction.PLANT, torch)
		if pea != null:
			pea.set_cell(2)
			_lawn.add_child(pea)
	await get_tree().create_timer(0.4).timeout
	var nodes := _lawn.get_children()
	var fireballs := 0
	for node: Node in nodes:
		var bullet := node as Bullet
		if bullet != null and bullet.definition != null and bullet.definition.id == &"pvz:fireball":
			fireballs += 1
	Log.info("PROBE fireballs=%d" % fireballs)
	var sprite_texture := ""
	var tall_animator := tall.animator if tall != null else null
	if tall_animator != null:
		var sprite := tall_animator.get_sprite(&"Anim_idle")
		sprite_texture = sprite.texture.resource_path if sprite != null and sprite.texture != null else "none"
	Log.info("PROBE tallnut texture=%s" % sprite_texture)
	## 辣椒：引信 1 秒，烧完自己消失（这一层里没有僵尸 / 地图，只验流程不炸）
	var jalapeno: Plant = _plants.get(&"pvz:jalapeno")
	if jalapeno != null:
		await get_tree().create_timer(1.2).timeout
		var gone := not is_instance_valid(jalapeno) or not jalapeno.is_alive()
		var fires := 0
		for node: Node in _lawn.get_children():
			if node is OneShotEffect:
				fires += 1
		Log.info("PROBE jalapeno gone=%s fires=%d" % [str(gone), fires])
	await get_tree().create_timer(0.5).timeout
	var alive := 0
	for id: StringName in _plants:
		var plant = _plants[id]
		if plant != null and is_instance_valid(plant) and plant.is_alive():
			alive += 1
	Log.info("PROBE done alive=%d" % alive)
	get_tree().quit()
