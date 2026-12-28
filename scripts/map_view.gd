extends Control
## 等距 2.5D 像素地图的画面：米色纸底的浮空岛、厚边悬崖、草地格、岩石、云雾、
## 出生点传送阵、事件图标、玩家小人。都在这里画和点。
## 规则在 scripts/world_map.gd，流程在 main.gd；这里只负责"看"和"点"。

signal tile_clicked(r: int, c: int)

const Sprites = preload("res://scripts/sprites.gd")

const TILE_W := 100.0
const TILE_H := 50.0
const THICK := 12.0                      # 兜底悬崖（没贴图时代码画的）的厚度
const TEX_DRAW_H := 60.0                 # 平台贴图的绘制高度：草面 50 + 土层 10
const ORIGIN := Vector2(640, 76)         # 格子 (0,0) 的逻辑中心（未放大）
const MAP_ZOOM := 1.29                   # 岛体放大倍数：整座岛（草面 51 ~ 悬崖底 518，高 467）刚好完整落进画面
const ISLAND_CENTER := Vector2(640, 284.5)   # 岛的包围盒中心（逻辑坐标）：上下尖 51 和 518 的中点
const VIEW_CENTER := Vector2(640, 360)   # 岛中心在屏幕上的落点：画面正中。信息条贴在屏幕最下面，不占中心
const MAP_DIR := "res://assets/map/"     # 贴图素材（assets 被 .gdignore，运行时读取）
const SPRITE := 32                       # 事件图标边长（16×16 放大 2 倍）
const BOSS := 64                         # boss 图标边长（16×16 放大 4 倍）：比小怪大一圈才看得出是 boss
const HERO := 48                         # 玩家小人边长（放大 3 倍）

# 亮色像素风配色：低饱和灰绿草地 + 米色纸底 + 厚重深色岩石，像素颗粒清晰、不做渐变
const PAPER := Color("d8d2c0")
const PAPER_LIT := Color("e4dfd0")
const GRASS_A := Color("9ab591")
const GRASS_B := Color("91ac85")
const GRASS_RIM_L := Color("c0d0b2")
const GRASS_RIM_D := Color("6d876c")
const TUFT := Color("7d9a78")            # 草丛
const FLOWER := Color("e9e6d5")          # 小花
const FLOWER_CORE := Color("cdbb8a")
const STONE := Color("8a9b88")           # 碎石
const STONE_LIT := Color("a8b8a4")
const CLIFF_L := Color("79926e")
const CLIFF_D := Color("5a7354")
const ISLAND_EDGE := Color("3f5340")
const ROCK_TOP := Color("7a9182")
const ROCK_L := Color("57705f")
const ROCK_D := Color("3f5649")
const ROCK_RIM := Color("27362d")
const ROCK_LIT := Color("9bb3a0")
const CLOUD := Color(0.96, 0.95, 0.9, 0.97)
const GOLD := Color("d3b268")
const PORTAL := Color("5f9e77")          # 出生点传送阵（入口）的颜色；boss 打败后的出口用 GOLD
const SHADOW := Color(0.15, 0.19, 0.13, 0.22)
const TILE_SIDE := Color("4d6153")       # 地块厚度侧面：比草地深的暗灰绿
const TILE_SIDE_D := Color("3e5044")

var world                       # WorldMap（scripts/world_map.gd）
var player: TextureRect         # 玩家小人（通用主角像素小人，先占位）
var icons: Dictionary = {}      # "行,列" -> TextureRect，明雷的敌人图标（只留当前图的：换图时 refresh 清场）
var boss_icon: TextureRect      # 本层 boss 的大图标（露脸时才画）
var _anim_time := 0.0           # 动画计时：传送阵脉冲用
var _cloud_alpha: Dictionary = {}   # Vector2i(行,列) -> 当前显示的云浓度 0~1，消雾时整团淡出
var _clouds: Array = []         # 装饰云的列表：{pos, scale, tile}，位置随机、可跨格，不和格子边框对齐
var _fog_rng := RandomNumberGenerator.new()   # 铺云专用的随机源，固定种子保证每局观感稳定
var _tex_platform: Texture2D    # 地块贴图（草面+自带土层悬崖）
var _tex_rock: Texture2D        # 岩石贴图
var _tex_cloud: Texture2D       # 云朵贴图
var _use_tex := false           # 三张贴图齐了就走贴图渲染，缺谁就整体退回代码画
var _assets_checked := false    # 素材只找一遍
var _feet_cache: Dictionary = {}   # 贴图 -> 最下一行不透明像素的 y，小人落地用


