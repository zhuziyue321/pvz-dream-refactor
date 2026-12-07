extends Node2D
## 泳池水面出图探针（临时）：真后院地图隔一秒截两张，验水波 / 焦散 / 波光在动。
##
##   godot --path . res://test/pool_water_shot.tscn --log-file <out.txt>
##
## 只给窗口模式用（headless 截不了图）。两张图进 `test/out/pool_water_a.png` / `_b.png`。

## 两次截图的间隔（秒）
const SHOT_GAP := 1.1
## 水面矩形（原版板坐标）
const POOL_RECT := Rect2i(35, 279, 720, 159)

var _map: BattleMap = null


func _ready() -> void:
	var setting: BattleSceneSetting = BattleScenes.build_all()[2]
	_map = load(setting.map_scene).instantiate() as BattleMap
	add_child(_map)
	_map.activate(setting)
	await get_tree().process_frame
	var water := _map.get_node_or_null("Terrain/PoolWater") as TextureRect
	var sparkly := _map.get_node_or_null("Terrain/PoolSparkly") as PoolSparkly
	Log.info("PROBE water=%s material=%s sparkly=%s sparkles=%d ticks=%s" % [
		str(water != null), str(water != null and water.material != null),
		str(sparkly != null), _count_sparkles(sparkly), _shader_ticks(water)])

	await get_tree().create_timer(SHOT_GAP).timeout
	await _capture("pool_water_a.png")
	Log.info("PROBE t1 ticks=%s sparkles=%d" % [_shader_ticks(water),
		_count_sparkles(sparkly)])
	await get_tree().create_timer(SHOT_GAP).timeout
	await _capture("pool_water_b.png")
	Log.info("PROBE t2 ticks=%s sparkles=%d" % [_shader_ticks(water),
		_count_sparkles(sparkly)])
	_compare()
	await _capture_fog()
	get_tree().quit()


## 浓雾（夜晚）泳池：换 night 贴图、焦散压暗，且**不该**有波光
func _capture_fog() -> void:
	var setting: BattleSceneSetting = BattleScenes.build_all()[3]
	var fog_map := load(setting.map_scene).instantiate() as BattleMap
	add_child(fog_map)
	fog_map.activate(setting)
	await get_tree().process_frame
	var water := fog_map.get_node_or_null("Terrain/PoolWater") as TextureRect
	Log.info("PROBE fog water=%s sparkly=%s" % [str(water != null),
		str(fog_map.get_node_or_null("Terrain/PoolSparkly") != null)])
	await get_tree().create_timer(SHOT_GAP).timeout
	await _capture("pool_water_fog.png")


func _capture(file_name: String) -> void:
	if DisplayServer.get_name() == "headless":
		Log.warn("PROBE headless 不截图")
		return
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png("res://test/out/" + file_name)


## 两张图的差别：水面那块要有动静（均值差 > 0），水面以外的棋盘不该整片变
func _compare() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var a := Image.load_from_file(ProjectSettings.globalize_path("res://test/out/pool_water_a.png"))
	var b := Image.load_from_file(ProjectSettings.globalize_path("res://test/out/pool_water_b.png"))
	if a == null or b == null or a.get_size() != b.get_size():
		Log.error("PROBE 两张图读不回来")
		return
	var origin := _map.get_battle_origin()
	var rect := Rect2i(POOL_RECT.position + Vector2i(origin), POOL_RECT.size)
	var moved := 0
	var total := 0.0
	for y in range(rect.position.y, rect.position.y + rect.size.y, 4):
		for x in range(rect.position.x, rect.position.x + rect.size.x, 4):
			if x < 0 or y < 0 or x >= a.get_width() or y >= a.get_height():
				continue
			var ca := a.get_pixel(x, y)
			var cb := b.get_pixel(x, y)
			total += absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b)
			if absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b) > 0.02:
				moved += 1
	Log.info("PROBE 水面变化像素=%d / %d  均值差=%.4f" % [moved,
		int(rect.size.x / 4) * int(rect.size.y / 4), total / float(int(rect.size.x / 4) * int(rect.size.y / 4))])


func _count_sparkles(sparkly: PoolSparkly) -> int:
	if sparkly == null or not is_instance_valid(sparkly):
		return 0
	return (sparkly.get("_sparkles") as Array).size()


func _shader_ticks(water: TextureRect) -> String:
	if water == null or water.material == null:
		return "n/a"
	return str(water.material.get_shader_parameter("pool_ticks"))
