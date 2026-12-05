class_name SeedPacketState
extends RefCounted
## 卡槽里的**一张卡**：卡片定义 + 这一轮的冷却计时。
##
## 单纯状态，不碰节点：卡面 / 遮罩怎么画由 `src/battle/card/seed_packet_ui.gd` 负责。
## 冷却口径照原版 `SeedPacket`：
##   · `mRefreshCounter / mRefreshTime` 为 1/100 秒，这里直接存秒；
##   · 种下时 `mRefreshing = true`，计时到 0 才算能再点；
##   · 遮罩高度比例 = 剩余冷却 / 总冷却（原版 `(mRefreshTime - mRefreshCounter) / mRefreshTime`）。

## 卡片定义（`setup()` 成功后才有）
var card: CardDef = null
## 这一轮冷却总时长（秒；0 = 没有冷却）
var cooldown_total: float = 0.0
## 剩余冷却（秒；<= 0 = 可以点）
var cooldown_left: float = 0.0


## 绑定卡片；失败返回 false
func setup(def: CardDef) -> bool:
	if def == null:
		Log.error("SeedPacketState：卡片定义为空，无法装配")
		return false
	card = def
	cooldown_total = 0.0
	cooldown_left = 0.0
	return true


## 按原版 `SetPacketType()` 给开局冷却（升级卡 35 秒 / 30 秒冷却卡 20 秒 / 其余 0）
func start_initial_cooldown() -> void:
	if card != null:
		start_cooldown(card.get_initial_cooldown())


## 开始一轮冷却；[param seconds] <= 0 视为不冷却
func start_cooldown(seconds: float) -> void:
	cooldown_total = maxf(seconds, 0.0)
	cooldown_left = cooldown_total


## 推进冷却；返回 true 表示这一帧刚好冷却完成（调用方据此播闪光 / 刷新）
func advance(delta: float) -> bool:
	if cooldown_left <= 0.0 or delta <= 0.0:
		return false
	cooldown_left = maxf(cooldown_left - delta, 0.0)
	return cooldown_left <= 0.0


## 冷却是否已经结束（可以点）
func is_ready() -> bool:
	return cooldown_left <= 0.0


## 遮罩高度比例：1 = 刚开始冷却，0 = 结束（原版把卡面顶部 68px 压暗）
func get_dark_ratio() -> float:
	if cooldown_total <= 0.0:
		return 0.0
	return clampf(cooldown_left / cooldown_total, 0.0, 1.0)


## 直接摆到「还剩 [param seconds] 秒」（存档 / 联机对时用；<= 0 直接结束）
func set_cooldown_left(seconds: float) -> void:
	if cooldown_total <= 0.0:
		cooldown_total = maxf(seconds, 0.0)
	cooldown_left = clampf(seconds, 0.0, cooldown_total)


func to_dict() -> Dictionary:
	return {
		"card": String(card.id) if card != null else "",
		"cooldown_total": cooldown_total,
		"cooldown_left": cooldown_left,
	}
