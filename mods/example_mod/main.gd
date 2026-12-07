extends ModBase
## 示例模组：演示事件总线 + 注册表的三种用法
##
##   1. 订阅核心事件（`core.mods_loaded` / `core.scene_changing` / `core.title_screen_ready`）——
##      监听一律走 `listen()`，`ModLoader.unload_all()` 时会自动退订；
##   2. 发出自定义事件（`example_mod.hello`）并自己接收，验证总线的往返；
##   3. 往注册表登记内容（`register()`，id 自动挂本模组命名空间），
##      并在 `on_all_loaded()` 里确认注册表已冻结、内容读得回来。
##
## 复制这个目录改 id / name 就是一个新模组；入口脚本必须 `extends ModBase`。
## 日志会出现在启动日志里（资源加载完成后、模组安装阶段）。

const EVENT_HELLO := &"example_mod.hello"
## 内容表名：不带命名空间就是核心的 `pvz:card`（模组可以往核心表里加自己的内容）
const TABLE_CARD := &"card"
## 只写路径部分；`register()` 会补成 `example_mod:demo_pea`
const DEMO_CARD := "demo_pea"


## 安装时调用：注册监听、登记内容，并把想共享的状态放 `data`
func on_load() -> void:
	Log.info("[%s] on_load：正在安装 %s v%s" % [id, display_name, version])
	data["loaded_at_msec"] = Time.get_ticks_msec()

	listen(CoreEvents.CORE_MODS_LOADED, _on_all_mods_loaded)
	listen(CoreEvents.CORE_TITLE_SCREEN_READY, _on_title_screen_ready)
	listen(CoreEvents.CORE_SCENE_CHANGING, _on_scene_changing)
	## 自定义事件：先订阅再发，证明总线能收回来
	listen(EVENT_HELLO, _on_hello)
	events.emit(EVENT_HELLO, {"from": id, "message": "事件总线往返正常"})

	## 注册内容：路径自动前缀成 example_mod:demo_pea
	register(TABLE_CARD, DEMO_CARD, {"name": "示例豌豆", "cost": 100, "cooldown": 7.5})


## 全部模组装完后调用：依赖别的模组时在这里取 `ModLoader.get_mod()` / 读别人的注册表
##
## 这是**最后一个能登记的窗口**：`ModLoader` 在跑完所有 `on_all_loaded()` 之后才冻结注册表。
func on_all_loaded() -> void:
	var elapsed := float(Time.get_ticks_msec() - int(data.get("loaded_at_msec", 0)))
	Log.info("[%s] on_all_loaded：全部模组就绪（本模组安装耗时 %.1f ms）" % [id, elapsed])

	var table := get_registry(TABLE_CARD)
	if table == null:
		Log.error("[%s] 注册表 %s 不存在" % [id, TABLE_CARD])
		return
	var entry: Variant = table.get_entry(String(namespace_name) + ModId.SEPARATOR + DEMO_CARD)
	if not (entry is Dictionary):
		Log.error("[%s] 注册表里取不到 %s:%s" % [id, namespace_name, DEMO_CARD])
		return
	var card: Dictionary = entry
	Log.info("[%s] 注册表 %s 共 %d 条（还在登记窗口内，冻结=%s）；%s:%s 代价 %d"
		% [id, table.get_name_key(), table.size(), table.is_frozen(),
			namespace_name, DEMO_CARD, int(card.get("cost", 0))])


## 卸载时调用（当前只会被 `ModLoader.unload_all()` 触发）
func on_unload() -> void:
	Log.info("[%s] on_unload：清理完毕" % id)


## 注册表在发这个事件之前已冻结：从这里开始只能读，登记会被拒（并记 error）
func _on_all_mods_loaded(payload: Dictionary) -> void:
	var table := get_registry(TABLE_CARD)
	var frozen := table != null and table.is_frozen()
	Log.info("[%s] 收到 core.mods_loaded：共 %d 个模组，注册表已冻结=%s"
		% [id, int(payload.get("count", 0)), frozen])


func _on_title_screen_ready(payload: Dictionary) -> void:
	Log.info("[%s] 收到 core.title_screen_ready：预热 %d 条资源，缓存 %d 条"
		% [id, int(payload.get("resource_count", 0)), int(payload.get("cached_count", 0))])


func _on_scene_changing(payload: Dictionary) -> void:
	Log.info("[%s] 收到 core.scene_changing：%s" % [id, String(payload.get("path", ""))])


func _on_hello(payload: Dictionary) -> void:
	Log.info("[%s] 收到自定义事件 example_mod.hello：%s（来自 %s）"
		% [id, String(payload.get("message", "")), String(payload.get("from", ""))])
