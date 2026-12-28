extends RefCounted
## 对战逻辑：只管规则和结算，不涉及任何界面。
## 规则出处见 docs/MVP设计文档.md 第 7 节（基本对战规则）和第 5 节（技能）。
##
## 对战是一个独立可调用的过程：
##   start_battle(玩家队伍状态, 敌人队伍状态) → 逐手推进 → result() 取结果
## 队伍状态每条是 {general, row, col, hp, armor, dmg_bonus, speed}。
## 战斗照单全收传入的状态：不补满、不重置、不回血、不清增益；
## 打完由 result() 交回存活我方武将的 {general, hp, armor, dmg_bonus, speed}。
## 队伍状态在战斗之间怎么延续（肉鸽继承 / 每场重置 / 战后回满）是上层的事，见 main.gd 的 run_mode。


const PLAYER := 0
const ENEMY := 1
const MAX_UNITS := 5          # 每方人口上限
const ARMOR_CAP_RATE := 0.5   # 单次受击最多抵消伤害的 50%


class Unit:
	var uid: int
	var side: int
	var def_id: String
	var name: String
	var max_hp: int
	var hp: int
	var max_armor: int
	var armor: int
	var pen: int
	var base_speed: int
	var speed: int
	var skills: Array = []
	var dmg_bonus: int = 0      # 武圣叠上去的伤害
	var row: int = -1
	var col: int = -1
	var alive: bool = true
	var acted: bool = false      # 本大回合是否已经行动
	var resting: bool = false    # 本大回合是否休整
	var rest_next: bool = false  # 下个大回合是否休整


var data                      # GameData
var rng := RandomNumberGenerator.new()
var units: Array = []         # 所有上过场的武将，阵亡的也留在里面
var grid: Array = []          # grid[方][行][列] -> Unit 或 null
var round_no: int = 0
var first_side: int = -1      # 本大回合的先手方
var turn_side: int = -1       # 现在轮到哪一方
var turn_index: int = 0       # 本大回合已经进行的手数
var over: bool = false
var winner: int = -1          # -1 表示没有胜方
var _next_uid: int = 1


func _init(game_data) -> void:
	data = game_data
	for _s in 2:
		var side_grid := []
		for _r in 3:
			side_grid.append([null, null, null])
		grid.append(side_grid)


## 开一场对战。player_team / enemy_team：[{general, row, col, hp, armor, dmg_bonus, speed}]，
## 数值按传入的算，不补满；人口上限 MAX_UNITS 由上层把关。
func start_battle(player_team: Array, enemy_team: Array) -> void:
	units.clear()
	_next_uid = 1
	round_no = 0
	over = false
	winner = -1
	for s in 2:
		for r in 3:
			for c in 3:
				grid[s][r][c] = null
	for st in player_team:
		_spawn(PLAYER, st)
	for st in enemy_team:
		_spawn(ENEMY, st)
	check_end()


## 按队伍状态条目上场：数值照单全收；名字、技能、穿甲、上限这些固有属性查武将表。
func _spawn(side: int, st: Dictionary) -> void:
	var d: Dictionary = data.generals[st["general"]]
	var u := Unit.new()
	u.uid = _next_uid
	_next_uid += 1
	u.side = side
	u.def_id = st["general"]
	u.name = d["name"]
	u.max_hp = int(d["hp"])
	u.hp = int(st["hp"])
	u.max_armor = int(d["armor"])
	u.armor = int(st["armor"])
	u.pen = int(d["pen"])
	u.base_speed = int(d["speed"])
	u.speed = int(st["speed"])
	u.dmg_bonus = int(st["dmg_bonus"])
	u.skills = d["skills"]
	u.row = int(st["row"])
	u.col = int(st["col"])
	units.append(u)
	grid[side][u.row][u.col] = u


# ---------- 查询 ----------


func alive_units(side: int) -> Array:
	var out := []
	for u in units:
		if u.alive and u.side == side:
			out.append(u)
	return out


func speed_sum(side: int) -> int:
	var total := 0
	for u in alive_units(side):
		total += u.speed
	return total


func row_units(side: int, row: int) -> Array:
	var out := []
	for c in 3:
		if grid[side][row][c] != null:
			out.append(grid[side][row][c])
	return out


func col_units(side: int, col: int) -> Array:
	var out := []
	for r in 3:
		if grid[side][r][col] != null:
			out.append(grid[side][r][col])
	return out


func frontmost(side: int, row: int) -> Unit:
	var list := row_units(side, row)
	return list[0] if list.size() > 0 else null   # 列号越小越靠前


func rearmost(side: int, row: int) -> Unit:
	var list := row_units(side, row)
	return list[list.size() - 1] if list.size() > 0 else null


func rows_with_units(side: int) -> Array:
	var out := []
	for r in 3:
		if row_units(side, r).size() > 0:
			out.append(r)
	return out


