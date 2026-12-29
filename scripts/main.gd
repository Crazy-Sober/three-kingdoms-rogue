extends Control
## 主界面：选关、布阵、战场上的点击、操作引导（提示文字），以及把一场战斗按节奏演出来。
## 规则在 scripts/battle.gd，这里不碰规则；长什么样集中在 scripts/skin.gd（皮肤）、
## scripts/sprites.gd（武将形象）、scripts/field_bg.gd（背景）；
## 画面下半部分在 scripts/hud.gd；九宫格里的一格在 scripts/unit_cell.gd。


const GameData = preload("res://scripts/game_data.gd")
const Battle = preload("res://scripts/battle.gd")
const PixelSkin = preload("res://scripts/skin.gd")
const Sprites = preload("res://scripts/sprites.gd")
const Actor = preload("res://scripts/actor.gd")
const FieldBg = preload("res://scripts/field_bg.gd")
const UnitCell = preload("res://scripts/unit_cell.gd")
const Hud = preload("res://scripts/hud.gd")
const WorldMap = preload("res://scripts/world_map.gd")
const MapView = preload("res://scripts/map_view.gd")
const SaveSystem = preload("res://scripts/save_system.gd")
const Stage = preload("res://scripts/battle_stage.gd")

# 布局：阵地的位置和间距全部在 scripts/battle_stage.gd，这里只引用
const SPEEDS := [1.0, 2.0, 4.0]

signal action_done

var data                      # GameData
var battle                    # Battle
var world_map                 # WorldMap：地图的规则和状态
var hud                       # Hud
var cell_btns: Array = []     # cell_btns[方][行][列] -> UnitCell
var field_layer: Control      # 整个战场。震屏时整体移动它
var fx_layer: Control         # 伤害数字、"第 N 回合"大字这类飘在最上面的东西
var top_label: Label
var hint_label: Label         # 画面中间那一行金色提示：现在该做什么
var banner_box: Control       # "第 N 回合"的横幅（横带 + 大字）
var banner: Label
var speed_btn: Button
var select_btn: Button
var restart_btn: Button
var select_layer: Control     # 选关界面，盖在整个画面最上层
var level_box: GridContainer  # 选关界面里放关卡按钮的容器
var map_layer: Control        # 地图界面：启动后先看它；战斗时藏起来
var map_view                  # MapView：等距地块的画和点
var map_dialog: Control       # 明雷的【战斗/跳过】选择框
var map_bar: Panel            # 地图页底部的信息条（标题 + 操作提示）
var roster_btn: Button        # 地图页右下角的「武将」入口按钮

# 下面这些节点实际放在 hud 里。这里留一份引用，别处（包括自检脚本）可以直接 main.xxx 拿到
var log_box: RichTextLabel
var pool_box: GridContainer
var pool_btns: Array = []
var start_btn: Button
var skill_box: Container      # 当前武将的技能按钮
var end_center: Control
var end_label: Label
var next_btn: Button          # 结算面板里的"下一关"

var battle_id: String = ""       # 当前关卡
var setup_units: Array = []      # 布阵阶段：[{general, row, col}]
var pool_selected: int = -1
var ui_state: String = "map"     # title / slots / map / select / setup / pick_unit / pick_info / pick_skill / pick_target / busy / over
var selected_unit               # 当前选中的我方武将（即将出手的那一个）
var viewing_unit                # 信息面板里正在查看的武将（还没决定出手）
var pending_skill_id: String = ""
var pending_choice: Dictionary = {}
var _kind: String = ""           # 正在让玩家多做的那一步选择
var _run_id: int = 0             # 重新布阵后，旧的战斗流程靠它知道自己已经作废
var _preview: Dictionary = {}    # 预览"会打到谁"：这些武将所在的格子标成目标色
var _acting_cell: UnitCell = null   # 正在出手的那一格：出手期间保持高亮
var _speed_index: int = 0
var _shake_left: float = 0.0
var _shake_power: float = 0.0
var _banner_tween: Tween
var _map_event: Dictionary = {}  # 正在打的地图战斗对应的事件；空 = 老关卡流程
var _map_is_boss := false        # 这一场是不是 boss 战：打赢要立传送阵，打输 boss 不消失
var _encounter: Dictionary = {}  # 正在弹选择框的事件（明雷或 boss）
var _dialog_boss := false        # 当前选择框是 boss 的【战斗/撤退】还是明雷的【战斗/跳过】
var _map_busy := false           # 地图上小人挪动期间不接点击
var _run_over := false           # 本次冒险已结束：上阵的武将全部阵亡（名单变空）
var _final_squad: Array = []     # 冒险结束时最终队伍的快照：[{id, name, hp, max_hp, alive}]
var summary_layer: Control       # 冒险总览：全灭后失败面板停两秒，自动弹出的收尾界面
var summary_squad_box: VBoxContainer   # 总览左列：最终队伍的武将，一行一个
var summary_items_label: Label   # 总览右列：道具总览

# runMode：队伍状态在战斗之间怎么延续。目前不显示模式选择，固定走默认值。
# roguelike：队伍状态直接继承（当前实现）
# resetPerBattle：每场战斗重置为满状态（占位，后续实现）
# recoverAfterBattle：继承队伍状态，战后回满血甲（占位，后续实现）
var run_mode: String = "roguelike"
var team_state: Array = []       # 跨战斗的玩家队伍状态：[{general, hp, armor, dmg_bonus, speed}]
var owned_generals: Array = []   # 玩家拥有的武将 id（开局只有关羽）。武将图鉴从这份名单读，以后加招募/解锁改这里
var roster_layer: Control        # 武将图鉴：地图页右下角「武将」进去，看每名武将的当前状态
var nav_box: VBoxContainer       # 图鉴选将栏的列表容器（每次打开图鉴按当前名单重建）
var roster_avatars: Array = []   # 图鉴左下角的头像按钮，顺序和 owned_generals 一致
var roster_index: int = 0        # 图鉴当前看的是哪名武将
var roster_actor                 # 图鉴里的大形象（Actor：会呼吸、会摸胡子）
var roster_name: Label
var roster_faction: Label
var roster_detail: VBoxContainer # 右侧的详情列，每次换人都重灌一遍
var save_btn: Button             # 地图页右下角的「存档」入口：回存档界面换档/开新档
var slot_layer: Control          # 存档界面：启动先见它，选完档才进地图
var slot_btns: Array = []        # 三张档位卡（整块可点：空档开新局，有档读档）
var slot_summaries: Array = []   # 每张卡的摘要行（图名 + 武将数 + 道具数 + 时间）
var slot_delete_btns: Array = [] # 有档卡片上的「删除」小按钮
var _delete_arm := -1            # 正在二次确认删除的档位；-1 = 没有
var slot_index: int = -1         # 当前局绑定的档位；-1 = 没绑（自检、老关卡流程不落盘）
var items: Dictionary = {}       # 道具：id -> 数量（道具系统还没做，先占位，存档跟着走）
var title_layer: Control         # 标题界面：启动第一眼；点「开始游戏」去选档
var title_btn: Button            # 标题界面上的「开始游戏」（盖在背景图的木牌上）
var title_glow: TextureRect      # 木牌上的金色光晕（径向渐变）：呼吸、悬停、按下的增亮都在它身上
var glow_fx: Tween               # 光晕增亮的补间：换状态先杀上一个，免得两次增亮互相拉扯
var title_plaque: TextureRect    # 「开始游戏」木牌本体（从背景里裁出来的小图）：悬停放大的是它
var plaque_fx: Tween             # 木牌放大的补间：同样先杀上一个再开新的


func _ready() -> void:
	theme = PixelSkin.make_theme()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST      # 像素图放大时保持清晰
	data = GameData.new()
	owned_generals = ["guanyu"]   # 初始武将：只有关羽（引导直道开局）。以后加招募/解锁改这里
	world_map = WorldMap.new()
	world_map.setup(data, data.map_order[0])
	_build()
	map_view.world = world_map
	_enter_title()   # 启动第一眼是标题界面：点「开始游戏」才去选档


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


# ---------- 搭界面 ----------


