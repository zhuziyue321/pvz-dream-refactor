extends RefCounted
## 指令表（指令模组）：一条指令 = 一行元数据 + `_run()` 里的一支 `match`
##
## 从 `../Dream/mods_builtin/command/command_table.gd` 移植。`/help`、模组详情里的列表、
## 执行分发**读的是同一张表** —— 加一条指令只动两处（`_builtin_commands()` 加一行、
## `_run()` 加一支），不会出现「帮助里写了但跑不动」或「能跑但没人知道」的漂移。
##
## ★ 指令从哪来：聊天框回车要发出去的那条消息，先过指令模组登记在 `ChatService` 上的拦截器。
##   以 `/` 开头的吃掉执行，其余的**原样**当聊天发出去。
##
## ★ 反馈怎么给玩家：一律 `ChatService.send_system()`（黄色、没有名字）。
##   成 / 败都用它：失败那句以「指令（失败）：」开头，别让人以为指令生效了。
##   唯一例外是 `/cls`：屏幕变空本身就是反馈，再回一行黄字等于没清干净，成功只写本地日志。
##
## ★ 联机：世界在房主那一台机器上，**客户端输指令一律拒绝**；
##   `LOCAL_COMMANDS` 里那些只动本机界面的指令（`/cls`）不在此限。
##
## ★ 与 Dream 的差异（都是本项目没有对应系统的部分，详见 `docs/模块/聊天与指令.md`）：
##   · 取战斗对象不用 Dream 的 `GameContext`，改走 `current_scene.get_battle_manager()`；
##   · 没有 `DamageSystem` 的 `is_instant_kill`：`/killall` 改成对每只僵尸发 999999 伤害，
##     僵王仍按自己的「只在低头窗口吃伤害、血量封 1」规则走；
##   · `/speed` 没有 `GlobalUtils.set_time_scale()`，直接写 `Engine.time_scale`（UI 也会一起变速）；
##   · `/mod` 只写 `user://mods.cfg`，**重启后生效**（`ModLoader.set_enabled()` 的口径）。
##
## 关联：main.gd ｜ command_api.gd ｜ chat/chat_service.gd ｜ `docs/模块/聊天与指令.md`

## 所有指令都带这个前缀；不带的 = 普通聊天
const PREFIX := "/"
## 纯本地界面类指令：不改世界状态、反馈也不广播，所以联机客户端照常可用
## （加一条本地指令时，除了 `_builtin_commands()` / `_run()`，这里也要登记）
const LOCAL_COMMANDS: Array[String] = ["cls"]
## 倍速指令的取值范围（超过 8 倍时帧步长会粗到出怪判定失真）
const MIN_TIME_SCALE := 0.25
const MAX_TIME_SCALE := 8.0
## `/mod` 的开关词
const ON_WORDS: Array[String] = ["on", "1", "true", "开", "开启"]
const OFF_WORDS: Array[String] = ["off", "0", "false", "关", "关闭"]

## 别的模组**运行期**登记进来的指令：主名 → 一条完整条目
## `{name, aliases, usage, desc, owner, handler}`
##
## 为什么放在静态表里：本文件全是 `static func`，`/help` / 别名解析 / 执行分发读的是同一张表 ——
## 外部指令必须**混进来**，否则就会出现「能敲但帮助里没有」这类两边各记一份的漂移。
## 生命周期跟着指令模组走：它 `on_unload()` 时整表清空（见 `clear_external()`）。
static var _external: Dictionary = {}


## 全部指令的元数据（顺序 = `/help` 的显示顺序；**内置在前，联动进来的在后**）
##
## 每项：`name` 主名 / `aliases` 别名 / `usage` 用法 / `desc` 一句话说明
static func commands() -> Array[Dictionary]:
	var rows: Array[Dictionary] = _builtin_commands()
	for name in _external:
		rows.append(_external[name])
	return rows


