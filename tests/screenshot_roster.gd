extends SceneTree
## 武将图鉴专项目检：入口显隐、初始拥有名单、真实鼠标点击开/关图鉴、详情排版截图。
## 会短暂弹出游戏窗口。运行：SHOT_DIR=<输出目录> Godot --path <工程目录> -s tests/screenshot_roster.gd

const MAIN = preload("res://scenes/main.tscn")

var main
var dir := ""
var fails := 0


func _initialize() -> void:
	dir = OS.get_environment("SHOT_DIR")
	main = MAIN.instantiate()
	root.add_child(main)
	_run()


func _check(ok: bool, what: String) -> void:
	if ok:
		return
	fails += 1
	print("FAIL：" + what)


## settle：截之前等几帧让排版稳定
func _shot(file_name: String, settle: int = 4) -> void:
	for i in settle:
		await process_frame
	var path: String = dir.path_join(file_name)
	root.get_texture().get_image().save_png(path)
	print("已保存 " + path)


func _settle(frames: int = 3) -> void:
	for i in frames:
		await process_frame


## 在某个位置按下、再松开鼠标左键。走完整事件链：按钮被别的控件挡住时这里会查出来
## （直接调 _to_roster/_close_roster 这类函数查不出遮挡，关闭按钮被盖住那次就是这么漏的）
func _tap(pos: Vector2) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.position = pos
	press.global_position = pos
	press.pressed = true
	root.push_input(press, true)
	# 按下和松开之间不要等帧：窗口是真的，这期间真实鼠标在窗口上动一下，发来的真实移动事件就会把这次按下取消掉，
	# 结果时过时不过。两个事件同一帧先后送进去，走的还是完整的事件链
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.position = pos
	release.global_position = pos
	release.pressed = false
	root.push_input(release, true)
	await process_frame


func _find_button(node: Node, text: String) -> Button:
	if node is Button and node.text == text:
		return node
	for child in node.get_children():
		var found := _find_button(child, text)
		if found != null:
			return found
	return null


func _run() -> void:
	await process_frame
	await process_frame
	_check(main.owned_generals == ["guanyu", "zhangfei", "zhaoyun", "machao", "huangzhong"],
		"初始拥有应为蜀国五将，实际 %s" % str(main.owned_generals))
	_check(main.roster_btn.visible, "地图页右下角应有武将入口")
	main._to_select()
	_check(not main.roster_btn.visible and not main.roster_layer.visible, "选关页不应出现武将入口和图鉴")
	main._to_map()
	_check(main.roster_btn.visible, "回到地图页武将入口应回来")

	# 真实点击右下角的武将入口：应打开全屏图鉴
	await _tap(main.roster_btn.get_global_rect().get_center())
	await _settle()
	_check(main.roster_layer.visible, "点武将入口应打开图鉴")
	await _shot("r0_guanyu.png")
	main._select_roster(2)
	await _shot("r1_zhaoyun.png")

	# 带伤带加成的状态：图鉴里应显示当前值（90/180 的血条、+10 的速度、伤害加成一行）
	main.team_state = [{"general": "machao", "hp": 90, "armor": 30, "dmg_bonus": 40, "speed": 35}]
	main._select_roster(3)
	var st: Dictionary = main._deploy_state("machao")
	_check(int(st["hp"]) == 90 and int(st["speed"]) == 35 and int(st["dmg_bonus"]) == 40,
		"图鉴的数值口径应和上阵一致（_deploy_state）")
	await _shot("r2_machao_wounded.png")

	# 真实点击右上角「关闭」：应关掉图鉴露出地图
	var close_btn: Button = _find_button(main.roster_layer, "关闭")
	_check(close_btn != null, "图鉴里应有「关闭」按钮")
	if close_btn != null:
		await _tap(close_btn.get_global_rect().get_center())
		await _settle()
	_check(not main.roster_layer.visible, "点「关闭」应关掉图鉴，露出地图")
	print("RESULT: %s（失败 %d 项）" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(0)
