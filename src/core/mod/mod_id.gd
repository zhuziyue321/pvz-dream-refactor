extends RefCounted
class_name ModId
## 带命名空间的全局唯一标识符（对齐 Minecraft / Forge 的 `ResourceLocation`）
##
## 形状固定 `命名空间:路径`：
##   pvz:sunflower           核心内容（命名空间 = 本体）
##   example_mod:demo_pea    模组内容（命名空间 = 模组 id）
##
## 为什么不用裸字符串：注册表是全局的，两个模组都叫 `sunflower` 时会互相覆盖；
## 命名空间把「谁注册的」编进 id，撞名于是变成一条可读的错误，而不是静默替换。
##
## 规则（与 Minecraft 一致，抄原版数据不用换算）：
##   · 命名空间：`a-z` `0-9` `_` `-` `.`，1~64 字符
##   · 路径：同上再加 `/`，1~128 字符
##   · **必须小写**：大写不自动转小写，直接判非法（免得同一份内容出现两种写法）
##
## 用法：
##   ModId.parse("sunflower")                    ## → pvz:sunflower（省略命名空间补核心）
##   ModId.parse("example_mod:demo_pea")         ## → example_mod:demo_pea
##   ModId.of("example_mod", "demo_pea")         ## 显式两段
##   ModId.resolve(x)                            ## 接受 ModId / String / StringName
##
## 查表直接用完整字符串即可（注册表内部就是先 `resolve()` 再比 `key()`）；
## 只有要拆命名空间、拼路径时才需要构造对象。

## 核心内容的命名空间：本体注册的卡片 / 植物 / 僵尸 / 关卡都挂这里
const CORE_NAMESPACE := "pvz"
## 省略命名空间时补的值
const DEFAULT_NAMESPACE := CORE_NAMESPACE
const SEPARATOR := ":"
const MAX_NAMESPACE_LENGTH := 64
const MAX_PATH_LENGTH := 128
## 命名空间允许的字符
const NAMESPACE_CHARS := "abcdefghijklmnopqrstuvwxyz0123456789_.-"
## 路径允许的字符（多一个 `/` 分段）
const PATH_CHARS := "abcdefghijklmnopqrstuvwxyz0123456789_.-/"

## 惰性编译的校验器（RegEx 构造有开销，别每次校验都 new）
static var _namespace_pattern: RegEx = null
static var _path_pattern: RegEx = null

## 命名空间（注册方：`pvz` 或模组 id）
##
## 字段名不叫 `namespace`：`namespace` 是 GDScript 保留字，写上去直接 Parse Error。
var namespace_name: String = CORE_NAMESPACE
## 路径（注册方内部的名字）
var path: String = ""

## 缓存 `命名空间:路径`，查表 / 比较走它，避免反复拼接
var _key: StringName = &""


func _init(namespace_value: String = CORE_NAMESPACE, path_value: String = "") -> void:
	namespace_name = namespace_value
	path = path_value
	_key = StringName(namespace_name + SEPARATOR + path)


#region 构造
## 显式两段构造；任一段非法返回 `null` 并记 warn（调用方照旧判空）
static func of(namespace_value: String, path_value: String) -> ModId:
	var ns := String(namespace_value)
	var p := String(path_value)
	if not is_valid_namespace(ns):
		_log_warn("命名空间非法「%s」：只允许 1~%d 位 %s" % [ns, MAX_NAMESPACE_LENGTH, NAMESPACE_CHARS])
		return null
	if not is_valid_path(p):
		_log_warn("路径非法「%s」：只允许 1~%d 位 %s" % [p, MAX_PATH_LENGTH, PATH_CHARS])
		return null
	return ModId.new(ns, p)


## 解析字符串：带 `:` 就按原样拆，不带就把 `default_namespace` 补上
static func parse(text: Variant, default_namespace: String = DEFAULT_NAMESPACE) -> ModId:
	var s := String(text).strip_edges()
	if s.is_empty():
		_log_warn("标识符为空")
		return null
	if s.contains(SEPARATOR):
		var parts := s.split(SEPARATOR, true, 1)
		return of(parts[0], parts[1])
	return of(default_namespace, s)


## 把「ModId / 字符串」统一成 ModId；`null` 与非法值都返回 `null`
static func resolve(value: Variant, default_namespace: String = DEFAULT_NAMESPACE) -> ModId:
	if value is ModId:
		return value
	return parse(value, default_namespace)
#endregion


#region 校验
## 字符串形式的标识符是否合法（必须带命名空间那一段）
static func is_valid_text(text: Variant) -> bool:
	var s := String(text)
	if not s.contains(SEPARATOR):
		return false
	var parts := s.split(SEPARATOR, true, 1)
	return is_valid_namespace(parts[0]) and is_valid_path(parts[1])


static func is_valid_namespace(text: Variant) -> bool:
	return _get_namespace_pattern().search(String(text)) != null


static func is_valid_path(text: Variant) -> bool:
	return _get_path_pattern().search(String(text)) != null


## 把任意字符串净化成合法命名空间：小写、非法字符换 `_`、超长截断
##
## 只给「用模组 id 派生命名空间」这类场合兜底用；业务代码别拿它当万能转换。
static func sanitize_namespace(text: String) -> String:
	var out := ""
	for i in text.length():
		var ch := text[i].to_lower()
		out += ch if NAMESPACE_CHARS.contains(ch) else "_"
	return out.substr(0, MAX_NAMESPACE_LENGTH)
#endregion


#region 实例
## 完整 id（`命名空间:路径`），也是注册表内部的 key
func key() -> StringName:
	return _key


func to_text() -> String:
	return String(_key)


## 只换命名空间，路径不变
func with_namespace(namespace_value: String) -> ModId:
	return ModId.of(namespace_value, path)


func equals(other: Variant) -> bool:
	return other is ModId and (other as ModId)._key == _key


func _to_string() -> String:
	return String(_key)
#endregion


#region 内部
static func _get_namespace_pattern() -> RegEx:
	if _namespace_pattern == null:
		_namespace_pattern = RegEx.new()
		_namespace_pattern.compile("^[a-z0-9_.-]{1,%d}$" % MAX_NAMESPACE_LENGTH)
	return _namespace_pattern


static func _get_path_pattern() -> RegEx:
	if _path_pattern == null:
		_path_pattern = RegEx.new()
		_path_pattern.compile("^[a-z0-9_./-]{1,%d}$" % MAX_PATH_LENGTH)
	return _path_pattern


## 本类可能被 autoload 初始化早期调用，`Log` 未必就绪 → 取不到就走 push_warning
static func _log_warn(msg: String) -> void:
	var loop := Engine.get_main_loop() as SceneTree
	if loop != null and loop.root != null and loop.root.has_node_or_null(^"Log") != null:
		Log.warn("ModId：" + msg)
	else:
		push_warning("ModId：" + msg)
#endregion
