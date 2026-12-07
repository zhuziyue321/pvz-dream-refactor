class_name BattleEventWaitAction
extends BattleTimelineEvent
## 等玩家做一个动作：捡卡 / 种植物 / 收阳光 / 攒够阳光 / 拿铲子 / 铲植物 / 铲光草坪 /
## 等第一只僵尸出现。
##
## 教程的「等玩家做什么」全写在这里，宿主只需要答得上当前的计数与阳光余额
## （`battle_screen.get_tutorial_progress()`），事件不认识卡槽 / 草坪 / 阳光层，
## 换关卡换宿主也能用。判定走轮询（0.25 秒一拍，与原版 100 tick 的粒度同量级），
## 比逐个节点连信号稳：玩家手快「拿卡 → 种下」连着点完时也不会漏掉。

enum Kind { TAKE_CARD, PLANT, COLLECT_SUN, SUN_ENOUGH, TAKE_SHOVEL, DIG_PLANT, DIG_ALL,
	ZOMBIE_APPEAR }

## 等哪一种动作
var kind: Kind = Kind.PLANT
## TAKE_CARD / PLANT / COLLECT_SUN / TAKE_SHOVEL / DIG_PLANT：要几个
var count: int = 1
## TAKE_CARD / PLANT 限定植物 id；空 = 任意
var plant_id: StringName = &""
## SUN_ENOUGH：阳光要攒到多少
var sun_value: int = 100
## 大于 0 时最多等这么久（超时放行，见 `wait_plant_timeout()`）
var timeout: float = 0.0
## 限时等待的结果：时限内做到 = true（`wait_plant_timeout()` 读它）
var is_done: bool = false

var _baseline: int = 0


func run(host: Node) -> void:
	if host == null or not host.has_method("get_tutorial_progress"):
		return
	var progress := _read(host)
	_baseline = int(progress.get("count", 0))
	## 阳光够不够看当前余额，不看增量；其余三种看「比这一步开始时多了几个」
	await wait_until(host, func() -> bool: return _satisfied(host), timeout)
	## 玩家退关时宿主在这里已经被释放，`wait_until` 会直接返回：
	## 这一下不能再把它塞进带 `Node` 类名的形参（会抛 previously freed），判定交给 `_satisfied` 里的判空
	is_done = _satisfied(host)


## 读宿主的计数 / 余额；宿主已释放时当空表（协程醒来时它可能已经没了）
##
## [param host] 故意**不标 `Node`**：已释放的实例进不了类型检查，只会在主循环里抛错（同基类 `_is_host_alive`）。
func _read(host) -> Dictionary:
	if not is_instance_valid(host):
		return {}
	var raw: Variant = host.get_tutorial_progress(int(kind), plant_id)
	return raw if raw is Dictionary else {}


func _satisfied(host) -> bool:
	if not is_instance_valid(host):
		return false
	var progress := _read(host)
	if kind == Kind.SUN_ENOUGH:
		return int(progress.get("value", 0)) >= sun_value
	## 拿铲子 / 铲光草坪 / 第一只僵尸是「已经做到」的绝对条件，不看增量：
	## 玩家在提示条刚出来那 0.25 秒里就把三株全铲了，基线会直接落在完成态，增量判据就永远不成立
	if kind == Kind.TAKE_SHOVEL or kind == Kind.DIG_ALL or kind == Kind.ZOMBIE_APPEAR:
		return int(progress.get("count", 0)) >= 1
	return int(progress.get("count", 0)) - _baseline >= maxi(count, 1)
