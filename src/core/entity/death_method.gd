class_name DeathMethod
extends RefCounted
## 一种死亡方法（`death_method` 注册表里的值）：实体死亡时「演哪一套」。
##
## 不持有任何状态：注册表里一行就是一个无状态句柄，实体 `die(method_id)` 时才解析、执行。
## 执行方式是调实体上的收场钩子（[member hook]）：`Entity` 为六种核心方法各留了一个
## `_play_*_death()`，默认实现都汇到 `_play_default_death()`，子类按需覆盖其中一个即可：
##
##   Entity._play_default_death()   植物 / 子弹立刻消失；僵尸覆写成倒地动画
##   Entity._play_ash_death()       僵尸覆写成炭黑尸体
##   Entity._play_devour_death()    被一口吞掉，整只立刻不见
##   Entity._play_burst_death()     载具爆胎（演出未接，先退回默认）
##   Entity._play_smash_death()     被砸扁（演出未接，先退回默认）
##   Entity._play_crush_death()     僵尸覆写成推车翻滚
##
## 想加一套实体没有的演法：继承本类覆写 `apply()`（可直接播粒子 / 建节点 / 调 `_dispose()`），
## 再 `ModBase.register(&"death_method", "zap", 实例)`；不需要改 `Entity`。
##
## 为什么是「注册表 + 钩子」而不是 `die()` 里写 `match`：模组要能加自己的死法，
## 而 `Entity` 不认识任何具体玩法（见 `docs/模块/实体.md` §3.2）。

## 带命名空间的 id（`pvz:ash` / `example_mod:zap`）
var id: StringName = &""
## 界面 / 日志显示名（如 `灰烬`）
var display_name: String = ""
## 实体上的收场钩子名（如 `_play_ash_death`）；`apply()` 只认这一个方法
var hook: StringName = &""


func _init(method_id: StringName = &"", name_text: String = "",
		hook_name: StringName = &"") -> void:
	id = method_id
	display_name = name_text
	hook = hook_name


## 登记前自检：id / 显示名 / 钩子都得有
func is_valid() -> bool:
	return id != &"" and not display_name.is_empty() and hook != &""


## 执行这套死法；返回 false = 没接上（实体没有对应钩子），由 `Entity` 兜底默认收场
func apply(target: Node) -> bool:
	if target == null or hook == &"":
		return false
	if not target.has_method(hook):
		return false
	target.call(hook)
	return true
