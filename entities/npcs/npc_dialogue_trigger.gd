## NPC 对话交互触发器
## 继承自 PuzzleTrigger，只需在检查器中配置 npc_id 与 JSON 文件路径，靠近按 E 键即可呼出对话面板。
class_name NPCDialogueTrigger
extends PuzzleTrigger

@export_group("NPC 对话数据配置")
## 对应 JSON 文件 "npcs" 字典下的角色唯一 ID（如 "uncle_bo"、"wandering_red_fox"）
@export var npc_id: String = "uncle_bo"

## 对话配置 JSON 资源路径
@export_file("*.json") var dialogue_json_path: String = "res://data/dialogues/market_npcs.json"


func _ready() -> void:
	minigame_id = "dialogue"
	super._ready()


func interact(interactor: Node2D = null) -> void:
	extra_context["npc_id"] = npc_id.strip_edges()
	extra_context["dialogue_json_path"] = dialogue_json_path.strip_edges()
	super.interact(interactor)