func _build() -> void:
	var bg := TextureRect.new()
	bg.texture = ImageTexture.create_from_image(FieldBg.make())
	bg.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR   # 背景是 1280×720 原生画的：窗口缩放时平滑插值，不要像素放大
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	# 战场：装在一个容器里，震屏时整体移动。背景（黄昏战场 + 地面）是 field_bg.gd 的一张图，
	# 这里只摆 18 个格子：武将直接站在场地上，没有底板。位置和近大远小的缩放都从 battle_stage 来，
	# 缩放的轴心是脚底（UnitCell.GROUND）——武将变大变小时脚底不挪窝。
	# 添加顺序是 远排 → 近排，所以近排的武将和他头顶的字自然画在远排上面
	field_layer = Control.new()
	field_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	field_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(field_layer)

	for side in 2:
		cell_btns.append([])
		var mine: bool = side == Battle.PLAYER
		var tag_rect := Rect2(16, 44, 100, 36) if mine else Rect2(1164, 44, 100, 36)
		field_layer.add_child(PixelSkin.label(tag_rect, 24, HORIZONTAL_ALIGNMENT_LEFT if mine else HORIZONTAL_ALIGNMENT_RIGHT,
			PixelSkin.GREEN if mine else PixelSkin.RED, "我方" if mine else "敌方"))
		for r in 3:
			cell_btns[side].append([])
			for c in 3:
				var cell := UnitCell.new(side, r, c)
				cell.data = data
				cell.position = Stage.anchor(side, r, c) - UnitCell.GROUND   # 脚底对准 battle_stage 给的地面点
				cell.pivot_offset = UnitCell.GROUND                          # 缩放轴心 = 脚底
				cell.scale = Vector2.ONE * Stage.row_scale(r)                # 近大远小：远排约为近排的八成
				cell.pressed.connect(_on_cell_pressed.bind(side, r, c))
				cell.hovered.connect(_on_cell_hover)
				cell.unhovered.connect(_on_cell_unhover)
				field_layer.add_child(cell)
				cell_btns[side][r].append(cell)

	# 遮挡关系：远的先画、近的后画。把格子按排深重排一遍（阵亡动画的 _raise 以这个顺序为基准）
	for row in 3:
		for side in 2:
			field_layer.move_child(cell_btns[side][row][0], -1)

	# 地图界面：盖住战场，但在顶栏、提示行、结算层下面（选关按钮、标题、提示都要露出来）
	map_layer = Control.new()
	map_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	map_layer.visible = false
	add_child(map_layer)
	map_view = MapView.new()
	map_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	map_view.tile_clicked.connect(_on_map_tile_clicked)
	map_layer.add_child(map_view)
	# 地图页底部的信息条：标题和操作提示收进这条贴着屏幕底边的深色带子。
	# 岛居中之后上下尖都完整落在画面里（下尖离底边还有几像素），带子只是压住纸底
	map_bar = Panel.new()
	map_bar.position = Vector2(0, 668)
	map_bar.size = Vector2(1280, 52)
	map_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_bar.add_theme_stylebox_override("panel", PixelSkin.box(PixelSkin.PANEL))
	map_bar.visible = false
	add_child(map_bar)

	# 地图页右下角的武将入口：像素小人头像 + 「武将」两个字，点开武将图鉴
	roster_btn = PixelSkin.button(Rect2(1204, 596, 64, 64), "", PixelSkin.BUTTON_GREY, 12, _to_roster)
	roster_btn.tooltip_text = "查看武将"
	var face := TextureRect.new()
	face.texture = Sprites.texture_for("hero")
	face.texture_filter = Sprites.filter_for("hero")
	face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	face.position = Vector2(12, 4)
	face.size = Vector2(40, 40)
	face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	roster_btn.add_child(face)
	roster_btn.add_child(PixelSkin.label(Rect2(0, 43, 64, 16), 12, HORIZONTAL_ALIGNMENT_CENTER, PixelSkin.TEXT_DIM, "武将"))
	roster_btn.visible = false
	add_child(roster_btn)

	# 地图页右下角的「存档」入口：随时回存档界面换档、开新档（进度已由自动存档写好）
	save_btn = PixelSkin.button(Rect2(1132, 596, 64, 64), "存档", PixelSkin.BUTTON_GREY, 24, _open_slots)
	save_btn.tooltip_text = "回到存档界面"
	save_btn.visible = false
	add_child(save_btn)

	# 顶栏（放在地图层之后：地图页上岛体会从顶栏位置穿过，按钮和文字必须浮在岛上面才点得到）
	speed_btn = PixelSkin.button(Rect2(16, 10, 124, 38), "速度 ×1", PixelSkin.BUTTON_GREY, 24, _on_speed_pressed)
	add_child(speed_btn)
	top_label = PixelSkin.label(Rect2(150, 10, 840, 38), 24, HORIZONTAL_ALIGNMENT_CENTER)
	add_child(top_label)
	select_btn = PixelSkin.button(Rect2(1004, 10, 120, 38), "选关", PixelSkin.BUTTON, 24, _to_select)
	add_child(select_btn)
	restart_btn = PixelSkin.button(Rect2(1136, 10, 128, 38), "重新布阵", PixelSkin.BUTTON, 24, _to_setup)
	add_child(restart_btn)

	# 提示行和画面下半部分
	hint_label = PixelSkin.label(Rect2(16, 517, 1248, 28), 24, HORIZONTAL_ALIGNMENT_LEFT, PixelSkin.GOLD)
	add_child(hint_label)
	hud = Hud.new()
	hud.build(data, self)          # 先铺满再挂上去：挂上去之后再改锚点，尺寸不会马上跟着变
	add_child(hud)
	log_box = hud.log_box
	pool_box = hud.pool_box
	pool_btns = hud.pool_btns
	start_btn = hud.start_btn
	skill_box = hud.skill_box
	end_center = hud.end_center
	end_label = hud.end_label
	next_btn = hud.next_btn

	# 飘在最上面的一层
	fx_layer = Control.new()
	fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fx_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(fx_layer)
	# "第 N 回合"的横幅：一条压暗的横带，上面一行大字
	banner_box = Control.new()
	banner_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_box.position = Vector2(0, 232)
	banner_box.size = Vector2(1280, 68)
	banner_box.visible = false
	fx_layer.add_child(banner_box)
	var band := Panel.new()
	band.set_anchors_preset(Control.PRESET_FULL_RECT)
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_theme_stylebox_override("panel", PixelSkin.box(Color(0.07, 0.06, 0.10, 0.9)))
	banner_box.add_child(band)
	banner = PixelSkin.label(Rect2(0, 10, 1280, 48), 36, HORIZONTAL_ALIGNMENT_CENTER, PixelSkin.GOLD)
	banner_box.add_child(banner)
	_build_map_dialog()

	_build_select()

	_build_roster()

	_build_summary()   # 冒险总览盖在图鉴上面；存档、标题再往上盖

	_build_slots()   # 存档界面最后添加：盖在所有界面上面

	_build_title()   # 标题界面再盖一层：启动时它是最上面的


## 选关界面：最后添加，所以盖在所有东西上面。关卡都写在 data/battles.json 里，这里照着读出来
func _build_select() -> void:
	select_layer = Control.new()
	select_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	select_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(select_layer)
	var veil := ColorRect.new()
	veil.color = Color(0.06, 0.05, 0.09, 0.985)   # 几乎不透明：不让底下的界面文字透出来干扰
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	select_layer.add_child(veil)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	select_layer.add_child(center)
	var panel := PanelContainer.new()
	PixelSkin.style_panel(panel)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)

	box.add_child(_box_label("三国肉鸽", 36, PixelSkin.GOLD))
	box.add_child(_box_label("回合制对战 · 测试版", 12, PixelSkin.TEXT_DIM))

	# 两边势力各站一排，先把十个小人亮出来
	var lineup := HBoxContainer.new()
	lineup.add_theme_constant_override("separation", 6)
	lineup.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(lineup)
	var factions: Array = ["蜀", "魏"]
	for f in factions.size():
		if f > 0:
			var vs := _box_label("VS", 36, PixelSkin.RED)
			vs.custom_minimum_size = Vector2(80, 0)
			vs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			lineup.add_child(vs)
		for id in data.general_order:
			if data.generals[id]["faction"] == factions[f]:
				lineup.add_child(_lineup_piece(id, f == 1))

	box.add_child(_box_label("选择关卡", 24, PixelSkin.TEXT))
	box.add_child(_box_label("点一关进入布阵。每一关都可以反复挑战；鼠标停在关卡上能看到敌方人数和建议。", 12, PixelSkin.TEXT_DIM))
	level_box = GridContainer.new()
	level_box.columns = 2
	level_box.add_theme_constant_override("h_separation", 8)
	level_box.add_theme_constant_override("v_separation", 8)
	box.add_child(level_box)
	for i in data.battle_order.size():
		var id: String = data.battle_order[i]
		var def: Dictionary = data.battles[id]
		var b := _box_button("%d. %s　敌 %d 人" % [i + 1, def["name"], def["enemy"].size()], PixelSkin.BUTTON, _open_level.bind(id))
		b.custom_minimum_size = Vector2(330, 46)
		b.tooltip_text = "%s：%s" % [def["name"], def.get("brief", "")]
		level_box.add_child(b)
	box.add_child(_box_button("返回地图", PixelSkin.BUTTON_GREY, _to_map))


## 选关界面上，一个武将的小人加名字
func _lineup_piece(id: String, flipped: bool) -> Control:
	var piece := VBoxContainer.new()
	piece.add_theme_constant_override("separation", 0)
	var pic := TextureRect.new()
	pic.texture = Sprites.texture_for(id)
	pic.texture_filter = Sprites.filter_for(id)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.custom_minimum_size = Vector2(64, 64)
	pic.flip_h = flipped          # 魏势力的小人镜像，和蜀势力面对面
	pic.stretch_mode = TextureRect.STRETCH_SCALE
	var name_label := _box_label(data.generals[id]["name"], 12, PixelSkin.TEXT_DIM)
	piece.add_child(pic)
	piece.add_child(name_label)
	return piece