## 内置指令的元数据（唯一的一份；`commands()` 在它后面接上外部登记的那些）
static func _builtin_commands() -> Array[Dictionary]:
	return [
		{
			"name": "help", "aliases": ["h", "?"],
			"usage": "/help [指令名]",
			"desc": "列出全部指令名；带一个指令名就只看那一条（用法 + 说明）",
		},
		{
			"name": "cls", "aliases": ["清屏"],
			"usage": "/cls",
			"desc": "清空聊天框的消息（只清本机，联机客户端也能用）",
		},
		{
			"name": "sun", "aliases": [],
			"usage": "/sun <数量>",
			"desc": "加阳光（负数是扣），只在关卡里生效",
		},
		{
			"name": "coin", "aliases": [],
			"usage": "/coin <数量>",
			"desc": "加金币（负数是扣，夹在 0~99999），主菜单里也能用",
		},
		{
			"name": "kill", "aliases": ["clear"],
			"usage": "/kill",
			"desc": "清场：场上僵尸走正常死亡流程（跳过僵王）",
		},
		{
			"name": "killall", "aliases": [],
			"usage": "/killall",
			"desc": "对每只僵尸发一次大伤害（含僵王；僵王仍要等低头窗口）",
		},
		{
			"name": "spawn", "aliases": ["zombie"],
			"usage": "/spawn <僵尸id> [行]",
			"desc": "刷一只僵尸，行从 1 数（不给 = 中间那行），如 /spawn pvz:cone 2",
		},
		{
			"name": "wave", "aliases": [],
			"usage": "/wave",
			"desc": "立刻推进一波（旗帜波会先播预警）",
		},
		{
			"name": "win", "aliases": [],
			"usage": "/win",
			"desc": "走真实通关流程（掉战利品 / 奖杯，点开才结算；只有关卡里有效）",
		},
		{
			"name": "speed", "aliases": ["timescale"],
			"usage": "/speed <倍率>",
			"desc": "全局倍速 %.2f - %.1f（含界面），如 /speed 2" % [MIN_TIME_SCALE, MAX_TIME_SCALE],
		},
		{
			"name": "mod", "aliases": [],
			"usage": "/mod <模组id> [on|off]",
			"desc": "开关模组（不给 on/off = 切换），重启后生效，如 /mod chat off",
		},
	]


## 模组详情里的指令清单（`用法 ｜ 说明`）；`/help` 只列名字，详情走 `/help <指令名>`
static func help_lines() -> Array[String]:
	var lines: Array[String] = []
	for row: Dictionary in commands():
		lines.append("%s ｜ %s" % [row["usage"], row["desc"]])
	return lines


## 执行一条聊天消息；**返回 true = 这条已被本模组吃掉**（调用方不再当聊天发出去）
##
## 只认 `/` 开头；`/` 后面是空的话给一句提示，也算吃掉（不该当聊天发出去）。
static func execute(raw_text: String, chat: Node) -> bool:
	var body := String(raw_text).strip_edges()
	if not body.begins_with(PREFIX):
		return false
	body = body.substr(PREFIX.length()).strip_edges()
	if body.is_empty():
		_reply(chat, "只敲一个斜杠没有指令；/help 看全部", true)
		return true
	## 参数按空白切（连续空格 / Tab 都算一个分隔）
	var parts := body.replace("\t", " ").split(" ", false)
	if parts.is_empty():
		_reply(chat, "只敲一个斜杠没有指令；/help 看全部", true)
		return true
	var typed := String(parts[0]).to_lower()
	var name := _canonical(typed)
	if name.is_empty():
		_reply(chat, "没有这条指令：%s%s（/help 看全部）" % [PREFIX, typed], true)
		return true
	## `split()` 给的是 PackedStringArray，逐个搬进 `Array`
	var args: Array = []
	for i in range(1, parts.size()):
		args.append(parts[i])
	## 联机时客户端不许改世界；`LOCAL_COMMANDS` 那些只动本机界面，客户端照常可用
	if not LOCAL_COMMANDS.has(name) and _is_remote_client(chat):
		_reply(chat, "联机时指令只在房主那台机器上生效", true)
		return true
	_run(name, args, chat)
	return true


