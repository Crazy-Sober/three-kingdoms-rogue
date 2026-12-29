extends RefCounted
## 程序生成的对战画面，按 1280×720 的原生分辨率直接画（不再是放大的像素块）：
## 上方是黄昏战场——落日、云霞、远山、城墙和城楼、城下对峙的两军；下方是纯色渐变的地面，
## 带着近疏远密的透视缝线，铺满整个画面。武将的影子和状态高亮不画在这里：
## 由 unit_cell.gd 用矢量画在格子上。地平线的高度取自 battle_stage.gd。

const W := 1280
const H := 720
const Stage = preload("res://scripts/battle_stage.gd")

# 剪影配色：越近越暗。城楼最暗，远山最浅，层次靠深浅拉开
const MOUNTAIN_FAR := Color("3c2236")
const MOUNTAIN_NEAR := Color("2c1828")
const WALL := Color("1c101c")
const TOWER := Color("150b17")
const WALL_LINE := Color("42232e")       # 墙头、砖缝：比墙体略亮的一线余晖
const ARMY_BACK := Color("2a1828")
const LANTERN := Color("d8904a")         # 城楼上的灯
const FLAG_LEFT := Color("2f5f46")       # 中线以左的军旗：绿（我方）
const FLAG_RIGHT := Color("9a3a2e")      # 中线以右的军旗：红（敌方）

# 地面：纯色渐变——地平线附近压暗、蒙着暮色，越近越暖越亮
const GROUND := [[0.0, Color("5c3f30")], [0.10, Color("73513a")], [0.5, Color("8a6648")], [1.0, Color("a8835b")]]
const HAZE := Color("b86a44")
const SKY := [[0.0, Color("140d22")], [0.42, Color("3a1f36")], [0.76, Color("7a3a30")], [1.0, Color("b45e3a")]]


static func _hz() -> int:
	return int(Stage.HORIZON_Y)


## 多段渐变：stops 是 [(位置 0~1, 颜色), ...]，按位置升序
static func _gradient(stops: Array, t: float) -> Color:
	t = clampf(t, 0.0, 1.0)
	for i in range(1, stops.size()):
		if t <= stops[i][0]:
			var span: float = maxf(0.0001, stops[i][0] - stops[i - 1][0])
			return (stops[i - 1][1] as Color).lerp(stops[i][1], (t - stops[i - 1][0]) / span)
	return stops[-1][1]


static func make() -> Image:
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	_draw_sky(img)
	_draw_mountains(img)
	_draw_wall(img)
	for tx in [150, 640, 1130]:
		_draw_tower(img, tx, tx == 640)
	_draw_army(img)
	_draw_smoke(img)
	_draw_ground(img)
	return img


# ---------- 天空与远景 ----------


## 黄昏天空：渐变、星、几道横向的云霞、半沉在城墙后的落日
static func _draw_sky(img: Image) -> void:
	var hz := _hz()
	for y in hz:
		img.fill_rect(Rect2i(0, y, W, 1), _gradient(SKY, float(y) / float(hz)))
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261228                 # 固定种子：每次打开画面都一样
	for i in 120:                       # 星：越靠上越亮
		var x := rng.randi_range(0, W - 1)
		var y := rng.randi_range(0, int(hz * 0.55))
		var k := 1.0 - float(y) / float(hz * 0.55)
		img.set_pixel(x, y, img.get_pixel(x, y).lerp(Color("e8dcc4"), 0.25 + 0.6 * k * rng.randf()))
	for i in 9:                         # 云霞：两头尖的横条，比天空略暗
		var cx := rng.randi_range(200, W - 200)   # 离两边至少 200：最长的云也不会画出画面
		var cy := rng.randi_range(int(hz * 0.18), int(hz * 0.86))
		var half_len := rng.randf_range(50.0, 170.0)
		var thick := rng.randi_range(1, 3)
		for dy in range(-thick, thick + 1):
			var f := sqrt(1.0 - pow(float(dy) / float(thick + 1), 2.0))
			var hl := int(half_len * f)
			var yy := cy + dy
			var a := 0.34 * f
			img.fill_rect(Rect2i(cx - hl, yy, hl * 2, 1), img.get_pixel(cx - hl, yy).lerp(Color("2a1430"), a))
	# 落日：外面一圈暖光，中间是半沉的日轮
	var cx := 640.0
	var cy := float(hz) + 10.0
	for y in range(maxi(0, hz - 150), hz):
		for x in range(430, 851):
			var d := Vector2(x - cx, (y - cy) * 1.15).length()
			var c := img.get_pixel(x, y)
			if d < 170.0:
				c = c.lerp(Color("e8804a"), 0.42 * pow(1.0 - d / 170.0, 2.0))
			if d < 44.0:
				var k := 1.0 - d / 44.0
				c = c.lerp(Color("f28a4c").lerp(Color("f8cc78"), k), clampf(k * 6.0, 0.0, 1.0))
			img.set_pixel(x, y, c)
	# 几只归鸟
	for b in [[492, 52], [516, 44], [790, 60], [812, 50], [828, 64]]:
		var bx: int = b[0]
		var by: int = b[1]
		var bc := Color("1a0f1c")
		for i in 3:
			img.set_pixel(bx - 1 - i, by + i, bc)
			img.set_pixel(bx + 2 + i, by + i, bc)


