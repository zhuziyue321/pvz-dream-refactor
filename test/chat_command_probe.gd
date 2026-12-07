extends Node
## 聊天 / 指令模组探针：不装完整模组链，直接实例化两个模组的入口脚本，
## 验「节点常驻 → 聊天收发 → 拦截器执行 → 系统回话 → 清屏 → 卸载」。
##
##   godot --headless --path . res://test/chat_command_probe.tscn
##
## 只碰聊天 / 指令这两条链路；战斗类指令（`/sun` `/spawn` `/wave` `/kill` `/win`）
## 用一场真实的 1-1 管理器跑一遍 —— 但把它的指针塞给本场景的 `get_battle_manager()`，
## 所以 `current_scene` 仍是本探针，指令表能按真实入口取到战斗对象。

var _failures := 0
## 探针场景自己冒充战斗宿主（`command_table._battle_manager()` 走 `current_scene.get_battle_manager()`）
var _manager: BattleManager = null


func _ready() -> void:
	var chat_mod = preload("res://mods/chat/main.gd").new()
	chat_mod.id = &"chat"
	chat_mod.on_load()
	var command_mod = preload("res://mods/command/main.gd").new()
	command_mod.id = &"command"
	command_mod.on_load()
	await get_tree().process_frame

	var service: Node = ModLoader.get_node_or_null("ChatService")
	var box: Node = ModLoader.get_node_or_null("ChatBox")
	_expect(service != null, "ChatService 常驻在 ModLoader 下")
	_expect(box != null, "ChatBox 常驻在 ModLoader 下")
	if service == null or box == null:
		_finish(chat_mod, command_mod)
		return

	## 1) 普通消息：不上网络时本地显示，带用户名
	service.submit("hello")
	var last := _last(service)
	_expect(not last.is_empty() and String(last.get("text", "")) == "hello", "普通消息进历史")
	_expect(not bool(last.get("system", false)), "普通消息不是系统消息")
	_expect(not String(last.get("name", "")).is_empty(), "普通消息带发信人名字")

	## 2) `/` 开头被拦截：执行 /help，回黄色系统消息，且不进聊天
	service.submit("/help")
	last = _last(service)
	_expect(bool(last.get("system", false)), "/help 回的是系统消息")
	_expect(String(last.get("text", "")).begins_with("指令："), "/help 回话带「指令：」前缀")
	_expect(String(last.get("text", "")).contains("/sun"), "/help 列出 /sun")

	## 3) 别名与参数错误：/h 等同 /help
	service.submit("/h")
	_expect(String(_last(service).get("text", "")).contains("/spawn"), "/h 别名可用")

	## 4) 没有战斗时 /sun 回失败（不是静默成功）
	service.submit("/sun 500")
	last = _last(service)
	_expect(String(last.get("text", "")).begins_with("指令（失败）："), "不在关卡里 /sun 明确报失败")

	## 5) `/` 快捷打开：输入框展开并预填斜杠
	box.open_box("/")
	_expect(bool(box._open), "/ 快捷打开后输入框展开")
	_expect(String(box._edit.text) == "/", "/ 快捷打开预填斜杠")
	box.close_box()

	## 6) 清屏：历史空、界面行也清空
	service.submit("/cls")
	_expect((service.history as Array).is_empty(), "/cls 清空历史")
	_expect(box._log_box.get_child_count() == 0, "/cls 清空界面消息行")

	## 7) 未知模组 id：/mod 回失败
	service.submit("/mod __nope__")
	_expect(String(_last(service).get("text", "")).contains("未登记的模组"), "/mod 未知 id 报错")

	## 8) 联动接口：登记一条外部指令，能敲、能出现在 /help、能按 owner 撤掉
	var api = command_mod.get_mod_api()
	_expect(api != null, "指令模组交出 get_mod_api()")
	if api != null:
		var handle = api.for_owner(&"probe")
		var got := {"args": null}
		var registered: bool = handle.command("probe_cmd") \
			.usage("/probe_cmd <x>").desc("探针指令") \
			.handle(func(args: Array, _chat: Node, reply: Callable) -> void:
				got["args"] = args.duplicate()
				reply.call("探针收到 %s" % str(args))).register()
		_expect(registered, "外部指令登记成功")
		service.submit("/probe_cmd 42")
		_expect(String(_last(service).get("text", "")).contains("探针收到"), "外部指令能执行")
		service.submit("/help")
		_expect(String(_last(service).get("text", "")).contains("/probe_cmd"), "外部指令进 /help")
		## 撤销要拿**for_owner() 交回来的句柄**：根接口的 owner 是空的，撤不到任何东西
		_expect(int(handle.unregister_owner()) == 1, "按 owner 撤销外部指令")
		service.submit("/probe_cmd 42")
		_expect(String(_last(service).get("text", "")).contains("没有这条指令"), "撤销后不再可用")

	## 9) 布局：输入条贴底、消息区在它上方
	service.send_system("布局探针")
	await get_tree().process_frame
	_expect(box._bar.size.y > 0.0, "输入条有高度")
	_expect(absf(box._column.offset_bottom) < 0.01, "底部这一列贴死窗口下沿")
	_expect(box._log_clip.custom_minimum_size.y > 0.0, "消息区高度钉死")

	await _probe_battle(service)
	_finish(chat_mod, command_mod)


