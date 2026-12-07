extends RefCounted
## 指令模组的**联动接口**：别的模组往指令表里加 / 撤自己的指令（唯一入口）
##
## 从 `../Dream/mods_builtin/command/command_api.gd` 移植。指令表全是 `static func`
## （`command_table.gd`），别的模组要按「装了指令模组才有这块功能」的条件登记 ——
## 于是把「登记 / 幂等 / 撤销」收成一个小对象：调用方只写几行，不用认识表结构，
## 也不会漏掉撤销（漏了这条指令会一直留在表里）。
##
## ★ 拿它的方式（本工程没有 Dream 的 `ModManager.get_mod_api()`）：
##   `var mod = ModLoader.get_mod("command")`
##   `var api = mod.get_mod_api() if mod != null else null`
##   没装 / 没启用 = `null`（这块机制不启用，不算错）。
##
## ★ 加载顺序：模组清单的 `dependencies` 写 `"command"` 就能保证它先装好；
##   不想写依赖的话，在 `on_load()` 里接 `CoreEvents.MOD_LOADED`（payload 的 `id == "command"`）
##   再登记一次 —— 谁先装好都能接上。
##
## [codeblock]
## ## 在别的模组的 on_load() 里
## func on_load() -> void:
##     _link_commands()
##     listen(CoreEvents.MOD_LOADED, _on_mod_loaded)
##
## func _on_mod_loaded(payload: Dictionary) -> void:
##     if String(payload.get("id", "")) == "command":
##         _link_commands()            ## 指令模组刚装好
##
## func _link_commands() -> void:
##     var mod = ModLoader.get_mod("command")
##     if mod == null:
##         return                      ## 指令模组没装 ⇒ 这块机制不启用
##     var api = mod.get_mod_api()
##     if api == null:
##         return
##     _handle = api.for_owner("my_mod")
##     _handle.command("room")
##         .aliases(["房间"])
##         .usage("/room [host|join|leave]")
##         .desc("管理联机房间")
##         .handle(_on_room_command)
##         .register()
##
## ## 处理函数签名：func(args: Array, chat: Node, reply: Callable) -> void
## ## reply 签名：func(text: String, is_error := false) -> void（黄色系统消息，前缀「指令：」自动加）
## func _on_room_command(args: Array, _chat: Node, reply: Callable) -> void:
##     reply.call("收到：%s" % str(args))
## [codeblock]
##
## ★ 撤销的三种时机（都不用手动管命令表）：
##   · 登记它的模组自己被卸载 ⇒ 它 `on_unload()` 里 `unregister_owner()`；
##   · 指令模组自己被卸载 ⇒ 它 `on_unload()` 里整表清空（重新打开时各模组重登记）；
##   · 只想撤一条 ⇒ `unregister("名字")`。
##
## ⚠️ 处理函数里**别再回存 `api` / `handle` 当永久引用**：指令模组被关掉再打开会交出**新对象**，
##   `reply` 是调用那一刻现造的，只有它保证有效。
##
## 关联：command_table.gd ｜ main.gd ｜ `docs/模块/聊天与指令.md`

const CommandTable := preload("command_table.gd")

## 本句柄替谁登记（`for_owner()` 绑定的那个模组 id）：登记 / 撤销都带上它，关模组时才能整批撤
var _owner: StringName = &""


## 绑一个 owner，返回**新句柄**（登记 / 撤销都自动带上它）：句柄自己存着，别丢
##
## 用 `get_script().new()` 而不是 `CommandApi.new()`：模组脚本可能从 `user://` 下加载，
## 那里的 `class_name` 不注册成全局类；本文件又不能在 `res://` 之外被同一份代码按名字 `new()`。
func for_owner(owner_id: StringName):
	var api = get_script().new()
	api._owner = owner_id
	return api


## 开始登记一条指令（链式）：`.usage()` / `.desc()` / `.aliases()` / `.handle()` → `.register()`
func command(name: String) -> CommandSpec:
	return CommandSpec.new(self, _owner, name)


## 直接按字典登记（不想用链式时）：`row` 的字段同 `CommandTable.commands()` 的元数据
func register(row: Dictionary, handler: Callable) -> bool:
	return CommandTable.register_external(row, handler, _owner)


## 撤销一条指令（按主名）：撤掉了返回 true
func unregister(name: String) -> bool:
	return CommandTable.unregister_external(name)


## 撤销**本 owner** 登记的全部指令（登记它的模组卸载时调）：返回撤掉了几条
func unregister_owner() -> int:
	return CommandTable.unregister_external_owner(_owner)


## 这条指令现在在不在表里（登记成没成 / 有没有被别人撤掉）
func has_command(name: String) -> bool:
	return CommandTable.has_external(name)


## 一条指令的登记单（链式用；**`register()` 之前什么都没发生**）
##
## 必填：`handle()`（处理函数）。`usage()` 不给就按 `/主名` 生成，`desc()` 不给就是空。
class CommandSpec:
	## 交出去的 `CommandApi`（`register()` 时把这条交给它）
	var _api = null
	var _owner: StringName = &""
	## 还没 register 的元数据（`handler` 也暂放在这里，登记时取出来单独交）
	var _row: Dictionary = {}

	func _init(api, owner: StringName, name: String) -> void:
		_api = api
		_owner = owner
		_row = {"name": name, "aliases": [], "usage": "", "desc": ""}

	## 用法示例（`/help` 与模组详情列表里显示的就是它）
	func usage(text: String) -> CommandSpec:
		_row["usage"] = text
		return self

	## 一句话说明
	func desc(text: String) -> CommandSpec:
		_row["desc"] = text
		return self

	## 别名（**不带斜杠**）：`["room", "房"]` ⇒ `/room`、`/房` 都认
	func aliases(names: Array) -> CommandSpec:
		_row["aliases"] = names
		return self

	## 处理函数：`func(args: Array, chat: Node, reply: Callable) -> void`
	func handle(handler: Callable) -> CommandSpec:
		_row["handler"] = handler
		return self

	## 真正交给指令表：重名 / 占内置名字会被拒绝（返回 false，原因已进日志）
	func register() -> bool:
		var handler: Callable = _row.get("handler", Callable())
		var row := _row.duplicate()
		row.erase("handler")
		return bool(_api.register(row, handler))
