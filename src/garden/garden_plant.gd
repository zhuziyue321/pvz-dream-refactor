class_name GardenPlant
extends Node2D
## 花盆里的一株植物：外观（花盆 / 幼苗 / 成株）+ 成长 / 需求 / 产币。
##
## 口径对齐原版 `ZenGarden.cpp` 的 `PottedPlantUpdate` / `GetPlantsNeed` /
## `PlantWatered` / `PlantFertilized` / `PlantFulfillNeed` / `PlantUpdateProduction`，
## 与 `../Dream` 的 `GardenComponent` 同一套数值。
##
## 节点结构：
##   GardenPlant（落在格子左上角）
##     Shadow           花盆影子
##     Visual           底边中点 = 盆口土面，成长缩放绕这里
##       Pot            `Pot_zengarden` / `Pot_waterplants`
##       Sprout         `ZenGarden_sprout_idle`
##       Plant          成株 `PlantAnimator`
##     Bubble           50×50 气泡 + 需求图标
##
## 时间戳全部是 unix 秒，落盘后关游戏也照常推进。

signal coin_requested(kind: int, world_position: Vector2)
signal visual_changed

const SHADOW_TEXTURE := "res://pak/images/plantshadow.png"
const BUBBLE_TEXTURE := "res://pak/images/plantspeechbubble.png"
const NEED_ICONS_TEXTURE := "res://pak/images/zen_need_icons.png"
const WATER_DROP_TEXTURE := "res://pak/images/waterdrop.png"

var data: Dictionary = {}
var area := GardenDefs.Area.GREENHOUSE
var cell := 0

var _visual: Node2D = null
var _shadow: Sprite2D = null
var _pot: Node2D = null
var _sprout: Node2D = null
var _plant: PlantAnimator = null
var _bubble: Node2D = null
var _bubble_sprite: Sprite2D = null
var _need_icon: Sprite2D = null
var _water_icon: Sprite2D = null
var _built_species := &""
var _built_stage := -1
var _plant_height := 60.0
var _need := GardenDefs.Need.NONE
var _refresh_left := 0.0
var _bubble_hide_left := 0.0


func setup(p_area: int, p_cell: int, p_data: Dictionary) -> void:
	area = p_area
	cell = p_cell
	data = p_data.duplicate(true)
	_build()
	_refresh_need(true)


func _build() -> void:
	_visual = Node2D.new()
	_visual.name = "Visual"
	var soil_y := GardenDefs.PLANT_SOIL_Y_WATER if int(data.get("condition", 2)) == 0 else GardenDefs.PLANT_SOIL_Y
	_visual.position = Vector2(GardenDefs.CELL_SIZE.x * 0.5, soil_y)
	add_child(_visual)

	_shadow = Sprite2D.new()
	_shadow.texture = AssetRegistry.get_texture(SHADOW_TEXTURE)
	_shadow.position = Vector2(0, GardenDefs.POT_BOTTOM_Y - soil_y - 4.0)
	_shadow.scale = Vector2(0.78, 0.55)
	_shadow.modulate = Color(1, 1, 1, 0.42)
	_visual.add_child(_shadow)

	_pot = _make_pot()
	_visual.add_child(_pot)
	await get_tree().process_frame
	_play_scene_anim(_pot, &"Pot_waterplants" if int(data.get("condition", 2)) == 0 else &"Pot_zengarden", true)
	await get_tree().process_frame
	_fit_node(_pot, GardenDefs.POT_BOTTOM_Y - soil_y)
	_pot.position.x += GardenDefs.POT_X_NUDGE

	_bubble = Node2D.new()
	_bubble.name = "Bubble"
	_bubble.z_index = 20
	add_child(_bubble)
	_bubble_sprite = Sprite2D.new()
	_bubble_sprite.texture = AssetRegistry.get_texture(BUBBLE_TEXTURE)
	_bubble.add_child(_bubble_sprite)
	_need_icon = Sprite2D.new()
	_need_icon.texture = AssetRegistry.get_texture(NEED_ICONS_TEXTURE)
	_need_icon.region_enabled = true
	_need_icon.region_rect = Rect2(0, 0, 30, 30)
	_need_icon.position = Vector2(11, 6)
	_bubble.add_child(_need_icon)
	_water_icon = Sprite2D.new()
	_water_icon.texture = AssetRegistry.get_texture(WATER_DROP_TEXTURE)
	_water_icon.position = Vector2(17, 8)
	_bubble.add_child(_water_icon)
	_bubble.visible = false

	await _build_body()