## 尝试加载 assets/map/ 下的贴图；放图即生效，删图退回代码画，规则层不受影响
func _load_assets() -> void:
	if _assets_checked:
		return
	_assets_checked = true
	_tex_platform = _load_tex("platform.png")
	_tex_rock = _load_tex("rock.png")
	_tex_cloud = _load_tex("cloud.png")
	_use_tex = _tex_platform != null and _tex_rock != null and _tex_cloud != null


func _load_tex(file_name: String) -> Texture2D:
	var path := ProjectSettings.globalize_path(MAP_DIR + file_name)
	if not FileAccess.file_exists(path):
		return null
	return ImageTexture.create_from_image(Image.load_from_file(path))


## 格子 (r, c) 的逻辑中心点（未放大）
func _tile_logical(r: int, c: int) -> Vector2:
	return ORIGIN + Vector2((c - r) * TILE_W / 2.0, (r + c) * TILE_H / 2.0)


## 逻辑坐标 → 屏幕坐标：把岛的包围盒中心放到画面正中（VIEW_CENTER），按 MAP_ZOOM 放大
func to_screen(p: Vector2) -> Vector2:
	return VIEW_CENTER + (p - ISLAND_CENTER) * MAP_ZOOM


## 格子 (r, c) 的中心点在屏幕上的位置（点击、小人和图标都用它）
func tile_pos(r: int, c: int) -> Vector2:
	return to_screen(_tile_logical(r, c))


## 让画面和地图的实际状态一致。规则那边改了什么，调这一下就全跟上了。
## 换图（通关传送、读档、开新局）也走这里：先把不属于当前图的东西清掉，再按当前图重画
func refresh() -> void:
	if world == null:
		return
	_load_assets()
	if player == null:
		player = TextureRect.new()
		player.texture = Sprites.texture_for("hero")
		player.texture_filter = Sprites.filter_for("hero")
		player.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		player.size = Vector2(HERO, HERO)
		player.stretch_mode = TextureRect.STRETCH_SCALE
		player.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(player)
	# 换图清场：icons 只增不减的话，上一张图的敌人图标会原样留在画面上（直道这种没有事件的图，
	# 上一张图的明雷会全部滞留）。不属于当前图事件的图标当场摘掉；恰好同在一格的留给下面的循环更新
	var live := {}
	for ev in world.def.get("events", []):
		live["%d,%d" % [ev["row"], ev["col"]]] = true
	for key in icons.keys():
		if not live.has(key):
			remove_child(icons[key])
			icons[key].queue_free()
			icons.erase(key)
	for ev in world.def.get("events", []):
		var key := "%d,%d" % [ev["row"], ev["col"]]
		var icon: TextureRect = icons.get(key)
		if icon == null:
			icon = TextureRect.new()
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.size = Vector2(SPRITE, SPRITE)
			icon.stretch_mode = TextureRect.STRETCH_SCALE
			icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(icon)
			icons[key] = icon
		var general: String = world.data.battles[ev["battle"]]["enemy"][0]["general"]
		icon.texture = Sprites.texture_for(general)
		icon.texture_filter = Sprites.filter_for(general)
		# 只有露在雾外、还没触发过的事件（明雷）亮着图标；触发即消失
		var show: bool = world.is_revealed_event(int(ev["row"]), int(ev["col"]))
		icon.visible = show
		if show:
			_place_grounded(icon, to_screen(_tile_logical(int(ev["row"]), int(ev["col"]))), 4.0)
	# 本层守关者：露脸时画图标（boss 比小怪大一圈，minion 样式同小怪）；被打败后换成出口格上的传送阵（在 _draw 里画）
	if world.has_boss():
		if boss_icon == null:
			boss_icon = TextureRect.new()
			boss_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			boss_icon.size = Vector2(BOSS, BOSS)
			boss_icon.stretch_mode = TextureRect.STRETCH_SCALE
			boss_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(boss_icon)
		var boss_general: String = world.data.battles[world.boss["battle"]]["enemy"][0]["general"]
		boss_icon.texture = Sprites.texture_for(boss_general)
		boss_icon.texture_filter = Sprites.filter_for(boss_general)
		boss_icon.size = Vector2(SPRITE, SPRITE) if world.boss_style() == "minion" else Vector2(BOSS, BOSS)
		var boss_show: bool = world.is_boss_revealed()
		boss_icon.visible = boss_show
		if boss_show:
			_place_grounded(boss_icon, to_screen(_tile_logical(world.boss_pos().x, world.boss_pos().y)), 4.0)
	elif boss_icon != null:
		boss_icon.visible = false   # 这张图没有守关者：上一张图露脸的守关者图标要收起来
	_place_grounded(player, to_screen(_tile_logical(world.pos.x, world.pos.y)), 2.0)
	queue_redraw()


