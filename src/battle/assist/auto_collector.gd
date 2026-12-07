class_name AutoCollector
extends Node
## 设置页「收集」组的自动收集（阳光 / 钱币）—— **完全外挂**在战斗侧的一份实现。
##
## 本体（`Sun` / `CoinBase`）不认识这个设置，也不再保存自动收集倒计时：
## 本节点每帧扫 `DropItem.GROUP`，按实例记「落地后还差多久」，到点走
## `DropItem.request_collect()` —— 与点击 / 滑动同一条收集路径，飞行、入账、音效都不另写。
##
## 口径（与原版手感一致）：
##   · 阳光：只对「落地」且会淡出的那档计时（教程那颗 `linger <= 0` = 等玩家自己点，不计时），
##     落地 0.35 秒后自己飞向卡槽；
##   · 钱币：只对停在草坪上（`CoinBase.State.IDLE`）的那档计时，落地 0.3 秒后自己飞向钱袋；
##   · 开关关掉就丢掉全部倒计时，再打开从「第一次看见它落地」重新算（与原实现一致）。
##
## 由 `BattleScreen._create_assists()` 建一次，挂在战斗场景下。

## 阳光落地后多久自己飞走
const SUN_DELAY := 0.35
## 钱币落地后多久自己飞走
const COIN_DELAY := 0.3

## 实例 id → 还剩多少秒（阳光 / 钱币各一份）
var _sun_left: Dictionary = {}
var _coin_left: Dictionary = {}


func _process(delta: float) -> void:
	var sun_on := GameplaySettings.is_auto_collect_sun()
	var coin_on := GameplaySettings.is_auto_collect_coin()
	if sun_on:
		_step_suns(delta)
	elif not _sun_left.is_empty():
		_sun_left.clear()
	if coin_on:
		_step_coins(delta)
	elif not _coin_left.is_empty():
		_coin_left.clear()


## 阳光：落地 + 会淡出 + 没被点走，才开始倒计时
func _step_suns(delta: float) -> void:
	for node in get_tree().get_nodes_in_group(DropItem.GROUP):
		var sun := node as Sun
		if sun == null:
			continue
		var key := sun.get_instance_id()
		if sun.is_picked() or sun.get_state() != Sun.State.LANDED or not sun.will_fade():
			_sun_left.erase(key)
			continue
		var left := float(_sun_left.get(key, SUN_DELAY)) - delta
		if left <= 0.0:
			_sun_left.erase(key)
			sun.request_collect()
		else:
			_sun_left[key] = left
	_prune(_sun_left)


## 钱币：停在草坪上才计时（扇开 / 下落那两档本来就自己进收集）
func _step_coins(delta: float) -> void:
	for node in get_tree().get_nodes_in_group(DropItem.GROUP):
		var coin := node as CoinBase
		if coin == null:
			continue
		var key := coin.get_instance_id()
		if coin.get_state() != CoinBase.State.IDLE:
			_coin_left.erase(key)
			continue
		var left := float(_coin_left.get(key, COIN_DELAY)) - delta
		if left <= 0.0:
			_coin_left.erase(key)
			coin.request_collect()
		else:
			_coin_left[key] = left
	_prune(_coin_left)


## 已经释放的掉落物把倒计时条目一起清掉（场上掉落物个位数，每帧扫一遍没负担）
func _prune(timers: Dictionary) -> void:
	for id: int in timers.keys():
		if not is_instance_id_valid(id):
			timers.erase(id)
