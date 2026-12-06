class_name SunPickButton
extends Button
## 阳光的点击 / 悬停判定（原版 `Coin::MouseHitTest()`），挂在 `sun.tscn` 的 `Button` 上。
##
## 为什么不用控件自己的矩形：`Button` 是 `Sun` 的子节点，会跟着 `Sun.scale` 缩放
## （向日葵刚冒出的阳光是 0.4 倍 → 只剩 36x36；大阳光 2 倍 → 180x180），
## 而原版判定框是 60x60 外扩 15，跟 `mScale` 无关。所以命中交给基类
## `DropItem.hit_test()`（`Sun` 在 `_ready()` 里 `fit_hit_box(60x60, 15, 最小 90)`），
## 这里只把「控件局部点」按控件自己的变换还原成画布全局点。
##
## 返回 false 时 Godot 会把鼠标事件继续往下找（卡槽卡片 / 草坪）：
##   · 点在卡槽条上 → 由卡槽栏吃下（原版 `mSeedBank->MouseHitTest()` 排在 Coin 之前）；
##   · 手里拿着植物卡 / 铲子 → 落到 `HandSystem._unhandled_input`，这一下是种 / 铲（原版同序）。
## 于是「拿着卡点阳光」不会再把卡憋在手上。

var _sun: Sun = null


func _ready() -> void:
	_sun = get_parent() as Sun
	if _sun == null:
		Log.warn("阳光点击框：父节点不是 Sun，这颗阳光将无法拾取")


func _has_point(point: Vector2) -> bool:
	if _sun == null or not is_instance_valid(_sun):
		return false
	return _sun.accepts_click(get_global_transform() * point)