func _box_label(text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", PixelSkin.EDGE_DARK)
	l.add_theme_constant_override("outline_size", PixelSkin.outline_for(font_size))
	return l


func _box_button(text: String, fill: Color, callback: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(168, 44)
	b.focus_mode = Control.FOCUS_NONE
	PixelSkin.style_button(b, fill, 24)
	b.pressed.connect(callback)
	return b


# ---------- 选关 ----------


## 关卡都写在 data/battles.json 里：加一关只需要在那里面加一条，排列顺序就是关卡顺序，不用改代码。
func _to_select() -> void:
	_run_id += 1
	ui_state = "select"
	map_layer.visible = false
	map_bar.visible = false
	roster_btn.visible = false
	save_btn.visible = false
	roster_layer.visible = false
	slot_layer.visible = false
	title_layer.visible = false
	_map_is_boss = false   # 离开地图上下文：boss 战标记作废
	field_layer.visible = true
	_reset_top_labels()
	speed_btn.visible = true
	restart_btn.visible = true
	select_layer.visible = true
	hud.show_pool(false)
	hud.show_log(false)
	hud.hide_end()
	hud.hide_stage()
	battle = Battle.new(data)
	selected_unit = null
	_preview.clear()
	_acting_cell = null
	banner_box.visible = false
	top_label.text = "三国肉鸽　测试版"
	hint_label.text = ""
	_refresh_all()


func _open_level(id: String) -> void:
	battle_id = id
	_map_event = {}        # 老关卡流程：和地图事件脱钩，结算不回写地图
	_map_is_boss = false
	select_layer.visible = false
	_to_setup()


func _next_level() -> void:
	var i: int = data.battle_order.find(battle_id)
	if i >= 0 and i + 1 < data.battle_order.size():
		_open_level(data.battle_order[i + 1])
	else:
		_to_select()


# ---------- 布阵阶段 ----------


func _to_setup() -> void:
	_run_id += 1
	ui_state = "setup"
	_run_over = false   # 新的一段流程开始：全灭标记作废（比如趁总览弹出前的两秒点了重新布阵）
	map_layer.visible = false
	map_bar.visible = false
	roster_btn.visible = false
	save_btn.visible = false
	roster_layer.visible = false
	slot_layer.visible = false
	title_layer.visible = false
	field_layer.visible = true
	_reset_top_labels()
	speed_btn.visible = true
	restart_btn.visible = true
	setup_units = []
	pool_selected = -1
	selected_unit = null
	_kind = ""
	_preview.clear()
	_acting_cell = null
	banner_box.visible = false
	hud.hide_end()
	hud.show_log(false)
	hud.clear_log()
	hud.show_pool(true)
	hud.hide_stage()
	var level_name: String = data.battles[battle_id]["name"]
	top_label.text = "《%s》　布阵阶段" % level_name
	hint_label.text = "《%s》：先看敌方的站位。点下面的武将，再点我方空格子放下。上阵 0～%d 人都能开战。" % [level_name, Battle.MAX_UNITS]
	battle = Battle.new(data)
	_refresh_all()


func _is_deployed(id: String) -> bool:
	for p in setup_units:
		if p["general"] == id:
			return true
	return false


func _on_pool_pressed(index: int) -> void:
	pool_selected = -1 if pool_selected == index else index
	if pool_selected >= 0:
		# 卡片序号对应的是开服时的完整名单（hud.pool_ids），不是缩水后的 owned_generals
		hint_label.text = "已选中 %s：点击我方的一个空格子放下。" % data.generals[hud.pool_ids[pool_selected]]["name"]
	else:
		hint_label.text = _setup_hint()
	hud.refresh_pool(setup_units, pool_selected, _pool_states())
	_apply_modes()


func _setup_unit_at(r: int, c: int):
	for p in setup_units:
		if p["row"] == r and p["col"] == c:
			return p
	return null


func _setup_hint() -> String:
	return "点下面的武将，再点我方空格子放下；点已放好的武将可以收回。摆好了点右下角的「开战」。"


# ---------- 刷新画面 ----------


## 让画面和实际一致：每一格对照战场上的真实情况重画
func _refresh_all() -> void:
	if ui_state == "setup":
		battle.start_battle(_build_player_team(), data.enemy_team(battle_id))   # 重新摆一遍，保证画面和实际一致
	for side in 2:
		for r in 3:
			for c in 3:
				cell_btns[side][r][c].sync(battle.grid[side][r][c])
	hud.refresh_pool(setup_units, pool_selected, _pool_states())
	_apply_modes()


## 决定每一格现在是什么状态（可以出手、会被打到、已行动……），然后重画。
## 一手出手的结算途中也会调用，所以这里只看"状态"，不改血量数字。
func _apply_modes() -> void:
	# 选完武将还没出手时，其余能出手的武将也继续亮着，提醒玩家可以点「返回」换人
	var picking: bool = ui_state == "pick_unit" or ui_state == "pick_info" or ui_state == "pick_skill"
	var pickable: Array = battle.selectable_units() if picking else []
	for side in 2:
		for r in 3:
			for c in 3:
				var cell: UnitCell = cell_btns[side][r][c]
				var u = cell.unit
				var m: String = ""
				if u != null:
					if cell == _acting_cell or (u == selected_unit and (ui_state == "pick_skill" or ui_state == "pick_target")):
						m = "chosen"
					elif _preview.has(u):
						m = "target"
					elif ui_state == "pick_target" and _is_choice_hint(u):
						m = "option"      # 这些格子点了就能定下目标；鼠标停上去才会变成"会被打到"的红色
					elif picking and pickable.has(u):
						m = "select"
					elif ui_state == "setup" and side == Battle.PLAYER:
						m = "select"
					elif u.resting:
						m = "rest"
					elif u.acted:
						m = "acted"
				cell.mode = m
				cell.mark_on = (ui_state == "pick_unit" or ui_state == "pick_info") and m == "select"
				cell.empty_lit = ui_state == "setup" and side == Battle.PLAYER and pool_selected >= 0
				cell.in_setup = ui_state == "setup" and side == Battle.PLAYER   # 布阵阶段：我方脚下画闪烁方格
				cell.refresh()


func _cell_of(u) -> UnitCell:
	return cell_btns[u.side][u.row][u.col]


## 多选一步时，把可以点的目标标亮
func _is_choice_hint(u) -> bool:
	var foe: int = 1 - selected_unit.side
	match _kind:
		"row_mid", "row_any":
			return u.side == foe and battle.row_units(foe, u.row).size() > 0
		"column":
			return u.side == foe and battle.col_units(foe, u.col).size() > 0
		"ally":
			return u.side == selected_unit.side and u != selected_unit
	return false


# ---------- 鼠标操作 ----------


func _on_cell_pressed(side: int, r: int, c: int) -> void:
	match ui_state:
		"setup":
			if side != Battle.PLAYER:
				return
			var placed = _setup_unit_at(r, c)
			if placed != null:
				setup_units.erase(placed)
				hint_label.text = _setup_hint()
			elif pool_selected >= 0:
				if setup_units.size() >= Battle.MAX_UNITS:
					hint_label.text = "已经达到 %d 人口上限，先收回一个再放。" % Battle.MAX_UNITS
				else:
					setup_units.append({"general": hud.pool_ids[pool_selected], "row": r, "col": c})
					pool_selected = -1
					hint_label.text = _setup_hint()
			else:
				hint_label.text = "要先点下面的武将，再点我方的空格子。"
			_refresh_all()
		"pick_unit", "pick_info":
			# 点任何一名武将（我方、敌方、行动过的都行）都打开他的信息面板；
			# 再点同一名收起面板，点别人就换人看
			var u = battle.grid[side][r][c]
			if u == null:
				return
			if ui_state == "pick_info" and u == viewing_unit:
				viewing_unit = null
				ui_state = "pick_unit"
				hud.show_idle()
				hint_label.text = _pick_hint(battle.turn_info())
			else:
				_show_info(u)
		"pick_target":
			var choice := _choice_at(side, r, c)
			if not choice.is_empty():
				pending_choice = choice
				_commit_action()


func _select_unit(u) -> void:
	selected_unit = u
	viewing_unit = null
	ui_state = "pick_skill"
	_kind = ""
	hud.show_unit(u)
	hint_label.text = "已选 %s：点右下角的技能出手。鼠标移到技能上，可以预览会打到谁。" % u.name
	_apply_modes()


## 点开一名武将的信息面板：能出手的我方武将面板上多一个「出手」，点了才进选技能
func _show_info(u) -> void:
	viewing_unit = u
	ui_state = "pick_info"
	_kind = ""
	_preview.clear()
	var can_go: bool = u.side == Battle.PLAYER and battle.selectable_units().has(u)
	hud.show_info(u, can_go)
	if can_go:
		hint_label.text = "%s 能出手：点「出手」开始行动。" % u.name
	elif u.side == Battle.PLAYER:
		hint_label.text = "%s 这一手不能行动（已行动过或在休整）。" % u.name
	else:
		hint_label.text = "%s 是敌方武将，出手由电脑决定。" % u.name
	_apply_modes()


## 信息面板上的「出手」：从看信息切到选技能
func _on_go_pressed() -> void:
	if ui_state != "pick_info" or viewing_unit == null:
		return
	var u = viewing_unit
	_select_unit(u)


func _on_skill_pressed(skill_id: String) -> void:
	if ui_state != "pick_skill" or selected_unit == null:
		return
	pending_skill_id = skill_id
	pending_choice = {}
	_kind = battle.choice_kind(selected_unit, skill_id)
	if _kind == "":
		_commit_action()
		return
	var options := _choice_options(_kind)
	if options.size() == 1:      # 只有一个可选目标时，不用再让玩家点
		pending_choice = options[0]
		_commit_action()
		return
	ui_state = "pick_target"
	_preview.clear()
	hud.set_skills_visible(false)
	hud.set_back_visible(true)
	hud.set_desc(_pending_text({}))
	hint_label.text = _target_hint()
	_apply_modes()


## 某一步选择下所有合法的选法
func _choice_options(kind: String) -> Array:
	var foe: int = 1 - selected_unit.side
	var out: Array = []
	match kind:
		"row_mid":
			for r in [0, 2]:
				if battle.row_units(foe, r).size() > 0:
					out.append({"row": r})
		"row_any":
			for r in battle.rows_with_units(foe):
				out.append({"row": r})
		"column":
			for c in battle.cols_with_units(foe):
				out.append({"col": c})
		"ally":
			for u in battle.alive_units(selected_unit.side):
				if u != selected_unit:
					out.append({"ally": u})
	return out


## 点这一格相当于选了什么。空字典表示这一格现在点了也没用。
func _choice_at(side: int, r: int, c: int) -> Dictionary:
	var foe: int = 1 - selected_unit.side
	match _kind:
		"row_mid", "row_any":
			if side == foe and battle.row_units(foe, r).size() > 0:
				return {"row": r}
		"column":
			if side == foe and battle.col_units(foe, c).size() > 0:
				return {"col": c}
		"ally":
			var u = battle.grid[side][r][c]
			if side == selected_unit.side and u != null and u != selected_unit:
				return {"ally": u}
	return {}


func _target_hint() -> String:
	match _kind:
		"row_mid":
			return "这一排没有敌人：点击敌方上排或下排的武将，选择打哪一排。"
		"row_any":
			return "%s 所在的一排没有敌人：点击敌方任意一排的武将，打那一排的最后一名。" % selected_unit.name
		"column":
			return "点击敌方武将，攻击他所在的那一列。"
		"ally":
			return "点击一名友方武将，和他互换位置。"
	return ""


## 把这一招会打到的武将记下来，格子会跟着标成目标色
func _show_preview(attacker, skill: Dictionary, choice: Dictionary) -> void:
	_preview.clear()
	match skill["kind"]:
		"swap":
			if choice.get("ally") != null:
				_preview[choice["ally"]] = true
		"damage":
			for t in battle.resolve_targets(attacker, skill, choice):
				_preview[t] = true
		_:
			pass            # 增益、治疗这类用在自己身上的技能，场上没有要标的目标


## 鼠标停在格子上：如果现在正要选目标，就把"点这里会打到谁"演给玩家看
func _on_cell_hover(cell: UnitCell) -> void:
	if ui_state != "pick_target" or selected_unit == null:
		return
	var choice := _choice_at(cell.side, cell.row, cell.col)
	if choice.is_empty():
		return
	_show_preview(selected_unit, data.skills[pending_skill_id], choice)
	hud.set_desc(_pending_text(choice))
	_apply_modes()


func _on_cell_unhover(_cell: UnitCell) -> void:
	if ui_state != "pick_target":
		return
	_preview.clear()
	hud.set_desc(_pending_text({}))
	_apply_modes()


## 鼠标停在技能按钮上：说明这一招，顺便把会打到的敌人标出来
func _on_skill_hover(skill_id: String) -> void:
	if ui_state != "pick_skill" or selected_unit == null:
		return
	var skill: Dictionary = data.skills[skill_id]
	var kind: String = battle.choice_kind(selected_unit, skill_id)
	var choice: Dictionary = {}
	var text: String = "【%s】%s" % [skill["name"], skill["desc"]]
	if kind != "":
		var options := _choice_options(kind)
		choice = options[0] if not options.is_empty() else {}
		text += "\n这一手需要你选目标；场上标的是其中一种打法。"
	_show_preview(selected_unit, skill, choice)
	if skill["kind"] == "swap":
		if not _preview.is_empty():
			text += "\n换位对象：" + _preview.keys()[0].name
	elif not _preview.is_empty():
		text += "\n会打到：" + _names(_preview.keys())
	hud.set_desc(text)
	_apply_modes()


func _on_skill_unhover(_skill_id: String) -> void:
	if ui_state != "pick_skill":
		return
	_preview.clear()
	hud.set_desc("鼠标移到技能上可以看说明；点下去就出手。")
	_apply_modes()


func _names(units: Array) -> String:
	var out: Array = []
	for u in units:
		out.append(u.name)
	return "、".join(out)


## 选目标时，展示区里的说明：技能 + 该怎么点 + 这样点会打到谁
func _pending_text(choice: Dictionary) -> String:
	var skill: Dictionary = data.skills[pending_skill_id]
	var text: String = "【%s】%s\n%s" % [skill["name"], skill["desc"], _target_hint()]
	var targets: Array = []
	if skill["kind"] == "swap":
		if choice.get("ally") != null:
			targets.append(choice["ally"])
	elif skill["kind"] == "damage":
		for t in battle.resolve_targets(selected_unit, skill, choice):
			targets.append(t)
	if targets.size() > 0:
		text += "\n%s%s" % ["换位对象：" if skill["kind"] == "swap" else "会打到：", _names(targets)]
	return text


func _on_back_pressed() -> void:
	if ui_state == "pick_target":
		ui_state = "pick_skill"
		_kind = ""
		_preview.clear()
		hud.show_unit(selected_unit)
		hint_label.text = "已选 %s：点右下角的技能出手。鼠标移到技能上，可以预览会打到谁。" % selected_unit.name
	elif ui_state == "pick_skill":
		_show_info(selected_unit)          # 从选技能退回他的信息面板
	else:
		selected_unit = null
		viewing_unit = null
		ui_state = "pick_unit"
		hud.show_idle()
		hint_label.text = _pick_hint(battle.turn_info())
	_apply_modes()


func _commit_action() -> void:
	ui_state = "busy"
	_kind = ""
	_preview.clear()
	hud.set_skills_visible(false)
	hud.set_back_visible(false)
	hud.set_desc("")
	_apply_modes()
	action_done.emit()


func _on_speed_pressed() -> void:
	_speed_index = (_speed_index + 1) % SPEEDS.size()
	Engine.time_scale = SPEEDS[_speed_index]
	speed_btn.text = "速度 ×%d" % int(SPEEDS[_speed_index])


# ---------- 地图 ----------


## 回到地图。事件在触发时就消失了（与输赢无关），这里只管把画面切回来
func _to_map() -> void:
	_run_id += 1
	ui_state = "map"
	_run_over = false   # 能回地图说明这一仗没打光：全灭标记作废
	map_layer.visible = true
	field_layer.visible = false   # 老战场（空格子和分界线）别从地图底下透出来
	speed_btn.visible = false
	restart_btn.visible = false
	select_layer.visible = false
	slot_layer.visible = false
	title_layer.visible = false
	hud.show_pool(false)
	hud.show_log(false)
	hud.hide_end()
	hud.hide_stage()
	battle = Battle.new(data)
	selected_unit = null
	_preview.clear()
	_acting_cell = null
	_encounter = {}
	map_dialog.visible = false
	banner_box.visible = false
	# 地图页：标题和提示收进贴着屏幕底边的信息条（深色底上用亮字），岛体居中，右下角挂武将入口
	map_bar.visible = true
	roster_btn.visible = true
	save_btn.visible = true
	top_label.position = Vector2(16, 674)
	top_label.size = Vector2(320, 40)
	top_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	top_label.add_theme_color_override("font_color", PixelSkin.TEXT)
	hint_label.position = Vector2(352, 676)
	hint_label.size = Vector2(912, 36)
	hint_label.add_theme_color_override("font_color", PixelSkin.TEXT)
	top_label.text = "《%s》" % world_map.def["name"]
	hint_label.text = _map_hint()
	map_view.refresh()
	map_view.rebuild_clouds()   # 按当前雾区重铺装饰云（位置随机、限在本格内）
	_save_game()   # 回地图页 = 进度已定型：自动写进当前档位（打完仗、传送去新层都会走到这里）


func _map_hint() -> String:
	return world_map.def.get("hint", "点相邻格子移动，岩石挡路。亮着的是明雷；雾里藏着伏兵和 boss，击败 boss 通关。")


## 标题和提示回到战斗页的原位（地图页会把它们收进底部信息条）
func _reset_top_labels() -> void:
	top_label.position = Vector2(150, 10)
	top_label.size = Vector2(840, 38)
	top_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top_label.add_theme_color_override("font_color", PixelSkin.TEXT)
	hint_label.position = Vector2(16, 517)
	hint_label.size = Vector2(1248, 28)
	hint_label.add_theme_color_override("font_color", PixelSkin.GOLD)


## 地图上的点击：能走就走，走完按报告顺序处理触发
func _on_map_tile_clicked(r: int, c: int) -> void:
	if ui_state != "map" or _map_busy or map_dialog.visible:
		return
	_try_move(Vector2i(r - world_map.pos.x, c - world_map.pos.y))


func _try_move(delta: Vector2i) -> void:
	if not world_map.can_move(delta):
		hint_label.text = "只能走到相邻的格子：上下左右各一格。"
		return
	_map_busy = true
	var reports: Array = world_map.move(delta)
	for rep in reports:
		match rep["type"]:
			"ambush":
				map_view.refresh()
				if not await _beat(0.4, _run_id):
					_map_busy = false
					return
				_map_busy = false
				_start_map_battle(rep["event"], true)   # 暗雷：不给选择，直接进布阵
				return
			"boss":
				map_view.refresh()
				if not await _beat(0.3, _run_id):
					_map_busy = false
					return
				_map_busy = false
				_show_boss_dialog(rep["event"])   # boss：让玩家选战斗/撤退，撤退不消耗
				return
			"encounter":
				map_view.refresh()
				if not await _beat(0.25, _run_id):
					_map_busy = false
					return
				_map_busy = false
				_show_encounter(rep["event"])     # 明雷：让玩家选
				return
	map_view.refresh()
	# 踩上击败 boss 后出现的传送阵：稍等一步让脚落地，然后传送
	if world_map.boss_defeated and world_map.has_boss() and world_map.pos == world_map.exit_pos():
		if not await _beat(0.45, _run_id):
			_map_busy = false
			return
		_map_busy = false
		_to_next_map()
		return
	await _wait(0.12)
	_map_busy = false
	hint_label.text = _map_hint()


## 明雷的【战斗 / 跳过】选择框
func _build_map_dialog() -> void:
	map_dialog = Control.new()
	map_dialog.set_anchors_preset(Control.PRESET_FULL_RECT)
	map_dialog.visible = false
	map_layer.add_child(map_dialog)
	var veil := ColorRect.new()
	veil.color = Color(0.04, 0.03, 0.06, 0.6)
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_dialog.add_child(veil)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_dialog.add_child(center)
	var panel := PanelContainer.new()
	PixelSkin.style_panel(panel, PixelSkin.PANEL_LIGHT)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	map_dialog.set_meta("title", _box_label("", 36, PixelSkin.RED))
	box.add_child(map_dialog.get_meta("title"))
	map_dialog.set_meta("info", _box_label("", 12, PixelSkin.TEXT_DIM))
	box.add_child(map_dialog.get_meta("info"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(row)
	row.add_child(_box_button("战斗", PixelSkin.BUTTON_GREEN, _on_map_fight))
	var skip_btn := _box_button("跳过", PixelSkin.BUTTON_GREY, _on_map_skip)
	row.add_child(skip_btn)
	map_dialog.set_meta("skip_btn", skip_btn)   # boss 的选择框里这个按钮会改写成「撤退」


func _show_encounter(ev: Dictionary) -> void:
	_encounter = ev
	_dialog_boss = false
	var def: Dictionary = data.battles[ev["battle"]]
	var names: Array = []
	for e in def["enemy"]:
		names.append(data.generals[e["general"]]["name"])
	map_dialog.get_meta("title").text = "《%s》" % def["name"]
	map_dialog.get_meta("info").text = "敌人挡在路上：%s。要打一场吗？跳过的话这条路就算走通了。" % "、".join(names)
	map_dialog.get_meta("skip_btn").text = "跳过"
	map_dialog.visible = true


## boss 的【战斗/撤退】选择框：撤退不消耗任何东西，boss 留在原地随时可以再战
func _show_boss_dialog(ev: Dictionary) -> void:
	_encounter = ev
	_dialog_boss = true
	var def: Dictionary = data.battles[ev["battle"]]
	var names: Array = []
	for e in def["enemy"]:
		names.append(data.generals[e["general"]]["name"])
	if world_map.boss_style() == "minion":
		map_dialog.get_meta("title").text = "《%s》" % def["name"]
		map_dialog.get_meta("info").text = "%s 拦在路中间。要打一场，还是先撤退？撤退的话他不会消失，随时可以回来再战。" % "、".join(names)
	else:
		map_dialog.get_meta("title").text = "《%s》　本层 boss" % def["name"]
		map_dialog.get_meta("info").text = "雾散开了——本层 boss「%s」就守在这里：%s。要决战，还是先撤退？撤退的话它不会消失，以后随时可以回来再战。" % [def["name"], "、".join(names)]
	map_dialog.get_meta("skip_btn").text = "撤退"
	map_dialog.visible = true


func _on_map_fight() -> void:
	map_dialog.visible = false
	_start_map_battle(_encounter, false, _dialog_boss)


func _on_map_skip() -> void:
	map_dialog.visible = false
	if _dialog_boss:
		_encounter = {}   # 撤退：boss 不消失，什么都不消耗
		hint_label.text = "你撤了回来：本层 boss 还守在那里，随时可以再战。"
		map_view.refresh()
		return
	_encounter = {}   # 事件在踩上去触发时就消失了，跳过只是不用打
	hint_label.text = "跳过了这一仗，这里的敌人已经散去。"
	map_view.refresh()


## 从地图进一场战斗：记下事件，走正常的布阵 → 战斗流程。
## ambush = 暗雷中伏；boss = 本层 boss 战（打赢立传送阵、打输 boss 不消失），提示语不同
func _start_map_battle(ev: Dictionary, ambush: bool = false, boss: bool = false) -> void:
	_map_event = ev
	_map_is_boss = boss
	battle_id = ev["battle"]
	map_layer.visible = false
	_to_setup()
	if ambush:
		hint_label.text = "中伏！《%s》的敌人就藏在雾里，快布阵迎战。" % data.battles[battle_id]["name"]
	elif boss:
		if world_map.boss_style() == "minion":
			hint_label.text = "拦路的敌人就在眼前！《%s》，布阵迎战。" % data.battles[battle_id]["name"]
		else:
			hint_label.text = "本层 boss 就在眼前！《%s》，布阵决战。" % data.battles[battle_id]["name"]


## 结算面板的「返回地图」：事件在触发时就消失了；打输的惩罚是回出生点。
## boss 战打赢：boss 消失，原格出现传送阵；打输：boss 还在
func _return_to_map() -> void:
	_map_event = {}
	var boss_won: bool = _map_is_boss and battle.winner == Battle.PLAYER   # battle 是无类型的，不能用 := 推断
	_map_is_boss = false
	if battle.winner != Battle.PLAYER:
		world_map.reset_to_spawn()
	if boss_won:
		world_map.defeat_boss()
	_to_map()
	if boss_won:
		if world_map.boss_style() == "minion":
			hint_label.text = "拦路的敌人已被击败！尽头的传送阵开启了，踩上去就能去下一层。"
		else:
			hint_label.text = "本层 boss 已被击败！它守着的格子上出现了传送阵，踩上去就能去下一层。"


## 踩上 boss 格出现的传送阵：传去下一张地图（队伍状态照肉鸽规则带过去）；最后一章显示通关
func _to_next_map() -> void:
	var next: String = world_map.next_map()
	if next == "":
		_banner("通关！")
		hint_label.text = "你击败了最后一层的 boss，打通了整章。（后续章节和通关结算待做）"
		return
	world_map.setup(data, next)
	map_view._cloud_alpha.clear()
	_to_map()
	_banner("进入下一层　《%s》" % world_map.def["name"])


# ---------- 武将图鉴 ----------


## 武将图鉴：不进战斗就能看每名武将的状态。**整页全屏**：深色底、顶上标题、右上角关闭，
## 三列排开——最左选将栏（图+名字，点谁看谁），中间大形象+名字+势力，右边详情
## （血量、护甲能量条，穿甲、速度，技能和效果）。全屏定死布局后，切换武将（比如技能
## 一个和两个的差别）不会再让画面跟着缩放；没内容的空位就空着，以后加技能、属性直接往右列塞。
## 状态一律走 _deploy_state：图鉴里看到的就是上阵会用的，和布阵页口径一致。
func _build_roster() -> void:
	roster_layer = Control.new()
	roster_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	roster_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	roster_layer.visible = false
	add_child(roster_layer)   # 最后添加：盖在选关界面上面
	var bg := ColorRect.new()
	bg.color = Color(0.06, 0.05, 0.09)   # 不透机的墨色底：全屏页面，不露底下的地图
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	roster_layer.add_child(bg)
	roster_layer.add_child(PixelSkin.label(Rect2(0, 18, 1280, 48), 36, HORIZONTAL_ALIGNMENT_CENTER, PixelSkin.GOLD, "武将"))
	roster_layer.add_child(PixelSkin.button(Rect2(1120, 20, 136, 44), "关闭", PixelSkin.BUTTON_GREY, 24, _close_roster))
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE   # 纯布局容器：不挡鼠标，右上角的「关闭」在它下面一层也能点到
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 84)    # 顶上让给标题和关闭按钮
	margin.add_theme_constant_override("margin_bottom", 24)
	roster_layer.add_child(margin)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 24)
	margin.add_child(columns)

	# 最左列：选将栏——一条就是一张小图 + 名字，点谁看谁，选中的金框。
	# 装进滚动容器：以后武将超过一屏也放得下
	var nav_scroll := ScrollContainer.new()
	nav_scroll.custom_minimum_size = Vector2(158, 0)
	nav_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	columns.add_child(nav_scroll)
	nav_box = VBoxContainer.new()
	nav_box.add_theme_constant_override("separation", 6)
	nav_scroll.add_child(nav_box)
	_rebuild_roster_nav()

	# 中列：大形象、名字、势力。整列上下居中，空出的地方匀给上下
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 8)
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	columns.add_child(left)
	var pic := Control.new()        # 一块 232×232 的地方，里面站一个 Actor
	pic.custom_minimum_size = Vector2(232, 232)
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(pic)
	roster_actor = Actor.new()
	pic.add_child(roster_actor)
	roster_name = _box_label("", 36, PixelSkin.GOLD)
	left.add_child(roster_name)
	roster_faction = _box_label("", 12, PixelSkin.TEXT_DIM)
	left.add_child(roster_faction)

	# 右列：详情。宽度撑满剩余画面，技能多了往下长就是了
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 10)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(right)
	var head := _box_label("详情", 24, PixelSkin.GOLD)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	right.add_child(head)
	roster_detail = VBoxContainer.new()
	roster_detail.add_theme_constant_override("separation", 6)
	right.add_child(roster_detail)
	_select_roster(0)