## 远山两层：中间低、两边高，把落日和城楼让出来
static func _draw_mountains(img: Image) -> void:
	var hz := _hz()
	for x in W:
		var s := pow(absf(float(x - 640.0)) / 640.0, 1.3)
		var h1 := 5.0 + 50.0 * s + 10.0 * sin(x * 0.0045 + 0.8) + 5.0 * sin(x * 0.013 + 2.0)
		img.fill_rect(Rect2i(x, hz - int(h1), 1, int(h1)), MOUNTAIN_FAR)
		var s2 := pow(absf(float(x - 640.0)) / 640.0, 1.6)
		var h2 := 1.0 + 22.0 * s2 + 6.0 * sin(x * 0.009 + 1.3) + 3.0 * sin(x * 0.027)
		var ih2 := maxi(1, int(h2))
		img.fill_rect(Rect2i(x, hz - ih2, 1, ih2), MOUNTAIN_NEAR)


## 城墙：横贯画面，墙头一圈垛口；砖缝和墙头有一线余晖
static func _draw_wall(img: Image) -> void:
	var hz := _hz()
	var top := hz - 24
	img.fill_rect(Rect2i(0, top, W, 24), WALL)
	for x in range(0, W, 18):           # 垛口：一齿一缺
		img.fill_rect(Rect2i(x, top - 7, 10, 7), WALL)
		img.fill_rect(Rect2i(x, top - 7, 10, 1), WALL_LINE)
	img.fill_rect(Rect2i(0, top, W, 1), WALL_LINE)
	img.fill_rect(Rect2i(0, top + 10, W, 1), WALL_LINE.lerp(WALL, 0.55))
	for x in range(0, W, 48):           # 砖缝
		img.fill_rect(Rect2i(x, top + 1, 1, 9), WALL_LINE.lerp(WALL, 0.55))
	for x in range(24, W, 48):
		img.fill_rect(Rect2i(x, top + 11, 1, 13), WALL_LINE.lerp(WALL, 0.55))


## 一座城楼：主体、两层上翘的屋檐、旗杆和军旗、两盏灯。big = 正中的那座，更高更大
static func _draw_tower(img: Image, cx: int, big: bool) -> void:
	var hz := _hz()
	var half := 30 if big else 22
	var top := hz - (46 if big else 36)
	img.fill_rect(Rect2i(cx - half, top, half * 2, hz - top), TOWER)
	for tier in [[top - 9, half + 14], [top - 24, half + 2]]:   # 两层屋檐：上窄下宽
		for dy in 9:
			var f := float(dy) / 8.0
			var w: float = (tier[1] as float) * (0.6 + 0.4 * f)
			if dy == 7:
				w += 4.0                                   # 檐角上翘：最宽的一行在倒数第二行
			elif dy == 8:
				w *= 0.86
			img.fill_rect(Rect2i(cx - int(w), tier[0] + dy, int(w) * 2, 1), TOWER)
		img.fill_rect(Rect2i(cx - int((tier[1] as float) * 0.62), tier[0], int((tier[1] as float) * 1.24), 1), WALL_LINE)
	img.fill_rect(Rect2i(cx - half + 10, top - 15, half * 2 - 20, 6), TOWER)   # 两层屋檐之间的楼身
	img.fill_rect(Rect2i(cx - 1, top - 50, 2, 26), TOWER)                      # 旗杆
	img.fill_rect(Rect2i(cx + 1, top - 49, 20, 10), FLAG_LEFT if cx < 640 else FLAG_RIGHT)
	img.fill_rect(Rect2i(cx + 1, top - 49, 20, 1), Color("d8b070"))             # 旗子上一线余晖
	for lx in [cx - 8, cx + 6]:                                               # 两盏灯
		img.fill_rect(Rect2i(lx, top + 8, 2, 3), LANTERN)


## 城下的两军：后排小而淡、前排大而暗，间隔竖着长矛；旗下插着两边的军旗
static func _draw_army(img: Image) -> void:
	var hz := _hz()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261229
	for rank in 2:
		var step := 9 if rank == 0 else 7
		var col := ARMY_BACK if rank == 0 else TOWER
		var head_y := hz - 13 if rank == 0 else hz - 10
		var x := 4 + rank * 4
		var n := 0
		while x < W:
			var j := rng.randi_range(-1, 1)
			img.fill_rect(Rect2i(x, head_y + j, 3, 3), col)                    # 脑袋
			img.fill_rect(Rect2i(x - 1, head_y + 3 + j, 5, hz - head_y - 3 - j), col)   # 肩膀到地面
			if n % 2 == 0:
				img.fill_rect(Rect2i(x + 4, head_y - 15 + j, 1, 15), col)      # 长矛
				img.set_pixel(x + 4, head_y - 17 + j, col)
			x += step
			n += 1
	for bx in [70, 260, 450, 830, 1020, 1210]:
		img.fill_rect(Rect2i(bx, hz - 42, 2, 42), TOWER)                        # 旗杆
		img.fill_rect(Rect2i(bx + 2, hz - 41, 16, 22), FLAG_LEFT if bx < 640 else FLAG_RIGHT)
		img.fill_rect(Rect2i(bx + 2, hz - 41, 16, 1), Color("d8b070"))


