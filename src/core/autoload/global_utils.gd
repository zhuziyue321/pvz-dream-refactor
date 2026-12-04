extends Node
class_name GlobalUtilsClass
## 全局工具（autoload: GlobalUtils）
##
## 精简移植自 Dream 的 `src/core/autoload/global_utils.gd`：
## 只保留标题画面用到的场景切换；进关 / 结算 / 倍速等内容随对应模块移植再补。

## 当前这次切换的序号：加载完成时序号变了 = 期间又发起了别的切换，旧结果丢弃
var _switch_serial := 0


## 切换主场景（全项目统一走这里，不要直接 `get_tree().change_scene_to_file`）
##
## 为什么要「后台加载 + 帧末切换」两步：
##   1. 后台加载：首次进某个场景要 `load()` 上百毫秒，同步读会把切换那一帧冻住；
##      交给加载线程期间旧场景照常显示。资源已在缓存时这一步几乎零开销。
##   2. 帧末切换：在输入 / 处理回调里同步换场景树，会让输入组的旧快照继续遍历已出树节点；
##      `call_deferred` 避开这类问题。
##
## 加载期间旧场景置 DISABLED，避免旧关卡逻辑在等待的几帧里继续推进。
## 调用方仍是 fire-and-forget（不要 await 本方法）。
func change_scene(scene_path: String) -> void:
	if scene_path.is_empty():
		Log.error("GlobalUtils.change_scene：场景路径为空，忽略本次切换")
		return
	ModLoader.events.emit(&"core.scene_changing", {"path": scene_path})
	_switch_serial += 1
	_change_scene_async(scene_path, _switch_serial)


## 后台加载目标场景，加载完成后帧末切换；[param serial] 与 `_switch_serial` 不符时放弃
func _change_scene_async(scene_path: String, serial: int) -> void:
	var tree := get_tree()
	if tree == null:
		return
	var old_scene: Node = tree.current_scene
	var old_process_mode: Node.ProcessMode = Node.PROCESS_MODE_INHERIT
	if old_scene != null and is_instance_valid(old_scene) and old_scene.is_inside_tree():
		old_process_mode = old_scene.process_mode
		old_scene.process_mode = Node.PROCESS_MODE_DISABLED

	var err := ResourceLoader.load_threaded_request(scene_path, "PackedScene")
	if err != OK:
		Log.warn("GlobalUtils.change_scene：后台加载请求失败(%d)，回落到同步切换：%s"
			% [err, scene_path])
		_restore_old_scene(old_scene, old_process_mode)
		tree.change_scene_to_file.call_deferred(scene_path)
		return

	while true:
		var status := ResourceLoader.load_threaded_get_status(scene_path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			break
		if status != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			Log.error("GlobalUtils.change_scene：后台加载失败(%d)：%s" % [status, scene_path])
			_restore_old_scene(old_scene, old_process_mode)
			tree.change_scene_to_file.call_deferred(scene_path)
			return
		await tree.process_frame
		if serial != _switch_serial:
			return

	var packed := ResourceLoader.load_threaded_get(scene_path) as PackedScene
	if packed == null:
		Log.error("GlobalUtils.change_scene：加载结果不是 PackedScene：%s" % scene_path)
		_restore_old_scene(old_scene, old_process_mode)
		tree.change_scene_to_file.call_deferred(scene_path)
		return
	tree.change_scene_to_packed.call_deferred(packed)


## 后台加载走不通时回落：把旧场景的 process_mode 放回去，交给引擎同步切
func _restore_old_scene(old_scene: Node, old_process_mode: Node.ProcessMode) -> void:
	if old_scene != null and is_instance_valid(old_scene):
		old_scene.process_mode = old_process_mode
