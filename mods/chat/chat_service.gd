extends Node
## 聊天模组的服务层：消息历史 + 单机 / 联机收发 + 对端名字登记
##
## 从 `../Dream/mods_builtin/chat/chat_service.gd` 移植。单独一颗节点挂在 `ModLoader` 下，
## 而不是塞进聊天框里：
##   · 消息要能在**任何场景**里收（主菜单 / 关卡 / 选卡界面）；
##   · 别的模组要用 `send_system()` 播系统消息 —— 界面可以随场景变，这一颗不行。
## 节点名固定（`ChatService`）、挂在 autoload `ModLoader` 下，两端路径都是
## `/root/ModLoader/ChatService`，RPC 才认得对方。
##
## 消息格式（`history` 里每一条都是一个字典）：
##   `{name: String, text: String, system: bool, peer_id: int}`
##   · 玩家消息：`name` 是发信人的名字，界面上渲染成 `<名字> 内容`
##   · 系统消息：`system = true`、`name` 为空，界面上是**黄色**的一整行
##
## 联机只看引擎的 `MultiplayerAPI`（`multiplayer.multiplayer_peer`）：设上了就自动联机，
## 没设 = 消息只落在自己屏幕上。本文件不认识任何联机模组。
##
## 对外接口：
##   `send_system(text)`  —— 黄色系统消息，**没有名字**
##   `peer_name(peer_id)` —— 某个 peer 报上来的名字（没报过就是空串）
##   `clear_history()`    —— 清掉本机消息历史，界面跟着一起清（指令模组的 `/cls`）
##   `register_interceptor(handler)` —— 回车要发出去的消息先过拦截器，
##                          返回 true = 被吃掉（不进聊天、不上行、不广播），指令模组用它执行 `/sun`
##
## 报名时机：客户端连上主机那一刻自动上行一次（`_on_connected_to_server`），
## 主机收到后 `peer_name_known` 一响；掉线 / 换房时把对应名字擦掉。
##
## 关联：main.gd ｜ chat_box.gd ｜ `docs/模块/聊天与指令.md`

## 主机在 Godot 高层多人 API 里的 peer id 恒为 1
const SERVER_PEER_ID := 1
## 没有用户名时的兜底显示名
const DEFAULT_NAME := "玩家"
## 单条消息的长度上限（防御手滑与超长刷屏）
const MAX_TEXT_LENGTH := 200
## 历史最多留多少条（界面只显示最近几条，这里只是别无限长）
const MAX_HISTORY := 100

## 多了一条消息（界面据此追加一行）
signal message_added(entry: Dictionary)
## 本机消息历史被清空（界面据此按空历史重画，把已显示的行一起抹掉）
signal history_cleared()
## 主机收到了某个客户端的名字（**只在主机侧发**）
signal peer_name_known(peer_id: int, peer_name: String)

## 消息历史（最近的在后）
var history: Array[Dictionary] = []
## 主机记下的对端名字：{peer_id = 名字}
var peer_names: Dictionary = {}
## 消息拦截器（指令类模组登记；签名 `func(text: String) -> bool`，true = 这条已被吃掉）
var _interceptors: Array[Callable] = []


func _ready() -> void:
	var mp := multiplayer
	if mp == null:
		return
	if not mp.connected_to_server.is_connected(_on_connected_to_server):
		mp.connected_to_server.connect(_on_connected_to_server)
	if not mp.peer_connected.is_connected(_on_peer_connected):
		mp.peer_connected.connect(_on_peer_connected)
	if not mp.peer_disconnected.is_connected(_on_peer_disconnected):
		mp.peer_disconnected.connect(_on_peer_disconnected)
	if not mp.server_disconnected.is_connected(_on_server_disconnected):
		mp.server_disconnected.connect(_on_server_disconnected)


#region 查询
## 本机显示名：就是当前登录用户的名字（没有账号时用兜底名）
func local_name() -> String:
	var player_name := UserManager.get_current_user_name().strip_edges()
	if player_name.is_empty():
		return DEFAULT_NAME
	return player_name


