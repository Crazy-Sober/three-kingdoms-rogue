extends Button
## 九宫格里的一格：一个站在场地上的武将，和他的血条、各种高亮、小动效都在这里，主界面只管下指令。
## 格子里的武将是一个 Actor（scripts/actor.gd）：它负责武将长什么样、会哪些动作；
## 这里只管"这一格"的事：什么时候出手、挨打、倒下，以及血条怎么滑。
## 摆放位置（左右对峙、近大远小）在 scripts/battle_stage.gd。

signal hovered(cell)       # 鼠标移进来（主界面用它预览"会打到谁"）
signal unhovered(cell)

const PixelSkin = preload("res://scripts/skin.gd")
const Sprites = preload("res://scripts/sprites.gd")
const Actor = preload("res://scripts/actor.gd")

const W := 136
const H := 144
const GROUND := Vector2(68, 100)        # 地面点：武将的脚底（= battle_stage 给的锚点）
const RIG_HOME := Vector2(28, 20)       # 小人方框左上角：框底边中心正好压在地面点上
const SPRITE_BOX := Vector2(80, 80)     # 小人最多占多大
const BAR_HP := Rect2(36, -8, 64, 6)    # 头顶的血条：小一号，贴着头顶
const BAR_AR := Rect2(36, 2, 64, 6)     # 头顶的护甲条
const ARMOR_FILL := Color("7d9cc4")     # 护甲条的填充色：冷色的铁灰蓝，和血量的红绿区分开
const SETUP_SQUARE := Rect2(28, 78, 80, 44)   # 布阵时脚下闪烁的方格：贴地的扁方格，以地面点为中心
const SETUP_LINE := Color("d2b084")           # 布阵方格的线色：淡淡的沙金色
# 鼠标命中区（_has_point 用，格子局部坐标）。判定跟着武将本体走，不认头顶的血条：
# 头顶信息浮得高，近排缩放又大，往上伸就盖住了中排武将的身体，点中排会判到下排。
# 整块按钮矩形也不能用（排距 117 < 格高 144）。三块区域都按上面的几何核对过，
# 相邻排的可点范围互不搭界（最近的也有 4 像素余量）
const HIT_BODY := Rect2(28, 20, 80, 80)       # 武将本体：就是小人方框
const HIT_RING := Rect2(32, 88, 72, 28)       # 脚前一点：状态光圈
const HIT_SQUARE := Rect2(28, 80, 80, 40)     # 布阵方格：比画出来的框略缩一圈，只在布阵阶段收点击

## 各种状态下小人的染色。格子本身不再有底板（武将直接站在地面上），
## 状态提示走脚下的光圈，那是后续步骤要加的。
const MODES := {
	"":       {"slab": "",       "body": Color.WHITE},
	"select": {"slab": "5c4b1c", "body": Color.WHITE},            # 可以出手、可以点
	"chosen": {"slab": "5c4b1c", "body": Color.WHITE},            # 已经选中的那个
	"option": {"slab": "2c3a58", "body": Color.WHITE},            # 选目标时可以点的格子
	"target": {"slab": "8a2f26", "body": Color(1.4, 0.9, 0.9)},   # 将会被打到
	"rest":   {"slab": "45335e", "body": Color(0.85, 0.75, 1.0)}, # 休整中
	"acted":  {"slab": "23212b", "body": Color(0.55, 0.55, 0.6)}, # 已经行动过
}
const LIT_EMPTY := "4a4022"             # 布阵时可以放人的空格子（脚下闪烁的方格用）

var side: int = 0
var row: int = 0
var col: int = 0
var data                       # GameData，用来查技能说明
var unit                       # 格子里显示的武将（Battle.Unit）；空格子是 null
var shown_hp: int = 0          # 画面上的数字。规则一次就把整手算完了，画面跟着事件一步一步变
var shown_armor: int = 0
var mode: String = ""          # 见 MODES 的键
var empty_lit: bool = false    # 空格子：现在能不能往里放人
var in_setup: bool = false     # 布阵阶段中（我方）：脚下画慢慢闪烁的方格
var mark_on: bool = false      # 头顶挂不挂"轮到你出手"的箭头

