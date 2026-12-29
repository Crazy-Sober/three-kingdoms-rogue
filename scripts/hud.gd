extends Control
## 画面下半部分：武将池、战斗记录、武将展示区（放大的形象 + 技能按钮 + 说明）、结算面板。
## 只负责显示，以及把点击转告主界面（host）；自己不做任何规则判断。

const PixelSkin = preload("res://scripts/skin.gd")
const Sprites = preload("res://scripts/sprites.gd")
const Actor = preload("res://scripts/actor.gd")

const TOP := 556.0            # 下半部分从这一行开始，高 156
const CARD := Vector2(220, 76)
const PICKED := Color("5c4b1c")          # 选中、可以点的时候的金色底
const FOE_BUTTON := Color("7a2f26")
# 还没选武将时，展示区里显示的操作指引
const GUIDE := "1　点一名武将：看他的状态和技能\n2　能出手的武将点「出手」，再点技能就能攻击；要选目标时再点敌人\n3　鼠标停在武将或技能上，能看到说明和会打到谁"
const GUIDE_TIP := "觉得慢可以点左上角加速；想重来点右上角「重新布阵」。"

var data                       # GameData
var host                       # main.gd

var pool_box: GridContainer
var pool_btns: Array = []      # 武将池里的卡片
var pool_ids: Array = []       # 武将池的名单 = 玩家拥有的武将（build 时从 host 拿）：布阵只能上拥有的
var start_btn: Button
var log_panel: PanelContainer
var log_box: RichTextLabel
var stage_panel: PanelContainer
var stage_frame: Panel
var stage_actor                   # 展示台上的武将（Actor：形象和动作都在它那儿）
var stage_title: Label
var stage_stats: Label
var guide_label: Label
var guide_tip: Label
var guide_caption: Label
var skill_box: HBoxContainer   # 当前武将的技能按钮
var go_btn: Button             # 信息面板上的「出手」：点了才进入选技能
var back_btn: Button
var desc_label: Label
var end_center: Control
var end_label: Label
var end_info: Label
var next_btn: Button
var again_btn: Button          # "再来一局"；地图上的战斗不显示
var map_btn: Button            # "返回地图"；只有地图上的战斗才显示
var home_btn: Button           # "返回选关"


func build(p_data, p_host) -> void:
	data = p_data
	host = p_host
	# 布阵只能上拥有的武将。复制一份：主界面那边的名单会随阵亡缩水，
	# 卡片是按开服名单造的，这里的序号得一直对得上
	pool_ids = p_host.owned_generals.duplicate()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_log()
	_build_stage()
	_build_pool()
	_build_end()
	show_pool(false)
	show_log(false)


# ---------- 搭界面 ----------


func _build_log() -> void:
	log_panel = PanelContainer.new()
	log_panel.position = Vector2(16, TOP)
	log_panel.size = Vector2(560, 156)
	PixelSkin.style_panel(log_panel)
	add_child(log_panel)
	log_box = RichTextLabel.new()
	log_box.bbcode_enabled = true
	log_box.scroll_following = true
	log_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_box.add_theme_color_override("default_color", PixelSkin.TEXT)
	for prop in ["normal_font_size", "bold_font_size", "italics_font_size", "bold_italics_font_size", "mono_font_size"]:
		log_box.add_theme_font_size_override(prop, PixelSkin.BASE_FONT_SIZE)
	log_panel.add_child(log_box)


