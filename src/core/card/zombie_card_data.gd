class_name ZombieCardData
extends RefCounted
## 我是僵尸（I, Zombie）的僵尸卡静态表：僵尸 id → 阳光价 / 卡面缩放落点。
##
## 数据来源：
##   · 阳光价 —— 原版 `Plant::GetSeedCost()` 的 `SEED_ZOMBIE_*` 分支；
##   · 卡面缩放 / 落点 —— 原版 `DrawSeedPacket()` 的 `switch (aSeedType)`（僵尸卡用
##     `MakeCachedZombieFrame()` 的 idle 首帧，再按这张表缩放进 50x70 的卡面）。
##
## 只有我是僵尸里真正会进卡槽的僵尸才登记；伴舞（舞王召唤）/ 跳跳 / 冰车这些没有卡。
## 卡 id 与僵尸 id 同源（`pvz:normal`），与植物卡在同一张 `card` 注册表里但 id 不冲突。

## 僵尸卡：`id: [阳光价, 卡面缩放, 卡面落点]`
const CARDS: Dictionary = {
	&"pvz:normal": [50, 0.35, Vector2(-3.0, -7.0)],
	&"pvz:cone": [75, 0.35, Vector2(-3.0, -7.0)],
	&"pvz:bucket": [125, 0.35, Vector2(-3.0, -7.0)],
	&"pvz:screen_door": [100, 0.35, Vector2(-3.0, -10.0)],
	&"pvz:pole_vaulter": [75, 0.35, Vector2(-24.25, -12.0)],
	&"pvz:football": [175, 0.33, Vector2(-7.0, -9.0)],
	&"pvz:dancer": [350, 0.35, Vector2(-3.0, -7.0)],
	&"pvz:imp": [50, 0.40, Vector2(-12.0, -17.0)],
	&"pvz:balloon": [150, 0.35, Vector2(-3.0, -5.0)],
	&"pvz:digger": [125, 0.35, Vector2(-3.0, -10.0)],
	&"pvz:ladder": [150, 0.35, Vector2(-3.0, -10.0)],
	&"pvz:bungee": [125, 0.30, Vector2(1.0, -1.0)],
	&"pvz:gargantuar": [300, 0.23, Vector2(4.0, 3.0)],
}


## 从 `zombie` 表派生僵尸卡；返回成功条数
##
## 必须在 `ZombieRegistry.register_into()` 之后调用（依赖僵尸已登记）。
static func register_into(registries: ModRegistries) -> int:
	if registries == null:
		Log.error("ZombieCardData：注册表集合不可用，僵尸卡登记被跳过")
		return 0
	var registered := 0
	for zombie_id: StringName in CARDS:
		var def := ZombieRegistry.find(registries, zombie_id)
		if def == null:
			Log.error("ZombieCardData：僵尸 %s 没登记，对应僵尸卡被跳过" % String(zombie_id))
			continue
		var row: Array = CARDS[zombie_id]
		var card := CardDef.from_zombie_def(
			def, int(row[0]), float(row[1]), row[2] as Vector2)
		if not card.is_valid():
			Log.error("ZombieCardData：僵尸卡数据不完整（%s），登记被跳过" % String(zombie_id))
			continue
		if registries.register(CardRegistry.TABLE, card.id, card):
			registered += 1
	return registered