## 战斗类指令：一条真的 1-1（阳光 / 刷怪 / 清场 / 推波 / 判胜）
func _probe_battle(service: Node) -> void:
	var level := BattleLevels.create(ModLoader.registries, &"pvz:adventure_01_01")
	var scene := BattleScenes.find(ModLoader.registries, level.scene_id) if level != null else null
	if level == null or scene == null:
		_expect(false, "1-1 装配材料缺失")
		return
	_manager = BattleManager.new()
	_manager.name = "ProbeBattleManager"
	add_child(_manager)
	_expect(_manager.setup(level, scene, 1, ModLoader.registries), "1-1 战斗管理器装配")
	_manager.flow.start_battle()
	await get_tree().process_frame
	_expect(_manager.flow.is_running(), "1-1 已开战")

	var sun_before := _manager.get_seed_bank().sun
	service.submit("/sun 100")
	_expect(_manager.get_seed_bank().sun == sun_before + 100, "/sun 真的加了 100 阳光")

	service.submit("/spawn pvz:cone 2")
	_expect(_manager.get_zombies().size() == 1, "/spawn 刷出一只路障")
	_expect(_manager.get_zombies()[0].lane == 1, "/spawn 行号从 1 数（2 → 下标 1）")

	var wave_before := _manager.flow.wave
	service.submit("/wave")
	## 探针没有 `BattleEventStartBattle` 在跑流程，手动推一帧（正常游戏里由它每帧调 `advance()`）
	_manager.flow.advance(0.1)
	_expect(_manager.flow.wave == wave_before + 1, "/wave 推进一步波次")

	service.submit("/kill")
	_expect(_count_alive() == 0, "/kill 清掉场上普通僵尸")
	service.submit("/spawn pvz:cone 3")
	_expect(_count_alive() == 1, "刷第二只用于 /killall")
	service.submit("/killall")
	_expect(_count_alive() == 0, "/killall 清掉场上的普通僵尸")

	service.submit("/win")
	_expect(not _manager.flow.is_running(), "/win 让战斗结束")
	_manager.queue_free()
	_manager = null


func _count_alive() -> int:
	var count := 0
	for zombie: Zombie in _manager.get_zombies():
		if zombie != null and is_instance_valid(zombie) and zombie.is_alive():
			count += 1
	return count


## `command_table._battle_manager()` 就是按这个方法名找宿主的
func get_battle_manager() -> BattleManager:
	return _manager


func _last(service: Node) -> Dictionary:
	var entries: Array = service.history
	if entries.is_empty():
		return {}
	return entries[entries.size() - 1]


func _finish(chat_mod, command_mod) -> void:
	command_mod.on_unload()
	chat_mod.on_unload()
	await get_tree().process_frame
	_expect(ModLoader.get_node_or_null("ChatService") == null, "卸载后 ChatService 已释放")
	_expect(ModLoader.get_node_or_null("ChatBox") == null, "卸载后 ChatBox 已释放")
	if _failures == 0:
		print("[probe] PASS  chat+command")
	else:
		print("[probe] FAIL  %d 项" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _expect(condition: bool, what: String) -> void:
	if condition:
		print("[probe] ok   ", what)
		return
	_failures += 1
	print("[probe] FAIL ", what)
