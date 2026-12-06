class_name DamageRangeFlags
extends RefCounted
## 原版 `DamageRangeFlags`（`ConstEnums.h`）：一次伤害能打到哪些「高度 / 状态」的僵尸。
##
## 位顺序照原版枚举（`2` 的幂次，按声明顺序左移一位），**别改数值** ——
## 植物数据表（`PlantDef.params.damage_flags`）与子弹数据表（`BulletDef.damage_flags`）
## 直接用这些常量按位或，判定在 `Zombie.effected_by_damage()`。
##
## 原版典型取值（`Plant::GetDamageRangeFlags()`）：
##   · 豌豆 / 寒冰 / 双发 = `DAMAGES_GROUND`（1）；
##   · 大嘴花 = `GROUND | DOG`（9）；
##   · 土豆地雷 = `GROUND | SUBMERGED | DOG | UNDERGROUND`（77）；
##   · 樱桃炸弹 / 火爆辣椒 / 毁灭菇 = 127（除「只打被魅惑」以外的全部）。

const GROUND := 1
const FLYING := 2
const SUBMERGED := 4
const DOG := 8
const OFF_GROUND := 16
const DYING := 32
const UNDERGROUND := 64
const ONLY_MINDCONTROLLED := 128

## 不筛的默认值：除 `ONLY_MINDCONTROLLED` 以外的全部位
##
## 数据表没写 `damage_flags` 时用它 —— 还没接的特殊僵尸（魅惑 / 蹦极 / 冰车…）
## 不会被误挡，接进来以后再把各自的位移到 `Zombie.effected_by_damage()` 里。
const ALL := 127