func cols_with_units(side: int) -> Array:
	var out := []
	for c in 3:
		if col_units(side, c).size() > 0:
			out.append(c)
	return out


## 队内速度最快的武将（可能并列，所以返回列表）
func fastest(side: int) -> Array:
	var best := -1
	for u in alive_units(side):
		best = max(best, u.speed)
	var out := []
	for u in alive_units(side):
		if u.speed == best:
			out.append(u)
	return out


## 站位顺序：先上排再中排再下排，同一排从前排格子往后数
func sorted_by_position(list: Array) -> Array:
	var out := list.duplicate()
	out.sort_custom(func(a, b): return a.row * 3 + a.col < b.row * 3 + b.col)
	return out


# ---------- 大回合与轮转 ----------


## 开始一个大回合：算速度和、定先手方、清行动标记、处理休整
func start_round() -> Dictionary:
	round_no += 1
	for u in units:
		if u.alive:
			u.acted = false
			u.resting = u.rest_next
			u.rest_next = false
	var a := speed_sum(PLAYER)
	var b := speed_sum(ENEMY)
	var tie := a == b
	first_side = PLAYER if a > b else ENEMY
	if tie:
		first_side = rng.randi() % 2
	turn_side = first_side
	turn_index = 0
	return {"type": "round_start", "round": round_no, "first": first_side, "speed": [a, b], "tie": tie}


## 这一侧还有没行动过的存活武将（休整的也算，他们那一手照常结算但不出手）
func can_act(side: int) -> bool:
	return pending_units(side).size() > 0


func pending_units(side: int) -> Array:
	var out := []
	for u in alive_units(side):
		if not u.acted:
			out.append(u)
	return out


## 当前这一手的情况。forced：先手方的第一手，固定由队内最快的武将出手；
## tied：队内最快并列时，可以从中选人的名单。
func turn_info() -> Dictionary:
	var forced = null
	var tied: Array = []
	if turn_index == 0:
		var f := fastest(first_side)
		if f.size() == 1:
			forced = f[0]
		else:
			tied = f
	return {"side": turn_side, "forced": forced, "tied": tied}


## 玩家现在可以点击选择出手的武将
func selectable_units(side: int = PLAYER) -> Array:
	var info := turn_info()
	var out := []
	for u in alive_units(side):
		if u.acted or u.resting:
			continue
		if info.forced != null and u != info.forced:
			continue
		if info.tied.size() > 0 and not info.tied.has(u):
			continue
		out.append(u)
	return out


## 这一手结束后轮到另一方；双方都出完就开始下一个大回合
func end_turn() -> Array:
	turn_index += 1
	if over:
		return []
	var other := 1 - turn_side
	if can_act(other):
		turn_side = other
	elif can_act(turn_side):
		pass
	else:
		return [start_round()]
	return []


# ---------- 电脑决策（文档 7.8）----------


func ai_decide(side: int = ENEMY) -> Dictionary:
	var info := turn_info()
	var unit = info.forced
	if unit == null and info.tied.size() > 0:
		unit = sorted_by_position(info.tied)[0]
	if unit == null:
		for u in sorted_by_position(pending_units(side)):
			unit = u
			break
	if unit == null:
		return {}
	var skill_id: String = unit.skills[0]   # 电脑固定用列表里第一个技能
	return {"unit": unit, "skill": skill_id, "choice": ai_choice(unit, skill_id)}


## 电脑做额外选择：行按默认换行顺序，列从最前排往后顺延，换位按站位顺序轮换
func ai_choice(unit, skill_id: String) -> Dictionary:
	var foe: int = 1 - unit.side
	match choice_kind(unit, skill_id):
		"row_mid", "row_any":
			for r in default_row_order(unit.row):
				if row_units(foe, r).size() > 0:
					return {"row": r}
		"column":
			for c in cols_with_units(foe):
				return {"col": c}
		"ally":
			var allies := sorted_by_position(alive_units(unit.side))
			var i := allies.find(unit)
			return {"ally": allies[(i - 1 + allies.size()) % allies.size()]}
	return {}


# ---------- 出手与结算 ----------


## 玩家用这个技能需不需要多点选一步：row_mid / row_any / column / ally，"" 表示不需要
func choice_kind(unit, skill_id: String) -> String:
	var skill: Dictionary = data.skills[skill_id]
	if skill["kind"] == "damage":
		var target: String = skill["target"]
		if target == "column":
			return "column"
		if row_units(1 - unit.side, unit.row).size() == 0:
			if target == "rear":
				return "row_any"
			if unit.row == 1:
				return "row_mid"
	elif skill["kind"] == "swap":
		if alive_units(unit.side).size() > 1:
			return "ally"
	return ""


## 默认换行顺序：上排→中排→下排，下排→中排→上排，中排先看上排
func default_row_order(row: int) -> Array:
	if row == 0:
		return [0, 1, 2]
	if row == 2:
		return [2, 1, 0]
	return [1, 0, 2]


