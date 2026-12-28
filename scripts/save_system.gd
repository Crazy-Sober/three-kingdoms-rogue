extends RefCounted
## 存档读写：三个档位 = user:// 下三个 JSON 文件（目录在 dir，自检脚本会把它改成测试专用目录，
## 不碰真实存档）。存的是"整局进度"：拥有武将、队伍状态、道具、当前地图与位置、雾区、
## 已触发的事件、boss 是否已败。打包/拆包的规则在 main.gd（_save_game / _load_game），这里只管文件。

const SLOT_COUNT := 3
static var dir: String = "user://saves"


static func slot_path(slot: int) -> String:
	return "%s/slot_%d.json" % [dir, slot]


## 把一局状态写进第 slot 档。state 的结构由 main._save_game 决定
static func save_slot(slot: int, state: Dictionary) -> bool:
	var base := DirAccess.open("user://")
	if base == null:
		return false
	base.make_dir_recursive(dir.trim_prefix("user://"))
	var f := FileAccess.open(slot_path(slot), FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(state, "  "))
	return true


## 读第 slot 档；没有文件或文件坏了返回空字典
static func load_slot(slot: int) -> Dictionary:
	if not FileAccess.file_exists(slot_path(slot)):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(slot_path(slot)))
	return parsed if parsed is Dictionary else {}


## 只取摘要给存档界面显示：{map_id, generals, items, saved_at}；空档返回空字典。
## 摘要只报数量不报名字（武将几个、道具几个），是存档界面的口径
static func peek(slot: int) -> Dictionary:
	var st := load_slot(slot)
	if st.is_empty():
		return {}
	var item_count := 0
	var items = st.get("items", {})
	if items is Dictionary:
		for v in items.values():
			item_count += int(v)
	return {
		"map_id": st.get("map_id", ""),
		"generals": st.get("owned", []).size(),
		"items": item_count,
		"saved_at": str(st.get("saved_at", "")),
	}


## 清空第 slot 档
static func erase_slot(slot: int) -> void:
	if FileAccess.file_exists(slot_path(slot)):
		DirAccess.remove_absolute(slot_path(slot))