## 贴图最下面一行"不透明像素"的 y（贴图坐标）。小人贴图底边往往有几行透明留白，
## 按矩形底边落地就会悬空，按脚底落地才踩得实
func _feet_row(tex: Texture2D) -> float:
	if _feet_cache.has(tex):
		return float(_feet_cache[tex])
	var bottom := float(tex.get_height())
	var img: Image = tex.get_image()
	if img != null:
		if img.is_compressed():
			img.decompress()
		var found := false
		for y in range(img.get_height() - 1, -1, -1):
			for x in img.get_width():
				if img.get_pixel(x, y).a > 0.2:
					bottom = float(y) + 1.0
					found = true
					break
			if found:
				break
	_feet_cache[tex] = bottom
	return bottom


## 把玩家小人和事件图标"钉"在格子上：贴图脚底对齐影子中心（ground_dy 是影子相对
## 格中心的下沉量）。scale=MAP_ZOOM、pivot 在底边中心（缩放时底边中心不动），
## 脚底最终 y = position.y + edge + (feet - edge) × MAP_ZOOM，反解出 position
func _place_grounded(node: TextureRect, center: Vector2, ground_dy: float) -> void:
	var edge: float = node.size.x
	var feet: float = _feet_row(node.texture) * (edge / float(node.texture.get_height()))
	node.pivot_offset = Vector2(edge / 2.0, edge)
	node.scale = Vector2(MAP_ZOOM, MAP_ZOOM)
	node.position = Vector2(center.x - edge / 2.0,
		center.y + ground_dy * MAP_ZOOM - edge - (feet - edge) * MAP_ZOOM)


# ---------- 画面 ----------


func _draw() -> void:
	if world == null:
		return
	_draw_backdrop()
	# 岛体整体放大 MAP_ZOOM 倍：screen = VIEW_CENTER + (逻辑 - ISLAND_CENTER) × 倍数
	# （拆成 平移 VIEW_CENTER - ISLAND_CENTER×倍数 + 缩放，和 to_screen 是同一个公式）
	draw_set_transform(VIEW_CENTER - ISLAND_CENTER * MAP_ZOOM, 0.0, Vector2(MAP_ZOOM, MAP_ZOOM))
	# 全局投影：一张垫在岛底下的大柔影，把整座岛"托"起来，增强悬浮沙盘感
	var gc := Vector2(640, 452)
	draw_colored_polygon(_ellipse(gc, 540, 150), Color(0.16, 0.19, 0.13, 0.10))
	draw_colored_polygon(_ellipse(gc + Vector2(0, 12), 460, 118), Color(0.16, 0.19, 0.13, 0.12))
	for r in world.size.x:
		for c in world.size.y:
			_draw_tile(r, c)
	if not _use_tex:   # 有贴图时土层是贴图自带的，不需要代码画悬崖
		for i in world.size.x:
			_draw_cliff(Vector2i(i, world.size.y - 1), 1)             # 岛的右下悬崖
			_draw_cliff(Vector2i(world.size.x - 1, i), -1)            # 岛的左下悬崖
	for d in world.DIRS:
		var t: Vector2i = world.pos + d
		if world.in_bounds(t.x, t.y) and not world.is_rock(t.x, t.y):
			var pts := _diamond(_tile_logical(t.x, t.y))
			draw_polyline(_closed(pts), Color(GOLD, 0.7), 3.0)    # 四邻里能走的格子描金边
	_draw_portal(_tile_logical(world.spawn.x, world.spawn.y), PORTAL)   # 出生点的入图传送阵
	# 击败守关者后，出口格上出现一个金色传送阵：踩上去传去下一张图（默认出口 = boss 原格，引导图另有 exit 定义）
	if world.boss_defeated:
		_draw_portal(_tile_logical(world.exit_pos().x, world.exit_pos().y), GOLD)
	_draw_shadows()
	_draw_clouds()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)   # 复位：纸底等背景不受放大影响


