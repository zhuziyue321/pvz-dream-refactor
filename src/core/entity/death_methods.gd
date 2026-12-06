class_name DeathMethods
extends RefCounted
## `death_method` 注册表：实体死亡时「怎么死」的 id → [DeathMethod]。
##
## 登记时机与植物 / 僵尸 / 子弹一致：`CoreBattleContent.register_all()`，早于任何模组 `on_load()`。
## 取用：
##   zombie.die(DeathMethods.ASH)                       ## 烧成炭黑
##   zombie.die(DeathMethods.DEVOUR)                    ## 被大嘴花吞掉，整只立刻不见
##   var method := DeathMethods.find(ModLoader.registries, &"pvz:default")
##
## 六个核心方法：默认 / 灰烬 / 吞噬 / 爆胎 / 砸击 / 碾压。前三个与碾压有完整演出，
## 爆胎 / 砸击先把 id 与词汇定下来（`Entity` 的钩子退回默认收场），等载具 / 巨人接上再补。
##
## 实体侧只认钩子名（见 `DeathMethod`）：`die()` 只负责挑方法，具体动画由各实体的
## `_play_*_death()` 决定，植物 / 僵尸 / 子弹互不复制。

## 注册表名
const TABLE := &"death_method"

#region 核心死亡方法 id
## 默认：各实体自己的收场（僵尸倒地 → 淡出；植物 / 子弹立即消失）
const DEFAULT := &"pvz:default"
## 灰烬：烧成炭黑（原版 `ApplyBurn()` / `Charred`）
const ASH := &"pvz:ash"
## 吞噬：被大嘴花一口吞掉（原版 `DieWithLoot()` 的整只消失）
const DEVOUR := &"pvz:devour"
## 爆胎：载具（冰车）轮胎爆掉（原版 `Zamboni` 的轮胎分支，演出未接）
const BURST := &"pvz:burst"
## 砸击：被重物砸扁（原版 `DoSquashDamage()` / 巨人锤子，演出未接）
const SMASH := &"pvz:smash"
## 碾压：被小推车碾过（原版 `MowDown()` / `LawnMoweredZombie` 的翻滚）
const CRUSH := &"pvz:crush"
#endregion


#region 登记
## 把内置死亡方法登记进 `death_method` 表；返回成功条数
##
## 表里存的是 [DeathMethod] 句柄，不是字典：`hook` 指向实体上的收场方法。
static func register_into(registries: ModRegistries) -> int:
	if registries == null:
		Log.error("DeathMethods：注册表集合不可用，死亡方法登记被跳过")
		return 0
	var registered := 0
	for method: DeathMethod in build_methods():
		if not method.is_valid():
			Log.error("DeathMethods：死亡方法数据不完整，登记被跳过（%s）" % String(method.id))
			continue
		if registries.register(TABLE, method.id, method):
			registered += 1
	return registered


## 内置六种死亡方法（登记顺序 = 这里列的顺序）
static func build_methods() -> Array[DeathMethod]:
	return [
		DeathMethod.new(DEFAULT, "默认", &"_play_default_death"),
		DeathMethod.new(ASH, "灰烬", &"_play_ash_death"),
		DeathMethod.new(DEVOUR, "吞噬", &"_play_devour_death"),
		DeathMethod.new(BURST, "爆胎", &"_play_burst_death"),
		DeathMethod.new(SMASH, "砸击", &"_play_smash_death"),
		DeathMethod.new(CRUSH, "碾压", &"_play_crush_death"),
	]
#endregion


#region 取用
## 按 id 取死亡方法；表没建 / 没这条 / id 非法都返回 null（查询是正常路径，不记 error）
static func find(registries: ModRegistries, method_id: Variant) -> DeathMethod:
	if registries == null:
		return null
	var table := registries.get_registry(TABLE)
	if table == null:
		return null
	return table.get_entry(method_id) as DeathMethod


## 已登记的死亡方法 id（登记顺序；表不存在返回空数组）
static func get_ids(registries: ModRegistries) -> Array[StringName]:
	var ids: Array[StringName] = []
	if registries == null:
		return ids
	var table := registries.get_registry(TABLE)
	if table == null:
		Log.warn("DeathMethods：`%s` 表还不存在（核心内容没登记？）" % String(TABLE))
		return ids
	ids.assign(table.get_ids())
	return ids
#endregion