## 选将栏按当前拥有的武将重排：阵亡的不再出现；以后加招募，这里也自动跟上
func _rebuild_roster_nav() -> void:
	for child in nav_box.get_children():
		nav_box.remove_child(child)
		child.queue_free()
	roster_avatars.clear()
	for i in owned_generals.size():
		var g0: Dictionary = data.generals[owned_generals[i]]
		var b := Button.new()
		b.custom_minimum_size = Vector2(140, 64)
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = g0["name"]
		PixelSkin.style_button(b, PixelSkin.BUTTON_GREY, 12)
		var pic := TextureRect.new()
		pic.texture = Sprites.texture_for(owned_generals[i])
		pic.texture_filter = Sprites.filter_for(owned_generals[i])
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.position = Vector2(10, 8)
		pic.size = Vector2(48, 48)
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(pic)
		b.add_child(PixelSkin.label(Rect2(66, 0, 70, 64), 24, HORIZONTAL_ALIGNMENT_LEFT, PixelSkin.TEXT, g0["name"]))
		b.pressed.connect(_select_roster.bind(i))
		nav_box.add_child(b)
		roster_avatars.append(b)


## 选中第 index 名武将：换头像高亮、大形象和右边的详情
func _select_roster(index: int) -> void:
	if owned_generals.is_empty():
		return   # 防御：名单空了（全灭）直接不动，别在 owned_generals[0] 上越界
	roster_index = index
	var id: String = owned_generals[index]
	var g: Dictionary = data.generals[id]
	var st: Dictionary = _deploy_state(id)
	for i in roster_avatars.size():
		PixelSkin.style_button(roster_avatars[i], PixelSkin.GOLD if i == index else PixelSkin.BUTTON_GREY, 12)
	roster_actor.show_same(id, false, Vector2(232, 232))   # 换人才重摆；同一个人不打断他正在做的动作
	roster_name.text = g["name"]
	roster_faction.text = str(g["faction"])
	for child in roster_detail.get_children():
		roster_detail.remove_child(child)
		child.queue_free()
	roster_detail.add_child(_roster_stat("血量", "%d/%d" % [int(st["hp"]), int(g["hp"])], _stat_bar(int(st["hp"]), int(g["hp"]))))
	roster_detail.add_child(_roster_stat("护甲", "%d/%d" % [int(st["armor"]), int(g["armor"])], _stat_bar(int(st["armor"]), int(g["armor"]))))
	roster_detail.add_child(_roster_stat("穿甲", str(int(g["pen"])), null))
	var spd_text := str(int(st["speed"]))
	if int(st["speed"]) > int(g["speed"]):
		spd_text += "（+%d）" % (int(st["speed"]) - int(g["speed"]))
	roster_detail.add_child(_roster_stat("速度", spd_text, null))
	if int(st["dmg_bonus"]) > 0:
		roster_detail.add_child(_roster_stat("伤害加成", "+%d" % int(st["dmg_bonus"]), null))
	var head := _box_label("技能", 24, PixelSkin.GOLD)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	roster_detail.add_child(head)
	for sid in g["skills"]:
		roster_detail.add_child(_roster_skill(data.skills[sid]))