## 米色纸底，撒几块淡色斑当纸纹
func _draw_backdrop() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), PAPER)
	for i in 7:
		var x := 120.0 + 190.0 * i
		var y := 80.0 + 130.0 * (i % 3)
		draw_colored_polygon(_ellipse(Vector2(x, y), 170, 64), Color(PAPER_LIT, 0.45))
		draw_colored_polygon(_ellipse(Vector2(x + 80, y + 210), 130, 50), Color(PAPER_LIT, 0.35))


func _draw_tile(r: int, c: int) -> void:
	var center := _tile_logical(r, c)
	var pts := _diamond(center)
	var h := r * 131 + c * 17
	if _use_tex:
		# 地块厚度：草面下沿向等距下方压出两片暗灰绿侧面（先画侧面再画贴图，土沿正好压住接缝）。
		# 只多画这一条厚度带，不覆盖地面贴图；内部格子的部分照旧被后画的邻居盖住
		var side_l := PackedVector2Array([pts[3] + Vector2(0, 10), pts[2] + Vector2(0, 10),
			pts[2] + Vector2(0, 17), pts[3] + Vector2(0, 17)])
		var side_r := PackedVector2Array([pts[1] + Vector2(0, 10), pts[2] + Vector2(0, 10),
			pts[2] + Vector2(0, 17), pts[1] + Vector2(0, 17)])
		draw_colored_polygon(side_l, TILE_SIDE)
		draw_colored_polygon(side_r, TILE_SIDE_D)
		# 整块平台贴图：草面 + 自带土层。按行优先顺序画，内部格子的土沿会被后画的
		# 邻居草面盖住，只剩岛缘两条边露出土层——悬崖自然成形
		draw_texture_rect(_tex_platform, Rect2(center.x - TILE_W / 2.0, center.y - TILE_H / 2.0, TILE_W, TEX_DRAW_H), false)
		if world.is_rock(r, c):
			var ra := _rock_alpha(r, c)   # 雾下的岩石完全不画，云缝里也不露
			if ra > 0.01:
				# 岩石的接触阴影：向下偏一点、透明度压低，跟着岩石一起淡入
				draw_colored_polygon(_ellipse(center + Vector2(4, 14), 40, 16), Color(SHADOW.r, SHADOW.g, SHADOW.b, 0.14 * ra))
				var rs := Vector2(88, 88.0 * _tex_rock.get_height() / _tex_rock.get_width())
				draw_texture_rect(_tex_rock, Rect2(center - rs / 2.0 + Vector2(0, -12), rs), false, Color(1, 1, 1, ra))
		return
	var grass := GRASS_A if (r + c) % 2 == 0 else GRASS_B
	if world.has_fog(r, c):
		grass = grass.darkened(0.2)       # 云底下隐约的地面
	draw_colored_polygon(pts, grass)
	draw_line(pts[3], pts[0], GRASS_RIM_L, 2.0)
	draw_line(pts[0], pts[1], GRASS_RIM_L, 2.0)
	draw_polyline(_closed(pts), Color(GRASS_RIM_D, 0.65), 2.0)
	# 草地小装饰：斑点打底，再按格子坐标挑一件草丛/小花/碎石，稀疏、每帧一致
	for i in 2:
		var ox := float((h * (i + 3)) % 60 - 30)
		var oy := float((h * (i + 7)) % 24 - 12) * 0.5
		draw_circle(center + Vector2(ox, oy), 2.0, Color(GRASS_RIM_D, 0.5))
	if not world.is_rock(r, c):
		var dx := float(h % 44 - 22)
		var dy := float(h % 17 - 8)
		var kind := h % 7
		if kind == 0 or kind == 3:
			var tuft := center + Vector2(dx, dy)           # 草丛：三根小竖线
			draw_line(tuft + Vector2(-3, 0), tuft + Vector2(-4, -5), TUFT, 2.0)
			draw_line(tuft, tuft + Vector2(0, -6), TUFT, 2.0)
			draw_line(tuft + Vector2(3, 0), tuft + Vector2(4, -5), TUFT, 2.0)
		elif kind == 1 or kind == 4:
			var flower := center + Vector2(dx, dy)         # 小花：白点带芯
			draw_circle(flower, 2.5, FLOWER)
			draw_circle(flower, 1.0, FLOWER_CORE)
		elif kind == 2:
			var pebble := center + Vector2(dx, dy)         # 碎石
			draw_circle(pebble, 3.0, STONE)
			draw_circle(pebble + Vector2(-1, -1), 1.5, STONE_LIT)
	if world.is_rock(r, c):
		_draw_rocks(center, h, _rock_alpha(r, c))


