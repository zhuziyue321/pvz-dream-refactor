extends Node
class_name GlobalUtilsClass
## 全局工具（autoload: GlobalUtils）
##
## 精简移植自 Dream 的 `src/core/autoload/global_utils.gd`：
## 只保留标题画面用到的场景切换；进关 / 结算 / 倍速等内容随对应模块移植再补。

## 当前这次切换的序号：加载完成时序号变了 = 期间又发起了别的切换，旧结果丢弃
var _switch_serial := 0
## 全屏模态覆盖层的登记表（设置面板这类常驻层自己登记；场景只问「现在有没有模态」）
##
## 为什么不让场景直接问 `SettingsPanel`：场景不该认识某个具体面板；谁盖住屏幕谁登记，
## 关掉就撤，战斗 / 主菜单只调 [method is_modal_overlay_open]。重复登记幂等。
var _modal_overlays: Dictionary = {}


#region 模态覆盖层
## 登记 / 撤销一个全屏模态覆盖层；[param source] 用稳定 id（如 `settings_panel`）
func set_modal_overlay(source: StringName, open: bool) -> void:
	if source == &"":
		Log.warn("GlobalUtils：模态登记缺少 id，忽略")
		return
	if open:
		_modal_overlays[source] = true
	else:
		_modal_overlays.erase(source)


## 现在有没有模态覆盖层开着（有 = 下层界面不该响应键鼠）
func is_modal_overlay_open() -> bool:
	return not _modal_overlays.is_empty()
#endregion


#region 原版动画小工具
## 原版 `GetFlashingColor()`（`Sexy.TodLib/TodCommon.cpp`）的**秒口径**版本：灰度呼吸，
## `灰度 = clamp(55 + 200 * |半周期 - 相位| / 半周期, 0, 255)`。
##
## [param time_seconds] 是当前时刻（秒，从闪烁开始算），[param period_seconds] 是一轮闪烁的秒数
## （教程里一律 0.75 秒）。教程里「该点的种子包」「该种草的草皮」都拿它刷灰度
## （见 `docs/模块/关卡1-1.md` §4）。
func flashing_color_at(time_seconds: float, period_seconds: float = 0.75) -> Color:
	var period := maxf(period_seconds, 0.001)
	var half := period * 0.5
	var phase := fmod(maxf(time_seconds, 0.0), period)
	var gray := roundi(clampf(55.0 + 200.0 * absf(half - phase) / half, 0.0, 255.0))
	return Color8(gray, gray, gray)


## 原版 `GetFlashingColor()` 的 tick 口径（只留给还在用 tick 的数据表；
## 业务代码一律用 [method flashing_color_at] 传秒）
func flashing_color(counter: int, flash_time: int = 75) -> Color:
	var period := maxi(flash_time, 1)
	var half := maxi(period / 2, 1)
	var gray := clampi(55 + 200 * absi(half - posmod(counter, period)) / half, 0, 255)
	return Color8(gray, gray, gray)
#endregion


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
	CoreEvents.emit(CoreEvents.CORE_SCENE_CHANGING, {"path": scene_path})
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
		_notify_scene_changed(scene_path, serial)
		return

	while true:
		var status := ResourceLoader.load_threaded_get_status(scene_path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			break
		if status != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			Log.error("GlobalUtils.change_scene：后台加载失败(%d)：%s" % [status, scene_path])
			_restore_old_scene(old_scene, old_process_mode)
			tree.change_scene_to_file.call_deferred(scene_path)
			_notify_scene_changed(scene_path, serial)
			return
		await tree.process_frame
		if serial != _switch_serial:
			return

	var packed := ResourceLoader.load_threaded_get(scene_path) as PackedScene
	if packed == null:
		Log.error("GlobalUtils.change_scene：加载结果不是 PackedScene：%s" % scene_path)
		_restore_old_scene(old_scene, old_process_mode)
		tree.change_scene_to_file.call_deferred(scene_path)
		_notify_scene_changed(scene_path, serial)
		return
	tree.change_scene_to_packed.call_deferred(packed)
	_notify_scene_changed(scene_path, serial)


## 切换完成后广播：等一帧让新场景 `_ready` 跑完，监听方拿到的就是可用场景
##
## 期间又发起别的切换（`serial` 变了）就不发 —— 与加载结果丢弃是同一个口径。
func _notify_scene_changed(scene_path: String, serial: int) -> void:
	var tree := get_tree()
	if tree == null:
		return
	await tree.process_frame
	if serial != _switch_serial:
		return
	CoreEvents.emit(CoreEvents.CORE_SCENE_CHANGED, {"path": scene_path})


## 后台加载走不通时回落：把旧场景的 process_mode 放回去，交给引擎同步切
func _restore_old_scene(old_scene: Node, old_process_mode: Node.ProcessMode) -> void:
	if old_scene != null and is_instance_valid(old_scene):
		old_scene.process_mode = old_process_mode
