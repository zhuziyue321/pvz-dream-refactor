extends RefCounted
class_name ModDependency
## 一条模组依赖声明（对齐 Forge 的 dependency，砍到够用）
##
## 写在 `mod.json` 的 `dependencies` 数组里，字符串 / 字典两种写法都认：
##   "base_lib"                          必需，任意版本，本模组排在它之后装
##   "base_lib@>=1.2.0"                  必需，版本要满足范围
##   {"id": "ui_kit", "optional": true}  可选：在就排在它之后，不在也不报错
##   {"id": "zombies", "before": true}   排序：本模组要排在它**之前**（Forge 的 BEFORE）
##
## 版本范围（逗号分隔取交集；空 / `*` / `+` 表示不限）：
##   "1.2.3" / "=1.2.3" | ">=1.2.0" | ">1.2" | "<=2.0.0" | "<2.0" | ">=1.0,<2.0"
## 版本号逐段比：都是数字按数值（`1.10` > `1.9`），否则按字符串；缺的段当 `0`。
## **不做完整 semver**：没有 `~` / `^` / 预发布优先级，够表达「至少要哪个版本」就停。
##
## 依赖只决定**装不装、谁先装**，不建立运行期引用：装了之后互相取用仍走
## `ModLoader.get_mod()` / 注册表 / 事件总线，不要互相持引用。

## 字符串写法里 id 与版本范围的分隔符
const VERSION_SEPARATOR := "@"
## 不限制版本
const ANY_VERSION := "*"
## 版本比较运算符（顺序有意义：先匹配两字符的，否则 `<=` 会被认成 `<`）
const OPERATORS := ["<=", ">=", "<", ">", "="]

## 被依赖的模组 id
var mod_id: String = ""
## 版本范围（空 / `*` / `+` = 不限）
var version_range: String = ANY_VERSION
## 可选依赖：缺席不报错，只在存在时约束安装顺序
var optional := false
## true = 本模组要排在它**之前**（默认排在它之后）
var before := false


func _init(id_value: String = "", range_value: String = ANY_VERSION) -> void:
	mod_id = id_value
	version_range = range_value if not range_value.strip_edges().is_empty() else ANY_VERSION


#region 解析
## 解析一个依赖条目（字符串 / 字典 / 字符串数组元素）；非法返回 null 并记 warn
static func parse(spec: Variant) -> ModDependency:
	if spec is String or spec is StringName:
		return parse_text(String(spec))
	if spec is Dictionary:
		return _parse_dict(spec)
	Log.warn("ModDependency：依赖条目写法不认识（%s），跳过" % str(spec))
	return null


## 解析 `"id"` / `"id@范围"` 两种字符串写法
static func parse_text(text: String) -> ModDependency:
	var s := text.strip_edges()
	if s.is_empty():
		Log.warn("ModDependency：依赖条目是空字符串，跳过")
		return null
	var dep := ModDependency.new()
	var at := s.find(VERSION_SEPARATOR)
	if at >= 0:
		dep.mod_id = s.substr(0, at).strip_edges()
		dep.version_range = s.substr(at + 1).strip_edges()
	else:
		dep.mod_id = s
	if dep.mod_id.is_empty():
		Log.warn("ModDependency：依赖条目「%s」缺模组 id，跳过" % text)
		return null
	return dep


## 解析 `{"id": ..., "version": ..., "optional": ..., "before": ...}`
static func _parse_dict(raw: Dictionary) -> ModDependency:
	var dep := ModDependency.new()
	dep.mod_id = String(raw.get("id", "")).strip_edges()
	dep.version_range = String(raw.get("version", ANY_VERSION)).strip_edges()
	dep.optional = bool(raw.get("optional", false))
	dep.before = bool(raw.get("before", false))
	if dep.mod_id.is_empty():
		Log.warn("ModDependency：依赖条目缺 id（%s），跳过" % str(raw))
		return null
	return dep


## 读清单里的 `dependencies`（也接受只写一个字符串）；坏条目跳过，不中断安装
static func parse_list(manifest: Dictionary) -> Array[ModDependency]:
	var out: Array[ModDependency] = []
	var raw: Variant = manifest.get("dependencies", [])
	if raw == null:
		return out
	if raw is Array:
		for item: Variant in raw:
			var dep := parse(item)
			if dep != null:
				out.append(dep)
		return out
	var single := parse(raw)
	if single != null:
		out.append(single)
	return out
#endregion


#region 版本
## 版本是否满足本条依赖声明的范围
func satisfies(version: String) -> bool:
	return version_satisfies(version, version_range)


## 版本是否落在 `range_text` 内；空 / `*` / `+` 一律满足
static func version_satisfies(version: String, range_text: String) -> bool:
	var text := range_text.strip_edges()
	if text.is_empty() or text == ANY_VERSION or text == "+":
		return true
	for raw_term: String in text.split(",", false):
		var term := raw_term.strip_edges()
		if term.is_empty() or term == ANY_VERSION or term == "+":
			continue
		var op := "="
		for candidate: String in OPERATORS:
			if term.begins_with(candidate):
				op = candidate
				term = term.substr(candidate.length()).strip_edges()
				break
		if term.is_empty():
			Log.warn("ModDependency：版本范围「%s」缺版本号，按满足处理" % range_text)
			continue
		var cmp := compare_versions(version, term)
		var hit := false
		if op == ">=":
			hit = cmp >= 0
		elif op == ">":
			hit = cmp > 0
		elif op == "<=":
			hit = cmp <= 0
		elif op == "<":
			hit = cmp < 0
		else:
			hit = cmp == 0
		if not hit:
			return false
	return true


## 比版本号：逐段比，返回 -1 / 0 / 1
static func compare_versions(a: String, b: String) -> int:
	var left := _split_version(a)
	var right := _split_version(b)
	var count := maxi(left.size(), right.size())
	for i in count:
		var x: String = left[i] if i < left.size() else "0"
		var y: String = right[i] if i < right.size() else "0"
		if x.is_valid_int() and y.is_valid_int():
			var diff := x.to_int() - y.to_int()
			if diff != 0:
				return 1 if diff > 0 else -1
		elif x != y:
			return 1 if x > y else -1
	return 0


## `1.2.3-rc1` → ["1", "2", "3", "rc1"]（`+` / `-` 都当分隔符）
static func _split_version(text: String) -> PackedStringArray:
	var normalized := text.strip_edges().to_lower().replace("+", ".").replace("-", ".")
	return normalized.split(".", false)
#endregion


## 日志用写法：`ui_kit@>=1.2.0（可选）`
func to_text() -> String:
	var text := mod_id
	if version_range != ANY_VERSION:
		text += VERSION_SEPARATOR + version_range
	if optional:
		text += "（可选）"
	if before:
		text += "（先于它装）"
	return text


func _to_string() -> String:
	return to_text()