## 岛缘悬崖：edge = 1 画格子的右下侧面，-1 画左下侧面
func _draw_cliff(tile: Vector2i, edge: int) -> void:
	var pts := _diamond(_tile_logical(tile.x, tile.y))
	var i1 := 1 if edge == 1 else 3
	var poly := PackedVector2Array([pts[i1], pts[2], pts[2] + Vector2(0, THICK), pts[i1] + Vector2(0, THICK)])
	draw_colored_polygon(poly, CLIFF_D if edge == 1 else CLIFF_L)
	draw_line(pts[i1] + Vector2(0, THICK), pts[2] + Vector2(0, THICK), ISLAND_EDGE, 2.0)
	draw_line(pts[2] + Vector2(0, THICK), pts[2], ISLAND_EDGE, 2.0)


## 岩石浓度跟着雾走：雾还在（浓度 1.0）时是 0——云缝里也不露；雾淡掉一半以上才
## 开始淡入，雾散尽时到 1。跟 _cloud_alpha 一起每帧重算，自然形成"雾散石现"的小动画
func _rock_alpha(r: int, c: int) -> float:
	var fog: float = _cloud_alpha.get(Vector2i(r, c), 1.0 if world.has_fog(r, c) else 0.0)
	return clampf(((1.0 - fog) - 0.55) / 0.45, 0.0, 1.0)


## 一块岩石格：一大两小三座方尖石，厚重深色、边缘清晰，和草地明显分开。
## a 是浓度：雾下为 0（不画），雾散过程中淡入
func _draw_rocks(center: Vector2, h: int, a: float) -> void:
	if a <= 0.01:
		return
	draw_colored_polygon(_ellipse(center + Vector2(0, 10), 40, 16), Color(SHADOW.r, SHADOW.g, SHADOW.b, SHADOW.a * a))
	var layout := h % 3
	_boulder(center + Vector2(-14, -6), 40, 20, 30, layout != 1, a)
	_boulder(center + Vector2(18, 6), 26, 13, 16, layout == 2, a)
	_boulder(center + Vector2(2, 12), 16, 8, 8, layout == 0, a)


