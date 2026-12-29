extends SceneTree
## 关羽在真实战场上出手的连环画：走完整的界面流程（选将 → 按技能 → 按节奏演事件），
## 每隔一小会儿拍一张"战场中排 + 展示区"，用来看格子里的小人和展示区的大图是不是一起动、动得对不对。
## 会弹出游戏窗口。运行：SHOT_DIR=<输出目录> Godot --path <工程目录> -s tests/screenshot_battle_actor.gd
## 照片存在 SHOT_DIR/frames/ 里，用 tools/portrait/framesheet.py 或 pick.py 拼图。

const MAIN = preload("res://scenes/main.tscn")

const LEVEL := "chuzhen"       # 初阵：敌人只有一个关羽，正好对照着看两边
const STEP := 0.06             # 多久拍一张（秒）
const PL := 0                  # 我方

var main
var dir := ""
var manifest: Array = []
var fails := 0
var _full_saved := false


func _initialize() -> void:
	dir = OS.get_environment("SHOT_DIR")
	DirAccess.make_dir_recursive_absolute(dir.path_join("frames"))
	main = MAIN.instantiate()
	root.add_child(main)
	_run()


func _check(ok: bool, what: String) -> void:
	if ok:
		return
	fails += 1
	print("FAIL：" + what)


func _settle(frames: int = 3) -> void:
	for i in frames:
		await process_frame


## 等到主界面进入某个状态（最多等 seconds 秒）
func _wait_state(state: String, seconds: float = 30.0) -> bool:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while main.ui_state != state and Time.get_ticks_msec() < until:
		await process_frame
	return main.ui_state == state


func _place(id: String, row: int, col: int) -> void:
	main._on_pool_pressed(main.hud.pool_ids.find(id))
	main._on_cell_pressed(PL, row, col)


func _guanyu():
	for u in main.battle.alive_units(PL):
		if u.def_id == "guanyu":
			return u
	return null


## 拍一张：战场中排那一条（左右两边的关羽都在这一排）+ 下面的展示区（缩一半）。
## 位置按设计尺寸 1280×720 写，再乘上换算系数
func _grab() -> Image:
	var full: Image = root.get_texture().get_image()
	var k := full.get_width() / 1280.0          # 窗口可能比设计尺寸大：换算一下
	if not _full_saved:
		_full_saved = true
		full.save_png(dir.path_join("frames/_full.png"))     # 留一张整屏的，核对裁剪位置
		print("整屏 %d×%d，换算系数 %.3f" % [full.get_width(), full.get_height(), k])
	var cells := full.get_region(Rect2i(int(240 * k), int(222 * k), int(800 * k), int(158 * k)))
	var stage := full.get_region(Rect2i(int(592 * k), int(556 * k), int(672 * k), int(156 * k)))
	stage.resize(500, 116, Image.INTERPOLATE_BILINEAR)
	var out := Image.create(1000, 320, false, Image.FORMAT_RGBA8)
	out.blit_rect(cells, Rect2i(0, 0, cells.get_width(), cells.get_height()), Vector2i.ZERO)
	out.blit_rect(stage, Rect2i(0, 0, 500, 116), Vector2i(0, 204))
	return out


## 连拍 seconds 秒
func _roll(name: String, seconds: float) -> void:
	var t0 := Time.get_ticks_msec() / 1000.0
	var next := 0.0
	var index := 0
	while true:
		await process_frame
		var t := Time.get_ticks_msec() / 1000.0 - t0
		if t >= seconds:
			break
		if t < next:
			continue
		_grab().save_png(dir.path_join("frames/%s_%02d.png" % [name, index]))
		manifest.append([name, index, snappedf(t, 0.01)])
		index += 1
		next += STEP
	print("%s：%d 张" % [name, index])


## 替玩家把别人的一手走完：选武将 → 选技能 → 需要的话选目标（关羽留给下面手动点）
func _auto_step() -> void:
	match main.ui_state:
		"pick_unit":
			var pool: Array = main.battle.selectable_units()
			for u in pool:
				if u.def_id != "guanyu":
					main._on_cell_pressed(u.side, u.row, u.col)
					return
		"pick_info":
			main._on_go_pressed()            # 信息面板：点「出手」进选技能
		"pick_skill":
			if main.selected_unit.def_id != "guanyu":
				main._on_skill_pressed(main.selected_unit.skills[0])
		"pick_target":
			if main.selected_unit.def_id != "guanyu":
				var choice: Dictionary = main._choice_options(main._kind)[0]
				if choice.has("row"):
					var t = main.battle.row_units(main.Battle.ENEMY, choice.row)[0]
					main._on_cell_pressed(t.side, t.row, t.col)
				elif choice.has("col"):
					var t = main.battle.col_units(main.Battle.ENEMY, choice.col)[0]
					main._on_cell_pressed(t.side, t.row, t.col)
				else:
					main._on_cell_pressed(choice.ally.side, choice.ally.row, choice.ally.col)


