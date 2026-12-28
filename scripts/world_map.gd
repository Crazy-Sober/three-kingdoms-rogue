extends RefCounted
## 地图逻辑：格子、玩家位置、随机雾区、事件。不涉及任何界面。
## 坐标一律 [行, 列]（Vector2i(x=行, y=列)），行 0 在上、列 0 在左。
## 事件不预设明暗：雾下的就是暗雷（不显示），露在外面的就是明雷（一直显示图标）。
## 触发即消失，与输赢、弃战无关：
##   明雷的触发边界 = 踩上去（弹出选择那一刻就消耗掉）；
##   暗雷的触发边界 = 雾散开的那一刻（直接进战斗）。
## 同一步散开的雾里有多个暗雷：随机触发一个，其余当场变成明雷。
## 界面：scripts/map_view.gd；流程：main.gd；战斗：battle.gd（地图只报事件，开战是 main 的事）。

const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]   # 下、上、右、左


var data                       # GameData，查事件引用的关卡配置
var def: Dictionary = {}       # data/maps.json 里的一条
var size := Vector2i.ZERO      # (行数, 列数)，整张矩形格子在等距视角下自然是一座菱形岛
var spawn := Vector2i.ZERO     # 出生点
var pos := Vector2i.ZERO       # 玩家现在的位置
var fog: Array = []            # fog[行][列] -> bool，true = 有雾（每局随机生成）
var rocks: Dictionary = {}     # 岩石格："行,列" -> true，不可通行
var done: Dictionary = {}      # 已触发（已消失）的事件格："行,列" -> true
var boss: Dictionary = {}      # 本层 boss：{row, col, battle}；空 = 这张图没有 boss
var boss_defeated := false     # boss 是否已被击败：击败后 boss 格出现传送阵
var rng := RandomNumberGenerator.new()   # 雾区生成用；测试前先设 rng.seed 可复现


func setup(game_data, map_id: String) -> void:
	data = game_data
	def = data.maps[map_id]
	size = Vector2i(int(def["size"]), int(def["size"]))
	spawn = Vector2i(int(def["spawn"][0]), int(def["spawn"][1]))
	pos = spawn
	done.clear()
	rocks.clear()
	for rc in def.get("rocks", []):
		rocks["%d,%d" % [int(rc[0]), int(rc[1])]] = true
	boss = {}
	boss_defeated = false
	if def.has("boss"):
		boss = {"row": int(def["boss"]["row"]), "col": int(def["boss"]["col"]), "battle": def["boss"]["battle"]}
		assert(not is_rock(int(boss["row"]), int(boss["col"])), "boss 不能压在岩石上：%s" % str(boss))
		assert(event_at(int(boss["row"]), int(boss["col"])).is_empty(), "boss 格不能和普通事件重叠：%s" % str(boss))
	fog.clear()
	for r in size.x:
		var row := []
		for c in size.y:
			row.append(false)
		fog.append(row)
	_generate_fog()
	# boss 只存在于迷雾区域：随机雾生成完，把 boss 所在格强制盖上雾
	if not boss.is_empty():
		fog[int(boss["row"])][int(boss["col"])] = true


## 随机生成几片雾区：整团随机生长，避开出生点和它四邻
func _generate_fog() -> void:
	var cfg: Dictionary = def.get("fog", {})
	for i in int(cfg.get("blobs", 3)):
		var target := rng.randi_range(int(cfg.get("min", 5)), int(cfg.get("max", 10)))
		var seed_cell := _random_far_cell()
		if seed_cell.x < 0:
			return
		fog[seed_cell.x][seed_cell.y] = true
		var cells: Array = [seed_cell]
		var tries := 0
		while cells.size() < target and tries < 300:
			tries += 1
			var from: Vector2i = cells[rng.randi() % cells.size()]
			var d: Vector2i = DIRS[rng.randi() % DIRS.size()]
			var next: Vector2i = from + d
			if not in_bounds(next.x, next.y) or fog[next.x][next.y] or _dist_spawn(next) <= 1:
				continue
			fog[next.x][next.y] = true
			cells.append(next)


func _random_far_cell() -> Vector2i:
	for attempt in 100:
		var cell := Vector2i(rng.randi() % size.x, rng.randi() % size.y)
		if _dist_spawn(cell) >= 3:
			return cell
	return Vector2i(-1, -1)


func _dist_spawn(cell: Vector2i) -> int:
	return absi(cell.x - spawn.x) + absi(cell.y - spawn.y)


# ---------- 查询 ----------


func in_bounds(r: int, c: int) -> bool:
	return r >= 0 and r < size.x and c >= 0 and c < size.y


func has_fog(r: int, c: int) -> bool:
	return fog[r][c]


func is_rock(r: int, c: int) -> bool:
	return rocks.has("%d,%d" % [r, c])


