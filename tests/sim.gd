extends SceneTree
## 无人值守的对战自检：不开窗口，直接跑对战逻辑，检查规则有没有写错。
## 运行：Godot --headless --path <工程目录> -s tests/sim.gd

const GameData = preload("res://scripts/game_data.gd")
const Battle = preload("res://scripts/battle.gd")
const WorldMap = preload("res://scripts/world_map.gd")
const SaveSystem = preload("res://scripts/save_system.gd")

var fails := 0


func _check(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		print("  失败：" + message)


func _init() -> void:
	var data = GameData.new()
	_test_data(data)
	_test_damage()
	_test_round_order(data)
	_test_targets(data)
	_test_skills(data)
	_test_rest(data)
	_test_contract(data)
	_test_map(data)
	_test_save_io()
	_test_sim(data)
	print("RESULT: %s（失败 %d 项）" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(0 if fails == 0 else 1)


func _test_data(data) -> void:
	print("数据表")
	_check(data.general_order.size() == 11, "武将表应有 11 人（含黄巾兵），实际 %d" % data.general_order.size())
	_check(data.skills.size() == 13, "技能表应有 13 个（含劈砍），实际 %d" % data.skills.size())
	for id in data.general_order:
		for s in data.generals[id]["skills"]:
			_check(data.skills.has(s), "武将 %s 的技能 %s 不存在" % [id, s])
	_check(data.cell_to_rowcol(9, "keypad") == Vector2i(0, 2), "小键盘 9 应为上排后排")
	_check(data.cell_to_rowcol(5, "keypad") == Vector2i(1, 1), "小键盘 5 应为中排中列")
	_check(data.cell_to_rowcol(1, "keypad") == Vector2i(2, 0), "小键盘 1 应为下排前排")
	# 关卡表：每关的敌人都存在、不站在同一格，并且能全部摆上场
	for id in data.battle_order:
		var def: Dictionary = data.battles[id]
		var seen := {}
		for e in def["enemy"]:
			var rc: Vector2i = data.cell_to_rowcol(int(e["cell"]), def.get("numbering", "keypad"))
			_check(not seen.has(rc), "关卡 %s 里有两个敌人站在同一格 %s" % [id, str(rc)])
			seen[rc] = true
			_check(data.generals.has(e["general"]), "关卡 %s 里有不存在的武将 %s" % [id, e["general"]])
		var lv = Battle.new(data)
		lv.start_battle([], data.enemy_team(id))
		_check(lv.over and lv.winner == Battle.ENEMY and lv.alive_units(Battle.ENEMY).size() == def["enemy"].size(), "关卡 %s 的敌方应全部上场" % id)
	_check(data.battle_order.size() >= 8, "关卡应至少有 8 关，实际 %d 关" % data.battle_order.size())


## 布阵 [{general, row, col}] → 满状态的队伍状态（战斗的入参）
func _team(data, lineup: Array) -> Array:
	var out: Array = []
	for p in lineup:
		var st: Dictionary = data.fresh_state(p["general"])
		st["row"] = p["row"]
		st["col"] = p["col"]
		out.append(st)
	return out


## 一次攻击：返回 [掉血, 剩余护甲]
func _hit(pen: int, armor: int, damage: int, ignore_armor: bool) -> Array:
	var b = Battle.new(null)
	var a = Battle.Unit.new()
	a.pen = pen
	var t = Battle.Unit.new()
	t.hp = 5000
	t.armor = armor
	b.apply_hit(a, t, damage, ignore_armor)
	return [5000 - t.hp, t.armor]


## 文档 7.6 的两个算例：技能伤害 100，目标护甲 60
func _test_damage() -> void:
	print("伤害算法")
	_check(_hit(20, 60, 100, false) == [60, 0], "算例一 期望掉血 60 剩甲 0，实际 %s" % str(_hit(20, 60, 100, false)))
	_check(_hit(0, 60, 100, false) == [50, 10], "算例二 期望掉血 50 剩甲 10，实际 %s" % str(_hit(0, 60, 100, false)))
	_check(_hit(0, 1000, 101, false) == [51, 950], "101 的 50% 应向下取整为 50")
	_check(_hit(0, 10, 60, false) == [50, 0], "护甲不够时按剩余护甲抵消")
	_check(_hit(30, 20, 40, false) == [40, 0], "穿甲高于护甲时护甲清零、不抵消")
	_check(_hit(20, 60, 50, true) == [50, 60], "无视护甲：全额掉血且护甲不变")


func _unit(b, side: int, id: String, row: int, col: int):
	var st: Dictionary = b.data.fresh_state(id)
	st["row"] = row
	st["col"] = col
	b._spawn(side, st)
	b.check_end()
	return b.grid[side][row][col]


func _test_round_order(data) -> void:
	print("大回合与出手顺序")
	var b = Battle.new(data)
	b.start_battle(_team(data, [{"general": "guanyu", "row": 0, "col": 2}, {"general": "zhangfei", "row": 1, "col": 1}, {"general": "zhaoyun", "row": 2, "col": 0}]), data.enemy_team("sanbing"))
	_check(not b.over, "双方都有人时不应立即结束")
	_check(b.grid[Battle.ENEMY][0][2].name == "张飞" and b.grid[Battle.ENEMY][1][1].name == "马超" and b.grid[Battle.ENEMY][2][0].name == "于禁", "敌方站位 9、5、1 不符")
	var e: Dictionary = b.start_round()   # 我方 20+15+30=65，敌方 15+25+10=50
	_check(e.first == Battle.PLAYER and not e.tie, "速度和 65:55 应为我方先手")
	var info: Dictionary = b.turn_info()
	_check(info.forced != null and info.forced.name == "赵云", "先手方第一手应为队内最快的赵云")
	var order := []
	while not b.over and b.round_no == 1:
		var d: Dictionary = b.ai_decide(b.turn_side)
		order.append(d.unit.name)
		b.act(d.unit, d.skill, d.choice)
		b.end_turn()
	_check(order == ["赵云", "张飞", "关羽", "马超", "张飞", "于禁"], "第一回合出手顺序不符：%s" % str(order))
	var ties := 0
	for i in 40:
		var c = Battle.new(data)
		_unit(c, Battle.PLAYER, "guanyu", 0, 0)
		_unit(c, Battle.ENEMY, "zhanghe", 0, 0)
		var r: Dictionary = c.start_round()   # 20:20 打平
		ties += 1 if r.tie and r.first == Battle.PLAYER else 0
	_check(ties > 5 and ties < 35, "速度和打平时应抽签，40 次里我方先手 %d 次" % ties)
	var z = Battle.new(data)
	z.start_battle([], data.enemy_team("sanbing"))
	_check(z.over and z.winner == Battle.ENEMY, "我方 0 人上阵应直接判负")


func _test_targets(data) -> void:
	print("目标判定")
	var b = Battle.new(data)   # 赵云在上排；敌方上排站了前、后两个人
	var zhaoyun = _unit(b, Battle.PLAYER, "zhaoyun", 0, 0)
	var front = _unit(b, Battle.ENEMY, "guanyu", 0, 1)
	var rear = _unit(b, Battle.ENEMY, "zhangfei", 0, 2)
	_check(b.choice_kind(zhaoyun, "chongzhen") == "", "所在行有敌人时冲阵不需要多选")
	_check(b.resolve_targets(zhaoyun, data.skills["chongzhen"], {}) == [rear], "冲阵应打同一行最后一名")
	_check(b.resolve_targets(zhaoyun, data.skills["nuzhan"], {}) == [front], "默认规则应打同一行最前排")

	var c = Battle.new(data)   # 关羽在中排；敌方中排没人，上、下排各一人
	var zhong = _unit(c, Battle.PLAYER, "guanyu", 1, 0)
	var top = _unit(c, Battle.ENEMY, "zhangfei", 0, 2)
	var bottom = _unit(c, Battle.ENEMY, "yujin", 2, 2)
	_check(c.choice_kind(zhong, "nuzhan") == "row_mid", "中排且对应行没人时应让玩家选排")
	_check(c.resolve_targets(zhong, data.skills["nuzhan"], {"row": 2}) == [bottom], "玩家选下排后应打下排")
	_check(c.ai_choice(zhong, "nuzhan") == {"row": 0}, "电脑在中排应先看上排")
	_check(c.resolve_targets(zhong, data.skills["tieqi"], {"row": 0}) == [top], "铁骑应打该排全体")

	var d = Battle.new(data)   # 马超在上排；敌方上排没人，中排两人（中列、后列），下排一人（前列）
	var ma = _unit(d, Battle.PLAYER, "machao", 0, 0)
	var mid = _unit(d, Battle.ENEMY, "guanyu", 1, 1)
	var yu = _unit(d, Battle.ENEMY, "yujin", 1, 2)
	var low = _unit(d, Battle.ENEMY, "yuejin", 2, 0)
	_check(d.choice_kind(ma, "tieqi") == "", "上排武将对应行没人时按默认换行规则，不需要多选")
	_check(d.resolve_targets(ma, data.skills["tieqi"], {}) == [mid, yu], "铁骑应上排找不到后换到中排，打全体")
	_check(low.row == 2 and low.col == 0, "下排那人应在前列")
	_check(d.choice_kind(ma, "chongzhen") == "row_any", "冲阵对应行没人时应让玩家自由选排")
	_check(d.ai_choice(ma, "chongzhen") == {"row": 1}, "电脑冲阵应按默认换行顺序选行")
	_check(d.resolve_targets(ma, data.skills["chongzhen"], {"row": 1}) == [yu], "冲阵选中排应打中排最后一名")
	_check(d.choice_kind(ma, "liegong") == "column", "猎弓应始终让玩家选列")
	_check(d.resolve_targets(ma, data.skills["liegong"], {"col": 2}) == [yu], "猎弓选后列应只打后列的人")
	_check(d.ai_choice(ma, "liegong") == {"col": 0}, "电脑猎弓默认打最前排那一列")
	_check(d.resolve_targets(ma, data.skills["liegong"], {"col": 0}) == [low], "猎弓最前排那一列应只有下排那人")


func _test_skills(data) -> void:
	print("技能结算")
	var b = Battle.new(data)
	var guanyu = _unit(b, Battle.PLAYER, "guanyu", 0, 0)
	var fei = _unit(b, Battle.ENEMY, "yujin", 0, 1)
	b.act(guanyu, "wusheng", {})
	_check(guanyu.dmg_bonus == 50, "武圣一次应加 50 伤害")
	b.act(guanyu, "wusheng", {})
	_check(guanyu.dmg_bonus == 100, "武圣可叠加")
	b.act(guanyu, "nuzhan", {})
	_check(fei.hp == 175 and fei.armor == 5, "叠两层武圣的怒斩（150）打满甲于禁：穿甲后 80，抵消 75，应剩血 175、剩甲 5，实际 %d/%d" % [fei.hp, fei.armor])

	var c = Battle.new(data)
	var yuejin = _unit(c, Battle.PLAYER, "yuejin", 0, 0)
	_unit(c, Battle.ENEMY, "guanyu", 0, 0)
	c.act(yuejin, "xiandeng", {})
	_check(yuejin.speed == 35, "先登一次应加 10 速度")

	var d = Battle.new(data)
	var zhanghe = _unit(d, Battle.ENEMY, "zhanghe", 0, 0)
	var ally = _unit(d, Battle.ENEMY, "guanyu", 0, 1)
	d.act(zhanghe, "qiaobian", d.ai_choice(zhanghe, "qiaobian"))
	_check(zhanghe.col == 1 and ally.col == 0 and d.grid[Battle.ENEMY][0][1] == zhanghe and d.grid[Battle.ENEMY][0][0] == ally, "巧变：排最前的应和最后一位交换位置")
	d.act(zhanghe, "qiaobian", d.ai_choice(zhanghe, "qiaobian"))
	_check(zhanghe.col == 0 and ally.col == 1, "巧变：再换一次应换回前一位")

	var e = Battle.new(data)
	var lone = _unit(e, Battle.ENEMY, "zhanghe", 0, 0)
	_unit(e, Battle.PLAYER, "guanyu", 0, 0)
	var ev: Array = e.act(lone, "qiaobian", e.ai_choice(lone, "qiaobian"))
	_check(ev.size() == 2 and ev[1].type == "skip", "没有友方时巧变应跳过")


func _test_rest(data) -> void:
	print("休整")
	var b = Battle.new(data)
	var yujin = _unit(b, Battle.ENEMY, "yujin", 0, 0)
	var guanyu = _unit(b, Battle.PLAYER, "guanyu", 0, 0)
	b.start_round()
	var ev: Array = b.act(guanyu, "nuzhan", {})
	_check(ev.size() == 2 and ev[1].loss == 25, "怒斩打满甲于禁应掉 25")
	b.end_turn()
	ev = b.act(yujin, "zhenjun", {})
	_check(yujin.hp == 250 and yujin.armor == 75 and ev[1].type == "heal" and ev[1].hp == 25, "镇军应回满血并回复 20 护甲")
	_check(not yujin.resting and yujin.rest_next, "镇军当回合不休整，下个回合才休整")
	b.end_turn()
	_check(b.round_no == 2 and yujin.resting and not yujin.rest_next, "下个回合应处于休整")
	_check(b.turn_info().forced == guanyu, "速度和 20:10 应我方先手，第一手是关羽")
	b.act(guanyu, "nuzhan", {})
	b.end_turn()
	ev = b.act(yujin, "", {})
	_check(ev.size() == 1 and ev[0].type == "blank" and yujin.acted, "休整中这一手应照常结算但不出手")
	b.end_turn()
	_check(b.round_no == 3 and not yujin.resting, "休整只持续一个回合")

	var c = Battle.new(data)   # 双方都只剩于禁：两边轮流休整
	var lone = _unit(c, Battle.ENEMY, "yujin", 0, 0)
	var other = _unit(c, Battle.PLAYER, "yujin", 0, 0)
	c.start_round()
	for i in 2:
		var d: Dictionary = c.ai_decide(c.turn_side)
		c.act(d.unit, d.skill, d.choice)
		c.end_turn()
	_check(c.round_no == 2 and lone.resting and other.resting, "第二回合双方都应在休整")
	var info: Dictionary = c.turn_info()
	_check(info.forced != null and info.forced.resting, "休整中的武将恰好是队里最快的时，第一手仍然轮到他")
	var blanks := 0
	while c.round_no == 2:
		var d: Dictionary = c.ai_decide(c.turn_side)
		blanks += 1 if c.act(d.unit, d.skill, d.choice)[0].type == "blank" else 0
		c.end_turn()
	_check(blanks == 2 and c.round_no == 3 and not c.over, "双方都只剩休整角色时两手都视为不出手，随后进入下一回合")


## 队伍状态契约：战斗照单全收传入的状态（不补满、不清增益），result() 交回存活我方武将的战后状态
func _test_contract(data) -> void:
	print("队伍状态契约")
	var hurt: Dictionary = data.fresh_state("guanyu")
	hurt["hp"] = 80
	hurt["armor"] = 10
	hurt["dmg_bonus"] = 50
	hurt["speed"] = 45
	hurt["row"] = 1
	hurt["col"] = 0
	var b = Battle.new(data)
	b.start_battle([hurt], [])   # 敌方没人：按规则直接获胜
	_check(b.over and b.winner == Battle.PLAYER, "敌方 0 人应直接获胜")
	var u = b.grid[Battle.PLAYER][1][0]
	_check(u.hp == 80 and u.armor == 10 and u.dmg_bonus == 50 and u.speed == 45,
		"战斗应按传入状态开局，不补满不清增益，实际 血%d 甲%d 伤+%d 速%d" % [u.hp, u.armor, u.dmg_bonus, u.speed])
	var r: Dictionary = b.result()
	_check(r["winner"] == Battle.PLAYER and r["rounds"] == 0, "result 应含胜方和回合数")
	_check(r["player_team"].size() == 1 and r["player_team"][0]["hp"] == 80 and r["player_team"][0]["dmg_bonus"] == 50,
		"result 应交回存活我方武将的队伍状态，实际 %s" % str(r["player_team"]))
	# 打一场真的：阵亡的不进结果，活着的带回战后数值
	var c = Battle.new(data)
	var weak: Dictionary = data.fresh_state("zhaoyun")
	weak["hp"] = 5
	weak["armor"] = 0
	weak["row"] = 1
	weak["col"] = 0
	c.start_battle([weak], data.enemy_team("sanbing"))
	c.start_round()
	var guard := 0
	while not c.over and guard < 400:
		var d: Dictionary = c.ai_decide(c.turn_side)
		if d.is_empty():
			break
		c.act(d.unit, d.skill, d.choice)
		c.end_turn()
		guard += 1
	_check(c.over and c.winner == Battle.ENEMY, "5 血赵云单挑散兵应很快阵亡并判负")
	var r2: Dictionary = c.result()
	_check(r2["player_team"].is_empty(), "阵亡的武将不应出现在 result 里，实际 %s" % str(r2["player_team"]))


## 地图逻辑：随机雾区、岩石、明暗雷的触发边界、触发即消失
func _test_map(data) -> void:
	print("地图逻辑")
	_check(data.map_order.size() >= 1, "maps.json 应至少有一张地图")
	# 引导直道在最前面：5×5 小岛，只有中间一列可走，守关的小兵压在路中间，出口在尽头
	_check(data.map_order[0] == "zhengdao", "maps.json 第一张应是引导直道图")
	var guide = WorldMap.new()
	guide.setup(data, "zhengdao")
	_check(guide.size == Vector2i(5, 5) and guide.spawn == Vector2i(4, 2), "直道应 5×5，出生在 (4,2)")
	_check(guide.boss_style() == "minion" and guide.boss_pos() == Vector2i(2, 2), "直道的守关者应是路中间的小兵样式")
	_check(guide.exit_pos() == Vector2i(0, 2), "直道的出口传送阵应在尽头 (0,2)")
	_check(not guide.is_rock(4, 2) and not guide.is_rock(2, 2) and not guide.is_rock(0, 2)
		and guide.is_rock(4, 1) and guide.is_rock(2, 3), "直道应只有中间一列可通行")
	# 真实测试图的基本盘（按 id 锁定：第一张换成引导直道后它仍是 9×9 老图）
	var real = WorldMap.new()
	real.rng.seed = 2026
	real.setup(data, "test01")
	_check(real.size == Vector2i(9, 9) and real.spawn == Vector2i(4, 4), "测试地图应 9×9，出生在 (4,4)")
	_check(real.rocks.size() >= 1, "测试地图应有岩石")
	var fog_count := 0
	for r in 9:
		for c in 9:
			if real.has_fog(r, c):
				fog_count += 1
	_check(fog_count > 0, "随机雾区应生成出雾")
	_check(not real.has_fog(4, 4) and not real.has_fog(3, 4) and not real.has_fog(5, 4), "出生点和四邻应无雾")
	for ev in real.def["events"]:
		var key := "%d,%d" % [int(ev["row"]), int(ev["col"])]
		_check(not real.rocks.has(key), "事件 %s 不应压在岩石上" % key)
		var diff := absi(int(ev["row"]) - 4) + absi(int(ev["col"]) - 4)
		_check(diff > 1, "事件 %s 不应贴着出生点" % key)
	# 自定义小图逐条验规则（fog blobs 0 = 开局无雾，事件全是明雷）
	data.maps["t"] = {"id": "t", "name": "t", "size": 9, "spawn": [4, 4], "rocks": [[6, 6]], "fog": {"blobs": 0},
		"events": [
			{"row": 4, "col": 1, "battle": "chuzhen"},
			{"row": 4, "col": 2, "battle": "sanbing"},
			{"row": 7, "col": 7, "battle": "hengpai"}]}
	var m = WorldMap.new()
	m.rng.seed = 5
	m.setup(data, "t")
	_check(not m.has_fog(0, 0) and m.is_revealed_event(4, 1) and m.is_revealed_event(4, 2),
		"无雾地图上所有事件应都是明雷")
	# 明雷：踩上去触发并消失
	m.move(Vector2i(0, -1))   # (4,4)→(4,3)
	var rep: Array = m.move(Vector2i(0, -1))   # (4,3)→(4,2) 踩上明雷
	var kinds := []
	for one in rep:
		kinds.append(one["type"])
	_check(kinds.has("encounter") and not kinds.has("ambush"), "踩上明雷应报 encounter 而不是 ambush")
	_check(m.event_at(4, 2).is_empty(), "触发后事件应消失")
	m.move(Vector2i(0, -1))   # (4,2)→(4,1) 踩上另一个明雷
	_check(m.event_at(4, 1).is_empty(), "第二个明雷踩上也应消失")
	# 岩石与边界
	m.pos = Vector2i(6, 5)
	_check(not m.can_move(Vector2i(0, 1)) and m.can_move(Vector2i(0, -1)), "岩石格不可进入，空格可以")
	m.pos = Vector2i(0, 0)
	_check(not m.can_move(Vector2i(-1, 0)) and not m.can_move(Vector2i(4, 4)), "越界和非相邻方向都不能走")
	# 批量暗雷：两个事件都压上雾，一步踩进雾里 → 随机触发一个，另一个变明雷
	data.maps["t2"] = {"id": "t2", "name": "t2", "size": 9, "spawn": [4, 4], "rocks": [], "fog": {"blobs": 0},
		"events": [{"row": 4, "col": 1, "battle": "chuzhen"}, {"row": 4, "col": 2, "battle": "sanbing"}]}
	var m2 = WorldMap.new()
	m2.rng.seed = 9
	m2.setup(data, "t2")
	m2.fog[4][1] = true
	m2.fog[4][2] = true
	m2.pos = Vector2i(4, 3)
	var rep2: Array = m2.move(Vector2i(0, -1))   # 踩进雾里的 (4,2)
	var ambush := 0
	var trig := Vector2i(-1, -1)
	for one in rep2:
		if one["type"] == "ambush":
			ambush += 1
			trig = one["pos"]
	_check(ambush == 1 and (trig == Vector2i(4, 1) or trig == Vector2i(4, 2)), "一批两个暗雷应随机触发一个，实际 %d 个" % ambush)
	var sibling := Vector2i(4, 1) if trig == Vector2i(4, 2) else Vector2i(4, 2)
	_check(m2.event_at(trig.x, trig.y).is_empty(), "触发的暗雷应消失")
	_check(not m2.has_fog(sibling.x, sibling.y) and not m2.event_at(sibling.x, sibling.y).is_empty(),
		"同批另一个暗雷应散雾变成明雷保留")
	# 打输回出生点
	m2.reset_to_spawn()
	_check(m2.pos == Vector2i(4, 4), "打输后应回到出生点")
	# boss：只存在于雾里；照到/踩上都给 boss 报告但不消耗；同批暗雷让位变明雷；击败后格子上不再触发
	data.maps["t3"] = {"id": "t3", "name": "t3", "size": 9, "spawn": [4, 4], "rocks": [], "fog": {"blobs": 0},
		"boss": {"row": 0, "col": 8, "battle": "juezhan"}, "next": "t2",
		"events": [{"row": 1, "col": 7, "battle": "chuzhen"}]}
	var m3 = WorldMap.new()
	m3.rng.seed = 3
	m3.setup(data, "t3")
	_check(m3.has_boss() and m3.boss_pos() == Vector2i(0, 8), "t3 应有位于 (0,8) 的 boss")
	_check(m3.has_fog(0, 8), "boss 所在格应强制有雾（哪怕这局雾区没罩到它）")
	m3.fog[0][8] = true
	m3.fog[1][7] = true
	m3.pos = Vector2i(0, 6)
	var rb: Array = m3.move(Vector2i(0, 1))   # (0,6)→(0,7)：雾散同时照亮 boss 和旁边的暗雷
	var rb_types := []
	for one in rb:
		rb_types.append(one["type"])
	_check(rb_types.has("boss") and not rb_types.has("ambush") and not rb_types.has("encounter"),
		"同批照到 boss 和暗雷时应优先报 boss，实际 %s" % str(rb_types))
	_check(not m3.boss_defeated and not m3.event_at(1, 7).is_empty() and not m3.has_fog(1, 7),
		"遭遇 boss 不应消耗任何东西，同批暗雷应散雾变成明雷保留")
	_check(m3.is_boss_revealed() and m3.pos == Vector2i(0, 7), "boss 露脸但玩家还站在旁边一格")
	var rb2: Array = m3.move(Vector2i(0, 1))   # (0,7)→(0,8) 踩上 boss
	_check(rb2.size() == 2 and rb2[1]["type"] == "boss", "踩上 boss 格应再给 boss 报告")
	m3.defeat_boss()
	m3.pos = Vector2i(0, 7)
	var rb3: Array = m3.move(Vector2i(0, 1))   # 打赢后再踩：boss 已消失，就是普通格子
	_check(rb3.size() == 1 and rb3[0]["type"] == "moved", "击败后的 boss 格应变回普通格子，实际 %s" % str(rb3))
	_check(not m3.is_boss_revealed() and m3.next_map() == "t2", "击败后 boss 不再露脸，next 字段应能读出下一张图")


## 双方都交给电脑，跑一批随机阵容，确认不会卡死、不会越界
func _test_sim(data) -> void:
	print("整局模拟")
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261225
	var wins := 0
	var losses := 0
	var draws := 0
	var stuck := 0
	var rounds_total := 0
	var games := 300
	for g in games:
		var b = Battle.new(data)
		var lineup := []
		var ids: Array = data.general_order.duplicate()
		for i in rng.randi_range(0, Battle.MAX_UNITS):
			var pick := rng.randi_range(0, ids.size() - 1)
			var row := rng.randi_range(0, 2)
			var col := rng.randi_range(0, 2)
			var taken := false
			for p in lineup:
				if p["row"] == row and p["col"] == col:
					taken = true
			if not taken:
				lineup.append({"general": ids[pick], "row": row, "col": col})
			ids.remove_at(pick)
		b.start_battle(_team(data, lineup), data.enemy_team("sanbing"))
		b.start_round()
		var guard := 0
		while not b.over and b.round_no <= 300 and guard < 400:
			var d: Dictionary = b.ai_decide(b.turn_side)
			_check(not d.is_empty(), "轮到出手时这一方必须有可出手的武将")
			if d.is_empty():
				break
			b.act(d.unit, d.skill, d.choice)
			b.end_turn()
			guard += 1
		if not b.over:
			stuck += 1
			continue
		rounds_total += b.round_no
		if b.winner == Battle.PLAYER:
			wins += 1
		elif b.winner == Battle.ENEMY:
			losses += 1
		else:
			draws += 1
		for u in b.units:
			_check(u.hp > 0 or not u.alive, "存活的武将血量必须大于 0")
			if not u.alive:
				_check(b.grid[u.side][u.row][u.col] != u, "阵亡的武将必须从格子上移走")
	_check(stuck == 0, "有 %d 局超过 300 回合没有结束" % stuck)
	print("  %d 局：我方胜 %d，敌方胜 %d，平局 %d，未结束 %d，平均 %.1f 回合" % [games, wins, losses, draws, stuck, rounds_total / max(1.0, float(games - stuck))])


## 存档读写：写入 → 读回 → 摘要 → 空档 → 删除（全程用测试专用目录，不碰真实档位）
func _test_save_io() -> void:
	print("存档读写")
	SaveSystem.dir = "user://saves_sim"
	var st := {"version": 1, "saved_at": "2026-12-28 12:00", "map_id": "zhengdao",
		"pos": [4, 2], "fog": [], "done": [], "boss_defeated": false,
		"owned": ["guanyu"], "team_state": [], "items": {}}
	_check(SaveSystem.save_slot(0, st), "存档应能写入档位")
	var back: Dictionary = SaveSystem.load_slot(0)
	_check(back.get("map_id", "") == "zhengdao" and int(back["pos"][0]) == 4 and int(back["pos"][1]) == 2,
		"读回的内容应与写入一致")
	var info: Dictionary = SaveSystem.peek(0)
	_check(int(info.get("generals", 0)) == 1 and str(info.get("saved_at", "")) != "", "摘要应给出武将数和存档时间")
	SaveSystem.dir = "user://saves_nowhere"
	_check(SaveSystem.peek(0).is_empty(), "没有存档文件的档位摘要应为空")
	SaveSystem.dir = "user://saves_sim"
	SaveSystem.erase_slot(0)
	_check(SaveSystem.load_slot(0).is_empty(), "删除后档位应为空")
