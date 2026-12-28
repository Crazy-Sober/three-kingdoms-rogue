extends RefCounted
## 武将形象。优先用 assets/portraits/<武将id>.png；没有图片的武将，用代码现画一个像素小人顶着。
## 以后要换正式美术（包括立绘）：把图片按武将 id 命名放进 portraits 文件夹就会自动生效，不用改代码。


const SIZE := 16                  # 小人是 16×16 像素，显示时放大整数倍
const DIR := "res://assets/portraits/"

const OUTLINE := Color("14121a")
const METAL := Color("d8dde6")
const METAL_DARK := Color("8c95a6")
const GOLD := Color("e6b650")
const RED := Color("d6503c")
const WOOD := Color("8a5a34")
const HAIR := Color("22202a")
const WHITE := Color("f2f2ee")
const BOOT := Color("3a2a22")
const BLADE := Color("a9d6b0")

## 每个武将的外观：主色、镶边、头饰、胡子、武器……只影响长相，不影响数值
const LOOKS := {
	"hero":       {"main": "2f6f5e", "trim": "e6b650", "head": "hair",   "weapon": "sword",  "cape": "f2f2ee"},
	"guanyu":     {"main": "2f8f5b", "trim": "e6b650", "head": "wrap",   "beard": "long",  "weapon": "guandao", "skin": "c8442f"},
	"zhangfei":   {"main": "5a5866", "trim": "d6503c", "head": "wrap",   "beard": "long",  "weapon": "spear",   "skin": "b9855c", "bushy": true},
	"zhaoyun":    {"main": "dfe3ea", "trim": "4f86c6", "head": "helmet", "weapon": "spear",  "tassel": "f2f2ee"},
	"machao":     {"main": "f0f1ee", "trim": "e6b650", "head": "helmet", "weapon": "spear",  "tassel": "d6503c", "cape": "d6503c"},
	"huangzhong": {"main": "9a6b3c", "trim": "e6b650", "head": "helmet", "beard": "long",   "weapon": "bow",    "skin": "d8a878", "beard_color": "f2f2ee"},
	"zhangliao":  {"main": "3f5f9f", "trim": "d6503c", "head": "helmet", "beard": "short",  "weapon": "halberd"},
	"yuejin":     {"main": "4a6fb5", "trim": "d8dde6", "head": "helmet", "weapon": "sword",  "short": true},
	"yujin":      {"main": "2f4470", "trim": "8c95a6", "head": "full",   "weapon": "sword",  "broad": true},
	"zhanghe":    {"main": "6f8fc0", "trim": "4f86c6", "head": "helmet", "beard": "short",  "weapon": "sword",  "cape": "4a3a78"},
	"xuhuang":    {"main": "51708f", "trim": "e6b650", "head": "helmet", "beard": "short",  "weapon": "axe"},
	"huangjin":   {"main": "c9a227", "trim": "8a6d1f", "head": "wrap",   "weapon": "spear",  "short": true},
}

static var _cache: Dictionary = {}
static var _portrait_ids: Dictionary = {}   # 用了图片（而不是代码小人）的武将 id -> true
static var _part_cache: Dictionary = {}     # "武将/部件" -> 贴图
static var _rig_cache: Dictionary = {}      # 武将 id -> 拆件说明（没拆件的是空字典）


## 某个武将的形象：有图片用图片，没有就用代码画的像素小人
static func texture_for(id: String) -> Texture2D:
	if _cache.has(id):
		return _cache[id]
	var path := DIR + id + ".png"
	var img: Image = null
	if FileAccess.file_exists(path):
		img = Image.load_from_file(ProjectSettings.globalize_path(path))
	if img == null:
		img = _draw(LOOKS.get(id, {}))
		_portrait_ids[id] = false
	else:
		_portrait_ids[id] = true
		img.generate_mipmaps()   # 大图缩小显示时配合多级贴图才不发糊
	var tex := ImageTexture.create_from_image(img)
	_cache[id] = tex
	return tex


## 这名武将的形象是不是外部图片。先取一次 texture 保证查过 portraits 文件夹
static func is_portrait(id: String) -> bool:
	texture_for(id)
	return _portrait_ids.get(id, false)


## 该武将的形象在节点上该用的滤波：图片是大图缩小，走线性+多级贴图；
## 代码画的 16px 小人是放大显示，走 NEAREST 才保持像素锐利
static func filter_for(id: String) -> int:
	return CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if is_portrait(id) else CanvasItem.TEXTURE_FILTER_NEAREST