func _make_pot() -> Node2D:
	var pot := AssetRegistry.instantiate(GardenDefs.POT_SCENE)
	if pot == null:
		Log.error("花园：花盆场景实例化失败")
		return Node2D.new()
	return pot as Node2D


func _build_body() -> void:
	_visual.scale = Vector2.ONE
	if _sprout != null:
		_sprout.queue_free()
		_sprout = null
	if _plant != null:
		_plant.queue_free()
		_plant = null
	var stage := int(data.get("stage", GardenDefs.Stage.SPROUT))
	var species := StringName(str(data.get("species", "")))
	_built_stage = stage
	_built_species = species
	if stage == GardenDefs.Stage.SPROUT:
		_sprout = AssetRegistry.instantiate(GardenDefs.SPROUT_SCENE)
		if _sprout == null:
			Log.error("花园：幼苗场景实例化失败")
			return
		_visual.add_child(_sprout)
		await get_tree().process_frame
		_play_scene_anim(_sprout, &"ZenGarden_sprout_idle")
		await get_tree().process_frame
		_fit_node(_sprout, 0.0)
		if int(data.get("direction", 1)) < 0:
			_visual.scale.x = -1.0
		_plant_height = _content_height(_sprout)
		visual_changed.emit()
		return
	_plant = PlantRegistry.create_animator(ModLoader.registries, species)
	if _plant == null:
		Log.error("花园：植物 %s 动画建不起来，退回幼苗" % String(species))
		_sprout = AssetRegistry.instantiate(GardenDefs.SPROUT_SCENE)
		if _sprout != null:
			_visual.add_child(_sprout)
			await get_tree().process_frame
			_play_scene_anim(_sprout, &"ZenGarden_sprout_idle")
			await get_tree().process_frame
			_fit_node(_sprout, 0.0)
		_plant_height = 30.0
		return
	_visual.add_child(_plant)
	_plant.play_role(PlantDef.ROLE_IDLE, true)
	await get_tree().process_frame
	await get_tree().process_frame
	_fit_node(_plant, 0.0)
	_plant_height = _content_height(_plant)
	var scale_factor := 1.0
	match stage:
		GardenDefs.Stage.SMALL:
			scale_factor = 0.5
		GardenDefs.Stage.MEDIUM:
			scale_factor = 0.75
	_visual.scale = Vector2(scale_factor, scale_factor)
	if int(data.get("direction", 1)) < 0:
		_visual.scale.x *= -1.0
	visual_changed.emit()


## 场景里所有可见 Sprite 拼出来的包围盒（以 root 的父节点坐标为原点）
func _content_rect(root: Node) -> Rect2:
	var rect := Rect2()
	var has := false
	var parent := root.get_parent()
	var base := (parent as Node2D).get_global_transform().affine_inverse() if parent is Node2D else Transform2D.IDENTITY
	for sprite: Sprite2D in _all_sprites(root):
		if sprite.texture == null or not sprite.visible or sprite.modulate.a <= 0.01:
			continue
		var xform := base * sprite.get_global_transform()
		var r_local := _sprite_content_rect(sprite)
		if r_local.size.x <= 0.0 or r_local.size.y <= 0.0:
			continue
		var p0 := xform * r_local.position
		var p1 := xform * r_local.end
		var r := Rect2(p0, Vector2.ZERO).expand(p1)
		rect = r if not has else rect.merge(r)
		has = true
	return rect


