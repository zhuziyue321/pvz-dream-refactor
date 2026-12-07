extends BattleLevel
## 僵尸迷阵 / 僵尸迷阵·旋风 的共用关卡壳（两个脚本只差 [member twist] 与入场提示）。
##
## 原版 `Challenge::InitLevel()` 对这两关做的同一套：
##   夜前院 → 棋盘铺满 → 没有小推车 / 钉耙 → 不选卡 / 不铲 → 0 阳光开局 →
##   出怪表只放普 / 路障 / 铁桶（外加旗帜僵尸）→ 首波 2 秒后就来。
## 胜负不看波次：75 次配对立刻判胜；最后一波之后流程挂着不结束（原版连续挑战，
## 后面的波次在出怪表里是空的）。

const ADVICE_DRAG := "点击并拖动来使3个相同植物配对"
const ADVICE_TWIST := "点击并扭转来使3个相同植物配对"

## 原版 `Board::PickZombieWaves()` 默认白名单（挑战关没有单独写 Beghouled 分支，
## 走的是 normal / cone / bucket 三档；旗帜僵尸由旗帜波自带）
const ZOMBIES: Array[StringName] = [
	&"pvz:normal",
	&"pvz:cone",
	&"pvz:bucket",
	&"pvz:flag",
]


func _configure_beghouled(twist_mode: bool) -> void:
	scene_id = BattleScenes.FRONT_NIGHT
	display_name = "僵尸迷阵 旋风" if twist_mode else "僵尸迷阵"
	is_beghouled = not twist_mode
	is_beghouled_twist = twist_mode
	wave_count = 40
	first_wave_delay = 2.0
	can_choose_cards = false
	show_shovel = false
	drop_sky_sun = false
	starting_sun = 0
	has_lawn_mowers = false
	allow_rake = false
	card_slot_count = 5
	flag_wave_gap = false
	respect_zombie_first_wave = false


## 五张卡：三档升级（升级后的植物卡面 / 原版价格）+ 刷新 100 + 填坑 200
func get_starting_cards(registries: ModRegistries) -> Array[CardDef]:
	var cards: Array[CardDef] = []
	for info: Dictionary in [
		{"from": &"pvz:peashooter", "to": &"pvz:repeater", "sun": 1000},
		{"from": &"pvz:puff_shroom", "to": &"pvz:fume_shroom", "sun": 500},
		{"from": &"pvz:wall_nut", "to": &"pvz:tall_nut", "sun": 250},
	]:
		var def := PlantRegistry.find(registries, info["to"])
		if def == null:
			Log.error("僵尸迷阵：升级卡面的植物 %s 没登记" % String(info["to"]))
			continue
		var card := CardDef.from_plant_def(def)
		card.id = StringName("beghouled:upgrade_%s" % String(info["to"]))
		card.sun_cost = int(info["sun"])
		card.refresh_seconds = 0.0
		card.display_name = def.display_name
		cards.append(card)
	cards.append(_make_special_card(&"beghouled:shuffle", "刷新盘面", 100))
	cards.append(_make_special_card(&"beghouled:crater", "填补弹坑", 200))
	return cards


func _make_special_card(card_id: StringName, card_name: String, sun: int) -> CardDef:
	var card := CardDef.new()
	card.id = card_id
	card.display_name = card_name
	card.sun_cost = sun
	card.refresh_seconds = 0.0
	return card


func run_flow(host: Node) -> void:
	bind_host(host)
	## 原版先摆出怪表预览再回镜头；这两关不进选卡
	await preview_zombie(ZOMBIES)
	await camera_back()
	var mode: BeghouledMode = host.get_beghouled() if host.has_method("get_beghouled") else null
	if mode == null:
		Log.error("僵尸迷阵：盘面模式没建起来，本关无法开局")
		return
	mode.setup_board()
	## 只开手、不放卡槽：卡槽底板由 `setup_board()` 落下，五张卡等第一次配对才露
	await allow_operation(false)
	mode.show_intro_hint()
	await start_battle(wave_count, ZOMBIES)
	await gain()


## 胜负只看配对次数（原版 `Challenge::Update()` 的 `mChallengeScore >= 75`）
func has_custom_victory() -> bool:
	return true


func is_custom_victory_met() -> bool:
	if _host == null or not is_instance_valid(_host) or not _host.has_method("get_beghouled"):
		return false
	var mode: BeghouledMode = _host.get_beghouled()
	return mode != null and is_instance_valid(mode) and mode.get_score() >= BeghouledMode.WIN_SCORE


## 连续挑战：波次不会「打完」，这里不会被问到；保守返回 false
func loses_when_waves_cleared() -> bool:
	return false