## 现在能不能把消息发给**别人**
##
## · 没设 peer（单机）= 不能
## · 主机：房里得真的有人（自己一个人开房 = 消息只给自己看）
## · 客户端：得已经连上主机（还在「连接中」时发的那些只落在本地）
func is_online() -> bool:
	var mp := multiplayer
	if mp == null or mp.multiplayer_peer == null:
		return false
	if mp.is_server():
		return not mp.get_peers().is_empty()
	return mp.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


## 某个 peer 报上来的名字（主机问自己 = 本地名，没报过 = 空串）
func peer_name(peer_id: int) -> String:
	if peer_id == SERVER_PEER_ID and multiplayer != null and multiplayer.is_server():
		return local_name()
	return str(peer_names.get(peer_id, ""))


## 一条消息渲染成界面上的那行字：玩家消息带 `<名字>`，系统消息只有正文
static func format_entry(entry: Dictionary) -> String:
	var text := str(entry.get("text", ""))
	if bool(entry.get("system", false)):
		return text
	var sender := str(entry.get("name", ""))
	if sender.is_empty():
		return text
	return "<%s> %s" % [sender, text]
#endregion


#region 消息拦截（指令类模组用）
## 登记一个拦截器（签名 `func(text: String) -> bool`）：玩家回车要发出去的那条消息先过它，
## 返回 true = 这条**不再是聊天**（不进历史、不上行、不广播），由拦截器自己处理。
##
## 指令模组（`mods/command/`）就挂在它上面：`/sun 500` 这类以斜杠开头的消息被吃掉执行。
## 普通聊天不会被影响（拦截器自己判前缀）。
func register_interceptor(handler: Callable) -> void:
	if not handler.is_valid() or _interceptors.has(handler):
		return
	_interceptors.append(handler)


## 撤掉一个拦截器（模组卸载时调）
func unregister_interceptor(handler: Callable) -> void:
	_interceptors.erase(handler)


## 把一条消息交给拦截器：任意一个返回 true 就算吃掉（后面的不再看）
func _try_interceptors(clean: String) -> bool:
	if _interceptors.is_empty():
		return false
	for handler in _interceptors:
		if not handler.is_valid():
			continue
		if bool(handler.call(clean)):
			return true
	return false
#endregion


#region 发送
## 发一条**玩家消息**（界面回车走这里）：单机就地显示；联机上行给主机再广播回来
##
## 先过一遍拦截器：那条被吃掉时不进聊天（指令模组的 `/xxx` 走这里）。
func submit(text: String) -> void:
	var clean := _sanitize(text)
	if clean.is_empty():
		return
	if _try_interceptors(clean):
		return
	var sender := _sanitize_name(local_name())
	if not is_online():
		_append_named(sender, clean, _local_peer_id())
		return
	if multiplayer.is_server():
		_append_named(sender, clean, SERVER_PEER_ID)
		_rpc_chat.rpc(sender, clean)
		return
	## 客户端**不本地回显**：等主机转发回来那一条（顺序与全屋一致，也不会重复）
	_rpc_chat.rpc_id(SERVER_PEER_ID, sender, clean)


## 发一条**系统消息**（黄色、没有名字）
##
## 主机：本地显示 + 广播给全屋；客户端：上行给主机，由主机显示并广播回来
## （系统消息以主机为准，客户端不自己抢着播）。
func send_system(text: String) -> void:
	var clean := _sanitize(text)
	if clean.is_empty():
		return
	if not is_online():
		_append_system(clean)
		return
	if multiplayer.is_server():
		_append_system(clean)
		_rpc_system.rpc(clean)
		return
	_rpc_system.rpc_id(SERVER_PEER_ID, clean)
#endregion