#region 分发
static func _run(name: String, args: Array, chat: Node) -> void:
	## 联动进来的指令先查（内置名字不许被外部占用，所以两边不会撞）
	if _external.has(name):
		_invoke_external(_external[name], args, chat)
		return
	match name:
		"help":
			_cmd_help(args, chat)
		"cls":
			_cmd_cls(chat)
		"sun":
			_cmd_sun(args, chat)
		"coin":
			_cmd_coin(args, chat)
		"kill":
			_cmd_kill(chat)
		"killall":
			_cmd_killall(chat)
		"spawn":
			_cmd_spawn(args, chat)
		"wave":
			_cmd_wave(chat)
		"win":
			_cmd_win(chat)
		"speed":
			_cmd_speed(args, chat)
		"mod":
			_cmd_mod(args, chat)
		_:
			_reply(chat, "没有这条指令：%s%s" % [PREFIX, name], true)


## 指令主名（含别名）→ 主名；不认识给空串
static func _canonical(typed: String) -> String:
	for row: Dictionary in commands():
		if String(row["name"]) == typed:
			return typed
		var aliases: Array = row["aliases"]
		if aliases.has(typed):
			return String(row["name"])
	return ""


## 一条指令的元数据（`/help <指令名>` 用）；不认识给空字典
static func _row_of(name: String) -> Dictionary:
	for row: Dictionary in commands():
		if String(row["name"]) == name:
			return row
	return {}
#endregion


#region 联动：别的模组登记进来的指令（由 `CommandApi` 调用，模组别直接调这里）
## 登记一条外部指令
##
## [param row] 元数据（`name` / `usage` / `desc` / `aliases`）
## [param handler] 处理函数：`func(args: Array, chat: Node, reply: Callable) -> void`
## [param owner] 登记它的模组 id（关掉那个模组时靠它整批撤走）
##
## 校验（都只打 error 返回 false，不抛异常 —— 一个模组写歪了不该把玩家的指令表搞坏）：
##   · 名字不能为空 / 带空格 / 带斜杠；
##   · **内置指令的名字与别名不许被占**；
##   · 别的模组已登记的名字 / 别名也不许占；
##   · 自己的同名指令重复登记 = 覆盖（幂等，方便「关掉再打开」时不用先撤）。
static func register_external(row: Dictionary, handler: Callable, owner: StringName) -> bool:
	var name := String(row.get("name", "")).strip_edges()
	if name.is_empty() or name.contains(" ") or name.contains(PREFIX):
		Log.error("指令模组: 外部指令名不合法「%s」（不能为空 / 带空格 / 带斜杠）" % name)
		return false
	if not handler.is_valid():
		Log.error("指令模组: 外部指令 /%s 没给处理函数，登记失败" % name)
		return false
	var aliases: Array[String] = []
	for alias in row.get("aliases", []):
		var text := String(alias).strip_edges()
		if not text.is_empty() and not aliases.has(text):
			aliases.append(text)
	var candidates: Array[String] = [name]
	candidates.append_array(aliases)
	## 内置优先：外部登记只能**新增**，不能拿内置的名字 / 别名
	for builtin: Dictionary in _builtin_commands():
		for candidate in candidates:
			if _row_has_name(builtin, candidate):
				Log.error("指令模组: /%s 是内置指令（或它的别名），模组 [%s] 不能占用" % [
					candidate, str(owner)])
				return false
	## 别的模组已经登记的也不许撞
	for other_name in _external:
		var other: Dictionary = _external[other_name]
		if StringName(other.get("owner", &"")) == owner:
			continue
		for candidate in candidates:
			if _row_has_name(other, candidate):
				Log.error("指令模组: /%s 已被模组 [%s] 占了，模组 [%s] 登记失败" % [
					candidate, str(other.get("owner", &"")), str(owner)])
				return false
	var usage := String(row.get("usage", "")).strip_edges()
	if usage.is_empty():
		usage = PREFIX + name
	_external[name] = {
		"name": name,
		"aliases": aliases,
		"usage": usage,
		"desc": String(row.get("desc", "")),
		"owner": owner,
		"handler": handler,
	}
	Log.info("指令模组: 模组 [%s] 登记了指令 /%s" % [str(owner), name])
	return true