## 这一格的事件；没有事件或已经触发消失就返回空字典
func event_at(r: int, c: int) -> Dictionary:
	var key := "%d,%d" % [r, c]
	if done.has(key):
		return {}
	for ev in def.get("events", []):
		if int(ev["row"]) == r and int(ev["col"]) == c:
			return ev
	return {}


## 这一格是不是明雷：事件还留着、已经露在雾外
func is_revealed_event(r: int, c: int) -> bool:
	return not fog[r][c] and not event_at(r, c).is_empty()


# ---------- boss ----------


func has_boss() -> bool:
	return not boss.is_empty()


func boss_pos() -> Vector2i:
	return Vector2i(int(boss["row"]), int(boss["col"]))


## 守关者的样式："boss"（默认：大图标，对话称"本层 boss"）；"minion"（普通小怪尺寸，按拦路敌人称呼）
func boss_style() -> String:
	return def.get("boss", {}).get("style", "boss")


func is_boss(r: int, c: int) -> bool:
	return has_boss() and boss_pos() == Vector2i(r, c)


## boss 现在是否露脸：还没被打败、所在格的雾已经散开
func is_boss_revealed() -> bool:
	return has_boss() and not boss_defeated and not has_fog(boss_pos().x, boss_pos().y)


## 打赢 boss 战之后由上层调用：boss 消失，出口格出现传送阵
func defeat_boss() -> void:
	boss_defeated = true


## 出口传送阵所在的格子：地图定义了 exit（比如引导直道把出口放在尽头）就用它，否则出口出现在 boss 原格
func exit_pos() -> Vector2i:
	if def.has("exit"):
		return Vector2i(int(def["exit"][0]), int(def["exit"][1]))
	return boss_pos()


## 下一张地图的 id；最后一章没有 next，返回空串
func next_map() -> String:
	return def.get("next", "")


## 现在能不能朝 delta 走一步：四方向一格、不出界、目标不是岩石
func can_move(delta: Vector2i) -> bool:
	if absi(delta.x) + absi(delta.y) != 1:
		return false
	var r := pos.x + delta.x
	var c := pos.y + delta.y
	return in_bounds(r, c) and not is_rock(r, c)


# ---------- 行动 ----------


## 走一步，返回按顺序排好的报告，上层照着演：
##   {type: "moved", pos}         走到了新格子
##   {type: "boss", pos, event}   遭遇了本层 boss（雾散照亮它，或踩上它）：
##                                上层弹【战斗/撤退】，撤退不消耗任何东西，boss 原地不动
##   {type: "ambush", pos, event} 踩进雾里触发了暗雷，上层直接进战斗
##   {type: "encounter", pos, event} 踩上了明雷，上层弹选择
func move(delta: Vector2i) -> Array:
	var reports: Array = []
	if not can_move(delta):
		return reports
	pos += delta
	reports.append({"type": "moved", "pos": pos})
	# 踩上还没被打败的 boss：直接遭遇（boss 格不放普通事件，撤退后再踩上还会再弹）
	if is_boss(pos.x, pos.y) and not boss_defeated:
		reports.append({"type": "boss", "pos": pos, "event": boss})
		return reports
	# 消开玩家所在格和四邻的雾，收集这一批刚露出来的东西
	var batch: Array = []
	var cells: Array = [pos]
	for d in DIRS:
		cells.append(pos + d)
	for cell in cells:
		if not in_bounds(cell.x, cell.y) or not fog[cell.x][cell.y]:
			continue
		fog[cell.x][cell.y] = false
		if is_boss(cell.x, cell.y) and not boss_defeated:
			batch.append({"pos": cell, "event": boss, "boss": true})
		var ev := event_at(cell.x, cell.y)
		if not ev.is_empty():
			batch.append({"pos": cell, "event": ev, "boss": false})
	if batch.is_empty():
		var ev := event_at(pos.x, pos.y)   # 没踩出新雾，看脚下是不是明雷
		if not ev.is_empty():
			mark_done(pos.x, pos.y)
			reports.append({"type": "encounter", "pos": pos, "event": ev})
		return reports
	# 这一步照到了东西：boss 优先遭遇；同批的暗雷照老规则保持雾散状态，变成明雷
	var pick: Dictionary = batch[rng.randi() % batch.size()]
	for b in batch:
		if b["boss"]:
			pick = b
			break
	if pick["boss"]:
		reports.append({"type": "boss", "pos": pick["pos"], "event": pick["event"]})
	else:
		mark_done(int(pick["pos"].x), int(pick["pos"].y))
		reports.append({"type": "ambush", "pos": pick["pos"], "event": pick["event"]})
	return reports


## 事件已触发：从地图上消失
func mark_done(r: int, c: int) -> void:
	done["%d,%d" % [r, c]] = true


## 打输的惩罚：回到出生点。事件在触发时就消失了，不用再做别的
func reset_to_spawn() -> void:
	pos = spawn
