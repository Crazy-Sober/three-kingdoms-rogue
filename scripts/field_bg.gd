extends RefCounted
## 程序生成的像素战场背景：夜空、月亮、远山、地面。
## 先按 320×180 画一遍（正好是窗口的四分之一），再放大 4 倍显示，所以是干净的像素块。


const W := 320
const H := 180
const HORIZON := 80      # 地平线所在的行


static func make() -> Image:
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261226            # 固定种子：每次打开画面都一样

	# 天空：从上到下由深变浅
	var sky_top := Color("121222")
	var sky_low := Color("3b2c48")
	for y in HORIZON:
		var t := float(y) / float(HORIZON)
		for x in W:
			img.set_pixel(x, y, sky_top.lerp(sky_low, t))

	# 星星
	for i in 70:
		var x := rng.randi_range(0, W - 1)
		var y := rng.randi_range(0, 40)
		img.set_pixel(x, y, Color("8f86a8") if rng.randf() < 0.7 else Color("e6dcc0"))

	# 月亮：先画一个圆，再用天空色盖掉一块，剩下月牙。
	# 放在两块九宫格中间的那条空当里（换算到画面上大约是左上角往右 550、往下 100 的地方），别处都会被格子挡住
	_disc(img, 146, 34, 8, Color("e9dcae"))
	_disc(img, 142, 32, 7, sky_top.lerp(sky_low, 34.0 / float(HORIZON)))

	# 远山：两层，越近越深
	for layer in 2:
		var base: float = 58.0 if layer == 0 else 68.0
		var col := Color("262040") if layer == 0 else Color("1b1730")
		for x in W:
			var h := base - 8.0 * sin(x * 0.055 + layer * 2.1) - 4.0 * sin(x * 0.17 + layer) - 2.0 * sin(x * 0.41)
			for y in range(int(h), HORIZON):
				img.set_pixel(x, y, col)

	# 地面
	var earth := Color("1c1a26")
	for y in range(HORIZON, H):
		for x in W:
			img.set_pixel(x, y, earth)
	for x in W:
		img.set_pixel(x, HORIZON, Color("3a3350"))

	# 地面上的碎石和草
	for i in 460:
		var x := rng.randi_range(0, W - 1)
		var y := rng.randi_range(HORIZON + 2, H - 1)
		var r := rng.randf()
		if r < 0.4:
			img.set_pixel(x, y, Color("262332"))
		elif r < 0.75:
			img.set_pixel(x, y, Color("2b4636"))
			img.set_pixel(x, y - 1, Color("355a42"))
		else:
			img.set_pixel(x, y, Color("151320"))
	return img


static func _disc(img: Image, cx: int, cy: int, r: int, c: Color) -> void:
	for y in range(cy - r, cy + r + 1):
		for x in range(cx - r, cx + r + 1):
			var dx := x - cx
			var dy := y - cy
			if dx * dx + dy * dy <= r * r:
				img.set_pixel(x, y, c)