## 不等待地让主界面去演一串事件
func _play(events: Array) -> void:
	await main._show_events(events)


func _run() -> void:
	await process_frame
	await process_frame
	Engine.time_scale = 1.0

	# ---------- 一、我方关羽先用武圣、再怒斩 ----------
	main._open_level(LEVEL)
	await _settle()
	_place("guanyu", 1, 1)
	_place("zhangfei", 1, 0)
	main._start_battle()
	_check(await _wait_state("pick_unit"), "开战后应当轮到我方选武将")
	await _settle()

	main._on_cell_pressed(PL, 1, 1)                  # 点关羽：打开他的信息面板
	await _settle()
	_check(main.ui_state == "pick_info" and main.hud.go_btn.visible, "点关羽应打开信息面板，上面有「出手」按钮")
	_check(main.hud.stage_actor.id == "guanyu", "信息面板应当显示关羽的立绘，实际 %s" % main.hud.stage_actor.id)
	_check(not main.hud.stage_actor.flipped, "展示区的关羽应当朝右")
	await _roll("a_info", 0.5)

	main._on_go_pressed()                            # 点「出手」：进选技能
	main._on_skill_pressed("wusheng")                # 武圣
	await _roll("b_cast", 2.8)
	var mine = _guanyu()
	_check(mine != null and mine.dmg_bonus > 0, "武圣放完，关羽的伤害应当加上去")
	_check(not main.cell_btns[PL][1][1].actor.is_busy(), "武圣放完，格子里的小人应当回到站姿")

	# 这一回合关羽已经出过手了。张飞和敌方照常出手，等下一回合又轮到关羽
	var guard := 0
	while guard < 200000:
		await process_frame
		guard += 1
		if main.ui_state == "pick_unit" and main.battle.selectable_units().has(mine):
			break
		_auto_step()
	_check(main.ui_state == "pick_unit" and main.battle.selectable_units().has(mine), "下一回合应当又轮到关羽出手")
	await _settle()
	main._on_cell_pressed(PL, 1, 1)
	main._on_go_pressed()                            # 信息面板上点「出手」
	main._on_skill_pressed("nuzhan")                 # 怒斩：默认目标，不用再点
	await _roll("c_slash", 2.4)
	var hurt := false
	for r in 3:
		for c in 3:
			var fc = main.cell_btns[1][r][c]
			if fc.unit != null and fc.unit.def_id == "guanyu" and fc.unit.hp < fc.unit.max_hp:
				hurt = true
	_check(hurt, "怒斩放完，敌方关羽应当掉血（现在是 %s 状态，战斗记录末尾：%s）" % [main.ui_state, main.hud.log_box.get_parsed_text().right(120)])

	# ---------- 二、敌方关羽出手，把我方关羽打死：看阵亡 ----------
	main._open_level(LEVEL)
	await _settle()
	_place("guanyu", 1, 1)                          # 只上关羽一个人：敌人只能打他
	main._start_battle()
	_check(await _wait_state("pick_unit"), "重新开战后应当轮到我方选武将")
	await _settle()
	mine = _guanyu()
	mine.hp = 1                                     # 只剩 1 点血：挨一下就倒
	var foe = main.battle.alive_units(1)[0]
	_check(foe.def_id == "guanyu", "初阵的敌人应当是关羽")
	var events: Array = main.battle.act(foe, "nuzhan", {})
	var kinds: Array = []
	for e in events:
		kinds.append(e.type)
	_check(events.size() == 3 and events[2].type == "death", "敌方关羽这一手应当把我方关羽打死，事件：" + str(kinds))
	var cell = main.cell_btns[PL][1][1]
	_play(events)                                  # 按平时的节奏演，同时连拍
	await _roll("d_death", 3.4)
	_check(not cell.is_dying(), "阵亡动画放完，这一格不应当还在「倒下中」")
	_check(cell.unit == null and not cell.rig.visible, "阵亡动画放完，这一格应当变空")
	_check(cell.get_index() < cell.get_parent().get_child_count() - 6, "阵亡动画放完，这一格应当挪回原来的绘制顺序")

	var f := FileAccess.open(dir.path_join("frames/_manifest.txt"), FileAccess.WRITE)
	for m in manifest:
		f.store_line("%s %d %.2f" % [m[0], m[1], m[2]])
	f.close()
	print("RESULT: " + ("PASS" if fails == 0 else "FAIL") + "（失败 %d 项）" % fails)
	quit(0 if fails == 0 else 1)
