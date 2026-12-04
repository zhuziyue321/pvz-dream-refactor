extends RefCounted
class_name ModDependencySolver
## 依赖解析：把「有哪些模组、各自要什么」算成「按什么顺序装、谁装不了」
##
## 由 `ModLoader.prepare_install()` 调用一次，业务代码不用碰：纯计算，不装模组、不发事件、不碰注册表。
##
## 输入 candidates（每项一个候选模组）：
##   {"id": String, "dir": String, "version": String, "deps": Array[ModDependency]}
## 输出：
##   order       Array[String]  可安装顺序：必需依赖一定在前面；同层按目录名升序（确定性优先）
##   skipped     Dictionary     id → 跳过原因（缺依赖 / 版本不符 / 循环依赖 / 依赖被跳过）
##   dependents  Dictionary     被依赖者 id → 直接依赖它的 id 列表（安装期级联跳过用）
##
## 三条规则：
##   1. 必需依赖缺席或版本不符 → 本模组跳过；
##   2. 必需依赖被跳过 → 本模组连坐（沿依赖链传递，「半个依赖」没有意义）；
##   3. 依赖成环 → 环上的模组全部跳过（GDScript 里没有「先装一半」这回事）。
## 可选依赖只影响顺序：缺席、被跳过都不连坐。
##
## 排序用 Kahn 拓扑排序：每轮从入度为 0 的集合里取目录名最小的，所以同样的模组集合
## 永远得到同样的顺序（加载条、日志、复现问题都靠这个）。


## 解析并排序；`candidates` 里的 id 必须唯一（去重由 `ModLoader` 在扫描阶段做掉）
static func resolve(candidates: Array[Dictionary]) -> Dictionary:
	var by_id: Dictionary = {}
	var ids: Array[String] = []
	var out_edges: Dictionary = {}
	var indegree: Dictionary = {}
	var dependents: Dictionary = {}
	var skipped: Dictionary = {}
	for cand: Dictionary in candidates:
		var cid := String(cand["id"])
		by_id[cid] = cand
		ids.append(cid)
		out_edges[cid] = []
		indegree[cid] = 0
		dependents[cid] = []

	# 第一轮：判必需依赖在不在 / 版本够不够，顺带把图建起来
	for cand: Dictionary in candidates:
		var cid := String(cand["id"])
		for raw_dep: Variant in cand.get("deps", []):
			var dep: ModDependency = raw_dep
			var provider := dep.mod_id
			if provider == cid:
				_mark_skipped(skipped, cid, "依赖了自己")
				continue
			if not by_id.has(provider):
				if dep.optional:
					continue
				_mark_skipped(skipped, cid, "缺少必需依赖「%s」" % provider)
				continue
			var provider_version := String((by_id[provider] as Dictionary).get("version", ""))
			if not dep.optional and not dep.satisfies(provider_version):
				_mark_skipped(skipped, cid,
					"依赖「%s」版本不满足（需要 %s，实际 %s）"
					% [provider, dep.version_range, provider_version])
			# 排序边：默认「被依赖者 → 依赖者」，`before = true` 时反过来
			if dep.before:
				_add_edge(out_edges, indegree, cid, provider)
			else:
				_add_edge(out_edges, indegree, provider, cid)
			if not dep.optional:
				(dependents[provider] as Array).append(cid)

	# 第二轮：拓扑排序，同时把「上游被跳过」的连坐判掉
	var ready: Array[String] = []
	for cid: String in ids:
		if int(indegree[cid]) == 0:
			ready.append(cid)
	ready.sort()
	var order: Array[String] = []
	while not ready.is_empty():
		var cid: String = ready.pop_front()
		if not skipped.has(cid):
			_propagate_skip(cid, by_id[cid], skipped)
		if not skipped.has(cid):
			order.append(cid)
		for next: String in (_out_list(out_edges, cid)):
			indegree[next] = int(indegree[next]) - 1
			if int(indegree[next]) == 0:
				ready.append(next)
				ready.sort()

	# 第三轮：排不出去的都在环里（或卡在环的下游），一起跳过
	var leftover: Array[String] = []
	for cid: String in ids:
		if int(indegree[cid]) > 0:
			leftover.append(cid)
	if not leftover.is_empty():
		leftover.sort()
		var chain := ", ".join(PackedStringArray(leftover))
		for cid: String in leftover:
			_mark_skipped(skipped, cid, "循环依赖（%s 互相等待）" % chain)

	var typed_order: Array[String] = []
	typed_order.assign(order)
	return {"order": typed_order, "skipped": skipped, "dependents": dependents}


## 必需依赖已被跳过 → 本模组也跳过（只记第一条原因，别把根因盖掉）
static func _propagate_skip(cid: String, cand: Dictionary, skipped: Dictionary) -> void:
	for raw_dep: Variant in cand.get("deps", []):
		var dep: ModDependency = raw_dep
		if dep.optional or not skipped.has(dep.mod_id):
			continue
		_mark_skipped(skipped, cid,
			"依赖「%s」未能加载（%s）" % [dep.mod_id, String(skipped[dep.mod_id])])
		return


## 没被跳过才记：一个模组可能同时踩多条，留第一条（通常就是根因）
static func _mark_skipped(skipped: Dictionary, cid: String, reason: String) -> void:
	if not skipped.has(cid):
		skipped[cid] = reason


## 加一条有向边 `from_id` 先于 `to_id`；重复边不重复计入度
static func _add_edge(out_edges: Dictionary, indegree: Dictionary, from_id: String, to_id: String) -> void:
	if not out_edges.has(from_id) or not out_edges.has(to_id):
		return
	var list: Array = out_edges[from_id]
	if list.has(to_id):
		return
	list.append(to_id)
	indegree[to_id] = int(indegree[to_id]) + 1


static func _out_list(out_edges: Dictionary, cid: String) -> Array:
	return out_edges.get(cid, []) as Array
