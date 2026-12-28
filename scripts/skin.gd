extends RefCounted
## 皮肤：界面"长什么样"都集中在这一个文件里——字体、配色、边框。
## 以后换风格（比如换成立绘风格）主要改这里，布局和规则的代码尽量不动。


const FONT_PATH := "res://assets/fonts/fusion-pixel-12px-proportional-zh_hans.ttf"
const BASE_FONT_SIZE := 12      # 像素字体的原生大小。界面上只用它的整数倍：12、24、36。

# 配色：墨、羊皮纸、铜金、朱砂、玉、天青
const INK := Color("15141b")
const PANEL := Color("2a2738")
const PANEL_LIGHT := Color("3a3550")
const SLAB_PLAYER := Color("22352f")    # 我方格子的底色
const SLAB_ENEMY := Color("3a2326")     # 敌方格子的底色
const SLAB_EMPTY := Color("1c1a25")     # 空格子的底色
const EDGE_DARK := Color("0c0b10")
const EDGE_LIGHT := Color("565170")
const TEXT := Color("efe3c2")
const TEXT_DIM := Color("9a9384")
const GOLD := Color("e6b650")
const RED := Color("d6503c")
const GREEN := Color("49a86f")
const BLUE := Color("4f86c6")
const BUTTON := Color("3d5a8c")
const BUTTON_GREEN := Color("2f6b4a")
const BUTTON_GREY := Color("34313f")

# 各种状态给格子染的颜色（乘在格子底色上）
const TINT_SELECT := Color(1.5, 1.4, 0.85)     # 可以出手、已选中
const TINT_TARGET := Color(1.7, 0.75, 0.7)     # 将会被打到
const TINT_ACTED := Color(0.5, 0.5, 0.55)      # 已行动
const TINT_REST := Color(0.85, 0.65, 1.2)      # 休整中
const TINT_EMPTY := Color(0.75, 0.75, 0.8)     # 空格子压暗

static var _box_cache: Dictionary = {}


## 像素字体。找不到字体文件时，退回系统字体并关掉抗锯齿。
static func load_font() -> Font:
	if FileAccess.file_exists(FONT_PATH):
		var pixel := FontFile.new()
		pixel.load_dynamic_font(FONT_PATH)
		pixel.antialiasing = TextServer.FONT_ANTIALIASING_NONE
		pixel.hinting = TextServer.HINTING_NONE
		pixel.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
		return pixel
	var sys := SystemFont.new()
	sys.font_names = PackedStringArray(["Microsoft YaHei", "SimHei", "Noto Sans CJK SC"])
	sys.antialiasing = TextServer.FONT_ANTIALIASING_NONE
	return sys


static func make_theme() -> Theme:
	var t := Theme.new()
	t.default_font = load_font()
	t.default_font_size = 24
	# 鼠标停在东西上时弹出的说明框
	t.set_stylebox("panel", "TooltipPanel", box(PANEL_LIGHT))
	t.set_font("font", "TooltipLabel", t.default_font)
	t.set_font_size("font_size", "TooltipLabel", BASE_FONT_SIZE)
	t.set_color("font_color", "TooltipLabel", TEXT)
	return t


## 描边粗细跟着字号走：12 号字 1 像素，24 号字 2 像素。太粗会把笔画之间的缝糊死
static func outline_for(font_size: int) -> int:
	return maxi(1, roundi(float(font_size) / BASE_FONT_SIZE))


## 像素风的方角边框：最外一圈深色描边，上、左两边亮，下、右两边暗。
## 四角保留原样，中间拉伸，所以边框在任何尺寸下都是清晰的直角。
static func box(fill: Color) -> StyleBoxTexture:
	var key := fill.to_html()
	if _box_cache.has(key):
		return _box_cache[key]
	var img := Image.create(12, 12, false, Image.FORMAT_RGBA8)
	for y in 12:
		for x in 12:
			var c := fill
			if x == 0 or y == 0 or x == 11 or y == 11:
				c = EDGE_DARK
			elif x == 1 or y == 1:
				c = fill.lightened(0.22)
			elif x == 10 or y == 10:
				c = fill.darkened(0.28)
			img.set_pixel(x, y, c)
	var sb := StyleBoxTexture.new()
	sb.texture = ImageTexture.create_from_image(img)
	sb.set_texture_margin_all(3)
	sb.set_content_margin_all(6.0)
	_box_cache[key] = sb
	return sb


## 给按钮铺上像素边框和文字颜色
static func style_button(b: Button, fill: Color, font_size: int = 24) -> void:
	b.add_theme_stylebox_override("normal", box(fill))
	b.add_theme_stylebox_override("hover", box(fill.lightened(0.14)))
	b.add_theme_stylebox_override("pressed", box(fill.darkened(0.18)))
	b.add_theme_stylebox_override("disabled", box(fill.darkened(0.35)))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for item in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(item, TEXT)
	b.add_theme_color_override("font_disabled_color", TEXT_DIM)
	b.add_theme_font_size_override("font_size", font_size)


## 给一块面板铺上像素边框
static func style_panel(p: PanelContainer, fill: Color = PANEL) -> void:
	p.add_theme_stylebox_override("panel", box(fill))


## 一行带描边的文字，像素游戏里白字加黑边最清楚
static func label(rect: Rect2, font_size: int, align: int = HORIZONTAL_ALIGNMENT_LEFT, color: Color = TEXT, text: String = "") -> Label:
	var l := Label.new()
	l.position = rect.position
	l.size = rect.size
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", EDGE_DARK)
	l.add_theme_constant_override("outline_size", outline_for(font_size))
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


static func button(rect: Rect2, text: String, fill: Color, font_size: int, callback: Callable) -> Button:
	var b := Button.new()
	b.position = rect.position
	b.size = rect.size
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	style_button(b, fill, font_size)
	b.pressed.connect(callback)
	return b
