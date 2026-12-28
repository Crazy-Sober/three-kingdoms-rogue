extends SceneTree
## 标题界面专项目检：启动停在标题页，截两张图——
##   t0_title.png     刚打开的样子（光晕应正盖住背景图里的「开始游戏」木牌）
##   t1_hover.png     鼠标悬在木牌上的样子（光晕应停在最亮、火星已在半空）
## 人眼对比两张图：光晕位置不对就调 main.gd _build_title 里的 plaque_img。
## 运行：SHOT_DIR=<输出目录> Godot --path <工程目录> -s tests/screenshot_title.gd

const MAIN = preload("res://scenes/main.tscn")

var main
var dir := ""


func _initialize() -> void:
	dir = OS.get_environment("SHOT_DIR")
	main = MAIN.instantiate()
	root.add_child(main)
	_run()


## settle：截之前等几帧，让排版、火星 preprocess 都稳定
func _shot(file_name: String, settle: int = 6) -> void:
	for i in settle:
		await process_frame
	var path: String = dir.path_join(file_name)
	root.get_texture().get_image().save_png(path)
	print("已保存 " + path)


func _run() -> void:
	await process_frame
	_check(main.ui_state == "title" and main.title_layer.visible, "启动应停在标题界面")
	await _shot("t0_title.png")
	# 模拟鼠标挪到木牌上：直接对隐形按钮发 entered 信号（截图脚本不开真鼠标）
	main.title_btn.mouse_entered.emit()
	await _shot("t1_hover.png", 12)
	print("RESULT: %s（失败 %d 项）" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(0 if fails == 0 else 1)


var fails := 0

func _check(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		print("  失败：" + message)