var rig: Node2D                # 小人的方框。冲刺、震动时整体移动它
var actor                      # Actor：这一格里的武将（形象和动作都在它那儿）
var bar_tags: Array = []       # 血条、甲条开头的那两个小字，跟着头顶信息一起显示/隐藏
var bar_hp_back: ColorRect
var bar_hp_fill: ColorRect
var bar_ar_back: ColorRect
var bar_ar_fill: ColorRect
var mark: TextureRect
var _tween: Tween
var _drain: Tween
var _hovered := false            # 鼠标悬在上面（后续步骤用它做悬停反馈）
var _phase: float = 0.0
var _dying := false            # 正在播阵亡动画
var _home_index := -1          # 播阵亡动画时这一格会被挪到最后画（倒下的身体要压在邻格上面），记下原来的位置


func _init(p_side: int, p_row: int, p_col: int) -> void:
	side = p_side
	row = p_row
	col = p_col
	_phase = float((row * 3 + col) % 4) * 0.3


func _ready() -> void:
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = Vector2(W, H)
	size = Vector2(W, H)
	tooltip_text = ""
	# 武将直接站在地面上，格子没有底板卡片：按钮的四态样式全清空，影子由 _draw 画在地上
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		add_theme_stylebox_override(st, StyleBoxEmpty.new())
	mouse_entered.connect(func():
		_hovered = true
		queue_redraw()
		hovered.emit(self))
	mouse_exited.connect(func():
		_hovered = false
		queue_redraw()
		unhovered.emit(self))

	rig = Node2D.new()
	rig.position = RIG_HOME
	add_child(rig)
	actor = Actor.new()
	rig.add_child(actor)

	mark = TextureRect.new()
	mark.texture = Sprites.arrow_texture()
	mark.position = Vector2(60, -30)
	mark.custom_minimum_size = Vector2(16, 10)
	mark.size = Vector2(16, 10)
	mark.stretch_mode = TextureRect.STRETCH_SCALE
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(mark)

	# 头顶只留两条小能量条（血、甲），贴着武将的头顶；没有名字——武将是谁靠鼠标提示
	# （悬停在本体上）和右下角的信息面板。具体数字也都在提示里
	bar_hp_back = ColorRect.new()
	bar_hp_back.position = BAR_HP.position
	bar_hp_back.size = BAR_HP.size
	bar_hp_back.color = PixelSkin.EDGE_DARK
	bar_hp_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bar_hp_back)
	bar_hp_fill = ColorRect.new()
	bar_hp_fill.position = BAR_HP.position + Vector2(1, 1)
	bar_hp_fill.size = Vector2(BAR_HP.size.x - 2, BAR_HP.size.y - 2)
	bar_hp_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bar_hp_fill)
	bar_ar_back = ColorRect.new()
	bar_ar_back.position = BAR_AR.position
	bar_ar_back.size = BAR_AR.size
	bar_ar_back.color = PixelSkin.EDGE_DARK
	bar_ar_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bar_ar_back)
	bar_ar_fill = ColorRect.new()
	bar_ar_fill.position = BAR_AR.position + Vector2(1, 1)
	bar_ar_fill.size = Vector2(BAR_AR.size.x - 2, BAR_AR.size.y - 2)
	bar_ar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bar_ar_fill)
	# 两条能量条开头各一个"血"/"甲"的小字，不细看数字也知道哪条是什么
	bar_tags = [
		PixelSkin.label(Rect2(8, -11, 18, 12), 10, HORIZONTAL_ALIGNMENT_LEFT, PixelSkin.TEXT_DIM, "血"),
		PixelSkin.label(Rect2(8, -1, 18, 12), 10, HORIZONTAL_ALIGNMENT_LEFT, PixelSkin.TEXT_DIM, "甲"),
	]
	for n in bar_tags:
		add_child(n)
	sync(null)