func _build_stage() -> void:
	stage_panel = PanelContainer.new()
	stage_panel.position = Vector2(592, TOP)
	stage_panel.size = Vector2(672, 156)
	PixelSkin.style_panel(stage_panel)
	add_child(stage_panel)
	var board := Control.new()
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_panel.add_child(board)

	# 展示台：放大的武将形象。以后要换立绘，主要改的就是这一块
	stage_frame = Panel.new()
	stage_frame.position = Vector2(8, 4)
	stage_frame.size = Vector2(136, 136)
	stage_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_frame.add_theme_stylebox_override("panel", PixelSkin.box(PixelSkin.SLAB_EMPTY))
	board.add_child(stage_frame)
	stage_actor = Actor.new()
	stage_actor.position = Vector2(12, 8)       # 占 128×128，正好在展示台的框里
	stage_actor.visible = false
	board.add_child(stage_actor)

	# 右边：名字、数值、技能按钮、说明。这块字体一行的高度是字号的 1.5 倍：12 号字一行 18，24 号字一行 36
	stage_title = PixelSkin.label(Rect2(158, -4, 300, 32), 24, HORIZONTAL_ALIGNMENT_LEFT, PixelSkin.GOLD)
	board.add_child(stage_title)
	stage_stats = PixelSkin.label(Rect2(158, 28, 496, 16), 12, HORIZONTAL_ALIGNMENT_LEFT, PixelSkin.TEXT_DIM)
	board.add_child(stage_stats)
	skill_box = HBoxContainer.new()
	skill_box.position = Vector2(158, 47)
	skill_box.add_theme_constant_override("separation", 6)
	board.add_child(skill_box)
	# 信息面板上的「出手」：看完信息、确认要出手时点它，切换成技能按钮。
	# 放在技能那排的右端（和上面的「返回」对齐成一列），说明文字从左边让开它
	go_btn = PixelSkin.button(Rect2(528, 47, 124, 40), "出手", PixelSkin.BUTTON_GREEN, 24, func(): host._on_go_pressed())
	go_btn.visible = false
	board.add_child(go_btn)
	back_btn = PixelSkin.button(Rect2(528, 0, 124, 36), "返回", PixelSkin.BUTTON_GREY, 24, func(): host._on_back_pressed())
	board.add_child(back_btn)
	desc_label = PixelSkin.label(Rect2(158, 91, 496, 54), 12, HORIZONTAL_ALIGNMENT_LEFT, PixelSkin.TEXT)
	desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	board.add_child(desc_label)
	# 还没选武将时，这一块改成本地操作指引
	guide_caption = PixelSkin.label(Rect2(500, 2, 152, 16), 12, HORIZONTAL_ALIGNMENT_RIGHT, PixelSkin.TEXT_DIM, "操作方法")
	board.add_child(guide_caption)
	guide_label = PixelSkin.label(Rect2(20, 4, 640, 98), 24, HORIZONTAL_ALIGNMENT_LEFT, PixelSkin.TEXT, GUIDE)
	guide_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	board.add_child(guide_label)
	guide_tip = PixelSkin.label(Rect2(20, 122, 640, 18), 12, HORIZONTAL_ALIGNMENT_LEFT, PixelSkin.TEXT_DIM, GUIDE_TIP)
	board.add_child(guide_tip)


func _build_pool() -> void:
	pool_box = GridContainer.new()
	pool_box.columns = 5
	pool_box.position = Vector2(16, TOP)
	pool_box.add_theme_constant_override("h_separation", 6)
	pool_box.add_theme_constant_override("v_separation", 6)
	add_child(pool_box)
	_fill_pool()
	# 开战按钮和武将池一行高：拥有的武将还只有一排卡片（5 人），和卡片对齐
	start_btn = PixelSkin.button(Rect2(1152, TOP, 112, 76), "开战", PixelSkin.BUTTON_GREEN, 36, func(): host._start_battle())
	add_child(start_btn)


## 名单变化后重造卡片（以后招募/解锁、或自检里重置名单时用）：序号重新从当前名单取
func rebuild_pool() -> void:
	for child in pool_box.get_children():
		pool_box.remove_child(child)
		child.queue_free()
	pool_btns.clear()
	_fill_pool()


## 按当前拥有名单把卡片铺进 pool_box
func _fill_pool() -> void:
	pool_ids = host.owned_generals.duplicate()
	for i in pool_ids.size():
		var id: String = pool_ids[i]
		var g: Dictionary = data.generals[id]
		var card := Button.new()
		card.custom_minimum_size = CARD
		card.focus_mode = Control.FOCUS_NONE
		PixelSkin.style_button(card, PixelSkin.PANEL_LIGHT, 24)
		var pic := TextureRect.new()
		pic.texture = Sprites.texture_for(id)
		pic.texture_filter = Sprites.filter_for(id)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.position = Vector2(6, 14)
		pic.size = Vector2(48, 48)
		pic.stretch_mode = TextureRect.STRETCH_SCALE
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(pic)
		card.add_child(PixelSkin.label(Rect2(60, 0, 96, 30), 24, HORIZONTAL_ALIGNMENT_LEFT, PixelSkin.TEXT, g["name"]))
		var tag := PixelSkin.label(Rect2(140, 4, 76, 22), 12, HORIZONTAL_ALIGNMENT_RIGHT, PixelSkin.TEXT_DIM, g["faction"])
		tag.name = "tag"                # 平时写势力，上阵以后改写成"已上阵"
		card.add_child(tag)
		# 数值区：血、甲各一条能量条，穿甲、速度保留数字；技能说明只在鼠标提示里出现。
		# 数值每次布阵页刷新时按当前状态重写，见 refresh_pool。
		card.add_child(_card_label(Rect2(60, 28, 18, 18), "血", "", PixelSkin.TEXT_DIM))
		card.add_child(_card_bar(Rect2(82, 33, 64, 8), "hp"))
		card.add_child(_card_label(Rect2(150, 28, 30, 18), "", "hp_num"))
		card.add_child(_card_label(Rect2(60, 50, 18, 18), "甲", "", PixelSkin.TEXT_DIM))
		card.add_child(_card_bar(Rect2(82, 55, 64, 8), "armor"))
		card.add_child(_card_label(Rect2(150, 50, 30, 18), "", "armor_num"))
		card.add_child(_card_label(Rect2(184, 28, 30, 18), "", "pen_label"))
		card.add_child(_card_label(Rect2(184, 50, 30, 18), "", "spd_label"))
		card.pressed.connect(func(): host._on_pool_pressed(i))
		pool_box.add_child(card)
		pool_btns.append(card)


