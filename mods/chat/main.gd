extends ModBase
## 模组「聊天」：屏幕最下方一条半透明输入框，按聊天键打字、回车发送。
##
## 从 `../Dream/mods_builtin/chat/` 移植。原版《植物大战僵尸》没有聊天，这是同人加的，
## 所以整条链路都在这个目录里，本体只认 `ModLoader`（发现 / 安装 / 卸载）。
##
## 装了两颗节点（都挂在本 autoload 名下，所以**跨场景常驻**：主菜单 / 关卡 / 选卡都能收发）：
##   1. `ChatService`（`chat_service.gd`）—— 消息历史 + 收发 + 对端名字登记。
##      别的模组要播一条黄色系统消息就调它的 `send_system(text)`。
##   2. `ChatBox`（`chat_box.gd`）—— 屏幕最下方那一条半透明输入框 + 最近几条消息。
##
## ★ 为什么挂在 `ModLoader` 下：本工程没有 Dream 的 `Global` autoload，而 `ModLoader`
##   是模组系统唯一的常驻 Node —— 挂在它下面，`unload_all()` 时两颗节点跟着本模组
##   一起释放，不留下无主节点。节点路径是 `/root/ModLoader/ChatService`（别的模组按这个取）。
##
## ★ 快捷键：动作 `chat.open`，默认 **T**，在设置面板「快捷键」页里改（`KeyBindings` 统一管）。
##   关掉模组 = 两颗节点一起释放、屏幕上一行不剩；动作本身留在 `KeyBindings` 里
##   （`KeyBindings` 没有撤销接口，留着也不会有监听方，重启后随模组一起消失）。
##
## 关联：chat_service.gd ｜ chat_box.gd ｜ `docs/模块/聊天与指令.md`

## 同目录脚本（模组脚本不写 `class_name`，一律 preload 引用）
const ChatServiceScript := preload("chat_service.gd")
const ChatBoxScript := preload("chat_box.gd")

## 两颗节点挂在 `ModLoader` 下的名字（`ChatService` 也是**别的模组取它的路径**：
## `ModLoader.get_node_or_null("ChatService")`，改名要同步改指令模组与文档）
const SERVICE_NODE_NAME := "ChatService"
const BOX_NODE_NAME := "ChatBox"
## 打字键的动作名与默认键（物理键位 T）
const OPEN_ACTION := &"chat.open"
const OPEN_KEY := KEY_T
## 设置面板「快捷键」页里那一行的显示名
const OPEN_ACTION_NAME := "聊天"

var _service: Node = null
var _box: Node = null


func on_load() -> void:
	_ensure_service()
	_ensure_box()
	_register_shortcut()
	set_settings_builder(_build_settings)
	Log.info("[%s] 聊天就绪（打开键 %s；服务节点 %s/%s）"
		% [id, KeyBindings.action_text(OPEN_ACTION), ModLoader.name, SERVICE_NODE_NAME])


func on_unload() -> void:
	if is_instance_valid(_box):
		_box.queue_free()
	_box = null
	if is_instance_valid(_service):
		_service.queue_free()
	_service = null


## 模组详情里的「设置」一段：怎么用 + 当前这个键是什么
func _build_settings(page: SettingsPage) -> void:
	page.add_hint("按「聊天键」（默认 T）展开屏幕最下方那条半透明输入框，打字后回车发送、Esc 取消；"
		+ "最近几条消息显示在输入框上方，一段时间没有新消息自动隐藏。")
	page.add_hint("消息前面是发信人的名字：`<名字> 内容`；系统消息没有名字，整行黄色。")
	page.add_hint("当前聊天键：%s（在「快捷键」页改，动作名「聊天」）。"
		% KeyBindings.action_text(OPEN_ACTION))
	page.add_hint("别的模组要播系统消息："
		+ "`ModLoader.get_node_or_null(\"ChatService\").send_system(\"文本\")`。")


#region 安装
func _ensure_service() -> void:
	if is_instance_valid(_service):
		return
	var existing: Node = ModLoader.get_node_or_null(SERVICE_NODE_NAME)
	if existing != null:
		_service = existing
		return
	_service = ChatServiceScript.new()
	_service.name = SERVICE_NODE_NAME
	ModLoader.add_child(_service)


func _ensure_box() -> void:
	if is_instance_valid(_box):
		return
	var existing: Node = ModLoader.get_node_or_null(BOX_NODE_NAME)
	if existing != null:
		_box = existing
		return
	_box = ChatBoxScript.new()
	_box.name = BOX_NODE_NAME
	_box.setup(_service)
	ModLoader.add_child(_box)


## 把打字键登记进 `KeyBindings`（不写死键：玩家在设置面板里改，本模组只认动作名）
##
## 重复注册（例如热重载）只会告警、不会覆盖已改过的键位。
func _register_shortcut() -> void:
	if not KeyBindings.has_action(OPEN_ACTION):
		KeyBindings.register_action(OPEN_ACTION, OPEN_ACTION_NAME, OPEN_KEY)
#endregion