func search_row(unit) -> int:
	for r in default_row_order(unit.row):
		if row_units(1 - unit.side, r).size() > 0:
			return r
	return -1


func resolve_targets(unit, skill: Dictionary, choice: Dictionary) -> Array:
	var foe: int = 1 - unit.side
	var row: int = unit.row
	if choice.has("row"):
		row = int(choice["row"])
	elif row_units(foe, row).size() == 0:
		row = search_row(unit)
	match skill["target"]:
		"default":
			return [frontmost(foe, row)] if row >= 0 else []
		"rear":
			return [rearmost(foe, row)] if row >= 0 else []
		"row":
			return row_units(foe, row)
		"column":
			var cols := cols_with_units(foe)
			var c := int(choice.get("col", cols[0]))
			if not cols.has(c):
				c = cols[0]
			return col_units(foe, c)
	return []


## 执行一次出手，返回给界面逐步播放的事件列表
func act(unit, skill_id: String, choice: Dictionary = {}) -> Array:
	unit.acted = true
	if unit.resting:
		return [{"type": "blank", "unit": unit}]
	var skill: Dictionary = data.skills[skill_id]
	var events: Array = [{"type": "action", "unit": unit, "skill": skill}]
	match skill["kind"]:
		"damage":
			for t in resolve_targets(unit, skill, choice):
				if t.alive:
					events.append_array(apply_hit(unit, t, int(skill["damage"]), bool(skill.get("ignore_armor", false))))
		"buff_damage":
			unit.dmg_bonus += int(skill["amount"])
			events.append({"type": "buff", "unit": unit, "stat": "伤害", "total": unit.dmg_bonus})
		"buff_speed":
			unit.speed += int(skill["amount"])
			events.append({"type": "buff", "unit": unit, "stat": "速度", "total": unit.speed})
		"heal_rest":
			var hp_gain: int = min(int(skill["hp"]), unit.max_hp - unit.hp)
			var armor_gain: int = min(int(skill["armor"]), unit.max_armor - unit.armor)
			unit.hp += hp_gain
			unit.armor += armor_gain
			unit.rest_next = true
			events.append({"type": "heal", "unit": unit, "hp": hp_gain, "armor": armor_gain})
		"swap":
			var ally = choice.get("ally")
			if ally != null:
				swap_units(unit, ally)
				events.append({"type": "swap", "a": unit, "b": ally})
			else:
				events.append({"type": "skip", "unit": unit})
	check_end()
	return events


## 伤害算法（文档 7.6）：穿甲先扣护甲 → 最多抵消伤害的 50% → 掉血 → 护甲再减去抵消量
func apply_hit(attacker, target, base_damage: int, ignore_armor: bool) -> Array:
	var damage: int = base_damage + attacker.dmg_bonus
	var negated := 0
	var hp_before: int = target.hp          # 挨打前的数值，界面拿它演血条变化
	var armor_before: int = target.armor
	if not ignore_armor:
		target.armor = max(0, target.armor - attacker.pen)
		negated = min(target.armor, int(floor(damage * ARMOR_CAP_RATE)))
		target.armor -= negated
	var loss: int = damage - negated
	target.hp -= loss
	var events: Array = [{"type": "hit", "attacker": attacker, "target": target, "damage": damage,
		"hp_before": hp_before, "armor_before": armor_before,
		"negated": negated, "loss": loss, "ignore_armor": ignore_armor}]
	if target.hp <= 0:
		kill(target)
		events.append({"type": "death", "unit": target})
	return events


func kill(target) -> void:
	target.alive = false
	grid[target.side][target.row][target.col] = null


func swap_units(a, b) -> void:
	grid[a.side][a.row][a.col] = b
	grid[b.side][b.row][b.col] = a
	var r: int = a.row
	var c: int = a.col
	a.row = b.row
	a.col = b.col
	b.row = r
	b.col = c


## 一方没有存活武将即结束（文档 7.7）
func check_end() -> void:
	var p := alive_units(PLAYER).size()
	var e := alive_units(ENEMY).size()
	over = p == 0 or e == 0
	winner = -1 if p == 0 and e == 0 else (ENEMY if p == 0 else PLAYER)


## 对战结果：winner（PLAYER / ENEMY / -1 平局）、rounds（打了几个大回合）、
## player_team（存活我方武将的队伍状态，阵亡的不在内；不含站位，站位是每场布阵的事）。
## 数值就是战场上的现状：这里不回血、不清增益。
func result() -> Dictionary:
	var team: Array = []
	for u in units:
		if u.side == PLAYER and u.alive:
			team.append({"general": u.def_id, "hp": u.hp, "armor": u.armor,
				"dmg_bonus": u.dmg_bonus, "speed": u.speed})
	return {"winner": winner, "rounds": round_no, "player_team": team}