## 这条元数据里的这个名字算不算「它的」：主名或任一别名
static func _row_has_name(row: Dictionary, name: String) -> bool:
	if String(row.get("name", "")) == name:
		return true
	var aliases: Variant = row.get("aliases", [])
	return aliases is Array and (aliases as Array).has(name)


## 撤销一条外部指令（按主名）：撤掉了返回 true
static func unregister_external(name: String) -> bool:
	if not _external.has(name):
		return false
	_external.erase(name)
	return true


## 撤销**某个模组**登记的全部外部指令：返回撤掉了几条
static func unregister_external_owner(owner: StringName) -> int:
	var removed: Array[String] = []
	for name in _external:
		if StringName(_external[name].get("owner", &"")) == owner:
			removed.append(str(name))
	for name in removed:
		_external.erase(name)
	if not removed.is_empty():
		Log.info("指令模组: 模组 [%s] 撤销了 %d 条指令 [%s]" % [
			str(owner), removed.size(), ", ".join(removed)])
	return removed.size()


## 这个模组有没有登记过这条指令
static func has_external(name: String) -> bool:
	return _external.has(name)


## 清空**全部**外部指令（本模组自己 `on_unload()` 时调）
static func clear_external() -> void:
	_external.clear()


## 调用一条外部指令：把「回一句话」包成 Callable 交给它，反馈口径与内置指令完全一致
static func _invoke_external(row: Dictionary, args: Array, chat: Node) -> void:
	var handler: Callable = row.get("handler", Callable())
	if not handler.is_valid():
		_reply(chat, "这条指令已经被它的模组撤掉了", true)
		return
	var reply := func(text: String, is_error := false) -> void:
		_reply(chat, text, is_error)
	handler.call(args, chat, reply)
#endregion


#region 各条指令
static func _cmd_help(args: Array, chat: Node) -> void:
	if not args.is_empty():
		var name := _canonical(String(args[0]).to_lower())
		var row := _row_of(name)
		if row.is_empty():
			_reply(chat, "没有这条指令：%s%s（/help 看全部）" % [PREFIX, args[0]], true)
			return
		_reply(chat, "%s ｜ %s" % [row["usage"], row["desc"]])
		return
	## 只列名字：说明留给 `/help <指令名>`，全堆在这里会刷屏
	var names := PackedStringArray()
	for row: Dictionary in commands():
		names.append(PREFIX + String(row["name"]))
	_reply(chat, "、".join(names))


## 清屏：把聊天框的历史与已画出来的消息行一起清掉（走聊天模组的 `clear_history()`）
##
## ★ 这里**故意不回系统消息**：屏幕变空本身就是看得见的反馈，
##   再补一行黄字等于没清干净；联机时那行还会广播给全屋，看着像别人也被清了。
##   成功只写一条本地 `Log`，失败才照旧用 `_reply()` 报错。
static func _cmd_cls(chat: Node) -> void:
	if chat == null or not chat.has_method("clear_history"):
		_reply(chat, "拿不到聊天服务，/cls 没生效", true)
		return
	var count := int(chat.clear_history())
	Log.info("指令：已清空聊天框（%d 条消息）" % count)


static func _cmd_sun(args: Array, chat: Node) -> void:
	if args.is_empty() or not String(args[0]).is_valid_int():
		_reply(chat, "用法：/sun <数量>（例：/sun 500；负数是扣）", true)
		return
	var manager := _battle_manager(chat)
	if manager == null:
		_reply(chat, "不在关卡里，/sun 没生效", true)
		return
	var value := String(args[0]).to_int()
	## 与玩家点掉一颗阳光同一入口：卡槽自己刷新数字并重判每张卡够不够钱
	manager.add_sun(value)
	_reply(chat, "阳光 %+d" % value)