func _build_end() -> void:
	end_center = Control.new()
	end_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	end_center.visible = false
	add_child(end_center)
	var veil := ColorRect.new()
	veil.color = Color(0.04, 0.03, 0.06, 0.6)
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	end_center.add_child(veil)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	end_center.add_child(center)
	var panel := PanelContainer.new()
	PixelSkin.style_panel(panel, PixelSkin.PANEL_LIGHT)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	end_label = _box_label("", 36, PixelSkin.GOLD)
	end_label.custom_minimum_size = Vector2(420, 0)
	box.add_child(end_label)
	end_info = _box_label("", 12, PixelSkin.TEXT_DIM)
	box.add_child(end_info)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(row)
	again_btn = _box_button("再来一局", PixelSkin.BUTTON_GREEN, func(): host._to_setup())
	row.add_child(again_btn)
	next_btn = _box_button("下一关", PixelSkin.BUTTON, func(): host._next_level())
	row.add_child(next_btn)
	map_btn = _box_button("返回地图", PixelSkin.BUTTON_GREEN, func(): host._return_to_map())
	map_btn.visible = false
	row.add_child(map_btn)
	home_btn = _box_button("返回选关", PixelSkin.BUTTON_GREY, func(): host._to_select())
	row.add_child(home_btn)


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


# ---------- 武将池 ----------


func show_pool(on: bool) -> void:
	pool_box.visible = on
	start_btn.visible = on


## states：{武将id: 队伍状态}，由主界面按 run_mode 算好。卡片数值显示的就是上阵会用的状态；
## 和原始面板不一样的（带伤、带加成）用金色标出来。
func refresh_pool(deployed: Array, selected: int, states: Dictionary) -> void:
	for i in pool_btns.size():
		var id: String = pool_ids[i]
		var card: Button = pool_btns[i]
		if not host.owned_generals.has(id):
			card.visible = false   # 阵亡的武将：卡片整个藏掉（永久死亡）
			continue
		card.visible = true
		var used := false
		for p in deployed:
			if p["general"] == id:
				used = true
		var fill := PICKED if i == selected else PixelSkin.PANEL_LIGHT
		card.disabled = used
		card.add_theme_stylebox_override("normal", PixelSkin.box(fill))
		card.add_theme_stylebox_override("hover", PixelSkin.box(fill.lightened(0.14)))
		var tag: Label = card.get_node("tag")
		tag.text = "已上阵" if used else data.generals[id]["faction"]
		tag.add_theme_color_override("font_color", PixelSkin.GOLD if used else PixelSkin.TEXT_DIM)
		var st: Dictionary = states[id]
		var full: Dictionary = data.generals[id]
		var max_hp := int(full["hp"])
		var max_armor := int(full["armor"])
		_set_bar(card, "hp", int(st["hp"]), max_hp)
		var hp_num: Label = card.get_node("hp_num")
		hp_num.text = str(int(st["hp"]))
		hp_num.add_theme_color_override("font_color", PixelSkin.GOLD if int(st["hp"]) < max_hp else PixelSkin.TEXT)
		_set_bar(card, "armor", int(st["armor"]), max_armor)
		var armor_num: Label = card.get_node("armor_num")
		armor_num.text = str(int(st["armor"]))
		armor_num.add_theme_color_override("font_color", PixelSkin.GOLD if int(st["armor"]) < max_armor else PixelSkin.TEXT)
		card.get_node("pen_label").text = "穿%d" % int(full["pen"])
		var spd: Label = card.get_node("spd_label")
		spd.text = "速%d" % int(st["speed"])
		spd.add_theme_color_override("font_color", PixelSkin.GOLD if int(st["speed"]) > int(full["speed"]) else PixelSkin.TEXT)
		card.tooltip_text = _tooltip(id, st)