#region 清空
## 清掉**本机**消息历史，返回清掉几条；聊天框接 `history_cleared` 把已画的行也抹掉
##
## ★ 为什么只清本机、不走 RPC：清屏是纯界面动作，各端的聊天框是各自的窗口，
##   不该由一台机器替别人清掉记录（指令模组的 `/cls` 因此也允许客户端清自己那块屏）。
##   只动历史与界面，不动 `peer_names` / 连接状态。
func clear_history() -> int:
	var count := history.size()
	history.clear()
	history_cleared.emit()
	return count
#endregion


#region RPC
## 客户端 ⇒ 主机 ⇒ 全屋：一条玩家消息
@rpc("any_peer", "reliable")
func _rpc_chat(sender_name: String, text: String) -> void:
	var clean := _sanitize(text)
	if clean.is_empty():
		return
	var sender := _sanitize_name(sender_name)
	var peer_id := multiplayer.get_remote_sender_id()
	if multiplayer.is_server():
		_append_named(sender, clean, peer_id)
		## 主机转发给**所有人**（含发起者：它自己那条回显就靠这一下）
		_rpc_chat.rpc(sender, clean)
		return
	_append_named(sender, clean, peer_id)


## 客户端 ⇒ 主机 ⇒ 全屋：一条系统消息
@rpc("any_peer", "reliable")
func _rpc_system(text: String) -> void:
	var clean := _sanitize(text)
	if clean.is_empty():
		return
	if multiplayer.is_server():
		_append_system(clean)
		_rpc_system.rpc(clean)
		return
	_append_system(clean)


## 客户端连上主机：把自己的名字报上去
@rpc("any_peer", "reliable")
func _rpc_register_name(peer_name_text: String) -> void:
	if not multiplayer.is_server():
		return
	var peer_id := multiplayer.get_remote_sender_id()
	if peer_id <= 0:
		return
	var clean := _sanitize_name(peer_name_text)
	## 同一个名字不重复报（重连 / 重复上行都只播一次）
	if str(peer_names.get(peer_id, "")) == clean:
		return
	peer_names[peer_id] = clean
	peer_name_known.emit(peer_id, clean)
#endregion


#region 内部
func _on_connected_to_server() -> void:
	_rpc_register_name.rpc_id(SERVER_PEER_ID, local_name())


## 有人连上来：这个 id 上**残留的旧名字**先作废（等他自己重新报一次）
##
## 为什么会有残留：主机关房 / 重开房间时 peer id 会被重新分配，不清的话
## 新来的人会顶着上一轮某个人的名字被播「加入了游戏」。
func _on_peer_connected(peer_id: int) -> void:
	if multiplayer.is_server():
		peer_names.erase(peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	peer_names.erase(peer_id)


func _on_server_disconnected() -> void:
	## 主机没了：记过的名字一律作废（下次连的是另一间房）
	peer_names.clear()


func _append_named(sender_name: String, text: String, peer_id: int) -> void:
	_append({"name": sender_name, "text": text, "system": false, "peer_id": peer_id})


func _append_system(text: String) -> void:
	_append({"name": "", "text": text, "system": true, "peer_id": 0})


func _append(entry: Dictionary) -> void:
	history.append(entry)
	while history.size() > MAX_HISTORY:
		history.pop_front()
	message_added.emit(entry)


func _local_peer_id() -> int:
	if multiplayer == null or multiplayer.multiplayer_peer == null:
		return 0
	return multiplayer.get_unique_id()


## 去掉换行 / 首尾空白，并夹到长度上限（打字时贴进来一整段也不会把界面撑爆）
static func _sanitize(text: String) -> String:
	var clean := text.replace("\n", " ").replace("\r", " ")
	clean = clean.strip_edges()
	if clean.length() > MAX_TEXT_LENGTH:
		clean = clean.substr(0, MAX_TEXT_LENGTH)
	return clean


## 名字同样要清洗（它会被渲染进 `<...>` 里）
static func _sanitize_name(raw: String) -> String:
	var clean := raw.replace("\n", " ").replace("\r", " ").strip_edges()
	if clean.length() > 24:
		clean = clean.substr(0, 24)
	if clean.is_empty():
		return DEFAULT_NAME
	return clean
#endregion