func _to_roster() -> void:
	if owned_generals.is_empty():
		return   # 全军覆没后不该再有图鉴可看：防一手空名单越界
	_rebuild_roster_nav()          # 重排：打了几仗之后名单可能变了（阵亡的消失）
	if roster_index >= owned_generals.size():
		roster_index = 0
	_select_roster(roster_index)   # 重灌一遍：打了几仗之后状态可能变了
	roster_layer.visible = true


func _close_roster() -> void:
	roster_layer.visible = false


## 详情里的一行：标签 + 数值（+ 可选的能量条）
func _roster_stat(label_text: String, value: String, bar: Control) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var lab := _box_label(label_text, 24, PixelSkin.TEXT)
	lab.custom_minimum_size = Vector2(96, 30)
	row.add_child(lab)
	var val := _box_label(value, 24, PixelSkin.TEXT)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	val.custom_minimum_size = Vector2(180, 30)
	row.add_child(val)
	if bar != null:
		row.add_child(bar)
	return row


## 详情里的能量条：深色底 + 彩色填充，颜色规则和武将池卡片、战场血条一致
func _stat_bar(cur: int, max_value: int) -> Control:
	var w := 420.0
	var back := Panel.new()
	back.custom_minimum_size = Vector2(w, 30)
	back.add_theme_stylebox_override("panel", PixelSkin.box(PixelSkin.SLAB_EMPTY))
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill := ColorRect.new()
	var ratio := clampf(float(cur) / float(maxi(1, max_value)), 0.0, 1.0)
	fill.position = Vector2(2, 2)
	fill.size = Vector2(floorf((w - 4.0) * ratio / 2.0) * 2.0, 26)
	fill.color = PixelSkin.GREEN if ratio > 0.5 else (PixelSkin.GOLD if ratio > 0.25 else PixelSkin.RED)
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	back.add_child(fill)
	return back


## 详情里的一个技能：名字一行、效果一行
func _roster_skill(sk: Dictionary) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	var head := _box_label("【%s】" % sk["name"], 24, PixelSkin.GOLD)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	box.add_child(head)
	var desc := _box_label(sk["desc"], 12, PixelSkin.TEXT_DIM)
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	desc.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(700, 0)
	box.add_child(desc)
	return box


# ---------- 存档界面 ----------


## 存档界面：全屏墨色底、标题、三张档位卡。空档整块点下去开新局；有档的读档，卡上带「删除」。
## 摘要只报数量不报名字：打到哪张图、武将几个、道具几个、存于何时
func _build_slots() -> void:
	slot_layer = Control.new()
	slot_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	slot_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	slot_layer.visible = false
	add_child(slot_layer)
	var bg := ColorRect.new()
	bg.color = Color(0.06, 0.05, 0.09)   # 不透明的墨色底：选档时不露底下的界面
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot_layer.add_child(bg)
	slot_layer.add_child(PixelSkin.label(Rect2(0, 118, 1280, 56), 44, HORIZONTAL_ALIGNMENT_CENTER, PixelSkin.GOLD, "三国肉鸽"))
	slot_layer.add_child(PixelSkin.label(Rect2(0, 184, 1280, 26), 16, HORIZONTAL_ALIGNMENT_CENTER, PixelSkin.TEXT_DIM, "选择存档"))
	var box := VBoxContainer.new()
	box.position = Vector2(330, 258)
	box.add_theme_constant_override("separation", 18)
	slot_layer.add_child(box)
	for i in SaveSystem.SLOT_COUNT:
		var card := Button.new()
		card.custom_minimum_size = Vector2(620, 100)
		card.focus_mode = Control.FOCUS_NONE
		PixelSkin.style_button(card, PixelSkin.PANEL, 24)
		card.pressed.connect(_on_slot_pressed.bind(i))
		card.add_child(PixelSkin.label(Rect2(24, 10, 220, 34), 24, HORIZONTAL_ALIGNMENT_LEFT, PixelSkin.TEXT, "存档%s" % ["一", "二", "三"][i]))
		var summary := PixelSkin.label(Rect2(24, 54, 470, 28), 16, HORIZONTAL_ALIGNMENT_LEFT, PixelSkin.TEXT_DIM, "")
		card.add_child(summary)
		var del := PixelSkin.button(Rect2(504, 26, 100, 48), "删除", PixelSkin.BUTTON_GREY, 20, _on_slot_delete_pressed.bind(i))
		del.visible = false
		card.add_child(del)
		box.add_child(card)
		slot_btns.append(card)
		slot_summaries.append(summary)
		slot_delete_btns.append(del)


## 打开存档界面（启动、或地图页点「存档」）：按三个档位的实际文件重画摘要
func _open_slots() -> void:
	_run_id += 1          # 作废还在后台跑的战斗流程（保险）
	ui_state = "slots"
	title_layer.visible = false
	_delete_arm = -1
	_refresh_slots()
	slot_layer.visible = true


## 按档位文件重画三张卡：空档显示"空"，有档显示图名 + 武将数 + 道具数 + 存档时间
func _refresh_slots() -> void:
	for i in SaveSystem.SLOT_COUNT:
		var info: Dictionary = SaveSystem.peek(i)
		var del: Button = slot_delete_btns[i]
		del.visible = not info.is_empty()
		del.text = "删除"
		if info.is_empty():
			slot_summaries[i].text = "—— 空 ——　点击开新局"
			continue
		var m: Dictionary = data.maps.get(info["map_id"], {})
		slot_summaries[i].text = "%s　武将 %d 人　道具 %d 个　%s" % [m.get("name", str(info["map_id"])), int(info["generals"]), int(info["items"]), info["saved_at"]]