## 卡片上的小字标签（12 号）。key 不为空时给节点起名，refresh_pool 里用 get_node 找回来重写
func _card_label(rect: Rect2, text: String, key: String = "", color: Color = PixelSkin.TEXT) -> Label:
	var l := PixelSkin.label(rect, 12, HORIZONTAL_ALIGNMENT_LEFT, color, text)
	if key != "":
		l.name = key
	return l


## 卡片上的能量条：深色底 + 彩色填充，颜色和战场格子上的血条同款。
## 底条叫 <key>_bar，填充叫 <key>_bar/<key>_fill，refresh_pool 里按路径找回。
func _card_bar(rect: Rect2, key: String) -> ColorRect:
	var back := ColorRect.new()
	back.name = key + "_bar"
	back.position = rect.position
	back.size = rect.size
	back.color = PixelSkin.EDGE_DARK
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill := ColorRect.new()
	fill.name = key + "_fill"
	fill.position = Vector2(1, 1)
	fill.size = Vector2(rect.size.x - 2, rect.size.y - 2)
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	back.add_child(fill)
	return back


## 把某张卡片上的一条能量条拉到 当前值/上限，并按比例上色（和战场上的血条一致）
func _set_bar(card: Button, key: String, value: int, max_value: int) -> void:
	var fill: ColorRect = card.get_node(key + "_bar").get_node(key + "_fill")
	var ratio := clampf(float(value) / float(maxi(1, max_value)), 0.0, 1.0)
	fill.size.x = floorf(62.0 * ratio / 2.0) * 2.0      # 吸成 2 的整数倍，像素风
	fill.color = PixelSkin.GREEN if ratio > 0.5 else (PixelSkin.GOLD if ratio > 0.25 else PixelSkin.RED)


## 鼠标停在武将池卡片上时显示的说明：数值是当前状态，括号里是伤害/速度加成
func _tooltip(id: String, st: Dictionary) -> String:
	var g: Dictionary = data.generals[id]
	var lines: Array = ["%s（%s）" % [g["name"], g["faction"]],
		"血 %d/%d　速度 %d　护甲 %d　穿甲 %d" % [st["hp"], g["hp"], st["speed"], st["armor"], g["pen"]]]
	if int(st["dmg_bonus"]) > 0:
		lines.append("伤害加成 +%d" % int(st["dmg_bonus"]))
	if int(st["speed"]) > int(g["speed"]):
		lines.append("速度加成 +%d" % (int(st["speed"]) - int(g["speed"])))
	for k in g["skills"].size():
		var sk: Dictionary = data.skills[g["skills"][k]]
		lines.append("%d. %s：%s" % [k + 1, sk["name"], sk["desc"]])
	return "\n".join(lines)


# ---------- 战斗记录 ----------


func show_log(on: bool) -> void:
	log_panel.visible = on


func log_line(text: String) -> void:
	log_box.append_text(text + "\n")


func clear_log() -> void:
	log_box.text = ""


# ---------- 武将展示区 ----------


## 显示一名武将：放大的形象、名字、数值和他的技能按钮。
## with_skills 传 false 是"正在出手"的时候：只给看说明，不摆按钮
func show_unit(u, with_skills: bool = true) -> void:
	stage_panel.visible = true
	stage_frame.visible = true
	stage_actor.visible = true
	stage_title.visible = true
	stage_stats.visible = true
	guide_label.visible = false
	guide_tip.visible = false
	guide_caption.visible = false
	# 换人才重摆；还是同一个人就不动他（他可能正在出手）
	stage_actor.show_same(u.def_id, u.side == 1, Vector2(128, 128))
	stage_title.text = "%s（%s）" % [u.name, "我方" if u.side == 0 else "敌方"]
	var g: Dictionary = data.generals[u.def_id]
	var stats: String = "血 %d/%d　护甲 %d　穿甲 %d　速度 %d" % [u.hp, u.max_hp, u.armor, g["pen"], u.speed]
	if u.dmg_bonus > 0:
		stats += "　伤害 +%d" % u.dmg_bonus
	if u.speed > u.base_speed:
		stats += "（速度 +%d）" % (u.speed - u.base_speed)
	stage_stats.text = stats
	for child in skill_box.get_children():
		skill_box.remove_child(child)
		child.queue_free()
	var fill := FOE_BUTTON if u.side == 1 else PixelSkin.BUTTON
	for id in u.skills:
		var sk: Dictionary = data.skills[id]
		var b := Button.new()
		b.custom_minimum_size = Vector2(164, 40)
		b.focus_mode = Control.FOCUS_NONE
		b.text = sk["name"]
		b.tooltip_text = "%s：%s" % [sk["name"], sk["desc"]]
		PixelSkin.style_button(b, fill, 24)
		b.pressed.connect(func(): host._on_skill_pressed(id))
		b.mouse_entered.connect(func(): host._on_skill_hover(id))
		b.mouse_exited.connect(func(): host._on_skill_unhover(id))
		skill_box.add_child(b)
	back_btn.visible = false
	go_btn.visible = false
	set_skills_visible(with_skills)
	set_desc("")