## 贴图实际不透明内容的局部矩形（去掉透明留白，避免盆栽悬空）
func _sprite_content_rect(sprite: Sprite2D) -> Rect2:
	var tex := sprite.texture
	var size := tex.get_size()
	var rect := Rect2(-size * 0.5, size) if sprite.centered else Rect2(Vector2.ZERO, size)
	if sprite.region_enabled:
		var region := sprite.region_rect.size
		rect = Rect2(-region * 0.5, region) if sprite.centered else Rect2(Vector2.ZERO, region)
		return rect
	var img := tex.get_image()
	if img == null or img.is_empty():
		return rect
	var used := img.get_used_rect()
	if used.size.x <= 0 or used.size.y <= 0:
		return Rect2()
	var origin := Vector2(used.position)
	if sprite.centered:
		origin -= size * 0.5
	return Rect2(origin, Vector2(used.size))


func _all_sprites(node: Node) -> Array[Sprite2D]:
	var out: Array[Sprite2D] = []
	for child: Node in node.get_children():
		if child is Sprite2D:
			out.append(child as Sprite2D)
		out.append_array(_all_sprites(child))
	return out


func _content_height(root: Node) -> float:
	var rect := _content_rect(root)
	return maxf(rect.size.y, 20.0)


## 把 root 摆到「底边中点 = 父节点原点」
func _fit_node(root: Node2D, bottom: float, center_x := true) -> void:
	var rect := _content_rect(root)
	var x := -rect.get_center().x if center_x else 0.0
	root.position = Vector2(x, -(rect.end.y - bottom))


func _play_scene_anim(root: Node, anim_name: StringName, settle := false) -> void:
	for child: Node in root.get_children():
		if child is AnimationPlayer:
			var player := child as AnimationPlayer
			if player.has_animation(anim_name):
				player.play(anim_name)
				if settle:
					# 花盆有“冒出”动画；先落到末帧再量包围盒，否则会按动画起始帧错位
					player.seek(maxf(player.current_animation_length - 0.001, 0.0), true)
					player.pause()
				return


func _process(delta: float) -> void:
	if data.is_empty():
		return
	_reset_future_timers()
	_refresh_left -= delta
	if _refresh_left <= 0.0:
		_refresh_left = 0.25
		_refresh_need(false)
	if _bubble_hide_left > 0.0:
		_bubble_hide_left -= delta
		if _bubble_hide_left <= 0.0:
			_bubble.visible = false
	_tick_production(delta)


func _tick_production(delta: float) -> void:
	if int(data.get("stage", 0)) != GardenDefs.Stage.FULL:
		return
	if not is_need_fulfilled_today():
		return
	var speed := 2.0 if is_high_on_chocolate() else 1.0
	var counter := float(data.get("launch_counter", 0.0)) - delta * speed
	if counter > 0.0:
		data["launch_counter"] = counter
		return
	_reset_launch_counter()
	var minutes := get_minutes_since_happy()
	var ratio := clampf((float(minutes) - GardenDefs.PRODUCTION_SLOW_START_MINUTES)
		/ (GardenDefs.PRODUCTION_SLOW_FULL_MINUTES - GardenDefs.PRODUCTION_SLOW_START_MINUTES), 0.0, 1.0)
	var hit := randi_range(0, 999) + int(lerpf(0.0, 80.0, ratio))
	_drop_coin(1 if hit < 100 else 0)


func _reset_launch_counter() -> void:
	var minutes := get_minutes_since_happy()
	var ratio := clampf((float(minutes) - GardenDefs.PRODUCTION_SLOW_START_MINUTES)
		/ (GardenDefs.PRODUCTION_SLOW_FULL_MINUTES - GardenDefs.PRODUCTION_SLOW_START_MINUTES), 0.0, 1.0)
	var max_seconds := lerpf(GardenDefs.PRODUCTION_MIN_SECONDS,
		GardenDefs.PRODUCTION_MAX_SECONDS, ratio)
	data["launch_counter"] = randf_range(GardenDefs.PRODUCTION_MIN_SECONDS, max_seconds)