## 点档位卡：有档读档；空档（或文件坏了）开新局。正在二次确认删除时，这一下只收掉确认
func _on_slot_pressed(slot: int) -> void:
	if _delete_arm >= 0:
		_delete_arm = -1
		_refresh_slots()
		return
	if not _load_game(slot):
		_start_new_run(slot)


## 删除档位：第一下只把按钮变成「确认删除」，再点同一档才真删
func _on_slot_delete_pressed(slot: int) -> void:
	if _delete_arm == slot:
		SaveSystem.erase_slot(slot)
		_delete_arm = -1
		_refresh_slots()
	else:
		_delete_arm = slot
		slot_delete_btns[slot].text = "确认删除"


## 开新局：名单回到只有关羽，绑上档位。回地图页时 _save_game 会立刻把开局写进档
func _start_new_run(slot: int) -> void:
	slot_index = slot
	owned_generals = ["guanyu"]
	team_state = []
	items = {}
	hud.rebuild_pool()
	world_map.setup(data, data.map_order[0])
	map_view._cloud_alpha.clear()
	slot_layer.visible = false
	_to_map()


## 读档：把整局进度还原出来。文件不存在/坏了/图已不存在返回 false，调用方改走开新局
func _load_game(slot: int) -> bool:
	var st: Dictionary = SaveSystem.load_slot(slot)
	if st.is_empty() or not data.maps.has(str(st.get("map_id", ""))):
		return false
	slot_index = slot
	owned_generals = st.get("owned", []).duplicate()
	if owned_generals.is_empty():
		owned_generals = ["guanyu"]   # 防一手坏档：没有名单就按新开局给关羽
	team_state = st.get("team_state", [])
	items = st.get("items", {})
	hud.rebuild_pool()
	world_map.setup(data, str(st["map_id"]))
	world_map.pos = Vector2i(int(st["pos"][0]), int(st["pos"][1]))
	var fog: Array = st.get("fog", [])
	for r in world_map.size.x:
		for c in world_map.size.y:
			world_map.fog[r][c] = r < fog.size() and c < fog[r].size() and bool(fog[r][c])
	world_map.done.clear()
	for key in st.get("done", []):
		world_map.done[str(key)] = true
	world_map.boss_defeated = bool(st.get("boss_defeated", false))
	map_view._cloud_alpha.clear()
	slot_layer.visible = false
	_to_map()
	return true


## 把整局进度写进当前档位。没绑档位（自检、老关卡流程）不落盘
func _save_game() -> void:
	if slot_index < 0:
		return
	var fog := []
	for r in world_map.size.x:
		fog.append(world_map.fog[r].duplicate())
	var now: Dictionary = Time.get_datetime_dict_from_system()
	SaveSystem.save_slot(slot_index, {
		"version": 1,
		"saved_at": "%04d-%02d-%02d %02d:%02d" % [now["year"], now["month"], now["day"], now["hour"], now["minute"]],
		"map_id": world_map.def["id"],
		"pos": [world_map.pos.x, world_map.pos.y],
		"fog": fog,
		"done": world_map.done.keys(),
		"boss_defeated": world_map.boss_defeated,
		"owned": owned_generals,
		"team_state": team_state,
		"items": items,
	})


# ---------- 冒险总览 ----------


## 冒险总览：全军覆没后的收尾界面。失败面板（血量耗尽）停两秒后自动弹出，
## 左列是最终队伍的武将（头像 + 名字 + 阵亡 + 最终血量），右列是道具总览，
## 底部「返回标题」清掉当前档位、回存档界面——肉鸽规则，全灭即这一局终了。
func _build_summary() -> void:
	summary_layer = Control.new()
	summary_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	summary_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	summary_layer.visible = false
	add_child(summary_layer)
	var bg := ColorRect.new()
	bg.color = Color(0.06, 0.05, 0.09)   # 不透机的墨色底：不露底下的战场和失败面板
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	summary_layer.add_child(bg)
	summary_layer.add_child(PixelSkin.label(Rect2(0, 64, 1280, 56), 44, HORIZONTAL_ALIGNMENT_CENTER, PixelSkin.GOLD, "冒险结束"))
	summary_layer.add_child(PixelSkin.label(Rect2(0, 132, 1280, 26), 16, HORIZONTAL_ALIGNMENT_CENTER, PixelSkin.TEXT_DIM,
		"血量耗尽——队伍里的武将全部阵亡，本次冒险到此为止。"))
	summary_layer.add_child(PixelSkin.label(Rect2(120, 200, 300, 36), 24, HORIZONTAL_ALIGNMENT_LEFT, PixelSkin.GOLD, "最终队伍"))
	summary_squad_box = VBoxContainer.new()
	summary_squad_box.position = Vector2(120, 248)
	summary_squad_box.size = Vector2(500, 340)
	summary_squad_box.add_theme_constant_override("separation", 10)
	summary_layer.add_child(summary_squad_box)
	summary_layer.add_child(PixelSkin.label(Rect2(720, 200, 300, 36), 24, HORIZONTAL_ALIGNMENT_LEFT, PixelSkin.GOLD, "道具"))
	summary_items_label = PixelSkin.label(Rect2(720, 248, 440, 200), 12, HORIZONTAL_ALIGNMENT_LEFT, PixelSkin.TEXT_DIM)
	summary_items_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary_items_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	summary_layer.add_child(summary_items_label)
	summary_layer.add_child(PixelSkin.button(Rect2(556, 628, 168, 44), "返回标题", PixelSkin.BUTTON_GREY, 24, _on_summary_home))


## 按快照重灌总览内容：每次全灭的队伍不一样
func _fill_summary() -> void:
	for child in summary_squad_box.get_children():
		summary_squad_box.remove_child(child)
		child.queue_free()
	for e in _final_squad:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var pic := TextureRect.new()
		pic.texture = Sprites.texture_for(e["id"])
		pic.texture_filter = Sprites.filter_for(e["id"])
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.custom_minimum_size = Vector2(48, 48)
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(pic)
		var name_l := PixelSkin.label(Rect2(0, 8, 120, 32), 24, HORIZONTAL_ALIGNMENT_LEFT, PixelSkin.TEXT, e["name"])
		name_l.custom_minimum_size = Vector2(120, 32)
		name_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(name_l)
		var dead := PixelSkin.label(Rect2(0, 8, 70, 32), 24, HORIZONTAL_ALIGNMENT_LEFT, PixelSkin.RED, "阵亡")
		dead.custom_minimum_size = Vector2(70, 32)
		dead.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(dead)
		var hp_text := PixelSkin.label(Rect2(0, 8, 160, 32), 12, HORIZONTAL_ALIGNMENT_LEFT, PixelSkin.TEXT_DIM,
			"最终血量 %d/%d" % [maxi(0, int(e["hp"])), int(e["max_hp"])])
		hp_text.custom_minimum_size = Vector2(160, 32)
		hp_text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(hp_text)
		summary_squad_box.add_child(row)
	if items.is_empty():
		summary_items_label.text = "本次冒险没有获得道具。"
	else:
		var lines: Array = []
		for id in items:
			lines.append("%s ×%d" % [id, int(items[id])])
		summary_items_label.text = "\n".join(lines)


## 全灭收尾：停两秒（让人看清"血量耗尽"）再自动弹总览。这期间点了重新布阵/选关就不弹了
func _open_summary_later() -> void:
	if not await _beat(2.0, _run_id):
		return
	if ui_state != "over" or not _run_over:
		return
	_show_run_summary()


func _show_run_summary() -> void:
	_fill_summary()
	summary_layer.visible = true


## 总览上的「返回标题」：全灭即终局，清掉当前档位再回存档界面（没绑档位的不用清）
func _on_summary_home() -> void:
	if slot_index >= 0:
		SaveSystem.erase_slot(slot_index)
	_run_over = false
	_final_squad = []
	summary_layer.visible = false
	_open_slots()


# ---------- 标题界面 ----------


## 进标题界面：启动的第一眼。ui_state 记成 "title"，点「开始游戏」选完档才进游戏流程
func _enter_title() -> void:
	_run_id += 1
	ui_state = "title"
	slot_layer.visible = false
	title_layer.visible = true


