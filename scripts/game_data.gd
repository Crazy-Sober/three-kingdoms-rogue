extends RefCounted
## 读取 data 目录里的三张表，供对战逻辑和界面查询。
## 改武将、技能、敌方阵容只需要改 data 下的 JSON，不用改代码。

var generals: Dictionary = {}     # id -> 武将数据
var general_order: Array = []     # 武将的排列顺序
var skills: Dictionary = {}       # id -> 技能数据
var battles: Dictionary = {}      # id -> 关卡数据
var battle_order: Array = []      # 关卡的先后顺序，和 battles.json 里的排列一致
var maps: Dictionary = {}         # id -> 地图数据
var map_order: Array = []         # 地图的先后顺序，和 maps.json 里的排列一致


func _init() -> void:
	for g in _read("res://data/generals.json"):
		generals[g["id"]] = g
		general_order.append(g["id"])
	for s in _read("res://data/skills.json"):
		skills[s["id"]] = s
	for b in _read("res://data/battles.json"):
		battles[b["id"]] = b
		battle_order.append(b["id"])
	for m in _read("res://data/maps.json"):
		maps[m["id"]] = m
		map_order.append(m["id"])


func _read(path: String) -> Array:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert(parsed is Array, "数据文件格式有误：" + path)
	return parsed


## 九宫格编号转成（行，列）。行 0/1/2 = 上/中/下排，列 0/1/2 = 前/中/后列。
## keypad：小键盘编号，1 在左下、9 在右上；reading：阅读顺序，1 在左上、9 在右下。
@warning_ignore("integer_division")
func cell_to_rowcol(cell: int, numbering: String) -> Vector2i:
	var col := (cell - 1) % 3
	if numbering == "reading":
		return Vector2i((cell - 1) / 3, col)
	return Vector2i(2 - (cell - 1) / 3, col)


## 一个武将的初始队伍状态：满血满甲、没有加成。
## 队伍状态条目 = {general, hp, armor, dmg_bonus, speed}；加 row / col 就是战斗（battle.gd）的入参。
func fresh_state(general_id: String) -> Dictionary:
	var g: Dictionary = generals[general_id]
	return {"general": general_id, "hp": int(g["hp"]), "armor": int(g["armor"]),
		"dmg_bonus": 0, "speed": int(g["speed"])}


## 关卡配置转成敌人队伍状态：全员满状态，站到配置的格子上
func enemy_team(battle_id: String) -> Array:
	var def: Dictionary = battles[battle_id]
	var out: Array = []
	for e in def["enemy"]:
		var rc := cell_to_rowcol(int(e["cell"]), def.get("numbering", "keypad"))
		var st := fresh_state(e["general"])
		st["row"] = rc.x
		st["col"] = rc.y
		out.append(st)
	return out
