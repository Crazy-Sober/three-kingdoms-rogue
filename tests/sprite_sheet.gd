extends SceneTree
## 不开窗口，把代码画的十个像素小人拼成一张图，用来检查长相。
## 运行：SHOT_DIR=<输出目录> Godot --headless --path <工程目录> -s tests/sprite_sheet.gd

const Sprites = preload("res://scripts/sprites.gd")
const GameData = preload("res://scripts/game_data.gd")


func _initialize() -> void:
	var data = GameData.new()
	var scale := 12
	var cols := 5                                       # 一行五个：上面一行蜀，下面一行魏
	var cell := Sprites.SIZE * scale + 8
	var sheet := Image.create(cell * cols, cell * 2, false, Image.FORMAT_RGBA8)
	sheet.fill(Color("22352f"))
	for i in data.general_order.size():
		var id: String = data.general_order[i]
		var img: Image = Sprites._draw(Sprites.LOOKS.get(id, {}))
		img.resize(Sprites.SIZE * scale, Sprites.SIZE * scale, Image.INTERPOLATE_NEAREST)
		@warning_ignore("integer_division")
		sheet.blit_rect(img, Rect2i(0, 0, img.get_width(), img.get_height()), Vector2i(cell * (i % cols), cell * (i / cols) + 4))
		print("%s %s" % [id, data.generals[id]["name"]])
	var path: String = OS.get_environment("SHOT_DIR").path_join("sprites.png")
	sheet.save_png(path)
	print("已保存 " + path)
	quit(0)