## 某个武将的拆件说明（assets/portraits/<id>_parts/rig.json）：各部件的叠放顺序、转轴，以及动作的角度。
## 没拆件的武将返回空字典。拆件是用 tools/portrait/ 里的工具从立绘切出来的，游戏运行时只读结果。
static func rig_for(id: String) -> Dictionary:
	if _rig_cache.has(id):
		return _rig_cache[id]
	var rig: Dictionary = {}
	var path := DIR + id + "_parts/rig.json"
	if FileAccess.file_exists(path):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			rig = parsed
	_rig_cache[id] = rig
	return rig


## 拆件里某一层的图。缺这个文件时返回 null（调用方要当心）
static func part_texture(id: String, part: String) -> Texture2D:
	var key := id + "/" + part
	if _part_cache.has(key):
		return _part_cache[key]
	var path := DIR + id + "_parts/" + part + ".png"
	var tex: Texture2D = null
	if FileAccess.file_exists(path):
		var img: Image = Image.load_from_file(ProjectSettings.globalize_path(path))
		if img != null:
			img.generate_mipmaps()
			tex = ImageTexture.create_from_image(img)
	_part_cache[key] = tex
	return tex


## 把一张图放进 w×h 的框里应该放大几倍。小图（像素画）只放大整数倍，保持清晰；
## 大图（外部立绘）允许缩小。
static func fit_scale(tex: Texture2D, box: Vector2) -> float:
	var w := float(maxi(1, tex.get_width()))
	var h := float(maxi(1, tex.get_height()))
	var s := minf(box.x / w, box.y / h)
	if w * 4.0 <= box.x and h * 4.0 <= box.y:
		s = floorf(s)
	return s


## 头顶上"轮到你出手"的小箭头
static func arrow_texture() -> Texture2D:
	if _cache.has("_arrow"):
		return _cache["_arrow"]
	var img := Image.create(11, 7, false, Image.FORMAT_RGBA8)
	for y in 7:
		for x in range(5 - (5 - y), 6 + (5 - y)):
			img.set_pixel(x, y, OUTLINE)
	for y in 6:
		for x in range(5 - (4 - y), 6 + (4 - y)):
			img.set_pixel(x, y, GOLD)
	var tex := ImageTexture.create_from_image(img)
	_cache["_arrow"] = tex
	return tex


# ---------- 代码画小人 ----------


static func _px(img: Image, x: int, y: int, c: Color) -> void:
	if x >= 0 and y >= 0 and x < SIZE and y < SIZE:
		img.set_pixel(x, y, c)


static func _rect(img: Image, x: int, y: int, w: int, h: int, c: Color) -> void:
	for yy in range(y, y + h):
		for xx in range(x, x + w):
			_px(img, xx, yy, c)