#region 需求
func get_now() -> int:
	return GardenSave.now()


func get_need() -> int:
	if data.is_empty():
		return GardenDefs.Need.NONE
	var stage := int(data.get("stage", 0))
	var species := StringName(str(data.get("species", "")))
	if stage != GardenDefs.Stage.SPROUT and GardenDefs.is_nocturnal(species) \
			and area == GardenDefs.Area.GREENHOUSE:
		return GardenDefs.Need.NONE
	if was_fertilized_in_last_hour() or is_need_fulfilled_today():
		return GardenDefs.Need.NONE
	var now := get_now()
	var last_watered := int(data.get("last_watered", 0))
	var too_long := now - last_watered > GardenDefs.WATER_NEED_INTERVAL
	var too_short := now - last_watered < GardenDefs.WATER_MIN_INTERVAL
	var aquatic := int(data.get("condition", 2)) == 0
	if aquatic and stage != GardenDefs.Stage.SPROUT:
		if stage == GardenDefs.Stage.FULL:
			if should_refresh_need():
				return GardenDefs.Need.NONE
			return int(data.get("daily_need", 0))
		if area != GardenDefs.Area.AQUARIUM:
			return GardenDefs.Need.NONE
		return GardenDefs.Need.FERTILIZER
	if not too_long:
		return GardenDefs.Need.NONE
	if int(data.get("times_fed", 0)) < int(data.get("feedings_per_grow", 5)):
		return GardenDefs.Need.WATER
	if too_short:
		return GardenDefs.Need.NONE
	if stage != GardenDefs.Stage.FULL:
		return GardenDefs.Need.FERTILIZER
	if should_refresh_need():
		return GardenDefs.Need.NONE
	var daily := int(data.get("daily_need", 0))
	if daily != GardenDefs.Need.NONE:
		return daily
	return GardenDefs.Need.WATER


func is_need_fulfilled_today() -> bool:
	var now := get_now()
	var last := int(data.get("last_fulfilled", 0))
	if last > 0 and now - last < GardenDefs.HAPPY_LASTS:
		return true
	if last <= 0:
		return false
	return _day_key(now) <= _day_key(last)


func should_refresh_need() -> bool:
	var now := get_now()
	if now - int(data.get("last_watered", 0)) < GardenDefs.HAPPY_LASTS:
		return false
	return _day_key(now) > _day_key(int(data.get("last_watered", 0)))


func was_fertilized_in_last_hour() -> bool:
	return get_now() - int(data.get("last_fertilized", 0)) < GardenDefs.FERTILIZED_LASTS


func is_high_on_chocolate() -> bool:
	return get_now() - int(data.get("last_chocolate", 0)) < GardenDefs.CHOCOLATE_LASTS


func can_have_chocolate() -> bool:
	return int(data.get("stage", 0)) == GardenDefs.Stage.FULL \
		and is_need_fulfilled_today() and not is_high_on_chocolate()


func get_minutes_since_happy() -> int:
	if is_high_on_chocolate():
		return 0
	@warning_ignore("integer_division")
	var minutes := (get_now() - int(data.get("last_fulfilled", 0))) / 60
	return maxi(minutes, 0)


func _day_key(unix_time: int) -> int:
	return int(Time.get_datetime_string_from_unix_time(unix_time, true).substr(0, 10).replace("-", ""))


func _reset_future_timers() -> void:
	var now := get_now()
	for key: String in ["last_watered", "last_fulfilled", "last_fertilized", "last_chocolate"]:
		if int(data.get(key, 0)) > now:
			data[key] = 0