func _boulder(base_center: Vector2, w: float, h: float, hgt: float, lit_right: bool, a: float) -> void:
	var base := _diamond(base_center, w / 2.0, h / 2.0)
	var top_center := base_center + Vector2(0, -hgt)
	var top := _diamond(top_center, w / 2.0, h / 2.0)
	draw_colored_polygon(PackedVector2Array([top[3], top[2], base[2], base[3]]), Color(ROCK_L.r, ROCK_L.g, ROCK_L.b, a))
	draw_colored_polygon(PackedVector2Array([top[1], top[2], base[2], base[1]]), Color(ROCK_D.r, ROCK_D.g, ROCK_D.b, a))
	draw_colored_polygon(top, Color(ROCK_TOP.r, ROCK_TOP.g, ROCK_TOP.b, a))
	var lit := top[1] if lit_right else top[3]
	draw_line(top[0], lit, Color(ROCK_LIT.r, ROCK_LIT.g, ROCK_LIT.b, a), 2.0)
	draw_polyline(_closed(base), Color(ROCK_RIM.r, ROCK_RIM.g, ROCK_RIM.b, a), 2.0)
	draw_polyline(_closed(top), Color(ROCK_RIM.r, ROCK_RIM.g, ROCK_RIM.b, a), 2.0)


## 传送阵（出生点是绿色入口；击败 boss 后 boss 格上是金色出口）：
## 法阵 + 呼吸缩放的光晕（透明度循环变化）+ 一圈扩散脉冲
func _draw_portal(center: Vector2, accent: Color) -> void:
	draw_colored_polygon(_ellipse(center + Vector2(0, 2), 36, 15), SHADOW)
	var breathe := 0.5 + 0.5 * sin(_anim_time * 1.6)
	var glow := Color(accent.r, accent.g, accent.b, 0.28)
	var core := accent.lightened(0.55)
	draw_colored_polygon(_ellipse(center, 34 + 3.0 * breathe, 15 + 1.6 * breathe),
		Color(glow.r, glow.g, glow.b, glow.a * (0.6 + 0.4 * breathe)))
	draw_polyline(_closed(_ellipse(center, 30, 13)), accent, 3.0)
	draw_polyline(_closed(_ellipse(center + Vector2(0, -2), 18, 8)), Color(accent.lightened(0.3)), 2.0)
	draw_colored_polygon(_ellipse(center + Vector2(0, -3), 10, 4.5),
		Color(core.r, core.g, core.b, 0.75 + 0.25 * breathe))
	for i in 4:
		var a := TAU * i / 4.0 + 0.4
		draw_circle(center + Vector2(cos(a) * 30.0, sin(a) * 13.0), 2.5, core)
	var pulse := fmod(_anim_time * 0.4, 1.0)   # 脉冲环：放大、变淡、循环
	var ring := _ellipse(center, 30.0 + 26.0 * pulse, 13.0 + 11.0 * pulse)
	draw_polyline(_closed(ring), Color(accent, 0.5 * (1.0 - pulse)), 2.0)


## 玩家小人、明雷和露脸 boss 脚下的影子（雾里的不画）
func _draw_shadows() -> void:
	draw_colored_polygon(_ellipse(_tile_logical(world.pos.x, world.pos.y) + Vector2(0, 2), 20, 9), SHADOW)
	if world.is_boss_revealed():
		var bp: Vector2i = world.boss_pos()   # world 是无类型的，不能用 := 推断
		draw_colored_polygon(_ellipse(_tile_logical(bp.x, bp.y) + Vector2(0, 4), 26, 11), SHADOW)
	for ev in world.def.get("events", []):
		var r := int(ev["row"])
		var c := int(ev["col"])
		if world.is_revealed_event(r, c):
			draw_colored_polygon(_ellipse(_tile_logical(r, c) + Vector2(0, 4), 18, 8), SHADOW)


