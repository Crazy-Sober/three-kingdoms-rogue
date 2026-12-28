extends SceneTree
## 地图专项目检：小人落地、雾下岩石隐藏、"雾散石现"动画。会短暂弹出游戏窗口。
## 运行：SHOT_DIR=<输出目录> Godot --path <工程目录> -s tests/screenshot_map.gd

const MAIN = preload("res://scenes/main.tscn")

var main
var dir := ""


func _initialize() -> void:
	dir = OS.get_environment("SHOT_DIR")
	main = MAIN.instantiate()
	root.add_child(main)
	_run()


## settle：截之前等几帧让排版稳定。抓动画中间的瞬间时传 0
func _shot(file_name: String, settle: int = 4) -> void:
	for i in settle:
		await process_frame
	var path: String = dir.path_join(file_name)
	root.get_texture().get_image().save_png(path)
	print("已保存 " + path)


func _run() -> void:
	await process_frame
	await process_frame
	# 固定种子重生成一局，保证"雾下有岩石"的布局可复现
	var w = main.world_map
	w.rng.seed = 20261
	w.setup(main.data, "test01")   # 截的是 9×9 测试图：有雾有岩石的完整观感
	main.map_view._cloud_alpha.clear()   # 清掉旧浓度，让云直接到位，开局不闪
	main.map_view.rebuild_clouds()
	main.map_view.refresh()
	await _shot("m0_start.png")
	var rock := Vector2i(-1, -1)
	for r in w.size.x:
		for c in w.size.y:
			if w.is_rock(r, c) and w.has_fog(r, c):
				rock = Vector2i(r, c)
				break
	if rock.x < 0:
		print("这一局没有雾下岩石，只检查了开局画面")
		quit(0)
		return
	print("雾下岩石在 ", rock)
	# 模拟消雾（和 move() 里的内联逻辑一致）：直接翻标志位，视觉层自己跟着淡出
	w.fog[rock.x][rock.y] = false
	# 云 2.2/秒 淡出：约 0.25s 后岩石开始淡入、0.45s 完成；中途抓一张、结束后抓一张
	await create_timer(0.3).timeout
	await _shot("m1_midfade.png", 0)
	await create_timer(0.6).timeout
	await _shot("m2_revealed.png")
	quit(0)
