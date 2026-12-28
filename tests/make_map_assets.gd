extends SceneTree
## 把 assets/map/src 里的原始贴图加工成游戏用的素材：抠白底、裁掉水印、切块、缩放。
## 源图是 2048×2048 的白底图（右下角有"豆包AI生成"水印）。
## 换了源图之后重跑：Godot --headless --path . -s tests/make_map_assets.gd
## 产出（assets/map/）：grass.png（地块顶面 200×100）、grass_side.png / grass_side_r.png
## （悬崖侧面 100×38，右版是镜像）、rock.png（宽 120）、cloud.png（宽 160）。

const SRC := "res://assets/map/src/"
const OUT := "res://assets/map/"
const WORK := 512          # 加工用的工作分辨率
const TOL := 18            # 判定"白底"的容差（每通道，0~255）


func _init() -> void:
	_grass()
	_simple("rock_src.png", "rock.png", 120)
	_simple("cloud_src.png", "cloud.png", 160)
	print("RESULT: DONE")
	quit(0)


## 地块：整块平台（草面 + 自带土层侧面）一起出。
## 游戏里每格画一整块、按行优先顺序画：先画的土沿会被后画的邻居草面盖住，
## 只剩岛缘两条边露出土层——悬崖自然成形，不需要单独切侧面。
## 贴图草面比标准 2:1 陡一点（约 1.74:1），切成 200×120 时纵向压到 2:1，肉眼看不出。
func _grass() -> void:
	var img := _load_keyed("grass_src.png")
	var box := _bbox(img)
	var out := img.get_region(box)
	out.resize(200, 120, Image.INTERPOLATE_NEAREST)
	out.save_png(OUT.path_join("platform.png"))
	print("platform.png %dx%d（源 %dx%d）" % [out.get_width(), out.get_height(), box.size.x, box.size.y])


## 岩石、云这类"整块"素材：抠底、裁边、按目标宽缩放
func _simple(src_name: String, out_name: String, target_w: int) -> void:
	var img := _load_keyed(src_name)
	var box := _bbox(img)
	var out := img.get_region(box)
	var target_h := int(round(float(target_w) * box.size.y / box.size.x))
	out.resize(target_w, target_h, Image.INTERPOLATE_NEAREST)
	out.save_png(OUT.path_join(out_name))
	print("%s %dx%d" % [out_name, out.get_width(), out.get_height()])


## 读源图 → 缩到工作分辨率 → 抹掉右下角水印 → 从四边泛洪抠掉白底
func _load_keyed(src_name: String) -> Image:
	var img := Image.load_from_file(ProjectSettings.globalize_path(SRC.path_join(src_name)))
	img.convert(Image.FORMAT_RGBA8)
	img.resize(WORK, WORK, Image.INTERPOLATE_LANCZOS)
	# 水印在右下角：整块抹成白（后面的抠底会把它当成背景删掉）
	img.fill_rect(Rect2i(int(WORK * 0.68), int(WORK * 0.86), WORK, WORK), Color(1, 1, 1))
	_key_white(img)
	return img


## 从图像四边泛洪：把连着边缘的"近白"像素都算作背景，透明掉。
## 云朵内部的高光被云身包着，泛洪够不到，不会被误删。
func _key_white(img: Image) -> void:
	@warning_ignore("integer_division")
	var w := img.get_width()
	@warning_ignore("integer_division")
	var h := img.get_height()
	var total := w * h
	var bg := PackedByteArray()
	bg.resize(total)
	var stack := PackedInt32Array()
	for x in w:
		stack.append(x)
		stack.append(total - w + x)
	@warning_ignore("integer_division")
	for y in h:
		stack.append(y * w)
		stack.append(y * w + w - 1)
	var head := 0
	while head < stack.size():
		var idx := stack[head]
		head += 1
		if bg[idx] == 1:
			continue
		var c := img.get_pixel(idx % w, idx / w)
		if c.r8 < 255 - TOL or c.g8 < 255 - TOL or c.b8 < 255 - TOL:
			continue
		bg[idx] = 1
		var x := idx % w
		if x > 0:
			stack.append(idx - 1)
		if x < w - 1:
			stack.append(idx + 1)
		if idx >= w:
			stack.append(idx - w)
		if idx < total - w:
			stack.append(idx + w)
	for i in total:
		if bg[i] == 1:
			img.set_pixel(i % w, i / w, Color(0, 0, 0, 0))


## 不透明像素的包围盒
func _bbox(img: Image) -> Rect2i:
	var w := img.get_width()
	var h := img.get_height()
	var minx := w
	var miny := h
	var maxx := -1
	var maxy := -1
	for y in h:
		for x in w:
			if img.get_pixel(x, y).a > 0.05:
				minx = mini(minx, x)
				maxx = maxi(maxx, x)
				miny = mini(miny, y)
				maxy = maxi(maxy, y)
	return Rect2i(minx, miny, maxx - minx + 1, maxy - miny + 1)
