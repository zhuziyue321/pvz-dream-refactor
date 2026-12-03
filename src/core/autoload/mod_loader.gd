extends Node
class_name ModLoaderClass
## 模组加载器（autoload: ModLoader）
##
## 目标架构：**类 Minecraft Forge**（事件总线 / 注册表 / 生命周期钩子），设计待定，
## 见 `docs/架构.md` §4。当前只提供标题画面加载条需要的「安装队列」三件套，
## 让加载流程先跑通；真正的发现 / 依赖排序 / 事件分发后续再补。

## 已安装模组：id → bool（运行期关掉的模组留 false，不能按 size 算个数）
var installed_mods: Dictionary = {}


## 排队待装模组，返回本次待装个数（当前无模组，恒为 0）
func prepare_install() -> int:
	return 0


## 装一个模组（加载条一帧调一次）；返回是否已全部装完
func install_step() -> bool:
	return true
