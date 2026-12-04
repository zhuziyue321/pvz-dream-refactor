extends ModBase
## 示例模组：演示事件总线的两种用法
##
##   1. 订阅核心事件（`core.mods_loaded` / `core.scene_changing` / `core.title_screen_ready`）——
##      监听一律走 `listen()`，`ModLoader.unload_all()` 时会自动退订；
##   2. 发出自定义事件（`example_mod.hello`）并自己接收，验证总线的往返。
##
## 复制这个目录改 id / name 就是一个新模组；入口脚本必须 `extends ModBase`。
## 日志会出现在启动日志里（资源加载完成后、模组安装阶段）。

const EVENT_HELLO := &"example_mod.hello"


## 安装时调用：注册监听，并把想共享的状态放 `data`
func on_load() -> void:
	Log.info("[%s] on_load：正在安装 %s v%s" % [id, display_name, version])
	data["loaded_at_msec"] = Time.get_ticks_msec()

	listen(&"core.mods_loaded", _on_all_mods_loaded)
	listen(&"core.title_screen_ready", _on_title_screen_ready)
	listen(&"core.scene_changing", _on_scene_changing)
	## 自定义事件：先订阅再发，证明总线能收回来
	listen(EVENT_HELLO, _on_hello)
	events.emit(EVENT_HELLO, {"from": id, "message": "事件总线往返正常"})


## 全部模组装完后调用：依赖别的模组时在这里取 `ModLoader.get_mod()`
func on_all_loaded() -> void:
	var elapsed := float(Time.get_ticks_msec() - int(data.get("loaded_at_msec", 0)))
	Log.info("[%s] on_all_loaded：全部模组就绪（本模组安装耗时 %.1f ms）" % [id, elapsed])


## 卸载时调用（当前只会被 `ModLoader.unload_all()` 触发）
func on_unload() -> void:
	Log.info("[%s] on_unload：清理完毕" % id)


func _on_all_mods_loaded(payload: Dictionary) -> void:
	Log.info("[%s] 收到 core.mods_loaded：共 %d 个模组" % [id, int(payload.get("count", 0))])


func _on_title_screen_ready(payload: Dictionary) -> void:
	Log.info("[%s] 收到 core.title_screen_ready：预热 %d 条资源，缓存 %d 条"
		% [id, int(payload.get("resource_count", 0)), int(payload.get("cached_count", 0))])


func _on_scene_changing(payload: Dictionary) -> void:
	Log.info("[%s] 收到 core.scene_changing：%s" % [id, String(payload.get("path", ""))])


func _on_hello(payload: Dictionary) -> void:
	Log.info("[%s] 收到自定义事件 example_mod.hello：%s（来自 %s）"
		% [id, String(payload.get("message", "")), String(payload.get("from", ""))])
