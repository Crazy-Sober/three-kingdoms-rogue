extends RefCounted
## 特效用的小贴图：代码现画，不需要素材文件。都是白底 + 透明度，颜色由用它的节点染。
## 配合叠加混合（add_material）画在深色战场上，就是发光的效果。


static var _cache: Dictionary = {}


## 叠加混合：颜色往上加，越叠越亮
static func add_material() -> CanvasItemMaterial:
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	return m


## 一团柔和的光斑：红气的气息团、脚下冒的火星都用它
static func wisp_texture() -> Texture2D:
	if _cache.has("wisp"):
		return _cache["wisp"]
	var n := 32
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var d := Vector2(x + 0.5 - n / 2.0, y + 0.5 - n / 2.0).length() / (n / 2.0)
			var a := clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a))
	var tex := ImageTexture.create_from_image(img)
	_cache["wisp"] = tex
	return tex


## 刀光：以握点为圆心、刀身长度为半径的一道弧，画在部件画布同尺寸的图上。
## 弧的正中间对准刀刃（用的时候把这张图转到"刀的角度减 SLASH_HALF"），两头各伸出 SLASH_HALF 度：
## 顺时针那头是刀劈过去的前锋，最亮；逆时针那头是拖尾，渐暗。中间一线发白，两侧透出刀的颜色 edge。
## pivot、tip 是部件画布上的像素坐标（来自 rig.json）
const SLASH_HALF := 58.0
const SLASH_TAIL := 0.06                # 拖尾最末尾还剩多少亮度

static func slash_texture(pivot: Vector2, tip: Vector2, edge: Color, size: int = 256) -> Texture2D:
	var key := "slash|%s|%s|%s|%d" % [pivot, tip, edge.to_html(), size]
	if _cache.has(key):
		return _cache[key]
	var r0 := (tip - pivot).length()
	var dir0 := (tip - pivot).normalized()
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var v := Vector2(x + 0.5, y + 0.5) - pivot
			var t := (v.length() - (r0 - 34.0)) / 46.0        # 0 弧的内缘 → 1 外缘
			if t < 0.0 or t > 1.0:
				continue
			var ang := rad_to_deg(dir0.angle_to(v))           # 顺时针为正
			if absf(ang) > SLASH_HALF:
				continue
			var thick := sin(t * PI)                           # 中间厚、两边薄
			var lead := (ang + SLASH_HALF) / (2.0 * SLASH_HALF)   # 0 拖尾 → 1 前锋
			var a := thick * (SLASH_TAIL + (1.0 - SLASH_TAIL) * pow(lead, 1.25))
			var core := exp(-pow((t - 0.45) / 0.14, 2.0))
			var c := edge.lerp(Color.WHITE, clampf(core * (0.3 + 0.7 * lead), 0.0, 1.0))
			img.set_pixel(x, y, Color(c.r, c.g, c.b, clampf(a, 0.0, 1.0)))
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex


## 一缕气息：竖着的柔光，上头亮、下面拖着尾巴（红气的气息带用它，顺着环绕方向摆）
static func streak_texture() -> Texture2D:
	if _cache.has("streak"):
		return _cache["streak"]
	var w := 24
	var h := 48
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		var dy := (y + 0.5) / h                          # 0 上头 → 1 尾巴
		var fall: float = 1.0 - dy
		for x in w:
			var dx := (x + 0.5 - w / 2.0) / (w / 2.0)
			var across := 1.0 - dx * dx * (0.35 + dy)
			var a := clampf(across, 0.0, 1.0) * pow(fall, 0.8)
			img.set_pixel(x, y, Color(1, 1, 1, a * a))
	var tex := ImageTexture.create_from_image(img)
	_cache["streak"] = tex
	return tex


## 地上的一圈光：扁扁的椭圆环（横着放），用在脚底
static func ring_texture() -> Texture2D:
	if _cache.has("ring"):
		return _cache["ring"]
	var w := 128
	var h := 48
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var e := Vector2((x + 0.5 - w / 2.0) / (w / 2.0 - 2.0), (y + 0.5 - h / 2.0) / (h / 2.0 - 2.0)).length()
			var band := 1.0 - absf(e - 1.0) / 0.22
			if band > 0.0:
				img.set_pixel(x, y, Color(1, 1, 1, band * band))
	var tex := ImageTexture.create_from_image(img)
	_cache["ring"] = tex
	return tex
