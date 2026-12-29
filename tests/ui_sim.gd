extends SceneTree
## 不开窗口，把界面流程整个跑一遍：选关 → 布阵 → 开战 → 像真人一样用鼠标点击 → 分出胜负 → 下一关。
## 这里的"点击"是真的鼠标事件，从窗口一路走到按钮上，所以按钮被挡住、被禁用这类问题也查得出来。
## 运行：Godot --headless --path <工程目录> -s tests/ui_sim.gd

const MAIN = preload("res://scenes/main.tscn")
const SaveSystem = preload("res://scripts/save_system.gd")

var main
var fails := 0
var clicks := 0


func _check(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		print("  失败：" + message)


func _initialize() -> void:
	Engine.time_scale = 40.0   # 把等待时间加速，一局几十秒的战斗几秒跑完
	SaveSystem.dir = "user://saves_ui"   # 测试专用存档目录：别碰真实存档
	for i in SaveSystem.SLOT_COUNT:
		SaveSystem.erase_slot(i)   # 每轮自检从空档开始：上一轮（尤其是跑挂时）留下的档位不影响这一轮
	main = MAIN.instantiate()
	root.add_child(main)
	_run()


# ---------- 模拟鼠标 ----------


## 在某个位置按下、再松开鼠标左键
func _tap(pos: Vector2) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.position = pos
	press.global_position = pos
	press.pressed = true
	root.push_input(press, true)
	await process_frame
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.position = pos
	release.global_position = pos
	release.pressed = false
	root.push_input(release, true)
	await process_frame
	clicks += 1


func _click(control: Control) -> void:
	if control == null:
		_check(false, "要点击的控件不存在")
		return
	await _tap(control.get_global_rect().get_center())


func _click_unit(u) -> void:
	await _click(main.cell_btns[u.side][u.row][u.col])


func _click_cell(side: int, row: int, col: int) -> void:
	await _click(main.cell_btns[side][row][col])


func _find_button(node: Node, text: String) -> Button:
	if node is Button and node.text == text:
		return node
	for child in node.get_children():
		var found := _find_button(child, text)
		if found != null:
			return found
	return null


# ---------- 小工具 ----------


## 选关界面里名字包含 level_name 的那个按钮
func _level_button(level_name: String) -> Button:
	for child in main.level_box.get_children():
		if child is Button and child.text.contains(level_name):
			return child
	return null


## 从选关界面点进某一关。如果当前不在选关界面，先回到选关界面（选关层隐藏时点它上面的按钮是点不到的）
func _open_level(level_name: String) -> void:
	if main.ui_state != "select":
		main._to_select()
		await process_frame
	await _click(_level_button(level_name))
	_check(main.ui_state == "setup" and main.battle_id != "", "点关卡「%s」后应进入布阵，停在 %s" % [level_name, main.ui_state])


## 技能面板里第 index 个技能按钮（"返回"不算）
func _skill_button(index: int) -> Button:
	var n := 0
	for child in main.skill_box.get_children():
		if child is Button and child.text != "返回":
			if n == index:
				return child
			n += 1
	return null


func _place(id: String, row: int, col: int) -> void:
	await _click(main.pool_btns[main.owned_generals.find(id)])
	await _click_cell(main.Battle.PLAYER, row, col)


## 地图上正亮着的明雷图标个数（换图清场的检查用）
func _lit_icons() -> int:
	var n := 0
	for key in main.map_view.icons:
		if main.map_view.icons[key].visible:
			n += 1
	return n


## 把当前地图的雾全部散开：所有明雷、守关者都露出来
func _unfog() -> void:
	for r in main.world_map.size.x:
		for c in main.world_map.size.y:
			main.world_map.fog[r][c] = false


func _enemy_on_grid() -> int:
	var n := 0
	for r in 3:
		for c in 3:
			if main.battle.grid[main.Battle.ENEMY][r][c] != null:
				n += 1
	return n


## 把拥有名单和队伍状态恢复成开局的样子：前面测试留下的阵亡/继承别串到后面的测试
func _reset_roster() -> void:
	main.owned_generals.clear()
	for id in main.data.general_order:
		if main.data.generals[id]["faction"] == "蜀":
			main.owned_generals.append(id)
	main.hud.rebuild_pool()   # 卡片是按启动时的名单（现在只有关羽）造的：重置名单后跟着重造
	main.team_state = []


## 地图上格子 (r, c) 的屏幕位置（map_view 铺满全屏，局部坐标就是全局坐标）
func _map_tile(r: int, c: int) -> Vector2:
	return main.map_view.tile_pos(r, c)


## 等几帧让地图的移动停顿过去
func _settle(frames: int = 5) -> void:
	for i in frames:
		await process_frame


# ---------- 测试内容 ----------


func _test_select() -> void:
	_check(main.ui_state == "title" and main.title_layer.visible, "启动后应先停在标题界面，停在 %s" % main.ui_state)
	await _click(main.title_btn)
	await _settle(2)
	_check(main.ui_state == "slots" and main.slot_layer.visible, "点「开始游戏」应进存档界面，停在 %s" % main.ui_state)
	_check(main.slot_summaries[0].text.contains("空"), "空档位应显示为空：%s" % main.slot_summaries[0].text)
	_check(not main.slot_summaries[0].text.contains("关羽"), "存档摘要不应显示武将名字")
	await _click(main.slot_btns[0])
	await _settle(3)
	_check(main.ui_state == "map" and main.map_layer.visible and main.world_map.def["id"] == "zhengdao",
		"点空档一应开新局进直道，停在 %s" % main.ui_state)
	_check(main.owned_generals == ["guanyu"], "新开局应只有关羽")
	main.slot_index = -1   # 后面的测试不绑档位：别把测试状态写进存档
	main._to_select()
	await process_frame
	_check(main.ui_state == "select" and main.select_layer.visible, "从地图应能进选关界面")
	# 选关时点不到底下的战场：布阵列表和开战按钮都不该出现
	_check(not main.pool_box.visible and not main.start_btn.visible, "选关界面不应露出武将池和开战按钮")
	var shown := 0
	for child in main.level_box.get_children():
		if child is Button:
			shown += 1
	_check(shown == main.data.battle_order.size(), "选关界面的关卡数应和 battles.json 一致")
	# 逐个关卡点进去，核对布阵页显示的就是这一关
	for id in main.data.battle_order:
		var def: Dictionary = main.data.battles[id]
		await _open_level(def["name"])
		_check(main.ui_state == "setup" and main.battle_id == id and not main.select_layer.visible, "点关卡 %s 后应进入布阵" % id)
		_check(_enemy_on_grid() == def["enemy"].size(), "关卡 %s 的敌方预览人数不符" % id)
		_check(main.top_label.text.contains(def["name"]), "布阵页标题应显示关卡名")
		await _click(main.select_btn)
	_check(main.ui_state == "select" and main.select_layer.visible, "点「选关」应回到选关界面")


## 地图：真实鼠标走图——明雷可见、踩上弹选择、跳过消失；雾里两个暗雷随机触发一个；
## 打赢回原地；0 人判负回出生点；中途弃战事件也算消耗；每局雾随机
func _test_map() -> void:
	_reset_roster()
	# 固定雾种子重开一局，再把雾全清掉：开局所有事件都是明雷，方便按坐标走
	main.world_map.rng.seed = 7
	main.world_map.setup(main.data, "test01")   # 走图测试固定在 9×9 的 test01 上做（按 id 锁定，第一张图换成引导直道也不影响）
	for r in 9:
		for c in 9:
			main.world_map.fog[r][c] = false
	main._to_map()
	await _settle(3)
	_check(main.ui_state == "map" and main.world_map.pos == Vector2i(4, 4), "应回到地图，站在出生点 (4,4)")
	var shown := 0
	for key in main.map_view.icons:
		if main.map_view.icons[key].visible:
			shown += 1
	_check(shown == main.world_map.def["events"].size(),
		"开局无雾时所有事件都应是明雷图标，实际 %d/%d" % [shown, main.world_map.def["events"].size()])
	# 点远处：走不动；点岩石：进不去
	await _tap(_map_tile(0, 7))
	await _settle(3)
	_check(main.world_map.pos == Vector2i(4, 4), "点不相邻的格子不应移动")
	for step in [[5, 4], [5, 5]]:
		await _tap(_map_tile(step[0], step[1]))
		await _settle()
	await _tap(_map_tile(5, 6))
	await _settle()
	_check(main.world_map.pos == Vector2i(5, 5) and main.world_map.is_rock(5, 6), "岩石格应不可进入")
	# 走到远处的明雷 (7,7) 踩上去
	for step in [[6, 5], [6, 6], [6, 7], [7, 7]]:
		await _tap(_map_tile(step[0], step[1]))
		await _settle()
	_check(main.map_dialog.visible, "踩上明雷应弹出【战斗/跳过】")
	await _click(_find_button(main.map_dialog, "跳过"))
	await _settle(3)
	_check(not main.map_dialog.visible and main.world_map.event_at(7, 7).is_empty(), "跳过后事件应消失")
	await _tap(_map_tile(6, 7))
	await _settle()
	await _tap(_map_tile(7, 7))
	await _settle()
	_check(not main.map_dialog.visible and main.ui_state == "map", "已消失的事件不应再弹选择")
	# 雾里埋一个暗雷 (4,1)：走过去雾散即触发；它旁边的明雷 (4,2)「散兵」不应受影响
	main.world_map.fog[4][1] = true
	main.world_map.pos = Vector2i(4, 4)
	main.map_view.refresh()
	await _settle(2)
	for step in [[4, 3], [4, 2]]:
		await _tap(_map_tile(step[0], step[1]))
		await _settle()
	_check(main.ui_state == "setup" and main.battle_id == "chuzhen",
		"雾散应触发暗雷「初阵」，停在 %s / %s" % [main.ui_state, main.battle_id])
	# 打赢这场伏击：布阵、开战、代打
	await _place("guanyu", 0, 2)
	await _place("zhangfei", 1, 1)
	await _place("zhaoyun", 2, 0)
	await _click(main.start_btn)
	var guard := 0
	while main.ui_state != "over" and guard < 20000:
		await process_frame
		guard += 1
		if main.ui_state == "pick_unit" or main.ui_state == "pick_info" or main.ui_state == "pick_skill" or main.ui_state == "pick_target":
			if not await _auto_step(guard):
				break
	_check(main.ui_state == "over" and main.end_label.text == "胜利", "伏击战应打胜，实际「%s」" % main.end_label.text)
	_check(main.hud.map_btn.visible and not main.hud.next_btn.visible and not main.hud.again_btn.visible,
		"地图战斗的结算应只有「返回地图」")
	await _click(main.hud.map_btn)
	await _settle()
	_check(main.ui_state == "map" and main.world_map.pos == Vector2i(4, 2), "打赢后应回地图原地")
	_check(main.world_map.event_at(4, 1).is_empty() and not main.world_map.has_fog(4, 1),
		"触发的暗雷应已消失、雾已散开")
	_check(not main.world_map.event_at(4, 2).is_empty() and not main.world_map.has_fog(4, 2),
		"旁边的明雷「散兵」应原样保留")
	_check(main.team_state.size() >= 1, "打赢后队伍状态应记下幸存者")
	# 单个暗雷故意打输：0 人上阵判负 → 回出生点；事件同样消失；队伍状态不动
	var team_before: int = main.team_state.size()
	main.world_map.fog[0][4] = true
	main.world_map.pos = Vector2i(1, 4)
	main.map_view.refresh()
	await _settle(2)
	await _tap(_map_tile(0, 4))
	await _settle()
	_check(main.ui_state == "setup" and main.battle_id == "changshe", "雾散踩中暗雷应直接进布阵，停在 %s" % main.ui_state)
	await _click(main.start_btn)
	guard = 0
	while main.ui_state != "over" and guard < 400:
		await process_frame
		guard += 1
	_check(main.ui_state == "over" and main.end_label.text == "失败", "0 人上阵应判负")
	_check(main.team_state.size() == team_before, "0 人上阵的判负不应动队伍状态")
	await _click(main.hud.map_btn)
	await _settle()
	_check(main.ui_state == "map" and main.world_map.pos == Vector2i(4, 4), "打输后应回到出生点")
	_check(main.world_map.event_at(0, 4).is_empty(), "打输的事件同样消失")
	# 中途弃战：触发暗雷后从「选关」绕回地图——事件也算消耗，人留在原地
	main.world_map.fog[4][8] = true
	main.world_map.pos = Vector2i(4, 7)
	main.map_view.refresh()
	await _settle(2)
	await _tap(_map_tile(4, 8))
	await _settle()
	_check(main.ui_state == "setup" and main.battle_id == "hengpai", "应触发暗雷「横排」")
	await _click(main.select_btn)
	await _settle(3)
	_check(main.ui_state == "select", "应能从布阵进选关")
	await _click(_find_button(main.select_layer, "返回地图"))
	await _settle(3)
	_check(main.ui_state == "map" and main.world_map.pos == Vector2i(4, 8), "弃战不打输：人留在原地")
	_check(main.world_map.event_at(4, 8).is_empty(), "弃战的事件也算消耗")
	# 每局随机的雾：换个种子重开，雾应该有、出生点周围应该没有
	main.world_map.rng.seed = 99
	main.world_map.setup(main.data, "test01")
	main._to_map()
	await _settle(3)
	var fog_count := 0
	for r in 9:
		for c in 9:
			if main.world_map.has_fog(r, c):
				fog_count += 1
	_check(fog_count > 0, "随机雾区应生成出雾")
	_check(not main.world_map.has_fog(4, 4) and not main.world_map.has_fog(3, 4), "出生点周围应无雾")
	# 地图页右上角的「选关」按钮要能点到（它浮在放大后的地图上面）
	await _click(main.select_btn)
	await _settle(3)
	_check(main.ui_state == "select", "地图页的「选关」按钮应可以点")
	await _click(_find_button(main.select_layer, "返回地图"))
	await _settle(3)
	_check(main.ui_state == "map", "应能再回地图")
	# 测试隔离：地图战留下的队伍状态别带进后面的老关卡测试
	main.team_state = []


## boss 与通关流程：雾里照出 boss → 【战斗/撤退】→ 撤退不消耗 → 踩上再弹 →
## 打赢 boss 出传送阵 → 踩上传送阵传去下一张地图
func _test_boss() -> void:
	_reset_roster()
	main.world_map.rng.seed = 11
	main.world_map.setup(main.data, "test01")
	var bp: Vector2i = main.world_map.boss_pos()
	_check(bp == Vector2i(0, 8) and not main.world_map.boss_defeated, "test01 应有位于 (0,8) 的未击败 boss")
	_check(main.world_map.has_fog(bp.x, bp.y), "boss 应一直在雾里")
	# 玩家挪到 boss 旁边两格，全图散雾只留 boss 格：走一步把 boss 照出来
	main.world_map.pos = Vector2i(bp.x, bp.y - 2)
	for r in 9:
		for c in 9:
			main.world_map.fog[r][c] = r == bp.x and c == bp.y
	main.map_view._cloud_alpha.clear()
	main._to_map()
	await _settle(2)
	await _tap(_map_tile(bp.x, bp.y - 1))
	await _settle()
	_check(main.map_dialog.visible, "雾散照亮 boss 应弹出选择框")
	_check(main.map_dialog.get_meta("skip_btn").text == "撤退", "boss 的选择框应是【战斗/撤退】")
	await _click(_find_button(main.map_dialog, "撤退"))
	await _settle()
	_check(not main.map_dialog.visible and not main.world_map.boss_defeated, "撤退后 boss 不应消失")
	_check(main.world_map.is_boss_revealed(), "撤退后雾已散开，boss 应一直可见")
	# 踩上 boss 格：再弹一次选择，这次选择战斗
	await _tap(_map_tile(bp.x, bp.y))
	await _settle()
	_check(main.map_dialog.visible, "撤退后再踩上 boss 格应再弹选择")
	await _click(_find_button(main.map_dialog, "战斗"))
	await _settle()
	_check(main.ui_state == "setup", "选择战斗应进布阵")
	var cells := [[0, 0], [0, 1], [1, 0], [1, 1], [2, 0]]
	for i in main.owned_generals.size():
		await _place(main.owned_generals[i], cells[i][0], cells[i][1])
	for u in main.battle.units:      # 流程测试只保证打完打胜：布阵后把敌人改成 1 血
		if u.side == main.Battle.ENEMY and u.alive:
			u.hp = 1
			u.armor = 0
	await _click(main.start_btn)
	var guard := 0
	while main.ui_state != "over" and guard < 20000:
		await process_frame
		guard += 1
		if main.ui_state == "pick_unit" or main.ui_state == "pick_info" or main.ui_state == "pick_skill" or main.ui_state == "pick_target":
			if not await _auto_step(guard):
				break
	_check(main.ui_state == "over" and main.end_label.text == "胜利",
		"boss 战（敌人改 1 血）应打胜，实际「%s」" % main.end_label.text)
	await _click(main.hud.map_btn)
	await _settle()
	_check(main.world_map.boss_defeated, "打赢 boss 后应标记为已击败")
	_check(main.ui_state == "map" and main.world_map.def["id"] == "test01", "应回到 test01 地图")
	_check(main.hint_label.text.contains("传送阵"), "打赢 boss 后应提示传送阵出现")
	# 踩上 boss 格上的传送阵：传去下一张地图
	main.world_map.pos = Vector2i(bp.x, bp.y - 1)
	main.map_view.refresh()
	await _tap(_map_tile(bp.x, bp.y))
	await _settle(6)
	_check(main.ui_state == "map" and main.world_map.def["id"] == "test02",
		"踩上传送阵应传到 test02，实际 %s / %s" % [main.ui_state, main.world_map.def["id"]])
	_check(main.world_map.has_boss() and not main.world_map.boss_defeated, "新地图应有自己的 boss 重新待命")
	main.team_state = []   # 测试隔离：boss 战留下的队伍状态别带进后面的老关卡测试


## 存档：地图页「存档」按钮回存档界面 → 空档开新局立即落盘 → 改动后再存 → 读档原样还原 →
## 摘要只报数量 → 删除按钮二次确认
func _test_save() -> void:
	_reset_roster()
	main._to_map()
	await _settle(2)
	_check(main.save_btn.visible, "地图页应有「存档」入口")
	await _click(main.save_btn)
	await _settle(2)
	_check(main.ui_state == "slots" and main.slot_layer.visible, "点「存档」应回到存档界面")
	SaveSystem.erase_slot(0)   # 启动点档一时落过盘：清掉，按空档流程走一遍
	await _click(main.slot_btns[0])
	await _settle(3)
	_check(main.ui_state == "map" and main.world_map.def["id"] == "zhengdao", "点空档应开新局进直道，停在 %s" % main.ui_state)
	_check(main.owned_generals == ["guanyu"], "新开局应只有关羽")
	var st: Dictionary = SaveSystem.load_slot(0)
	_check(not st.is_empty() and st["map_id"] == "zhengdao" and int(st["pos"][0]) == 4 and int(st["pos"][1]) == 2,
		"开新局应立即自动存档")
	# 玩家挪一步、boss 标记成已败：手动落盘后把现场弄乱，再读档应原样还原
	main.world_map.pos = Vector2i(3, 2)
	main.world_map.boss_defeated = true
	main.map_view.refresh()
	await _settle(2)
	main._save_game()
	main.world_map.pos = Vector2i(4, 2)
	main.world_map.boss_defeated = false
	main._load_game(0)
	await _settle(3)
	_check(main.ui_state == "map" and main.world_map.pos == Vector2i(3, 2), "读档应回到存档时的位置")
	_check(main.world_map.boss_defeated, "读档应还原 boss 已败标记")
	_check(main.owned_generals == ["guanyu"] and main.hud.pool_btns.size() == 1, "读档后名单与武将池应一致")
	# 摘要口径：只报数量，不报名字
	main._open_slots()
	await _settle(2)
	_check(main.slot_summaries[0].text.contains("武将 1") and main.slot_summaries[0].text.contains("道具 0"),
		"存档摘要应显示武将数和道具数：%s" % main.slot_summaries[0].text)
	_check(not main.slot_summaries[0].text.contains("关羽"), "存档摘要不应显示武将名字")
	# 删除：第一下只变成「确认删除」，再点同一档才真删
	await _click(main.slot_delete_btns[0])
	_check(not SaveSystem.load_slot(0).is_empty(), "第一下删除不应真删")
	await _click(main.slot_delete_btns[0])
	await _settle(2)
	_check(SaveSystem.load_slot(0).is_empty() and not main.slot_delete_btns[0].visible, "确认后档位应清空")
	SaveSystem.erase_slot(0)
	main.slot_index = -1   # 测试收尾：别让后面的测试往档里写东西


## 换图清场：上一张地图的敌人图标不能滞留在新地图上。
## 照玩家遇到的情形走：存档一在直道、存档二在测试地图（散开全雾，明雷全亮），
## 先开存档二、再开存档一——直道上不该出现测试地图的敌人
func _test_map_switch() -> void:
	for i in SaveSystem.SLOT_COUNT:
		SaveSystem.erase_slot(i)
	main._open_slots()
	await _settle(2)
	# 存档一：点空档开新局，落在直道（回地图页时已自动存档）
	await _click(main.slot_btns[0])
	await _settle(3)
	_check(main.ui_state == "map" and main.world_map.def["id"] == "zhengdao", "开新局应落在直道，停在 %s" % main.ui_state)
	_check(_lit_icons() == 0, "直道没有事件，画面上不应有明雷图标，实际 %d 个" % _lit_icons())
	# 存档二：直接摆一张散开全雾的测试地图存进档位二（真走到那儿要打完一整层，这里省掉）
	main.slot_index = 1
	main.world_map.setup(main.data, "test01")
	_unfog()
	main._to_map()
	await _settle(3)
	_check(_lit_icons() == 6, "测试地图散雾后应亮着 6 个明雷图标，实际 %d 个" % _lit_icons())
	# 先开存档二（测试地图）
	await _click(main.save_btn)
	await _settle(2)
	await _click(main.slot_btns[1])
	await _settle(3)
	_check(main.ui_state == "map" and main.world_map.def["id"] == "test01", "开存档二应回到测试地图，停在 %s" % main.ui_state)
	_check(_lit_icons() == 6, "读回测试地图应亮着 6 个明雷图标，实际 %d 个" % _lit_icons())
	# 再开存档一（直道）
	await _click(main.save_btn)
	await _settle(2)
	await _click(main.slot_btns[0])
	await _settle(3)
	_check(main.ui_state == "map" and main.world_map.def["id"] == "zhengdao", "开存档一应回到直道，停在 %s" % main.ui_state)
	_check(_lit_icons() == 0 and main.map_view.icons.size() == 0,
		"切回直道后测试地图的敌人图标应清干净，实际亮着 %d 个、残留 %d 个" % [_lit_icons(), main.map_view.icons.size()])
	main.slot_index = -1
	# 同类隐患：换到没有守关者的地图时，上一张图露脸的守关者图标也要收起来
	main.world_map.setup(main.data, "test01")
	_unfog()
	main._to_map()
	await _settle(2)
	_check(main.map_view.boss_icon.visible, "测试地图散雾后守关者应露脸")
	main.data.maps["t_noboss"] = {"id": "t_noboss", "name": "t", "size": 5, "spawn": [4, 2], "rocks": [], "fog": {"blobs": 0}, "events": []}
	main.world_map.setup(main.data, "t_noboss")
	main._to_map()
	await _settle(2)
	_check(not main.map_view.boss_icon.visible, "没有守关者的地图上不应露着上一张图的守关者图标")
	main.data.maps.erase("t_noboss")
	main.world_map.setup(main.data, "zhengdao")   # 测试收尾：地图放回开局那张
	SaveSystem.erase_slot(0)
	SaveSystem.erase_slot(1)


func _test_setup() -> void:
	_reset_roster()
	await _open_level("初阵")
	# 没选武将就点空格子：放不进去，但要有提示
	await _click_cell(main.Battle.PLAYER, 0, 0)
	_check(main.setup_units.is_empty() and main.hint_label.text.contains("要先点"), "没选武将就点空格子时应提示先点武将")
	# 点敌方的格子不应有任何效果
	var before: int = main.setup_units.size()
	await _click_cell(main.Battle.ENEMY, 0, 0)
	_check(main.setup_units.size() == before, "布阵时点敌方格子不应生效")
	# 再点一次已选中的武将：取消选中
	await _click(main.pool_btns[0])
	await _click(main.pool_btns[0])
	_check(main.pool_selected == -1, "再点一次已选中的武将应取消选中")
	# 武将池只列拥有的武将（蜀国五将），5 人全能上阵
	_check(main.hud.pool_ids == main.owned_generals and main.pool_btns.size() == 5,
		"武将池应只列玩家拥有的武将（蜀国五将）")
	var ids: Array = main.owned_generals
	var cells := [[0, 0], [0, 1], [1, 0], [1, 1], [2, 0]]
	for i in 5:
		await _place(ids[i], cells[i][0], cells[i][1])
	_check(main.setup_units.size() == 5, "5 名拥有武将应全能上阵，实际 %d 人" % main.setup_units.size())
	var tag: Label = main.pool_btns[0].get_node("tag")
	_check(main.pool_btns[0].disabled and tag.text == "已上阵", "上阵后卡片应禁用并标「已上阵」")
	# 点已放好的武将：收回
	await _click_cell(main.Battle.PLAYER, 0, 0)
	_check(main.setup_units.size() == 4, "点已放好的武将应能收回，实际 %d 人" % main.setup_units.size())
	# 回归：判定跟着武将本体走。点中排武将的头部附近（头顶信息曾经浮在这个高度，
	# 近排放大后信息区盖到中排身体，点中排会判到下排）
	await _click(main.pool_btns[main.owned_generals.find("guanyu")])
	var mid: Control = main.cell_btns[main.Battle.PLAYER][1][2]
	var gr := mid.get_global_rect()
	await _tap(Vector2(gr.get_center().x, gr.position.y + 35.0))   # 本体上半部：约在脚底上方 65 像素
	_check(main.setup_units.size() == 5 and int(main.setup_units[4]["row"]) == 1 and int(main.setup_units[4]["col"]) == 2,
		"点中排武将本体应落中排，实际 %s" % str(main.setup_units[4]))
	await _click_cell(main.Battle.PLAYER, 1, 2)   # 收回
	_check(main.setup_units.size() == 4, "点本体应能收回，实际 %d 人" % main.setup_units.size())
	# 头顶上方（原来血条飘的高度）不再收点击：点了也不该有任何变化
	await _click(main.pool_btns[main.owned_generals.find("guanyu")])
	await _tap(Vector2(gr.get_center().x, gr.position.y + 8.0))
	_check(main.setup_units.size() == 4, "头顶血条的高度不应再收点击，实际 %d 人" % main.setup_units.size())
	await _click(main.pool_btns[main.owned_generals.find("guanyu")])   # 取消选中


func _test_restart() -> void:
	_reset_roster()
	await _open_level("初阵")
	await _place("guanyu", 0, 2)
	await _click(main.start_btn)
	for i in 40:
		await process_frame
		if main.ui_state == "pick_unit":
			break
	_check(main.ui_state == "pick_unit", "开战后应轮到玩家选择武将，停在 %s" % main.ui_state)
	await _click(main.restart_btn)
	_check(main.ui_state == "setup" and main.setup_units.is_empty() and main.pool_box.visible, "点「重新布阵」应回到本关布阵")


## 用给定的阵容打一局，玩家的每一步都由这里用鼠标代点。停在结算面板上返回。
## 轮到玩家时用鼠标代走一手（永远选排在最前面的选项）。返回 false 表示卡住了：没有可点的东西
func _auto_step(guard: int) -> bool:
	match main.ui_state:
		"pick_unit":
			var pool: Array = main.battle.selectable_units()
			if pool.is_empty():
				return false
			await _click_unit(pool[0])
		"pick_info":
			# 点开的武将信息面板：点「出手」才进选技能
			if not main.hud.go_btn.visible:
				return false
			await _click(main.hud.go_btn)
		"pick_skill":
			var skills: Array = main.selected_unit.skills
			await _click(_skill_button(guard % skills.size()))
		"pick_target":
			var options: Array = main._choice_options(main._kind)
			if options.is_empty():
				return false
			var choice: Dictionary = options[guard % options.size()]
			if choice.has("row"):
				await _click_unit(main.battle.row_units(main.Battle.ENEMY, choice.row)[0])
			elif choice.has("col"):
				await _click_unit(main.battle.col_units(main.Battle.ENEMY, choice.col)[0])
			else:
				await _click_unit(choice.ally)
	return true


## 画面上的每一格和战场上的实际情况对得上：站的是谁、血和护甲是多少
func _check_sync(tag: String) -> void:
	for side in 2:
		for r in 3:
			for c in 3:
				var cell = main.cell_btns[side][r][c]
				var u = main.battle.grid[side][r][c]
				if cell.unit != u:
					_check(false, "%s：(%d,%d,%d) 这一格显示的武将和战场上不一致" % [tag, side, r, c])
				elif u != null and (cell.shown_hp != u.hp or cell.shown_armor != u.armor):
					_check(false, "%s：(%d,%d,%d) %s 画面上是 %d 血 %d 甲，实际是 %d 血 %d 甲" % [tag, side, r, c, u.name, cell.shown_hp, cell.shown_armor, u.hp, u.armor])


## 用给定的阵容打一局，玩家的每一步都由这里用鼠标代点。停在结算面板上返回。
func _play(level_name: String, lineup: Array) -> Dictionary:
	await _open_level(level_name)
	for p in lineup:
		await _place(p[0], p[1], p[2])
	_check(main.setup_units.size() == lineup.size(), "布阵后应有 %d 人，实际 %d" % [lineup.size(), main.setup_units.size()])
	await _click(main.start_btn)
	var guard := 0
	var stuck := false
	while main.ui_state != "over" and guard < 20000:
		await process_frame
		guard += 1
		if main.ui_state == "pick_unit":
			_check_sync("《%s》" % level_name)      # 轮到玩家时，画面应该已经跟着事件追上了实际数值
		if main.ui_state == "pick_unit" or main.ui_state == "pick_info" or main.ui_state == "pick_skill" or main.ui_state == "pick_target":
			if not await _auto_step(guard):
				stuck = true
				break
	_check(not stuck, "轮到玩家时没有可点的目标")
	_check(main.ui_state == "over" and main.battle.over, "《%s》应打完并进入结算，停在 %s，第 %d 回合" % [level_name, main.ui_state, main.battle.round_no])
	_check(main.end_center.visible, "结束后应显示胜负面板")
	_check_sync("《%s》结束时" % level_name)
	return {"rounds": main.battle.round_no, "text": main.end_label.text}


## 鼠标停在技能、敌人身上时的"会打到谁"预览。自己用的技能、打一个的技能、要选目标的技能各走一遍
func _test_preview() -> void:
	_reset_roster()
	await _open_level("横排")
	await _place("guanyu", 1, 1)
	await _place("huangzhong", 2, 2)
	await _click(main.start_btn)
	var guard := 0
	while main.ui_state != "pick_unit" and guard < 400:
		await process_frame
		guard += 1
	await _click_unit(main.battle.grid[main.Battle.PLAYER][1][1])       # 关羽
	_check(main.ui_state == "pick_info" and main.viewing_unit.def_id == "guanyu", "点关羽后应先看他的信息，停在 %s" % main.ui_state)
	_check(main.hud.go_btn.visible, "能出手的我方武将，信息面板上应有「出手」按钮")
	await _click(main.hud.go_btn)
	_check(main.ui_state == "pick_skill" and main.selected_unit.def_id == "guanyu", "点「出手」后应进入选技能，停在 %s" % main.ui_state)
	main._on_skill_hover("wusheng")                                      # 用在自己身上的技能：场上没有目标可标
	_check(main._preview.is_empty(), "武圣没有目标，不应标出会被打到的格子")
	main._on_skill_hover("nuzhan")                                       # 怒斩：标出同排最前面的敌人
	var expect = main.battle.frontmost(main.Battle.ENEMY, 1)
	_check(main._preview.size() == 1 and main._preview.has(expect), "怒斩应预览到同排最前面的 %s" % expect.name)
	_check(main.cell_btns[main.Battle.ENEMY][1][expect.col].mode == "target", "会被打到的格子应标成目标色")
	main._on_skill_unhover("nuzhan")
	_check(main._preview.is_empty() and main.cell_btns[main.Battle.ENEMY][1][expect.col].mode != "target", "鼠标移开后应取消标记")
	# 一直替玩家走，直到轮到黄忠选技能
	while main.ui_state != "over" and guard < 8000:
		await process_frame
		guard += 1
		if main.ui_state == "pick_skill" and main.selected_unit.def_id == "huangzhong":
			break
		if main.ui_state == "pick_unit" or main.ui_state == "pick_info" or main.ui_state == "pick_skill" or main.ui_state == "pick_target":
			await _auto_step(guard)
	_check(main.ui_state == "pick_skill" and main.selected_unit.def_id == "huangzhong", "应轮到黄忠选技能，停在 %s" % main.ui_state)
	main._on_skill_hover("liegong")
	_check(not main._preview.is_empty(), "猎弓停在技能上时应预览到目标")
	main._on_skill_pressed("liegong")
	_check(main.ui_state == "pick_target", "猎弓有好几列可打，应让玩家选目标，停在 %s" % main.ui_state)
	var foe = main.battle.alive_units(main.Battle.ENEMY)[0]
	var cell = main.cell_btns[main.Battle.ENEMY][foe.row][foe.col]
	main._on_cell_hover(cell)
	_check(main._preview.size() == main.battle.col_units(main.Battle.ENEMY, foe.col).size(), "停在敌人身上，应标出他那一列的所有人")
	_check(cell.mode == "target", "鼠标停着的敌人应标成目标色，实际 %s" % cell.mode)
	main._on_cell_unhover(cell)
	_check(main._preview.is_empty(), "鼠标移开后应取消标记")
	await _click(_find_button(main.hud, "返回"))
	_check(main.ui_state == "pick_skill", "选目标时点「返回」应回到选技能，停在 %s" % main.ui_state)
	main._to_select()


## 左上角的加速按钮：×1 → ×2 → ×4 → ×1
func _test_speed() -> void:
	var steps: Array = [["速度 ×2", 2.0], ["速度 ×4", 4.0], ["速度 ×1", 1.0]]
	for s in steps:
		await _click(main.speed_btn)
		_check(main.speed_btn.text == s[0] and is_equal_approx(Engine.time_scale, s[1]),
			"点加速后应是 %s，实际 %s（%s）" % [s[0], main.speed_btn.text, Engine.time_scale])
	Engine.time_scale = 40.0


func _test_end_buttons() -> void:
	_reset_roster()
	var order: Array = main.data.battle_order
	await _play("初阵", [["guanyu", 0, 2], ["zhangfei", 1, 1]])
	_check(main.next_btn.visible, "第一关打完后应有「下一关」")
	await _click(main.next_btn)
	_check(main.ui_state == "setup" and main.battle_id == order[1] and main.setup_units.is_empty(), "点「下一关」应进入下一关的布阵")
	await _play("初阵", [["guanyu", 0, 2], ["zhangfei", 1, 1]])
	await _click(_find_button(main.end_center, "再来一局"))
	_check(main.ui_state == "setup" and main.battle_id == order[0] and main.setup_units.is_empty(), "点「再来一局」应回到同一关的布阵")
	# 最后一关：0 人上阵直接判负，不应有「下一关」
	await _open_level(main.data.battles[order[order.size() - 1]]["name"])
	await _click(main.start_btn)
	for i in 200:
		if main.ui_state == "over":
			break
		await process_frame
	_check(main.ui_state == "over" and main.end_label.text == "失败", "最后一关 0 人上阵应判负")
	_check(not main.next_btn.visible, "最后一关不应有「下一关」")
	await _click(_find_button(main.end_center, "返回选关"))
	_check(main.ui_state == "select" and main.select_layer.visible, "点「返回选关」应回到选关界面")


## roguelike 状态继承：打完一场，活着的人带着战后的血、甲、加成进下一场布阵
## 永久死亡：阵亡的武将从名单、武将池、图鉴里消失；没上场的武将状态原样保留
func _test_permadeath() -> void:
	_reset_roster()
	main.team_state = [{"general": "zhaoyun", "hp": 99, "armor": 9, "dmg_bonus": 5, "speed": 31}]
	await _open_level("初阵")
	await _place("zhangfei", 1, 1)
	# 只有张飞上阵（速 15 < 敌方关羽 20，敌方先手打他）；开战前把张飞改成 1 血：必死于第一手
	for u in main.battle.units:
		if u.side == main.Battle.PLAYER:
			u.hp = 1
			u.armor = 0
	await _click(main.start_btn)
	var guard := 0
	while main.ui_state != "over" and guard < 4000:
		await process_frame
		guard += 1
	_check(main.ui_state == "over" and main.end_label.text == "失败",
		"张飞应阵亡并判负，实际停在 %s「%s」" % [main.ui_state, main.end_label.text])
	_check(not main.owned_generals.has("zhangfei") and main.owned_generals.size() == 4,
		"阵亡的张飞应从拥有名单消失，实际 %s" % str(main.owned_generals))
	_check(main.team_state.size() == 1 and main.team_state[0]["general"] == "zhaoyun" and int(main.team_state[0]["hp"]) == 99,
		"没上场的赵云状态应原样保留，实际 %s" % str(main.team_state))
	var zhang_card: Button = main.pool_btns[main.hud.pool_ids.find("zhangfei")]
	_check(not zhang_card.visible, "阵亡武将的卡片应从武将池里隐藏")
	await _click(_find_button(main.end_center, "返回选关"))
	main._to_map()
	main._to_roster()
	_check(main.roster_avatars.size() == 4, "图鉴选将栏应只剩 4 人，实际 %d" % main.roster_avatars.size())
	main._close_roster()
	_reset_roster()


## 全军覆没：唯一的武将上阵阵亡 → 失败面板只报「血量耗尽」、没有按钮 →
## 停两秒自动弹冒险总览（最终队伍 + 道具）→「返回标题」清掉当前档位回存档界面
func _test_run_death() -> void:
	_reset_roster()
	main.owned_generals = ["guanyu"]   # 只有关羽：他一死冒险就结束
	main.hud.rebuild_pool()
	main.team_state = []
	main.slot_index = 2
	SaveSystem.save_slot(2, {"version": 1, "saved_at": "t", "map_id": "zhengdao", "pos": [4, 2],
		"fog": [], "done": [], "boss_defeated": false, "owned": ["guanyu"], "team_state": [], "items": {}})
	_check(not SaveSystem.load_slot(2).is_empty(), "测试前置：档位二应先有档")
	await _open_level("初阵")
	await _place("guanyu", 1, 1)
	for u in main.battle.units:
		if u.side == main.Battle.PLAYER:
			u.hp = 1
			u.armor = 0
	await _click(main.start_btn)
	var guard := 0
	while main.ui_state != "over" and guard < 20000:
		await process_frame
		guard += 1
		if main.ui_state == "pick_unit" or main.ui_state == "pick_info" or main.ui_state == "pick_skill" or main.ui_state == "pick_target":
			if not await _auto_step(guard):
				break
	_check(main.ui_state == "over" and main.end_label.text == "失败", "全灭应判负，实际停在 %s「%s」" % [main.ui_state, main.end_label.text])
	_check(main.hud.end_info.text.contains("血量耗尽"), "失败面板应写明血量耗尽：%s" % main.hud.end_info.text)
	_check(not main.hud.again_btn.visible and not main.hud.next_btn.visible and not main.hud.home_btn.visible and not main.hud.map_btn.visible,
		"全灭的失败面板不应有任何按钮")
	_check(main.owned_generals.is_empty(), "全灭后拥有名单应为空，实际 %s" % str(main.owned_generals))
	_check(main._final_squad.size() == 1 and main._final_squad[0]["id"] == "guanyu" and not main._final_squad[0]["alive"],
		"总览快照应记下阵亡的关羽，实际 %s" % str(main._final_squad))
	# 失败面板停两秒（40 倍速下很快）自动弹总览
	guard = 0
	while not main.summary_layer.visible and guard < 4000:
		await process_frame
		guard += 1
	_check(main.summary_layer.visible, "停两秒后应自动弹出冒险总览")
	_check(not main.summary_squad_box.get_children().is_empty(), "总览应列出最终队伍的武将")
	_check(main.summary_items_label.text.contains("没有获得道具"), "没有道具时道具栏应说明：%s" % main.summary_items_label.text)
	await _click(_find_button(main.summary_layer, "返回标题"))
	await _settle(3)
	_check(main.ui_state == "slots" and SaveSystem.load_slot(2).is_empty(),
		"点「返回标题」应清掉档位二并回存档界面，停在 %s" % main.ui_state)
	# 收尾：恢复名单，别影响后面的测试
	main.slot_index = -1
	main.owned_generals = ["guanyu"]
	main.hud.rebuild_pool()


func _test_inherit() -> void:
	_check(main.run_mode == "roguelike", "runMode 默认应是 roguelike，实际 %s" % main.run_mode)
	_reset_roster()   # 从满状态开始：前面的测试把这两个人打残了会影响这场的结果
	await _play("初阵", [["guanyu", 0, 2], ["zhangfei", 1, 1]])
	var survivors := {}
	for u in main.battle.units:
		if u.side == main.Battle.PLAYER and u.alive:
			survivors[u.def_id] = {"hp": u.hp, "armor": u.armor, "dmg_bonus": u.dmg_bonus, "speed": u.speed}
	_check(not survivors.is_empty(), "初阵两个人打一个关羽，应有人活着")
	_check(main.team_state.size() == survivors.size(), "结算后队伍状态应记下 %d 名幸存者，实际 %d" % [survivors.size(), main.team_state.size()])
	await _open_level("初阵")
	var spots := [[0, 2], [1, 1]]
	var i := 0
	for id in survivors:
		await _place(id, spots[i][0], spots[i][1])
		var cell = main.cell_btns[main.Battle.PLAYER][spots[i][0]][spots[i][1]]
		var s: Dictionary = survivors[id]
		_check(cell.unit != null and cell.shown_hp == s["hp"] and cell.shown_armor == s["armor"],
			"%s 布阵时应继承上一场状态：画面 血%d 甲%d，应 血%d 甲%d" % [id, cell.shown_hp, cell.shown_armor, s["hp"], s["armor"]])
		var st: Dictionary = main.team_state[i]
		_check(st["general"] == id and st["hp"] == s["hp"] and st["dmg_bonus"] == s["dmg_bonus"],
			"队伍状态里的 %s 应是战后数值，实际 %s" % [id, str(st)])
		# 武将池卡片应是当前状态：血量数字、血条跟着走，带伤的金色标出；卡片上不再有技能文字
		var card: Button = main.pool_btns[main.owned_generals.find(id)]
		var hp_num: Label = card.get_node("hp_num")
		_check(hp_num.text == str(s["hp"]), "武将池 %s 应显示当前血量 %d，实际「%s」" % [id, s["hp"], hp_num.text])
		var full: Dictionary = main.data.generals[id]
		if s["hp"] < int(full["hp"]):
			_check(hp_num.get_theme_color("font_color") == main.hud.PixelSkin.GOLD, "带伤的 %s 血量数字应标金色" % id)
			var ratio := float(s["hp"]) / float(int(full["hp"]))
			var want: Color = main.hud.PixelSkin.GREEN if ratio > 0.5 else (main.hud.PixelSkin.GOLD if ratio > 0.25 else main.hud.PixelSkin.RED)
			var fill: ColorRect = card.get_node("hp_bar/hp_fill")
			_check(fill.color == want, "%s 的血条颜色应跟着比例走" % id)
		for sk_id in full["skills"]:
			var sk: Dictionary = main.data.skills[sk_id]
			var leaked := ""
			for child in card.get_children():
				if child is Label and child.text.contains(sk["name"]):
					leaked = sk["name"]
			_check(leaked == "", "武将池 %s 卡片上不应显示技能文字「%s」" % [id, leaked])
		i += 1
	# 没上过场的人照旧满状态上场：血量数字是原始值，血条拉满，穿/速标签都在
	var zh_card: Button = main.pool_btns[main.owned_generals.find("zhaoyun")]
	var zh_hp: Label = zh_card.get_node("hp_num")
	var zh_full: int = int(main.data.generals["zhaoyun"]["hp"])
	_check(zh_hp.text == str(zh_full), "没上过场的武将血量数字应是原始值，实际「%s」" % zh_hp.text)
	var zh_fill: ColorRect = zh_card.get_node("hp_bar/hp_fill")
	_check(zh_fill.size.x == 62 and zh_fill.color == main.hud.PixelSkin.GREEN, "满状态的血条应拉满且是绿色")
	var zh_pen: Label = zh_card.get_node("pen_label")
	var zh_spd: Label = zh_card.get_node("spd_label")
	_check(zh_pen.text == "穿%d" % int(main.data.generals["zhaoyun"]["pen"]), "穿甲数字缺失，实际「%s」" % zh_pen.text)
	_check(zh_spd.text == "速%d" % int(main.data.generals["zhaoyun"]["speed"]), "速度数字缺失，实际「%s」" % zh_spd.text)
	await _place("zhaoyun", 2, 0)
	var fresh = main.cell_btns[main.Battle.PLAYER][2][0].unit
	_check(fresh != null and fresh.hp == int(main.data.generals["zhaoyun"]["hp"]), "没上过场的武将应满状态上场")
	main._to_select()


## 拆了件的武将（关羽）：格子里和展示区都是会做动作的 Actor（scripts/actor.gd）；
## 出手时格子和展示区一起动；敌方镜像；阵亡动画放完这一格变空。画面好不好看另有截图脚本，这里只查状态对不对
func _test_actor() -> void:
	_reset_roster()
	await _open_level("初阵")
	await _place("guanyu", 1, 1)
	await _place("zhangfei", 1, 0)
	var mine = main.cell_btns[main.Battle.PLAYER][1][1]
	var other = main.cell_btns[main.Battle.PLAYER][1][0]
	_check(mine.actor.is_rig and mine.actor.parts.size() == 3 and mine.actor.weapon != null,
		"关羽应按拆件显示（两条手臂、胡子会动，手里有刀），实际部件 %d 个" % mine.actor.parts.size())
	_check(not other.actor.is_rig, "张飞没有拆件，应显示一整张图")
	_check(not mine.actor.flipped and mine.actor.figure.position == Vector2.ZERO, "我方关羽应朝右、不偏移")

	await _click(main.start_btn)
	var guard := 0
	while main.ui_state != "pick_unit" and guard < 4000:
		await process_frame
		guard += 1
	_check(main.ui_state == "pick_unit", "开战后应轮到我方选武将，停在 %s" % main.ui_state)
	var foe = main.cell_btns[main.Battle.ENEMY][1][1]
	_check(foe.unit != null and foe.unit.def_id == "guanyu", "初阵的敌人应是关羽，站在中排中列")
	_check(foe.actor.is_rig and foe.actor.flipped and foe.actor.scale.x < 0.0
		and foe.actor.figure.position.is_equal_approx(Vector2(-foe.actor.canvas, 0)),
		"敌方关羽应镜像朝左，并且翻过来还落在自己的方框里")

	# 点关羽：展示区显示他。放武圣，格子里的小人和展示区一起做施法的动作
	var stage = main.hud.stage_actor
	await _click_unit(mine.unit)
	_check(main.ui_state == "pick_info" and main.viewing_unit == mine.unit, "点关羽后应先看他的信息，停在 %s" % main.ui_state)
	await _click(main.hud.go_btn)
	_check(main.ui_state == "pick_skill", "点「出手」后应进入选技能，停在 %s" % main.ui_state)
	_check(stage.visible and stage.id == "guanyu" and stage.is_rig and not stage.flipped and stage.box == Vector2(128, 128),
		"展示区应显示朝右的关羽（128 大小）")
	var cast_btn := _find_button(main.hud, "武圣")
	_check(cast_btn != null, "展示区应有「武圣」按钮")
	if cast_btn != null:
		# 这里不等帧（40 倍速下两帧就够放完一段动作）：按下的一瞬间紧接着看，格子里和展示区都应在做施法动作
		cast_btn.pressed.emit()
		_check(mine.actor.is_busy() and stage.is_busy(), "放武圣时，格子里和展示区的关羽都应在做施法动作")
	# 这一回合关羽出过手了。张飞和敌方照常出手，等下一回合又轮到关羽
	guard = 0
	while guard < 20000:
		await process_frame
		guard += 1
		if main.ui_state == "over" or (main.ui_state == "pick_unit" and main.battle.selectable_units().has(mine.unit)):
			break
		if main.ui_state == "pick_unit" or main.ui_state == "pick_info" or main.ui_state == "pick_skill" or main.ui_state == "pick_target":
			await _auto_step(guard)
	_check(mine.unit.dmg_bonus > 0, "武圣放完，关羽的伤害应加上去，实际 +%d" % mine.unit.dmg_bonus)
	_check(not mine.actor.is_busy() and not stage.is_busy(), "武圣放完，格子里和展示区的关羽应回到站姿")
	_check(mine.actor.weapon.position.distance_to(mine.actor._grip) < 1.5, "武圣放完，刀的握点应回到手上")

	# 怒斩
	_check(main.ui_state == "pick_unit", "下一回合应又轮到关羽出手，停在 %s" % main.ui_state)
	if main.ui_state == "pick_unit":
		await _click_unit(mine.unit)
		await _click(main.hud.go_btn)          # 信息面板上点「出手」才进选技能
		await _click(_find_button(main.hud, "怒斩"))
		guard = 0
		while main.ui_state != "pick_unit" and main.ui_state != "over" and guard < 20000:
			await process_frame
			guard += 1
		_check(foe.unit != null and foe.unit.hp < foe.unit.max_hp, "怒斩应打掉敌方关羽的血")
		_check(not mine.actor.is_busy() and mine.actor._weapon_swing == 0.0, "怒斩放完，刀应回到原位")
		_check(not foe.is_dying(), "敌方关羽没死，不应当在倒下")

	# 阵亡动画：放的过程中这一格就当是空的（规则上人已经没了），但不打断；放完干干净净
	var home: int = mine.get_index()
	main.battle.kill(mine.unit)
	mine.fall()
	_check(mine.is_dying() and mine.get_index() == mine.get_parent().get_child_count() - 1,
		"阵亡动画开始后，这一格应在倒下中，并挪到最后画")
	mine.sync(null)
	_check(mine.unit == null and mine.is_dying() and mine.rig.visible, "倒下途中这一格规则上已经空了，但动画不该被打断")
	guard = 0
	while mine.is_dying() and guard < 2000:
		await process_frame
		guard += 1
	_check(not mine.is_dying(), "阵亡动画应自己放完")
	_check(mine.unit == null and not mine.rig.visible, "阵亡动画放完，这一格应变空")
	_check(mine.get_index() == home, "阵亡动画放完，这一格应挪回原来的绘制顺序（第 %d 个），实际第 %d 个" % [home, mine.get_index()])
	_check(mine.actor.stand.rotation == 0.0 and is_equal_approx(mine.actor.figure.modulate.a, 1.0),
		"阵亡动画放完，下一次显示时应是站好的样子")

	# 没拆件的武将阵亡：还是老办法（转 90 度淡出），放完同样变空
	main.battle.kill(other.unit)
	other.fall()
	_check(other.is_dying(), "张飞阵亡也应有一段倒下的动画")
	guard = 0
	while other.is_dying() and guard < 2000:
		await process_frame
		guard += 1
	_check(not other.is_dying() and other.unit == null and not other.rig.visible, "张飞的阵亡动画放完，这一格应变空")
	main._to_select()


func _run() -> void:
	await process_frame
	await process_frame
	print("选关")
	await _test_select()
	print("地图")
	await _test_map()
	print("boss与通关")
	await _test_boss()
	print("存档")
	await _test_save()
	print("换图")
	await _test_map_switch()
	print("布阵操作")
	await _test_setup()
	print("重新布阵")
	await _test_restart()
	print("加速按钮")
	await _test_speed()
	print("目标预览")
	await _test_preview()
	print("结算面板上的按钮")
	await _test_end_buttons()
	print("永久死亡")
	await _test_permadeath()
	print("全军覆没")
	await _test_run_death()
	print("状态继承")
	await _test_inherit()
	print("武将动作")
	await _test_actor()
	print("每一关用鼠标完整打一遍")
	var plan := [
		["初阵", [["guanyu", 0, 2], ["zhangfei", 1, 1]]],
		["一字长蛇", [["huangzhong", 0, 0], ["machao", 1, 1], ["zhaoyun", 2, 2]]],
		["横排", [["machao", 0, 0], ["zhangfei", 1, 0], ["zhaoyun", 1, 1]]],
		["重甲", [["guanyu", 0, 0], ["huangzhong", 1, 0], ["zhaoyun", 2, 0]]],
		["疾风", [["zhaoyun", 0, 0], ["machao", 1, 0], ["guanyu", 2, 0]]],
		["散兵", [["guanyu", 0, 2], ["zhangfei", 1, 1], ["zhaoyun", 2, 0]]],
		["前盾后攻", [["zhaoyun", 0, 2], ["machao", 1, 0], ["zhangfei", 1, 1], ["huangzhong", 2, 0], ["guanyu", 2, 2]]],
		["决战", [["guanyu", 0, 2], ["zhangfei", 1, 0], ["zhaoyun", 2, 2], ["machao", 2, 0], ["huangzhong", 1, 1]]],
		["拦路黄巾兵", [["guanyu", 1, 1]]],
	]
	_check(plan.size() == main.data.battle_order.size(), "自检里的关卡清单和 battles.json 的关卡数不一致")
	for item in plan:
		_reset_roster()   # 每关独立：前面关卡打输的阵亡别影响这里的阵容
		var before := clicks
		var r: Dictionary = await _play(item[0], item[1])
		print("  《%s》：%s，%d 回合，鼠标点击 %d 次" % [item[0], r.text, r.rounds, clicks - before])
		await _click(_find_button(main.end_center, "返回选关"))
	_check(clicks > 150, "鼠标点击次数太少，流程可能没走到：%d" % clicks)
	print("RESULT: %s（失败 %d 项）" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(0 if fails == 0 else 1)
