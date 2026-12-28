extends SceneTree
## 选关界面专项目检：截图看武将合影、关卡按钮的排版。
## 会短暂弹出游戏窗口。运行：SHOT_DIR=<输出目录> Godot --path <工程目录> -s tests/screenshot_select.gd

const MAIN = preload("res://scenes/main.tscn")

var main
var dir := ""


func _initialize() -> void:
	dir = OS.get_environment("SHOT_DIR")
	main = MAIN.instantiate()
	root.add_child(main)
	_run()


func _shot(file_name: String, settle: int = 4) -> void:
	for i in settle:
		await process_frame
	var path: String = dir.path_join(file_name)
	root.get_texture().get_image().save_png(path)
	print("已保存 " + path)


func _run() -> void:
	await process_frame
	await process_frame
	main._to_select()
	await _shot("s0_select.png")
	quit(0)
