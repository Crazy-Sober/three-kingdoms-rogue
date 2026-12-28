extends SceneTree
## 不开窗口，把一张截图的某一块裁出来放大，方便检查细节。
## 运行：SRC=<原图> DST=<输出图> X= Y= W= H= SCALE= Godot --headless --path <工程目录> -s tests/crop.gd

func _initialize() -> void:
	var src: String = OS.get_environment("SRC")
	var dst: String = OS.get_environment("DST")
	var rect := Rect2i(int(OS.get_environment("X")), int(OS.get_environment("Y")),
		int(OS.get_environment("W")), int(OS.get_environment("H")))
	var scale: int = int(OS.get_environment("SCALE")) if OS.get_environment("SCALE") != "" else 2
	var img: Image = Image.load_from_file(src).get_region(rect)
	img.resize(rect.size.x * scale, rect.size.y * scale, Image.INTERPOLATE_NEAREST)
	img.save_png(dst)
	print("已保存 " + dst)
	quit(0)
