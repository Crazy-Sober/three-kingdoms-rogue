extends Button
## 九宫格里的一格：自己的武将、血条、各种高亮和小动效都在这里，主界面只管下指令。
## 格子里的武将是一个 Actor（scripts/actor.gd）：它负责武将长什么样、会哪些动作；
## 这里只管"这一格"的事：什么时候出手、挨打、倒下，以及血条数字怎么滑。

signal hovered(cell)       # 鼠标移进来（主界面用它预览"会打到谁"）
signal unhovered(cell)

const PixelSkin = preload("res://scripts/skin.gd")
const Sprites = preload("res://scripts/sprites.gd")
const Actor = preload("res://scripts/actor.gd")

const W := 136
const H := 144
const RIG_HOME := Vector2(28, 14)       # 小人方框左上角在格子里的位置
const SPRITE_BOX := Vector2(80, 80)     # 小人最多占多大
const BAR := Rect2(10, 119, 116, 8)

## 各种状态下格子的底色和小人的染色。底色是空的表示用本方平时的颜色。
const MODES := {
	"":       {"slab": "",       "body": Color.WHITE},
	"select": {"slab": "5c4b1c", "body": Color.WHITE},            # 可以出手、可以点
	"chosen": {"slab": "5c4b1c", "body": Color.WHITE},            # 已经选中的那个
	"option": {"slab": "2c3a58", "body": Color.WHITE},            # 选目标时可以点的格子
	"target": {"slab": "8a2f26", "body": Color(1.4, 0.9, 0.9)},   # 将会被打到
	"rest":   {"slab": "45335e", "body": Color(0.85, 0.75, 1.0)}, # 休整中
	"acted":  {"slab": "23212b", "body": Color(0.55, 0.55, 0.6)}, # 已经行动过
}
const LIT_EMPTY := "4a4022"             # 布阵时可以放人的空格子

var side: int = 0
var row: int = 0
var col: int = 0
var data                       # GameData，用来查技能说明
var unit                       # 格子里显示的武将（Battle.Unit）；空格子是 null
var shown_hp: int = 0          # 画面上的数字。规则一次就把整手算完了，画面跟着事件一步一步变
var shown_armor: int = 0
var mode: String = ""          # 见 MODES 的键
var empty_lit: bool = false    # 空格子：现在能不能往里放人
var mark_on: bool = false      # 头顶挂不挂"轮到你出手"的箭头

var rig: Node2D                # 小人的方框。冲刺、震动时整体移动它
var actor                      # Actor：这一格里的武将（形象和动作都在它那儿）
var status_label: Label
var name_label: Label
var bar_back: ColorRect
var bar_fill: ColorRect
var hp_label: Label
var mark: TextureRect
var _tween: Tween
var _drain: Tween
var _slab_key: String = ""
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
	mouse_entered.connect(func(): hovered.emit(self))
	mouse_exited.connect(func(): unhovered.emit(self))

	rig = Node2D.new()
	rig.position = RIG_HOME
	add_child(rig)
	actor = Actor.new()
	rig.add_child(actor)

	mark = TextureRect.new()
	mark.texture = Sprites.arrow_texture()
	mark.position = Vector2(57, -20)
	mark.custom_minimum_size = Vector2(22, 14)
	mark.size = Vector2(22, 14)
	mark.stretch_mode = TextureRect.STRETCH_SCALE
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(mark)

	status_label = PixelSkin.label(Rect2(2, -1, 132, 16), 12, HORIZONTAL_ALIGNMENT_CENTER, PixelSkin.GOLD)
	add_child(status_label)
	name_label = PixelSkin.label(Rect2(0, 92, W, 26), 24, HORIZONTAL_ALIGNMENT_CENTER)
	add_child(name_label)
	bar_back = ColorRect.new()
	bar_back.position = BAR.position
	bar_back.size = BAR.size
	bar_back.color = PixelSkin.EDGE_DARK
	bar_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bar_back)
	bar_fill = ColorRect.new()
	bar_fill.position = BAR.position + Vector2(1, 1)
	bar_fill.size = Vector2(BAR.size.x - 2, BAR.size.y - 2)
	bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bar_fill)
	hp_label = PixelSkin.label(Rect2(0, 126, W, 18), 12, HORIZONTAL_ALIGNMENT_CENTER)
	add_child(hp_label)
	sync(null)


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


## 按 unit 和 mode 重画文字、血条和染色。不改数字，也不打断正在播的动画。
func refresh() -> void:
	if unit != null and not unit.alive:
		return                         # 正在倒下：交给动画收尾
	if unit == null and _dying:
		return                         # 已经空了，但阵亡动画还没放完：底色先别换
	var has: bool = unit != null
	if has:
		_use_slab(_side_slab() if mode == "" else str(MODES[mode]["slab"]))
		self_modulate = Color.WHITE
		actor.tint(MODES[mode]["body"])
		status_label.text = _status_text()
		status_label.add_theme_color_override("font_color", _status_color())
		name_label.text = unit.name
		_show_numbers()
		tooltip_text = _tooltip()
	else:
		_use_slab(LIT_EMPTY if empty_lit else PixelSkin.SLAB_EMPTY.to_html())
		self_modulate = Color.WHITE if empty_lit else Color(0.5, 0.5, 0.56)
		tooltip_text = ""
	for n in [status_label, name_label, bar_back, bar_fill, hp_label]:
		n.visible = has
	mark.visible = mark_on and has


func _hide_info() -> void:
	for n in [status_label, name_label, bar_back, bar_fill, hp_label, mark]:
		n.visible = false
	tooltip_text = ""


func _side_slab() -> String:
	return PixelSkin.SLAB_PLAYER.to_html() if side == 0 else PixelSkin.SLAB_ENEMY.to_html()


func _use_slab(key: String) -> void:
	if key == _slab_key:
		return
	_slab_key = key
	var base := Color(key)
	for st in ["normal", "pressed", "disabled", "focus"]:
		add_theme_stylebox_override(st, PixelSkin.box(base))
	add_theme_stylebox_override("hover", PixelSkin.box(base.lightened(0.14)))   # 鼠标移上去亮一点：这里能点


func _show_numbers() -> void:
	hp_label.text = "%d/%d　甲%d　速%d" % [maxi(0, shown_hp), unit.max_hp, shown_armor, unit.speed]
	var ratio := clampf(float(shown_hp) / float(maxi(1, unit.max_hp)), 0.0, 1.0)
	bar_fill.size.x = floorf((BAR.size.x - 2.0) * ratio / 2.0) * 2.0      # 吸成 2 的整数倍，像素风
	bar_fill.color = PixelSkin.GREEN if ratio > 0.5 else (PixelSkin.GOLD if ratio > 0.25 else PixelSkin.RED)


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


## 鼠标停在这里时显示的说明
func _tooltip() -> String:
	var g: Dictionary = data.generals[unit.def_id]
	var lines: Array = ["%s（%s）" % [unit.name, "我方" if side == 0 else "敌方"],
		"血 %d/%d　护甲 %d　穿甲 %d　速度 %d" % [maxi(0, shown_hp), unit.max_hp, shown_armor, g["pen"], unit.speed]]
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


## 头顶的箭头一跳一跳。（小人的呼吸在 actor 里）
func _process(delta: float) -> void:
	if rig == null or not rig.visible:
		return
	_phase += delta
	mark.position.y = -20.0 + (0.0 if fmod(_phase, 0.6) < 0.3 else -3.0)