## 标题界面：概念图加工出的像素背景铺满全屏——金色标题字、「开始游戏」木牌和 ENTER GAME
## 都已经画在图里（加工脚本 tools/title/prep_title_bg.py，水印和假 UI 条已在源头裁掉）。
## 代码只做三件事让画面"活"起来、点得动：
##   ① 背景图最近邻放大铺满（图是 640×360，正好两倍铺满 1280×720，颗粒感和像素小人一致）；
##   ② 在图里木牌的位置盖一条呼吸的金色光晕 + 满屏飘升的金色火星（战场余烬）；
##   ③ 木牌上盖一个隐形的真按钮负责点击，悬停时光晕变亮。
## 以后换背景图若木牌挪了位置，改 _build_title 里的 plaque_img 一个常量即可。
func _build_title() -> void:
	# 背景图里木牌的格子（含金框和四角饰件）：按 640×360 原图像素写的，显示时坐标和尺寸都 ×2。
	# 必须包住整个金框——悬停放大的是这块，框不全就会出现"只有脸放大、金框不动"的错位感。
	# 要和 tools/title/prep_title_bg.py 里的 PLAQUE 保持一致
	var plaque_img := Rect2(237, 241, 173, 58)
	var plaque := Rect2(plaque_img.position * 2, plaque_img.size * 2)

	title_layer = Control.new()
	title_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	title_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	title_layer.visible = false
	add_child(title_layer)

	# 背景：图和窗口都是 16:9，全屏锚点一比一铺满、不变形不露边。项目素材不走 Godot
	# 的导入系统（assets/.gdignore），统一运行时直接读文件，跟 sprites.gd 一个读法
	var bg := TextureRect.new()
	bg.texture = ImageTexture.create_from_image(Image.load_from_file(ProjectSettings.globalize_path("res://assets/title/title_bg.png")))
	bg.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST   # 像素图放大必须最近邻，双线性会糊
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE         # 不按原图尺寸撑开，按锚点铺满
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_layer.add_child(bg)

	# 「开始游戏」木牌的本体：从背景里裁出来的同一块像素（tools/title/prep_title_bg.py
	# 第 5 步），叠在背景的木牌上、一像素不差。悬停放大、按下弹一下的都是它——
	# 背景里那块被它严严盖住，放大时才不会露出第二块边。PLAQUE 坐标两边要保持一致
	title_plaque = TextureRect.new()
	title_plaque.texture = ImageTexture.create_from_image(Image.load_from_file(ProjectSettings.globalize_path("res://assets/title/title_btn.png")))
	title_plaque.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST   # 像素图放大保持颗粒
	title_plaque.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	title_plaque.stretch_mode = TextureRect.STRETCH_SCALE
	title_plaque.position = plaque_img.position * 2                   # 和背景同源：坐标同样 ×2
	title_plaque.size = plaque.size
	title_plaque.pivot_offset = plaque.size / 2.0                     # 以木牌中心为轴放大
	title_plaque.mouse_filter = Control.MOUSE_FILTER_IGNORE           # 点击由上面的隐形按钮接
	title_layer.add_child(title_plaque)

	# 呼吸的金色光晕：一张代码现做的径向渐变（中心暖金、往边缘完全透明），比木牌大一圈，
	# 光从牌子里往外溢。特意不用带边框的样式盒——那种会显出一圈方方的轮廓，看着像贴了张卡片
	var glow := TextureRect.new()
	var glow_tex := GradientTexture2D.new()
	glow_tex.width = 360
	glow_tex.height = 180
	glow_tex.fill = GradientTexture2D.FILL_RADIAL   # 径向渐变：从圆心向外渐隐
	glow_tex.fill_from = Vector2(0.5, 0.5)          # 圆心在贴图正中
	glow_tex.fill_to = Vector2(0.5, 0.0)            # 半径到上缘：椭圆铺满整张贴图
	var glow_gradient := Gradient.new()
	glow_gradient.set_color(0, Color(1.0, 0.87, 0.55, 0.42))   # 中心：暖金半透明
	glow_gradient.set_color(1, Color(1.0, 0.87, 0.55, 0.0))    # 边缘：完全透明
	glow_tex.gradient = glow_gradient
	glow.texture = glow_tex
	glow.size = Vector2(360, 180)
	glow.position = plaque.position + (plaque.size - glow.size) / 2.0   # 罩住木牌、四周留一圈溢光
	glow.pivot_offset = glow.size / 2.0             # 缩放以中心为轴（按下时光晕向外胀）
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_layer.add_child(glow)
	title_glow = glow
	# 呼吸：self_modulate 的透明度缓慢起伏。悬停/按下的增亮改写在 modulate（颜色乘区）上，
	# 两个通道互不打架，呼吸一直都在
	var glow_tween := glow.create_tween().set_loops()
	glow_tween.tween_property(glow, "self_modulate:a", 1.0, 1.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	glow_tween.tween_property(glow, "self_modulate:a", 0.3, 1.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	# 隐形的真按钮：样式全清空（StyleBoxEmpty，连 disabled 态也要清，不然按下后会冒出灰盒子）
	# 不画任何东西，只负责接点击。悬停把光晕明显推亮，移开缓缓还原——鼠标放上去得一眼看出"点我"
	title_btn = Button.new()
	title_btn.position = plaque.position
	title_btn.size = plaque.size
	title_btn.focus_mode = Control.FOCUS_NONE
	for state in ["normal", "hover", "pressed", "disabled"]:
		title_btn.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	title_btn.pressed.connect(_on_start_pressed)
	title_btn.mouse_entered.connect(func():
		_glow_boost(Color(1.6, 1.5, 1.2, 1.0), 0.12)   # 悬停：光晕明显变亮
		_plaque_zoom(Vector2(1.06, 1.06), 0.16))       #          木牌也变大一点，像迎上来
	title_btn.mouse_exited.connect(func():
		_glow_boost(Color.WHITE, 0.3)                  # 移开：光晕缓缓还原
		_plaque_zoom(Vector2.ONE, 0.2))                #        木牌缩回原样
	title_layer.add_child(title_btn)

	# 金色火星：从画面下缘缓缓升起、微微摇曳，像战场上飘过来的余烬。
	# preprocess 让画面一打开火星就已在半空，不用干等它们从零开始升
	var embers := CPUParticles2D.new()
	embers.position = Vector2(640, 740)                          # 发射口在画面下缘外
	embers.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	embers.emission_rect_extents = Vector2(720, 8)               # 横着一条缝：整个宽度都有火星
	embers.amount = 26
	embers.lifetime = 8.0
	embers.preprocess = 8.0
	embers.direction = Vector2(0, -1)
	embers.spread = 10.0
	embers.gravity = Vector2(0, -16)                             # 负重力 = 缓缓上飘
	embers.initial_velocity_min = 16.0
	embers.initial_velocity_max = 44.0
	embers.scale_amount_min = 1.0
	embers.scale_amount_max = 3.0
	embers.color = PixelSkin.GOLD
	var fade := Gradient.new()                                   # 一生三段：出生透明→低空最亮→消散透明
	fade.set_color(0, Color(PixelSkin.GOLD, 0.0))
	fade.add_point(0.25, Color(PixelSkin.GOLD, 0.85))
	fade.set_color(1, Color(PixelSkin.GOLD, 0.0))
	embers.color_ramp = fade
	title_layer.add_child(embers)


## 点「开始游戏」：光晕瞬间爆亮、木牌再迎一下、光向外胀一圈（明确的"按下去了"），
## 演完这一下再收标题去选档
func _on_start_pressed() -> void:
	title_btn.disabled = true                       # 反馈演完之前不接第二次点击
	_glow_boost(Color(2.0, 1.85, 1.5, 1.0), 0.01)   # 瞬间到最亮：点击的第一下反馈
	_plaque_zoom(Vector2(1.1, 1.1), 0.14)           # 木牌在悬停放大的基础上再迎一下
	var bloom := title_glow.create_tween()          # 光晕向外胀一圈，像光"绽开"
	bloom.tween_property(title_glow, "scale", Vector2(1.08, 1.08), 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	await get_tree().create_timer(0.18).timeout
	_open_slots()


## 把光晕往某个亮度推过去（悬停变亮、移开还原、按下爆亮共用）。每次先杀掉上一个补间，
## 不然两次增亮会互相拉扯。目标写在 modulate（颜色乘区）上，不碰呼吸用的 self_modulate
func _glow_boost(to: Color, time: float) -> void:
	if glow_fx != null and glow_fx.is_valid():
		glow_fx.kill()
	glow_fx = title_glow.create_tween()
	glow_fx.tween_property(title_glow, "modulate", to, time)


## 把木牌放大/缩回（悬停变大、移开还原、按下再迎一下共用）。TRANS_BACK 在到位前会轻轻
## 弹过头一点点，像按钮"迎上来"接住鼠标。同样先杀上一个补间，免得放大缩小互相拉扯
func _plaque_zoom(to: Vector2, time: float) -> void:
	if plaque_fx != null and plaque_fx.is_valid():
		plaque_fx.kill()
	plaque_fx = title_plaque.create_tween()
	plaque_fx.tween_property(title_plaque, "scale", to, time).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


# ---------- 队伍状态（runMode）----------


## 某名武将现在上阵会用什么状态（不含站位）。武将池的面板显示和开战入参都走这里，保证看到的就
## 是上场用的。以后加新的 run_mode 时，改这里和 _apply_result。
func _deploy_state(general_id: String) -> Dictionary:
	var st: Dictionary = {}
	match run_mode:
		"roguelike":
			st = _team_entry(general_id).duplicate()   # 有上一场留下的状态就接着用
		"resetPerBattle":
			pass                                       # 占位：每场都从满状态开始
		"recoverAfterBattle":
			pass                                       # 占位：继承状态并回满血甲
	if st.is_empty():
		st = data.fresh_state(general_id)              # 没有存量状态：满状态上场
	return st


## 武将池要显示的每名武将的当前状态（只列拥有的武将）
func _pool_states() -> Dictionary:
	var out := {}
	for id in owned_generals:
		out[id] = _deploy_state(id)
	return out


## 布阵 + 队伍状态 → 战斗的入参
func _build_player_team() -> Array:
	var out: Array = []
	for p in setup_units:
		var st: Dictionary = _deploy_state(p["general"])
		st["row"] = p["row"]
		st["col"] = p["col"]
		out.append(st)
	return out


## 队伍状态里某名武将的条目；没有就返回空字典
func _team_entry(general_id: String) -> Dictionary:
	for st in team_state:
		if st["general"] == general_id:
			return st
	return {}


## 打完了：按 run_mode 决定队伍状态怎么延续；阵亡的武将从名单里永久消失（肉鸽规则）。
## 中途放弃（重新布阵、返回选关）不会走到这里，弃战不算阵亡。
func _apply_result() -> void:
	if setup_units.is_empty():
		return   # 0 人上阵的判负没人参战，队伍状态原样保留
	var result: Dictionary = battle.result()
	var deployed_ids: Array = []
	for p in setup_units:
		deployed_ids.append(p["general"])
	var survivor_ids := {}
	for st in result["player_team"]:
		survivor_ids[st["general"]] = true
	for id in deployed_ids:
		if not survivor_ids.has(id):
			owned_generals.erase(id)   # 阵亡：永久消失
	match run_mode:
		"roguelike":
			# 幸存者带战后状态；没上场的武将原样保留；阵亡者的旧条目随之丢弃
			var merged: Array = []
			for st in team_state:
				if survivor_ids.has(st["general"]) or not owned_generals.has(st["general"]):
					continue
				merged.append(st)
			for st in result["player_team"]:
				merged.append(st)
			team_state = merged
		"resetPerBattle":
			pass                                 # 占位：每场战斗重置为满状态，队伍状态不动
		"recoverAfterBattle":
			pass                                 # 占位：继承队伍状态，战后回满血甲
	# 全军覆没：名单上的最后一批人全部阵亡，冒险到此为止。先把最终队伍拍快照给总览界面看
	_run_over = owned_generals.is_empty()
	_final_squad = []
	if _run_over:
		for u in battle.units:
			if u.side == Battle.PLAYER:
				_final_squad.append({"id": u.def_id, "name": u.name, "hp": u.hp,
					"max_hp": u.max_hp, "alive": u.alive})


# ---------- 战斗流程 ----------


func _start_battle() -> void:
	hud.show_pool(false)
	hud.show_log(true)
	hud.clear_log()
	hud.show_idle()
	hint_label.text = "战斗开始。"
	ui_state = "busy"
	_apply_modes()
	_run_battle(_run_id)   # 不等待它，让它自己在后台按节奏推进


func _pick_hint(info: Dictionary) -> String:
	if info.forced != null:
		return "本回合我方先手，第一手固定由队里最快的 %s 出手：点击他。" % info.forced.name
	if info.tied.size() > 0:
		return "我方队里最快的并列，第一手由你决定：点击 %s 中的一个。" % _names(info.tied)
	return "轮到我方：点击高亮的武将出手。灰色是已行动，紫色是休整中。"


func _run_battle(run: int) -> void:
	if battle.over:
		_log("我方没有上阵武将，按规则直接判负。")
		if not await _beat(0.5, run):
			return
		_apply_result()
		_show_end()
		return
	await _show_events([battle.start_round()])
	while not battle.over and run == _run_id:
		var info: Dictionary = battle.turn_info()
		if info.side == Battle.PLAYER:
			if battle.selectable_units().is_empty():
				# 只剩休整中的武将：这一手照常结算，但不出手
				if not await _beat(0.8, run):
					return
				await _show_events(battle.act(battle.pending_units(Battle.PLAYER)[0], "", {}))
			else:
				ui_state = "pick_unit"
				hint_label.text = _pick_hint(info)
				hud.show_idle()
				_apply_modes()
				await action_done
				if run != _run_id:
					return
				await _show_events(battle.act(selected_unit, pending_skill_id, pending_choice))
				selected_unit = null
		else:
			hint_label.text = "轮到敌方…"
			if not await _beat(1.0, run):
				return
			var d: Dictionary = battle.ai_decide()
			await _show_events(battle.act(d.unit, d.skill, d.choice))
		if run != _run_id:
			return
		ui_state = "busy"
		_apply_modes()
		var more: Array = battle.end_turn()
		if not await _beat(0.3 if not more.is_empty() else 0.6, run):
			return
		if not more.is_empty():
			await _show_events(more)
	if run == _run_id:
		_apply_result()
		_show_end()


## 停顿一下。如果这期间玩家重新布阵或换了关卡，返回 false，调用方就此收手
func _beat(seconds: float, run: int) -> bool:
	await _wait(seconds)
	return run == _run_id


## 出手以后等多久再演结果。劈砍：刀落到身上那一刻（0.35 秒）；
## 施法（关羽的武圣）：等红气绕完一整圈再结算，见 Actor.CAST_HOLD
func _action_beat(cell: UnitCell, kind: String) -> float:
	if cell.actor.is_rig and (kind == "buff_damage" or kind == "buff_speed" or kind == "heal_rest"):
		return 0.05 + Actor.CAST_HOLD
	return 0.35


## 等这一格里的武将把手上的动作放完（劈砍、施法）。最多等 2 秒（按当前倍速算），动作卡住了也不耽误战斗往下走
func _wait_action(cell: UnitCell, run: int) -> bool:
	var waited := 0.0
	while run == _run_id and cell.actor.is_busy() and waited < 2.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	return run == _run_id


## 把一串事件按节奏演出来：小人冲出去、挨打闪白震屏、弹数字、写战斗记录。
## 规则那边的数值早就结算完了，画面上的血条跟着事件一步一步变。
func _show_events(events: Array) -> void:
	var run: int = _run_id
	for e in events:
		match e.type:
			"round_start":
				var who: String = _side_name(e.first)
				var tie: String = "（速度和打平，抽签）" if e.tie else ""
				var level_name: String = data.battles[battle_id]["name"]
				top_label.text = "《%s》　第 %d 回合　先手：%s　速度和 我方 %d ：敌方 %d" % [level_name, e.round, who, e.speed[0], e.speed[1]]
				_log("[color=#e6b650]—— 第 %d 回合：速度和 我方 %d ：敌方 %d，%s先手%s ——[/color]" % [e.round, e.speed[0], e.speed[1], who, tie])
				_banner("第 %d 回合　%s先手" % [e.round, who])
				if not await _beat(1.1, run):
					return
			"action":
				_acting_cell = _cell_of(e.unit)
				hud.show_unit(e.unit, false)   # 出手期间只看说明，不摆技能按钮
				hud.set_desc("【%s】%s" % [e.skill["name"], e.skill["desc"]])
				_log("%s %s 使用「%s」" % [_tag(e.unit.side), e.unit.name, e.skill["name"]])
				_cell_of(e.unit).act(1 if e.unit.side == Battle.PLAYER else -1, e.skill["kind"])
				hud.stage_play(e.skill["kind"])
				_apply_modes()
				if not await _beat(_action_beat(_cell_of(e.unit), e.skill["kind"]), run):
					return
			"hit":
				var cell := _cell_of(e.target)
				cell.shown_hp = e.hp_before       # 先回到挨打前的数字，再让血条滑下去
				cell.shown_armor = e.armor_before
				cell.hurt()
				_popup(e.target, "-%d" % e.loss, PixelSkin.RED)
				var note: String = "（无视护甲）" if e.ignore_armor else ""
				if e.negated > 0:
					note = "（护甲抵消 %d）" % e.negated
					_popup(e.target, "护甲 -%d" % e.negated, PixelSkin.TEXT_DIM, true)
				_log("　→ %s 受到 %d 点伤害%s，剩余护甲 %d" % [_name(e.target), e.loss, note, maxi(0, e.target.armor)])
				cell.slide_to(e.target.hp, e.target.armor)
				_shake(5.0)
				if not await _beat(0.65, run):
					return
			"death":
				_log("　%s 倒下" % _name(e.unit))
				var fallen := _cell_of(e.unit)
				fallen.fall()
				# 拆了件的武将（关羽）倒下以后还要闪几下才消失，多留一会儿给人看
				if not await _beat(1.3 if fallen.actor.is_rig else 0.55, run):
					return
			"buff":
				_popup(e.unit, "%s→%d" % [e.stat, e.total], PixelSkin.GOLD)
				_log("　%s 的%s提高到 %d" % [_name(e.unit), e.stat, e.total])
				_cell_of(e.unit).glow(PixelSkin.GOLD)
				_apply_modes()
				if not await _beat(0.5, run):
					return
				if not await _wait_action(_cell_of(e.unit), run):   # 施法的动作（比如气息绕身体一整圈）放完再往下走
					return
			"heal":
				_popup(e.unit, "+%d" % e.hp, PixelSkin.GREEN)
				if e.armor > 0:
					_popup(e.unit, "护甲 +%d" % e.armor, PixelSkin.GREEN, true)
				_log("　%s 回复 %d 点血、%d 点护甲，下个回合休整" % [_name(e.unit), e.hp, e.armor])
				_cell_of(e.unit).glow(PixelSkin.GREEN)
				_cell_of(e.unit).slide_to(e.unit.hp, e.unit.armor)
				if not await _beat(0.6, run):
					return
				if not await _wait_action(_cell_of(e.unit), run):
					return
			"swap":
				var ca := _cell_of(e.a)
				var cb := _cell_of(e.b)
				_log("　%s 和 %s 互换位置" % [_name(e.a), _name(e.b)])
				ca.sync(e.a)                   # 两个小人各自从对方的格子滑过来
				cb.sync(e.b)
				# 各自从对方的格子滑过来：屏幕上的距离按本格缩放折回格子内部的坐标
				var off: Vector2 = (cb.position - ca.position) / ca.scale.x
				ca.slide_from(off)
				cb.slide_from(-off)
				_apply_modes()
				if not await _beat(0.5, run):
					return
			"blank":
				_popup(e.unit, "休整", Color("b79be0"))
				_log("%s %s 休整中，这一手照常结算，但不出手" % [_tag(e.unit.side), e.unit.name])
				_apply_modes()
				if not await _beat(0.8, run):
					return
			"skip":
				_popup(e.unit, "跳过", PixelSkin.TEXT_DIM)
				_log("%s %s 没有可换位的友方，这一手跳过" % [_tag(e.unit.side), e.unit.name])
				if not await _beat(0.6, run):
					return
	_acting_cell = null
	_refresh_all()


## 在武将头顶弹一个字，往上飘并淡出
func _popup(u, text: String, color: Color, small: bool = false) -> void:
	var origin: Vector2 = _cell_of(u).head_pos() + Vector2(-UnitCell.W * 0.5, -10.0)
	var l := PixelSkin.label(Rect2(origin, Vector2(UnitCell.W, 18 if small else 30)),
		12 if small else 24, HORIZONTAL_ALIGNMENT_CENTER, color, text)
	fx_layer.add_child(l)
	var tw := l.create_tween()
	tw.tween_property(l, "position:y", origin.y - (18.0 if small else 40.0), 0.8)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.5).set_delay(0.3)
	tw.tween_callback(l.queue_free)


## 战场正中闪一条横幅（"第 N 回合　我方先手"）：淡入、停一下、淡出
func _banner(text: String) -> void:
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()            # 上一条还没淡完就来了新的（比如刚重新布阵又开战）：别让旧的把新的收走
	banner.text = text
	banner_box.visible = true
	banner_box.modulate.a = 0.0
	_banner_tween = banner_box.create_tween()
	_banner_tween.tween_property(banner_box, "modulate:a", 1.0, 0.15)
	_banner_tween.tween_interval(0.55)
	_banner_tween.tween_property(banner_box, "modulate:a", 0.0, 0.35)
	_banner_tween.tween_callback(func(): banner_box.visible = false)


## 震屏：挨打时整个战场抖一下
func _shake(power: float) -> void:
	_shake_power = power
	_shake_left = 0.25


func _process(delta: float) -> void:
	if _shake_left <= 0.0:
		return
	_shake_left -= delta
	if _shake_left <= 0.0:
		field_layer.position = Vector2.ZERO
	else:
		var k: float = _shake_left / 0.25 * _shake_power
		field_layer.position = Vector2(roundf(randf_range(-k, k)), roundf(randf_range(-k, k)))


func _log(text: String) -> void:
	hud.log_line(text)


func _side_name(side: int) -> String:
	return "我方" if side == Battle.PLAYER else "敌方"


## 战斗记录里，我方、敌方的名字用不同颜色
func _tag(side: int) -> String:
	return "[color=#49a86f]我方[/color]" if side == Battle.PLAYER else "[color=#d6503c]敌方[/color]"


## 战斗记录里的武将名字染上阵营色。双方可能出现同名武将（比如都是张飞），光看名字分不清打的是谁
func _name(u) -> String:
	return "[color=#b5e6c3]%s[/color]" % u.name if u.side == Battle.PLAYER else "[color=#f5a99c]%s[/color]" % u.name


func _show_end() -> void:
	ui_state = "over"
	_acting_cell = null
	hint_label.text = ""
	hud.set_skills_visible(false)
	hud.set_back_visible(false)
	var title: String = "胜利" if battle.winner == Battle.PLAYER else ("失败" if battle.winner == Battle.ENEMY else "平局")
	var from_map := not _map_event.is_empty()
	var has_next := false
	var info: String
	if _run_over:
		# 全军覆没：面板只报"血量耗尽"，不摆按钮，停两秒自动切冒险总览（_open_summary_later）
		title = "失败"
		info = "血量耗尽：上阵的武将全部阵亡，本次冒险到此为止。"
	elif from_map and _map_is_boss:
		var minion: bool = world_map.boss_style() == "minion"
		var tail: String
		if battle.winner == Battle.PLAYER:
			tail = "拦路的敌人已被击败，尽头的传送阵开启了。" if minion else "本层 boss 已被击败，原地上出现了传送阵。"
		else:
			tail = "打输了：回到出生点，拦路的敌人还在。" if minion else "打输了：回到出生点，本层 boss 还在。"
		info = "《%s》　%s　打了 %d 个大回合　%s" % [data.battles[battle_id]["name"], "遭遇战" if minion else "boss 战", battle.round_no, tail]
	elif from_map:
		info = "《%s》　打了 %d 个大回合　%s" % [data.battles[battle_id]["name"], battle.round_no,
			"这块格子安全了。" if battle.winner == Battle.PLAYER else "打输了：回到出生点，这里的敌人还在。"]
	else:
		has_next = data.battle_order.find(battle_id) + 1 < data.battle_order.size()   # 最后一关没有下一关
		info = "《%s》　打了 %d 个大回合" % [data.battles[battle_id]["name"], battle.round_no]
	hud.show_end(title, info, has_next, from_map, _run_over)
	_refresh_all()
	if _run_over:
		_open_summary_later()