## 信息面板：点武将时显示他的当前状态和技能说明。can_go = 他能出手，面板上摆「出手」按钮
func show_info(u, can_go: bool) -> void:
	stage_panel.visible = true
	stage_frame.visible = true
	stage_actor.visible = true
	stage_title.visible = true
	stage_stats.visible = true
	guide_label.visible = false
	guide_tip.visible = false
	guide_caption.visible = false
	stage_actor.show_same(u.def_id, u.side == 1, Vector2(128, 128))
	stage_title.text = "%s（%s）" % [u.name, "我方" if u.side == 0 else "敌方"]
	var g: Dictionary = data.generals[u.def_id]
	var stats: String = "血 %d/%d　护甲 %d　穿甲 %d　速度 %d" % [u.hp, u.max_hp, u.armor, g["pen"], u.speed]
	if u.dmg_bonus > 0:
		stats += "　伤害 +%d" % u.dmg_bonus
	if u.speed > u.base_speed:
		stats += "（速度 +%d）" % (u.speed - u.base_speed)
	if u.resting:
		stats += "　休整中"
	elif u.acted:
		stats += "　已行动"
	stage_stats.text = stats
	for child in skill_box.get_children():
		skill_box.remove_child(child)
		child.queue_free()
	skill_box.visible = false
	back_btn.visible = false
	go_btn.visible = can_go
	set_skills_visible(false)
	if can_go:
		# 说明文字让开右边的「出手」按钮：窄一截，从按钮左边一直排下去
		desc_label.position = Vector2(158, 47)
		desc_label.size = Vector2(356, 97)
	# 技能说明放进说明区（这时候说明区是大号的），一行一个技能
	var lines: Array = []
	for id in u.skills:
		var sk: Dictionary = data.skills[id]
		lines.append("【%s】%s" % [sk["name"], sk["desc"]])
	set_desc("\n".join(lines) if lines.size() > 0 else "（这名武将没有技能）")


## 展示台上的武将跟着做一个动作：kind 是技能类型（见 scripts/actor.gd 的 play）。
## 战场上那一格出手的同时调用，大图和小人一起动
func stage_play(kind: String) -> void:
	stage_actor.play(kind)


## 布阵、选关的时候不摆展示区（下半部分被武将池占满，露出来的边角会捣乱）
func hide_stage() -> void:
	stage_panel.visible = false


## 还没选武将时，展示区显示操作指引
func show_idle() -> void:
	stage_panel.visible = true
	stage_frame.visible = false
	stage_actor.visible = false
	stage_title.visible = false
	stage_stats.visible = false
	guide_label.visible = true
	guide_tip.visible = true
	guide_caption.visible = true
	for child in skill_box.get_children():
		skill_box.remove_child(child)
		child.queue_free()
	skill_box.visible = false
	back_btn.visible = false
	go_btn.visible = false
	set_desc("")


func set_desc(text: String) -> void:
	desc_label.text = text


## 技能按钮藏起来的时候（正在选目标、正在出手），说明文字可以占更大的地方
func set_skills_visible(on: bool) -> void:
	skill_box.visible = on
	desc_label.position = Vector2(158, 91 if on else 47)
	desc_label.size = Vector2(496, 54 if on else 97)


func set_back_visible(on: bool) -> void:
	back_btn.visible = on


# ---------- 结算面板 ----------


## wiped = 全军覆没：面板上不摆任何按钮，停两秒后由主界面自动切到冒险总览
func show_end(title: String, info: String, has_next: bool, from_map: bool = false, wiped: bool = false) -> void:
	end_label.text = title
	end_label.add_theme_color_override("font_color",
		PixelSkin.GOLD if title == "胜利" else (PixelSkin.RED if title == "失败" else PixelSkin.TEXT))
	end_info.text = info
	next_btn.visible = has_next and not from_map and not wiped
	again_btn.visible = not from_map and not wiped
	home_btn.visible = not from_map and not wiped
	map_btn.visible = from_map and not wiped
	end_center.visible = true


func hide_end() -> void:
	end_center.visible = false
