extends SceneTree
## 关卡平衡参考：让一个"会挑伤害最高的技能、但不会布阵"的电脑玩家，用随机阵容去打每一关，统计胜率。
## 它比真人笨（不懂留人、不懂布阵），所以胜率只能当粗略参考：全胜说明太简单，全败说明可能打不过。
## 运行：Godot --headless --path <工程目录> -s tests/balance.gd
## 只跑其中几关：设环境变量 ONLY=关卡id,关卡id

const GameData = preload("res://scripts/game_data.gd")
const Battle = preload("res://scripts/battle.gd")

const GAMES := 120      # 每种上阵人数跑多少局
const ROUND_CAP := 60   # 超过这么多回合算没打完

## 指定阵容：[关卡id, [武将id, ...]]，站位随机，用来检查"预想的解法"能不能过
const INTENDED := []

## 还没写进 battles.json、想先比较一下的候选阵型：[名字, [{general, cell}, ...]]
const VARIANTS := []


func _init() -> void:
	var data = GameData.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261225
	print("每格 %d 局；电脑玩家只会挑伤害最高的技能，不会布阵" % GAMES)
	var only := OS.get_environment("ONLY").split(",", false)
	for id in data.battle_order:
		if only.is_empty() or only.has(id):
			_report(data, rng, id, data.battles[id]["name"])
	for v in VARIANTS:
		data.battles["variant"] = {"id": "variant", "enemy": v[1], "numbering": "keypad"}
		_report(data, rng, "variant", v[0])
	for entry in INTENDED:
		var wins := 0
		var rounds := 0
		for g in GAMES:
			var r: Dictionary = _play(data, entry[0], _random_lineup(data, rng, entry[1].size(), entry[1]), rng)
			wins += 1 if r.win else 0
			rounds += r.rounds
		print("指定阵容 %s 上阵 %s：胜 %d/%d，平均 %.1f 回合" % [entry[0], str(entry[1]), wins, GAMES, float(rounds) / GAMES])
	quit(0)


## 上阵 1～5 人各打一批，打印一张胜率表
func _report(data, rng, battle_id: String, title: String) -> void:
	var def: Dictionary = data.battles[battle_id]
	var names: Array = []
	for e in def["enemy"]:
		names.append("%s@%d" % [data.generals[e["general"]]["name"], e["cell"]])
	print("关卡 %s《%s》：%s" % [battle_id, title, "、".join(names)])
	for n in [1, 2, 3, 4, 5]:
		var wins := 0
		var unfinished := 0
		var rounds := 0
		for g in GAMES:
			var r: Dictionary = _play(data, battle_id, _random_lineup(data, rng, n, []), rng)
			if r.rounds >= ROUND_CAP:
				unfinished += 1
			elif r.win:
				wins += 1
				rounds += r.rounds
		print("  上阵 %d 人：胜 %3d/%d，没打完 %d，获胜局平均 %.1f 回合" % [n, wins, GAMES, unfinished, float(rounds) / max(1, wins)])


func _play(data, battle_id: String, lineup: Array, rng) -> Dictionary:
	var b = Battle.new(data)
	b.rng.seed = rng.randi()
	var team: Array = []
	for p in lineup:
		var st: Dictionary = data.fresh_state(p["general"])
		st["row"] = p["row"]
		st["col"] = p["col"]
		team.append(st)
	b.start_battle(team, data.enemy_team(battle_id))
	b.start_round()
	var guard := 0
	while not b.over and b.round_no <= ROUND_CAP and guard < 4000:
		var d: Dictionary = _greedy(b) if b.turn_side == Battle.PLAYER else b.ai_decide()
		if d.is_empty():
			break
		b.act(d.unit, d.skill, d.choice)
		b.end_turn()
		guard += 1
	if b.over and b.round_no <= ROUND_CAP:
		return {"win": b.winner == Battle.PLAYER, "rounds": b.round_no}
	return {"win": false, "rounds": ROUND_CAP}


## 每一手在所有"武将 × 技能 × 目标"里挑总掉血最多的；没有伤害技能可用时退回固定规则
func _greedy(b) -> Dictionary:
	var info: Dictionary = b.turn_info()
	var best: Dictionary = {}
	var best_score := -1
	for u in b.pending_units(Battle.PLAYER):
		if u.resting:
			continue
		if info.forced != null and u != info.forced:
			continue
		if info.tied.size() > 0 and not info.tied.has(u):
			continue
		for skill_id in u.skills:
			for choice in _choices(b, u, skill_id):
				var score := _score(b, u, skill_id, choice)
				if score > best_score:
					best_score = score
					best = {"unit": u, "skill": skill_id, "choice": choice}
	return best if not best.is_empty() else b.ai_decide(Battle.PLAYER)


func _choices(b, u, skill_id: String) -> Array:
	var foe: int = 1 - u.side
	var out: Array = []
	match b.choice_kind(u, skill_id):
		"":
			out.append({})
		"row_mid":
			for r in [0, 2]:
				if b.row_units(foe, r).size() > 0:
					out.append({"row": r})
		"row_any":
			for r in b.rows_with_units(foe):
				out.append({"row": r})
		"column":
			for c in b.cols_with_units(foe):
				out.append({"col": c})
	return out   # 换位技能不评分，交给固定规则


## 这一手的总掉血量；能击杀的额外加分
func _score(b, u, skill_id: String, choice: Dictionary) -> int:
	var skill: Dictionary = b.data.skills[skill_id]
	if skill["kind"] != "damage":
		return 0
	var damage: int = int(skill["damage"]) + u.dmg_bonus
	var total := 0
	for t in b.resolve_targets(u, skill, choice):
		var loss := damage
		if not bool(skill.get("ignore_armor", false)):
			var armor_left: int = max(0, t.armor - u.pen)
			loss = damage - min(armor_left, int(floor(damage * Battle.ARMOR_CAP_RATE)))
		loss = min(loss, t.hp)
		total += loss + (30 if loss >= t.hp else 0)
	return total


## fixed 是指定要上的武将；为空时随机抽人。站位一律随机。
func _random_lineup(data, rng, n: int, fixed: Array) -> Array:
	var ids: Array = data.general_order.duplicate()
	var cells: Array = []
	for r in 3:
		for c in 3:
			cells.append([r, c])
	var lineup: Array = []
	for i in n:
		var id: String = fixed[i] if i < fixed.size() else ids[rng.randi_range(0, ids.size() - 1)]
		ids.erase(id)
		var cell_index: int = rng.randi_range(0, cells.size() - 1)
		var cell: Array = cells[cell_index]
		cells.remove_at(cell_index)
		lineup.append({"general": id, "row": cell[0], "col": cell[1]})
	return lineup