## 画一个正面站立、右手持械的小人。各部位的位置按"头顶那一行"推算，矮个武将整体往下错一行、身体短一截。
static func _draw(look: Dictionary) -> Image:
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var main: Color = Color(look.get("main", "6f6f7f"))
	var trim: Color = Color(look.get("trim", "e6b650"))
	var skin: Color = Color(look.get("skin", "e8b98a"))
	var top: int = 2 if look.get("short", false) else 1
	var torso_top: int = top + 6
	var torso_bottom: int = top + 8 if look.get("short", false) else top + 10
	var left: int = 1 if look.get("broad", false) else 2
	var right: int = 12 if left == 1 else 11
	var pole: int = right + 1          # 武器杆所在的列

	# 披风：画在最底下，只在身体两侧露出一条
	if look.has("cape"):
		_rect(img, left - 1, torso_top - 1, right - left + 3, torso_bottom - torso_top + 4, Color(look["cape"]).darkened(0.3))
	# 躯干：主色，右侧压暗一点做出体积；肩甲和腰带用镶边色
	_rect(img, left, torso_top, right - left + 1, torso_bottom - torso_top + 1, main)
	_rect(img, right - 1, torso_top + 1, 2, torso_bottom - torso_top, main.darkened(0.25))
	_rect(img, left, torso_top, 2, 1, trim)
	_rect(img, right - 1, torso_top, 2, 1, trim)
	_rect(img, left + 1, torso_bottom, right - left - 1, 1, trim)
	# 腿和靴子
	var lx: int = left + 2
	_rect(img, lx, torso_bottom + 1, 2, 2, main.darkened(0.45))
	_rect(img, lx + 3, torso_bottom + 1, 2, 2, main.darkened(0.45))
	_rect(img, lx - 1, torso_bottom + 3, 3, 1, BOOT)
	_rect(img, lx + 3, torso_bottom + 3, 3, 1, BOOT)
	# 头
	var hx: int = 4
	_rect(img, hx, top + 2, 6, 4, skin)
	_px(img, hx + 1, top + 3, HAIR)
	_px(img, hx + 4, top + 3, HAIR)
	# 头饰：都画成圆顶（上面一行窄、下面一行宽），最上面一粒是盔缨
	match look.get("head", "hair"):
		"wrap":
			_rect(img, hx, top, 6, 1, main.lightened(0.12))
			_rect(img, hx - 1, top + 1, 8, 1, main)
			_px(img, hx + 7, top + 2, main)
		"helmet":
			_rect(img, hx, top, 6, 1, METAL)
			_rect(img, hx - 1, top + 1, 8, 1, METAL_DARK)
			_px(img, hx + 2, top - 1, trim)
			_px(img, hx + 3, top - 1, trim)
		"full":
			_rect(img, hx, top, 6, 1, METAL)
			_rect(img, hx - 1, top + 1, 8, 2, METAL)
			_rect(img, hx - 1, top + 3, 1, 2, METAL_DARK)
			_rect(img, hx + 6, top + 3, 1, 2, METAL_DARK)
			_px(img, hx + 2, top + 3, METAL)
			_px(img, hx + 3, top + 3, METAL)
			_px(img, hx + 2, top - 1, trim)
			_px(img, hx + 3, top - 1, trim)
		_:
			_rect(img, hx, top, 6, 1, HAIR)
			_rect(img, hx - 1, top + 1, 8, 1, HAIR)
	# 胡子
	var beard: String = look.get("beard", "none")
	if beard != "none":
		var bc: Color = Color(look.get("beard_color", "22202a"))
		_rect(img, hx, top + 5, 6, 1, bc)
		if look.get("bushy", false):
			_rect(img, hx, top + 6, 6, 2, bc)
			_rect(img, hx + 1, top + 8, 4, 1, bc)
		elif beard == "long":
			_rect(img, hx + 1, top + 6, 4, 3, bc)
		else:
			_rect(img, hx + 1, top + 6, 4, 1, bc)
	# 握武器的手
	_px(img, right, torso_top + 2, skin)
	# 武器
	var x: int = pole
	var tip: int = maxi(top - 1, 0)
	match look.get("weapon", "sword"):
		"spear", "halberd":
			_rect(img, x, top, 1, torso_bottom + 2 - top, WOOD)
			_px(img, x, tip, METAL)
			_px(img, x + 1, top, METAL)
			if look.get("weapon", "") == "halberd":
				_px(img, x - 1, top, METAL)
				_px(img, x + 1, top + 1, METAL)
			if look.has("tassel"):
				_px(img, x - 1, top + 1, Color(look["tassel"]))
				_px(img, x - 1, top + 2, Color(look["tassel"]))
		"guandao":
			_rect(img, x, top + 2, 1, torso_bottom - top, WOOD)
			_px(img, x, tip, METAL)
			_rect(img, x - 1, top, 3, 1, METAL)
			_px(img, x, top + 1, BLADE)
			_px(img, x - 1, top + 2, RED)
		"sword":
			_rect(img, x, top + 2, 1, torso_top - top, METAL)
			_rect(img, x - 1, torso_top + 2, 3, 1, GOLD)
			_rect(img, x, torso_top + 3, 1, 2, WOOD)
		"axe":
			_rect(img, x, top, 1, torso_bottom + 2 - top, WOOD)
			_rect(img, x, tip, 3, 3, METAL)
			_rect(img, x + 2, tip, 1, 3, METAL_DARK)
		"bow":
			_rect(img, x + 1, top + 3, 1, 7, WOOD)
			_px(img, x, top + 2, WOOD)
			_px(img, x, top + 10, WOOD)
			_rect(img, x, top + 3, 1, 7, WHITE)
	return _outline(img)


## 给所有不透明像素的外面加一圈深色描边（4 个方向）
static func _outline(img: Image) -> Image:
	var out := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	for y in SIZE:
		for x in SIZE:
			if img.get_pixel(x, y).a > 0.0:
				out.set_pixel(x, y, img.get_pixel(x, y))
				continue
			var near := false
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nx: int = x + d.x
				var ny: int = y + d.y
				if nx >= 0 and ny >= 0 and nx < SIZE and ny < SIZE and img.get_pixel(nx, ny).a > 0.0:
					near = true
			if near:
				out.set_pixel(x, y, OUTLINE)
	return out