## 鼠标（和悬停提示）只认武将本体、脚前一点和布阵方格：判定跟着武将走，
## 头顶的血条不收点击（浮得高，近排放大后会盖住中排的身体，点中排会判到下排）。
## point 是格子局部坐标（Godot 已按缩放换算回来），所以这里不用管近大远小
func _has_point(point: Vector2) -> bool:
	if HIT_BODY.has_point(point) or HIT_RING.has_point(point):
		return true
	return in_setup and HIT_SQUARE.has_point(point)


func _draw() -> void:
	# 有武将（或正在倒下）时先垫一片椭圆影子，武将才像站在地面上
	if unit != null or _dying:
		draw_colored_polygon(_ellipse(GROUND + Vector2(0, 3), 30, 10), Color(0.06, 0.04, 0.04, 0.42))
	# 脚下的光圈（贴着地面的椭圆）：会被打到的红、已经选中的金、选目标时能点的淡灰。
	# 平时什么都不画，战场干干净净
	if mode == "target" or mode == "chosen" or mode == "option":
		var ring := PixelSkin.RED if mode == "target" else (PixelSkin.GOLD if mode == "chosen" else Color("9a9384"))
		var pts := _ellipse(GROUND + Vector2(0, 3), 36, 14)
		draw_colored_polygon(pts, Color(ring, 0.15))
		draw_polyline(_closed_pts(pts), Color(ring, 0.75), 2.0)
	# 布阵方格：淡淡的、慢慢闪烁的方框，只有我方布阵阶段才有。
	# 手里选了武将时空位亮一些（提示"放这里"），放了人的暗一些（这里有人了）
	if in_setup:
		var blink := 0.5 + 0.5 * sin(_phase * 2.2)
		var a := 0.16 + 0.14 * blink       # 没选武将：全排都很淡地闪
		if empty_lit:
			a = 0.35 + 0.30 * blink        # 选了武将：空位亮起来，提示"放这里"
		elif unit != null:
			a = 0.30                       # 放了人的位置：固定一个暗框
		draw_rect(SETUP_SQUARE, Color(SETUP_LINE, a), false, 2.0)