static func _cmd_coin(args: Array, chat: Node) -> void:
	if args.is_empty() or not String(args[0]).is_valid_int():
		_reply(chat, "用法：/coin <数量>（例：/coin 1000；负数是扣）", true)
		return
	var profile := UserManager.get_current_profile()
	if profile == null:
		_reply(chat, "没有当前用户，/coin 没生效", true)
		return
	var value := String(args[0]).to_int()
	profile.add_coins(value)
	UserManager.save_users()
	UserManager.notify_profile_changed()
	_reply(chat, "金币 %+d（当前 %d）" % [value, profile.coins])


static func _cmd_kill(chat: Node) -> void:
	var manager := _battle_manager(chat)
	if manager == null:
		_reply(chat, "不在关卡里，/kill 没生效", true)
		return
	var killed := 0
	for zombie: Zombie in manager.get_zombies():
		if zombie == null or not is_instance_valid(zombie) or not zombie.is_alive():
			continue
		## 僵王不吃这条（Dream 的「清场」同样跳过僵王）
		if zombie.is_boss() or zombie.is_mowed():
			continue
		zombie.die(DeathMethods.DEFAULT)
		killed += 1
	_reply(chat, "已清场 %d 只（僵王不受影响）" % killed)


## 秒杀全屏：对每只僵尸发一次 999999 伤害 —— 走完整伤害管线，死亡流程 / 亡语 / 掉落与被打死一致
##
## 与 Dream 的差异：本项目没有 `DamageSystem.is_instant_kill`，所以僵王仍按自己的规则
## （只在低头窗口吃伤害、血量封 1）走，这一发不一定当场打死它。
static func _cmd_killall(chat: Node) -> void:
	var manager := _battle_manager(chat)
	if manager == null:
		_reply(chat, "不在关卡里，/killall 没生效", true)
		return
	var hit := 0
	for zombie: Zombie in manager.get_zombies():
		if zombie == null or not is_instance_valid(zombie) or not zombie.is_alive():
			continue
		zombie.take_damage(DamageKeys.create(999999, null, 0, DamageKeys.TYPE_NORMAL))
		hit += 1
	_reply(chat, "对 %d 只僵尸造成大伤害（僵王只在低头窗口吃）" % hit)


static func _cmd_spawn(args: Array, chat: Node) -> void:
	if args.is_empty():
		_reply(chat, "用法：/spawn <僵尸id> [行]（例：/spawn pvz:cone 2）", true)
		return
	var zombie_type := StringName(String(args[0]).strip_edges().to_lower())
	if ZombieRegistry.find(ModLoader.registries, zombie_type) == null:
		_reply(chat, "未知僵尸类型：%s（带命名空间，如 pvz:cone）" % args[0], true)
		return
	if args.size() >= 2 and not String(args[1]).is_valid_int():
		_reply(chat, "行号要写数字（从 1 数），如 /spawn pvz:cone 2", true)
		return
	var manager := _battle_manager(chat)
	if manager == null:
		_reply(chat, "不在关卡里，/spawn 没生效", true)
		return
	var flow := manager.get_flow()
	if flow == null or not flow.is_running():
		_reply(chat, "还没开战（选卡 / 准备阶段不能刷僵尸）", true)
		return
	var rows := manager.get_row_count()
	if rows <= 0:
		_reply(chat, "本关没有僵尸行", true)
		return
	## 不给行 = 中间那行（5 行时是第 3 行）
	var lane := int(float(rows - 1) / 2.0)
	if args.size() >= 2:
		lane = clampi(String(args[1]).to_int() - 1, 0, rows - 1)
	var spawned := manager.spawn_zombie(zombie_type, lane)
	if spawned == null:
		_reply(chat, "第 %d 行刷不出 %s（类型没登记？详见日志）" % [lane + 1, zombie_type], true)
		return
	_reply(chat, "第 %d 行刷出一只 %s" % [lane + 1, zombie_type])