## 两道狼烟从城墙后升起：随风往右飘，越升越淡
static func _draw_smoke(img: Image) -> void:
	var hz := _hz()
	for i in 2:
		var sx := 330 + 620 * i
		for t in 78:
			var y := hz - 26 - t
			if y < 0:
				break
			var x := sx + int(9.0 * sin(t * 0.06 + i * 2.0) + t * 0.22)
			var w := 3 + int(t * 0.16)
			var a := 0.17 * (1.0 - float(t) / 78.0)
			for dx in w:
				var xx := x + dx
				img.set_pixel(xx, y, img.get_pixel(xx, y).lerp(Color("9a8a86"), a))


# ---------- 地面 ----------


## 纯色渐变的地面，铺满屏幕下半：地平线附近压暗并蒙上暮色，越近越暖越亮
static func _draw_ground(img: Image) -> void:
	var hz := _hz()
	for y in range(hz, H):
		var t := float(y - hz) / float(H - hz)
		var c := _gradient(GROUND, t)
		var near := float(y - hz)
		if near < 30.0:
			c = c.lerp(HAZE, pow(1.0 - near / 30.0, 1.6) * 0.5)
		img.fill_rect(Rect2i(0, y, W, 1), c)
	# 一道道横着的土纹：越近越疏，看着是整片往远处铺的地，但不改变武将和方砖的大小
	var y := hz + 14
	var gap := 14.0
	while y < H:
		var c := img.get_pixel(640, y).darkened(0.12)
		img.fill_rect(Rect2i(0, y, W, 1), img.get_pixel(640, y).lerp(c, 0.5))
		gap *= 1.22
		y += int(gap)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261230
	for i in 9000:                      # 土粒：亮暗各一半，近处更密
		var x := rng.randi_range(0, W - 1)
		var yy := hz + int(float(H - hz) * pow(rng.randf(), 0.75))
		var c := img.get_pixel(x, yy)
		img.set_pixel(x, yy, c.lightened(0.07) if rng.randf() < 0.5 else c.darkened(0.07))
	for i in 80:                        # 碎石：上亮下暗的小块
		var x := rng.randi_range(4, W - 8)
		var yy := hz + 24 + rng.randi_range(0, H - hz - 60)
		var w := rng.randi_range(2, 5)
		img.fill_rect(Rect2i(x, yy, w, max(1, w - 1)), Color("4a3a2e"))
		img.set_pixel(x, yy, Color("c0a07a"))
	for i in 70:                        # 枯草：三两根短竖线
		var x := rng.randi_range(6, W - 8)
		var yy := hz + 30 + rng.randi_range(0, H - hz - 70)
		var gc := img.get_pixel(x, yy).lerp(Color("4c5430"), 0.8)
		for b in [[0, 4], [-2, 2], [2, 3]]:
			img.fill_rect(Rect2i(x + (b[0] as int), yy - (b[1] as int), 1, b[1] as int), gc)
	# 中线：两军之间一条踩出来的浅色土道，从地平线到最近一排方砖脚下
	var end_y := int(Stage.ROW_FEET_Y[2]) + 14
	for yy in range(hz + 2, end_y):
		for x in range(637, 644):
			var a := 0.42 if x == 640 or x == 641 else (0.2 if x == 639 or x == 642 else 0.08)
			img.set_pixel(x, yy, img.get_pixel(x, yy).lerp(Color("d2b084"), a))
	# 地板的纵缝：从中线的消失点向下方张开，越近越宽——地面是往里延伸的一块，不是平板贴图
	for xb in [140, 280, 420, 560, 720, 860, 1000, 1140]:
		var steps := 30
		for i in steps + 1:
			var t := float(i) / float(steps)
			var yy := hz + 5 + t * float(H - hz - 6)
			var xx := 640.0 + (float(xb) - 640.0) * pow(t, 1.3)
			img.set_pixel(int(xx), int(yy), img.get_pixel(int(xx), int(yy)).darkened(0.09))
	# 左右两侧压暗一点，视线往中间收。用一条渐变条做混合，任何窗口大小下都没有硬边
	var strip := Image.create(220, 1, false, Image.FORMAT_RGBA8)
	for x in 220:
		strip.set_pixel(x, 0, Color(0.05, 0.02, 0.04, 0.30 * pow(1.0 - x / 220.0, 2.0)))
	var flipped := strip.duplicate()
	flipped.flip_x()
	for yy in range(hz, H):
		img.blend_rect(strip, Rect2i(0, 0, 220, 1), Vector2i(0, yy))
		img.blend_rect(flipped, Rect2i(0, 0, 220, 1), Vector2i(W - 220, yy))