func _refresh_need(force: bool) -> void:
	if _bubble == null:
		return
	var need := get_need()
	if not force and need == _need:
		return
	_need = need
	_bubble.visible = need != GardenDefs.Need.NONE
	if not _bubble.visible:
		return
	_need_icon.visible = need in [GardenDefs.Need.BUG_SPRAY, GardenDefs.Need.PHONOGRAPH]
	_water_icon.visible = need == GardenDefs.Need.WATER
	if _need_icon.visible:
		var index := int(GardenDefs.NEED_ICONS.get(need, 0))
		_need_icon.region_rect = Rect2(index * 30, 0, 30, 30)
	var height := _plant_height * absf(_visual.scale.y)
	_bubble.position = Vector2(2.0, _visual.position.y - height - 40.0)
	_bubble_hide_left = 0.0


## 点中时把需求气泡再亮一下（原版气泡常驻；这里给一个 2 秒的提示）
func flash_bubble() -> void:
	if _need == GardenDefs.Need.NONE:
		return
	_bubble.visible = true
	_bubble_hide_left = 2.0
#endregion


#region 照顾
## 用工具满足需求；工具不匹配返回 false（不扣库存由调用方判断）
func satisfy(need_tool: int) -> bool:
	var need := get_need()
	if need == GardenDefs.Need.NONE:
		return false
	match need_tool:
		GardenDefs.Tool.WATERING_CAN, GardenDefs.Tool.GOLD_WATERING_CAN:
			if need != GardenDefs.Need.WATER:
				return false
			_water()
		GardenDefs.Tool.FERTILIZER:
			if need != GardenDefs.Need.FERTILIZER:
				return false
			_fertilize()
		GardenDefs.Tool.BUG_SPRAY:
			if need != GardenDefs.Need.BUG_SPRAY:
				return false
			_fulfill()
		GardenDefs.Tool.PHONOGRAPH:
			if need != GardenDefs.Need.PHONOGRAPH:
				return false
			_fulfill()
		_:
			return false
	_refresh_need(true)
	return true


func _water() -> void:
	data["times_fed"] = int(data.get("times_fed", 0)) + 1
	data["last_watered"] = get_now() - randi_range(0, 8)
	_drop_coin(0)
	if int(data.get("stage", 0)) == GardenDefs.Stage.FULL \
			and int(data.get("daily_need", 0)) == GardenDefs.Need.NONE:
		data["daily_need"] = [GardenDefs.Need.BUG_SPRAY, GardenDefs.Need.PHONOGRAPH].pick_random()


func _fertilize() -> void:
	data["last_fertilized"] = get_now()
	data["daily_need"] = GardenDefs.Need.NONE
	data["times_fed"] = 0
	var stage := int(data.get("stage", 0))
	if stage < GardenDefs.Stage.FULL:
		stage += 1
		data["stage"] = stage
	match stage:
		GardenDefs.Stage.SMALL:
			_drop_coin(1)
		GardenDefs.Stage.MEDIUM:
			_drop_coin(1)
			_drop_coin(1)
		GardenDefs.Stage.FULL:
			_drop_coin(2)
			if StringName(str(data.get("species", ""))) != &"pvz:marigold":
				_drop_coin(2)
	if stage != _built_stage or (stage == GardenDefs.Stage.SMALL and _plant == null):
		_build_body()
	visual_changed.emit()


func _fulfill() -> void:
	data["last_fulfilled"] = get_now()
	data["daily_need"] = GardenDefs.Need.NONE
	data["times_fed"] = 0
	_drop_coin(0)
	if int(data.get("condition", 2)) == 0 or GardenDefs.is_nocturnal(StringName(str(data.get("species", "")))):
		_drop_coin(0)
		_drop_coin(0)


func feed_chocolate() -> bool:
	if not can_have_chocolate():
		return false
	data["last_chocolate"] = get_now()
	data["launch_counter"] = 1.0
	return true


func _drop_coin(kind: int) -> void:
	var world := global_position + Vector2(GardenDefs.CELL_SIZE.x * 0.5, 26.0)
	coin_requested.emit(kind, world)
#endregion


func get_data() -> Dictionary:
	return data.duplicate(true)
