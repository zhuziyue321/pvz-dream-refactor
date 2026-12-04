extends ModBase
## 调试模式模组：往设置面板挂一个「调试」页签
##
## 页签走 `SettingsPanel.register_page()`，内容由 `SettingsPage` 的 `add_*` 拼；
## 本模组目前留空（不传 builder），先把入口占好，后续调试开关直接往里加。
##
## 面板已经就绪才注册得上：模组在标题画面的安装阶段装，此时设置浮层早已建好。

## 页签 key，带模组命名空间：面板按它去重，卸载也用同一个
const PAGE_KEY := &"debug_mode:settings"


func on_load() -> void:
	if not SettingsPanel.register_page(PAGE_KEY, "调试"):
		Log.warn("[%s] 设置页「调试」注册失败" % id)


func on_unload() -> void:
	SettingsPanel.unregister_page(PAGE_KEY)