## 按雾区铺装饰云：每块有雾的格子一朵主云（基本盖住本格）+ 五成几率一朵小伴云。
## 位置和大小都限制在本格菱形范围内（最多压一点点边），保证一眼看得出哪格被雾盖着。
## 每朵云记住它中心落在哪一格，那格被探索时它跟着慢慢淡出（透明度渐变，不直接删除）。
## 铺云的随机源用固定种子，每局观感稳定，规则层完全不知道这层存在。
func rebuild_clouds() -> void:
	_fog_rng.seed = 20260
	_clouds.clear()
	if world == null:
		return
	var rows: int = world.size.x
	var cols: int = world.size.y
	for r in rows:
		for c in cols:
			if not world.has_fog(r, c):
				continue
			var center := _tile_logical(r, c)
			_clouds.append({
				"pos": center + Vector2(_fog_rng.randf_range(-8, 8), _fog_rng.randf_range(-3, 3)),
				"scale": _fog_rng.randf_range(0.62, 0.72),
				"tile": Vector2i(r, c),
			})
			if _fog_rng.randf() < 0.5:
				_clouds.append({
					"pos": center + Vector2(_fog_rng.randf_range(-16, 16), _fog_rng.randf_range(-7, 7)),
					"scale": _fog_rng.randf_range(0.44, 0.55),
					"tile": Vector2i(r, c),
				})


## 雾：每块有雾的格子用云朵贴图盖住（位置、大小在 rebuild_clouds 里限定在本格内），
## 浓度跟着 _cloud_alpha 淡入淡出，那格被探索时云就散了。雾只做视觉遮挡。
func _draw_clouds() -> void:
	for cl in _clouds:
		var a2: float = _cloud_alpha.get(cl["tile"], 0.0)
		if a2 < 0.02:
			continue
		var cpos: Vector2 = cl["pos"]
		var cscale: float = cl["scale"]
		var alpha := CLOUD.a * a2 * 0.96
		if _use_tex:
			var sz := Vector2(150, 100) * cscale
			draw_texture_rect(_tex_cloud, Rect2(cpos - sz / 2.0, sz), false, Color(1, 1, 1, alpha))
		else:
			for i in 3:
				var rr := (20.0 + 6.0 * i) * cscale
				draw_circle(cpos + Vector2(-10.0 + 9.0 * i, 3.0 * i - 4), rr,
					Color(CLOUD.r, CLOUD.g, CLOUD.b, alpha * (0.8 + 0.1 * i)))


## 动画驱动：云的淡入淡出 + 传送阵脉冲。地图没显示时不转，规则层完全不知道动画的存在
func _process(delta: float) -> void:
	if not visible or world == null:
		return
	_anim_time += delta
	var rows: int = world.size.x
	var cols: int = world.size.y
	for r in rows:
		for c in cols:
			var key := Vector2i(r, c)
			var target := 1.0 if world.has_fog(r, c) else 0.0
			if _cloud_alpha.has(key):
				var cur: float = _cloud_alpha[key]
				if absf(cur - target) > 0.01:
					_cloud_alpha[key] = move_toward(cur, target, delta * 2.2)
			else:
				_cloud_alpha[key] = target   # 第一次见到这格直接到位，开局不闪
	queue_redraw()


# ---------- 画图小工具 ----------


## 等距菱形（w/h 是半宽半高）
func _diamond(center: Vector2, w: float = TILE_W / 2.0, h: float = TILE_H / 2.0) -> PackedVector2Array:
	return PackedVector2Array([center + Vector2(0, -h), center + Vector2(w, 0),
		center + Vector2(0, h), center + Vector2(-w, 0)])


func _ellipse(center: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 28:
		var a := TAU * i / 28.0
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	return pts


func _closed(pts: PackedVector2Array) -> PackedVector2Array:
	var out := pts.duplicate()
	out.append(pts[0])
	return out


# ---------- 点击 ----------


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		# 屏幕坐标先按放大倍数折回逻辑坐标，再反推格子（和 to_screen 互为逆运算）
		var p: Vector2 = (event.position - VIEW_CENTER) / MAP_ZOOM + ISLAND_CENTER - ORIGIN
		var fx := p.x / (TILE_W / 2.0)
		var fy := p.y / (TILE_H / 2.0)
		var c := int(roundf((fx + fy) / 2.0))
		var r := int(roundf((fy - fx) / 2.0))
		if world != null and world.in_bounds(r, c):
			tile_clicked.emit(r, c)