func _ellipse(center: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 24:
		var a := TAU * i / 24.0
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	return pts


func _closed_pts(pts: PackedVector2Array) -> PackedVector2Array:
	var out := pts.duplicate()
	out.append(pts[0])
	return out


## 武将头顶在父层（战场层）坐标系里的位置：飘字、提示都锚到这里，随格子的远近缩放
func head_pos() -> Vector2:
	return position + pivot_offset + (Vector2(68, -30) - pivot_offset) * scale


## 让这一格显示武将 u（传 null 就是空格子）。数字直接跳到武将当前的数值。
func sync(u) -> void:
	if u != unit:
		if _dying and u == null:
			# 规则上这格已经空了，但倒下的动画还没放完：先把它当空格，让动画自己收尾
			unit = null
			_hide_info()
			return
		_stop_tween()
		_stop_drain()
		if _dying:
			_cancel_death()
		unit = u
		rig.visible = u != null
		if u != null:
			actor.show_unit(u.def_id, side == 1, SPRITE_BOX)
	if u != null:
		shown_hp = u.hp
		shown_armor = u.armor
		_stop_drain()
	refresh()


## 按 unit 和 mode 重画名字、血条和染色。不改数字，也不打断正在播的动画。
func refresh() -> void:
	if unit != null and not unit.alive:
		return                         # 正在倒下：交给动画收尾
	var has: bool = unit != null
	if has:
		actor.tint(MODES[mode]["body"])
		_show_numbers()
		tooltip_text = _tooltip()
	else:
		tooltip_text = ""
	for n in [bar_hp_back, bar_hp_fill, bar_ar_back, bar_ar_fill] + bar_tags:
		n.visible = has
	mark.visible = mark_on and has
	queue_redraw()


func _hide_info() -> void:
	for n in [bar_hp_back, bar_hp_fill, bar_ar_back, bar_ar_fill, mark] + bar_tags:
		n.visible = false
	tooltip_text = ""


func _show_numbers() -> void:
	var g: Dictionary = data.generals[unit.def_id]
	var max_armor: int = maxi(1, int(g["armor"]))
	var hp_ratio := clampf(float(shown_hp) / float(maxi(1, unit.max_hp)), 0.0, 1.0)
	bar_hp_fill.size.x = floorf((BAR_HP.size.x - 2.0) * hp_ratio / 2.0) * 2.0   # 吸成 2 的整数倍，像素风
	bar_hp_fill.color = PixelSkin.GREEN if hp_ratio > 0.5 else (PixelSkin.GOLD if hp_ratio > 0.25 else PixelSkin.RED)
	var ar_ratio := clampf(float(maxi(0, shown_armor)) / float(max_armor), 0.0, 1.0)
	bar_ar_fill.size.x = floorf((BAR_AR.size.x - 2.0) * ar_ratio / 2.0) * 2.0
	bar_ar_fill.color = ARMOR_FILL


func _status_text() -> String:
	var parts: Array = []
	if unit.dmg_bonus > 0:
		parts.append("伤害+%d" % unit.dmg_bonus)
	if unit.speed > unit.base_speed:
		parts.append("速度+%d" % (unit.speed - unit.base_speed))
	if unit.resting:
		parts.append("休整中")
	elif unit.acted:
		parts.append("已行动")
	return "　".join(parts)


func _status_color() -> Color:
	if unit.resting:
		return Color("b79be0")
	if unit.acted:
		return PixelSkin.TEXT_DIM
	return PixelSkin.GOLD


## 鼠标停在这里时显示的说明：血量、状态这些平时不上画面的信息都在这里
func _tooltip() -> String:
	var g: Dictionary = data.generals[unit.def_id]
	var lines: Array = ["%s（%s）" % [unit.name, "我方" if side == 0 else "敌方"],
		"血 %d/%d　护甲 %d　穿甲 %d　速度 %d" % [maxi(0, shown_hp), unit.max_hp, shown_armor, g["pen"], unit.speed]]
	var st := _status_text()
	if st != "":
		lines.append(st)
	for id in unit.skills:
		var sk: Dictionary = data.skills[id]
		lines.append("%s：%s" % [sk["name"], sk["desc"]])
	if side == 1:
		lines.append("电脑固定使用第一个技能")
	return "\n".join(lines)


# ---------- 小动效 ----------


func _stop_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null


func _stop_drain() -> void:
	if _drain != null and _drain.is_valid():
		_drain.kill()
	_drain = null


## 出手：小人朝 dir（-1 朝左，1 朝右）冲一下再回来；拆了件的武将同时按技能类型做动作
func act(dir: int, kind: String) -> void:
	if _dying:
		return
	lunge(dir)
	actor.play(kind)
	if actor.is_rig:
		_raise(true)                 # 刀会甩到格子外面：这一格挪到最后画，才不被邻格挡住
		get_tree().create_timer(0.9).timeout.connect(_lower_later)


func _lower_later() -> void:
	if not _dying:
		_raise(false)


## 往某个方向冲一下、停一拍再回来。dir：-1 朝左，1 朝右
func lunge(dir: int) -> void:
	if _dying:
		return
	_stop_tween()
	_tween = create_tween()
	_tween.tween_property(rig, "position:x", RIG_HOME.x + dir * 20.0, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween.tween_interval(0.16)
	_tween.tween_property(rig, "position:x", RIG_HOME.x, 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


## 挨打：闪白、左右震动
func hurt() -> void:
	if _dying:
		return
	_stop_tween()
	actor.flash(Color(6, 6, 6), 0.0, 0.3)
	_tween = create_tween()
	_tween.tween_property(rig, "position:x", RIG_HOME.x - 5.0, 0.04)
	_tween.tween_property(rig, "position:x", RIG_HOME.x + 5.0, 0.05)
	_tween.tween_property(rig, "position:x", RIG_HOME.x - 3.0, 0.05)
	_tween.tween_property(rig, "position:x", RIG_HOME.x, 0.05)


## 被增益或治疗时亮一下
func glow(c: Color) -> void:
	actor.flash(c * 4.0, 0.0, 0.45)


## 血条和数字滑到新的数值
func slide_to(hp: int, armor: int) -> void:
	_stop_drain()
	var from_hp := shown_hp
	var from_armor := shown_armor
	_drain = create_tween()
	_drain.tween_method(func(t: float): _set_shown(
		int(round(lerpf(from_hp, hp, t))), int(round(lerpf(from_armor, armor, t)))), 0.0, 1.0, 0.35)


## 小人从偏移 offset 的地方滑回原位（换位时用）
func slide_from(offset: Vector2) -> void:
	_stop_tween()
	rig.position = RIG_HOME + offset
	_tween = create_tween()
	_tween.tween_property(rig, "position", RIG_HOME, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


## 阵亡。拆了件的武将：人倒下、刀留在原地、闪几下后消失（动作在 actor 里）；
## 没拆件的：朝着对面倒下去并淡出。放完都变成空格子
func fall() -> void:
	_stop_tween()
	_stop_drain()
	_hide_info()
	_dying = true
	_raise(true)                 # 倒下的身体会伸到邻格上：这一格挪到最后画，才压得住
	rig.position = RIG_HOME
	rig.rotation = 0.0
	if actor.is_rig:
		actor.die(_death_done)
		return
	# 转的是小人的左上角，所以转完以后要把它挪回格子中间：朝右倒的（我方）挪到右下角，朝左倒的（敌方）挪到左下角
	var dir: float = 1.0 if side == 0 else -1.0
	var span: float = SPRITE_BOX.x
	var end := Vector2(RIG_HOME.x + span, RIG_HOME.y + 26.0) if side == 0 else Vector2(RIG_HOME.x, RIG_HOME.y + span + 26.0)
	_tween = create_tween()
	_tween.set_parallel(true)
	_tween.tween_property(rig, "rotation_degrees", 90.0 * dir, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_tween.tween_property(rig, "position", end, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	actor.fade_out(0.15, 0.35)
	_tween.chain().tween_callback(_death_done)


func _death_done() -> void:
	_dying = false
	_raise(false)
	if unit != null and not unit.alive:
		unit = null          # 规则那边早就把这格清空了；整体刷新还没轮到的话，这里自己收尾，别留一个看不见的阵亡武将
	rig.visible = false
	rig.position = RIG_HOME
	rig.rotation = 0.0
	actor.reset()
	refresh()


## 阵亡动画没放完，这一格又有武将进来了（换位）：立刻收摊
func _cancel_death() -> void:
	_stop_tween()
	actor.reset()
	_dying = false
	_raise(false)
	rig.position = RIG_HOME
	rig.rotation = 0.0


func is_dying() -> bool:
	return _dying


## on = true：把这一格挪到父节点的最后（画在所有邻格上面）；false：挪回原来的位置
func _raise(on: bool) -> void:
	var parent := get_parent()
	if parent == null:
		return
	if on:
		if _home_index < 0:
			_home_index = get_index()
		parent.move_child(self, parent.get_child_count() - 1)
	elif _home_index >= 0:
		parent.move_child(self, mini(_home_index, parent.get_child_count() - 1))
		_home_index = -1


func _set_shown(hp: int, armor: int) -> void:
	shown_hp = hp
	shown_armor = armor
	if unit != null:
		_show_numbers()


## 头顶的箭头一跳一跳；布阵方格慢慢闪烁。（小人的呼吸在 actor 里）
func _process(delta: float) -> void:
	_phase += delta
	if in_setup:
		queue_redraw()            # 方格在闪：布阵阶段每帧重画一次
	if rig == null or not rig.visible:
		return
	mark.position.y = -30.0 + (0.0 if fmod(_phase, 0.6) < 0.3 else -3.0)
