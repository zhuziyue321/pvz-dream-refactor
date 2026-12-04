extends ModBase
## 依赖示例模组：`mod.json` 里声明 `"dependencies": ["example_mod@>=0.1.0"]`
##
## 验证两件事：
##   1. `ModLoader` 按依赖排序 —— 本目录名（`example_dependent`）排在 `example_mod` 前面，
##      但 `on_load()` 跑的时候 `example_mod` 已经装好、它登记的 `example_mod:demo_pea` 已经读得到，
##      不需要靠 `on_all_loaded()` 抢时间；
##   2. 必需依赖不满足时本模组整体不装 —— 把上面的 id 改成不存在的名字再启动，
##      日志里会写清跳过原因（`ModLoader.get_skip_reason("example_dependent")` 也读得到）。
##
## 复制这个目录改 id / name 就是一个「需要前置模组」的新模组。

const UPSTREAM_MOD := "example_mod"
const UPSTREAM_CARD := "example_mod:demo_pea"
const TABLE_CARD := &"card"


func on_load() -> void:
	Log.info("[%s] on_load：必需依赖 %s 已由加载器排在前面"
		% [id, ", ".join(PackedStringArray(dependencies))])

	var upstream := ModLoader.get_mod(UPSTREAM_MOD)
	if upstream == null:
		Log.error("[%s] 依赖「%s」没装上，说明依赖排序失效" % [id, UPSTREAM_MOD])
		return

	var table := get_registry(TABLE_CARD)
	if table == null:
		Log.error("[%s] 注册表 %s 还没人创建" % [id, TABLE_CARD])
		return
	var card: Variant = table.get_entry(UPSTREAM_CARD)
	if card == null:
		Log.error("[%s] 读不到依赖登记的 %s" % [id, UPSTREAM_CARD])
		return
	Log.info("[%s] 前置模组 %s v%s 已就绪；它的卡片 %s = %s"
		% [id, upstream.display_name, upstream.version, UPSTREAM_CARD, str(card)])


## 全部装完：这里能安全地读「还有谁在」——可选依赖是否到位就在这一步判断
func on_all_loaded() -> void:
	var missing: Array[String] = []
	for optional_id: String in optional_dependencies:
		if not ModLoader.is_loaded(optional_id):
			missing.append(optional_id)
	Log.info("[%s] on_all_loaded：%d 个可选依赖，其中 %d 个不在（%s）"
		% [id, optional_dependencies.size(), missing.size(),
			"无" if missing.is_empty() else ", ".join(PackedStringArray(missing))])
