extends SceneTree
## 开窗口截几张图，用来检查画面排版：选关、布阵、选武将、选技能、选目标、战斗中、结算。
## 会短暂弹出游戏窗口。运行：SHOT_DIR=<输出目录> Godot --path <工程目录> -s tests/screenshot.gd

const MAIN = preload("res://scenes/main.tscn")
const LEVEL := "hengpai"      # 敌人全挤在中排，方便看范围攻击的目标预览

var main
var dir := ""


func _initialize() -> void:
	dir = OS.get_environment("SHOT_DIR")
	main = MAIN.instantiate()
	root.add_child(main)
	_run()


## settle：截之前等几帧让排版稳定。拍动画中间的瞬间时传 0，不然等完动画已经过去了
func _shot(file_name: String, settle: int = 4) -> void:
	for i in settle:
		await process_frame
	var path: String = dir.path_join(file_name)
	root.get_texture().get_image().save_png(path)
	print("已保存 " + path)


## 已经倒下去、还没消失的那一格（没有就返回 null）
func _falling():
	for side in 2:
		for r in 3:
			for c in 3:
				var cell = main.cell_btns[side][r][c]
				if not cell.is_dying():
					continue
				if cell.actor.is_rig:
					if absf(cell.actor.stand.rotation_degrees) > 70.0:      # 拆了件的：人倒到底了
						return cell
				elif absf(cell.rig.rotation_degrees) > 40.0:
					return cell
	return null


func _place(index: int, row: int, col: int) -> void:
	main._on_pool_pressed(index)
	main._on_cell_pressed(main.Battle.PLAYER, row, col)


## 替玩家走完一手：选武将 → 选技能 → 需要的话选目标
func _auto_step() -> void:
	match main.ui_state:
		"pick_unit":
			var pool: Array = main.battle.selectable_units()
			if not pool.is_empty():
				main._on_cell_pressed(pool[0].side, pool[0].row, pool[0].col)
		"pick_skill":
			main._on_skill_pressed(main.selected_unit.skills[0])
		"pick_target":
			var choice: Dictionary = main._choice_options(main._kind)[0]
			if choice.has("row"):
				var t = main.battle.row_units(main.Battle.ENEMY, choice.row)[0]
				main._on_cell_pressed(t.side, t.row, t.col)
			elif choice.has("col"):
				var t = main.battle.col_units(main.Battle.ENEMY, choice.col)[0]
				main._on_cell_pressed(t.side, t.row, t.col)
			else:
				main._on_cell_pressed(choice.ally.side, choice.ally.row, choice.ally.col)


func _run() -> void:
	await process_frame
	await process_frame
	Engine.time_scale = 4.0
	await _shot("shot0_map.png")

	main._open_level(LEVEL)
	await _shot("shot1_setup.png")
	main._on_pool_pressed(4)                              # 点一下黄忠：看空格子亮起来的样子
	await _shot("shot2_pool_picked.png")
	_place(0, 1, 1)       # 关羽
	_place(1, 1, 0)      # 张飞
	_place(4, 2, 2)      # 黄忠
	_place(3, 0, 2)      # 马超
	await _shot("shot3_deployed.png")

	main._start_battle()
	var guard := 0
	while guard < 5000 and not (main.banner_box.visible and main.banner_box.modulate.a >= 0.99):
		await process_frame
		guard += 1
	await _shot("shot3b_banner.png", 0)                  # "第 1 回合"的大字
	guard = 0
	while main.ui_state != "pick_unit" and guard < 5000:
		await process_frame
		guard += 1
	await _shot("shot4_pick_unit.png")

	# 一直替玩家走，直到轮到黄忠选技能
	while guard < 20000:
		await process_frame
		guard += 1
		if main.ui_state == "over":
			break
		if main.ui_state == "pick_skill" and main.selected_unit.def_id == "huangzhong":
			break
		if main.ui_state == "pick_target" or main.ui_state == "pick_skill" or main.ui_state == "pick_unit":
			_auto_step()
	await _shot("shot5_skills.png")
	var foe = main.battle.alive_units(main.Battle.ENEMY)[0]
	var foe_cell = main.cell_btns[foe.side][foe.row][foe.col]
	main._on_skill_hover("liegong")                      # 鼠标停在技能上的样子：会打到谁被标出来
	await _shot("shot6_skill_hover.png")
	main._on_skill_unhover("liegong")
	main._on_skill_pressed("liegong")
	if main.ui_state == "pick_target":
		main._on_cell_hover(foe_cell)                    # 选目标时，停在敌人身上看会打到谁
		await _shot("shot7_target_hover.png")
		main._on_cell_unhover(foe_cell)
		main._on_cell_pressed(foe.side, foe.row, foe.col)

	# 打到分出胜负为止，中途抓一张挨打的瞬间、一张倒下的瞬间
	var got_hit := false
	var got_death := false
	while main.ui_state != "over" and guard < 60000:
		await process_frame
		guard += 1
		_auto_step()
		if not got_hit and main.fx_layer.get_child_count() > 1:
			await _shot("shot8_hit.png", 0)
			got_hit = true
		if not got_death and _falling() != null:
			await _shot("shot9_death.png", 2)
			got_death = true
	await _shot("shot10_end.png")
	quit(0)