static func _cmd_wave(chat: Node) -> void:
	var manager := _battle_manager(chat)
	if manager == null:
		_reply(chat, "不在关卡里，/wave 没生效", true)
		return
	var flow := manager.get_flow()
	if flow == null:
		_reply(chat, "拿不到波次管理器", true)
		return
	if not flow.is_running():
		_reply(chat, "还没开战，/wave 没生效", true)
		return
	if not flow.request_next_wave():
		_reply(chat, "这一波推不动（最后一波已发 / 正播大波预告 / 本关不出波）", true)
		return
	_reply(chat, "已请求下一波（旗帜波会先播预警）")


static func _cmd_win(chat: Node) -> void:
	var manager := _battle_manager(chat)
	if manager == null:
		_reply(chat, "不在关卡里，/win 没生效", true)
		return
	var flow := manager.get_flow()
	if flow == null or not flow.is_running():
		_reply(chat, "战斗还没开打，/win 没生效", true)
		return
	## 与「最后一波已发完 + 已清场」同一出口：战利品 / 淡出 / 颁奖照常走
	flow.all_waves_are_spawned = true
	flow.notify_battle_cleared()
	_reply(chat, "已触发通关流程（点开奖杯 / 战利品即结算）")


static func _cmd_speed(args: Array, chat: Node) -> void:
	if args.is_empty() or not String(args[0]).is_valid_float():
		_reply(chat, "用法：/speed <倍率>（%.2f - %.1f，例：/speed 2）"
			% [MIN_TIME_SCALE, MAX_TIME_SCALE], true)
		return
	var value := clampf(String(args[0]).to_float(), MIN_TIME_SCALE, MAX_TIME_SCALE)
	## Dream 走 `GlobalUtils.set_time_scale()`；本工程没有倍速系统，直接改引擎时间缩放
	Engine.time_scale = value
	_reply(chat, "全局倍速：%.2f（界面也会一起变速）" % value)


static func _cmd_mod(args: Array, chat: Node) -> void:
	if args.is_empty():
		_reply(chat, "用法：/mod <模组id> [on|off]（不给 on/off = 切换），如 /mod chat off", true)
		return
	var mod_id := String(args[0]).strip_edges().to_lower()
	if not ModLoader.get_mod_ids().has(mod_id):
		_reply(chat, "未登记的模组 id：%s" % args[0], true)
		return
	var enable := not ModLoader.is_enabled(mod_id)
	if args.size() >= 2:
		var flag := String(args[1]).to_lower()
		if ON_WORDS.has(flag):
			enable = true
		elif OFF_WORDS.has(flag):
			enable = false
		else:
			_reply(chat, "第二个参数只能是 on / off", true)
			return
	if not ModLoader.set_enabled(mod_id, enable):
		_reply(chat, "模组 [%s] 已经是%s状态（重启后仍%s）"
			% [mod_id, "开启" if enable else "关闭", "开启" if enable else "关闭"], true)
		return
	_reply(chat, "模组 [%s] 将于下次启动%s" % [mod_id, "启用" if enable else "禁用"])
#endregion


#region 工具
## 当前战斗管理器：`current_scene` 是 `battle_screen` 时才有（模组不绑具体场景脚本）
static func _battle_manager(_chat: Node = null) -> BattleManager:
	var loop := Engine.get_main_loop() as SceneTree
	if loop == null:
		return null
	var scene := loop.current_scene
	if scene == null or not is_instance_valid(scene):
		return null
	if not scene.has_method("get_battle_manager"):
		return null
	return scene.call("get_battle_manager") as BattleManager


## 是不是「联机里的客户端」（世界在房主那台机器上，客户端不执行指令）
static func _is_remote_client(chat: Node) -> bool:
	if chat == null:
		return false
	var mp := chat.multiplayer
	if mp == null or mp.multiplayer_peer == null:
		return false
	return not mp.is_server()


## 回一句话（黄色系统消息，没有名字）：走聊天模组的 `send_system()`
## [param is_error] true = 失败那一类（前缀写成「指令（失败）：」，别让人以为生效了）
static func _reply(chat: Node, text: String, is_error := false) -> void:
	var line := "指令：%s" % text
	if is_error:
		line = "指令（失败）：%s" % text
	if chat == null or not chat.has_method("send_system"):
		Log.info(line)
		return
	chat.send_system(line)
#endregion
