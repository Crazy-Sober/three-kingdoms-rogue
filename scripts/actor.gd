extends Node2D
## 一个武将在画面上的"人"。战场上格子里、展示区、武将图鉴里显示的都是它。
## 没拆件的武将：一整张图，只有上下浮动的呼吸（和以前一样）。
## 拆了件的武将（assets/portraits/<id>_parts/rig.json）：身体、两条手臂、胡子、武器各是一层，
## 各有自己的转轴，由这里带着做动作——
##   待机：呼吸，隔一会儿抬手摸一下胡子
##   劈砍（伤害类技能）：刀向后蓄力再向前劈下，带一道刀光
##   施法（增益、治疗类技能）：手向下、闭上眼，周身的气息绕身体跑一周
##   阵亡：人向后倒下，刀留在原地立着，闪几下后消失
## 这里只管"看起来怎么样"，不知道战斗规则。动作的角度在 rig.json 的 anims 里，节奏写在这里。
## 本节点的原点是人物方框的左上角，方框边长 = box；镜像（朝左）用负的横向缩放实现。

const Sprites = preload("res://scripts/sprites.gd")
const Fx = preload("res://scripts/fx.gd")
const FxAura = preload("res://scripts/fx_aura.gd")

const SLASH_EDGE := Color(0.62, 0.98, 0.72)      # 刀光的颜色：青龙刀的青绿色
const AURA_COLOR := Color("ff5a3c")              # 武圣的红气
const DEFAULT_BOX := Vector2(80, 80)
const CAST_HOLD := 1.22            # 施法从开始到"做完"（红气正好绕完一圈）的秒数：界面等这么久再结算这一手

var id := ""
var box := DEFAULT_BOX           # 这个人占多大的方框
var flipped := false             # true = 镜像，朝左
var is_rig := false              # 是不是拆了件的武将

var figure: Node2D               # 人和刀的总节点：状态染色、闪白、阵亡时的闪烁都作用在它上面
var stand: Node2D                # 以脚底为原点：呼吸缩放、阵亡时倒下，转的是它
var weapon: Node2D               # 刀的转轴节点。故意不放在 stand 下面：人倒下时刀留在原地
var weapon_tail: Node2D          # 刀杆的后半截：变换和 weapon 一样，只是画在身体后面
var fx_back: Node2D              # 画在人后面的特效
var fx_front: Node2D             # 画在人前面的特效
var single: Sprite2D             # 没拆件的武将：一整张图
var eyes: Sprite2D               # 闭眼补丁（平时藏着）
var parts: Dictionary = {}       # 会动的部件：名字 -> {"node": 转轴节点, "sprite": 它带的那张图}
var rig: Dictionary = {}         # 拆件说明
var anims: Dictionary = {}       # 各个动作的角度
var canvas := 256.0              # 部件画布的边长（像素）
var feet := Vector2.ZERO         # 脚底在画布上的位置
var _grip := Vector2.ZERO        # 握点在画布上的位置

var _t := 0.0                    # 待机计时
var _next_stroke := 3.0          # 到这个时刻摸一次胡子
var _stroke_tw: Tween
var _act_tw: Tween
var _eyes_tw: Tween
var _flash_tw: Tween
var _glow_tw: Tween              # 刀身的青光
var _stroking := false           # 正在摸胡子
var _acting := false             # 正在劈砍或施法
var _dying := false
var _weapon_free := false        # 刀不跟手了（阵亡）
var _weapon_planted := false     # 刀立在地上：杆底不动，只跟着手的左右（施法时手向下滑）
var _weapon_swing := 0.0         # 刀绕握点转了多少（弧度）
var _tint := Color.WHITE         # 状态染色
var _flash := Color.WHITE        # 挨打闪白、被增益时发光
var _alpha := 1.0                # 整个人的透明度
var _single_y := 0.0             # 没拆件的：整张图摆正中时的高度


## 显示一个武将。box 是这个人占的方框；flipped = 镜像朝左。同一个武将再调用只是恢复站立姿势。
func show_unit(p_id: String, p_flipped: bool = false, p_box: Vector2 = Vector2(-1, -1)) -> void:
	var want := box
	if id == "":
		want = DEFAULT_BOX
	if p_box.x > 0.0:
		want = p_box
	if p_id != id or want != box or p_flipped != flipped:
		_setup(p_id, want, p_flipped)
	else:
		reset()


## 和 show_unit 一样，但要显示的已经是这个武将、这个姿势朝向时什么都不做：不打断他正在做的动作。
## 展示区用：鼠标移来移去会反复要求显示同一个武将
func show_same(p_id: String, p_flipped: bool = false, p_box: Vector2 = Vector2(-1, -1)) -> void:
	if p_id != "" and p_id == id and p_flipped == flipped and (p_box.x <= 0.0 or p_box == box):
		return
	show_unit(p_id, p_flipped, p_box)


## 状态染色（可以出手、已行动、休整中……）：乘在整个人身上
func tint(c: Color) -> void:
	_tint = c
	_apply_tint()


## 身上闪一下颜色 c：先停 hold 秒，再用 fade 秒褪回原色。挨打闪白、被增益时发光都用它
func flash(c: Color, hold := 0.0, fade := 0.3) -> void:
	_kill(_flash_tw)
	_set_flash(c)
	_flash_tw = create_tween()
	if hold > 0.0:
		_flash_tw.tween_interval(hold)
	_flash_tw.tween_method(_set_flash, c, Color.WHITE, fade)


## 整个人过 delay 秒后用 dur 秒淡出（没拆件的武将阵亡时用）
func fade_out(delay: float, dur: float) -> void:
	_kill(_flash_tw)
	_flash_tw = create_tween()
	_flash_tw.tween_method(_set_alpha, 1.0, 0.0, dur).set_delay(delay)


## 正在劈砍或施法（还没回到站姿）
func is_busy() -> bool:
	return _acting


func _set_flash(c: Color) -> void:
	_flash = c
	_apply_tint()


func _set_alpha(a: float) -> void:
	_alpha = a
	_apply_tint()


## 染色、闪光、透明度三样乘在一起才是人最终的颜色。
## （figure 自己不画东西，所以不能用 self_modulate：那个只管节点自己画的，管不到子节点）
func _apply_tint() -> void:
	if figure == null:
		return
	figure.modulate = Color(_tint.r * _flash.r, _tint.g * _flash.g, _tint.b * _flash.b, _tint.a * _alpha)


## 按技能类型（data/*.json 里技能的 kind）播动作：damage（伤害）= 劈砍；
## buff_damage、buff_speed、heal_rest（增益、治疗）= 施法。换位不做什么动作
func play(kind: String) -> void:
	if not is_rig or _dying:
		return
	match kind:
		"damage":
			_attack()
		"buff_damage", "buff_speed", "heal_rest":
			_cast()


## 阵亡（只对拆了件的武将）：人向后倒下，刀留在原地立着；闪几下后消失，然后调 on_done
func die(on_done: Callable = Callable()) -> void:
	if not is_rig:
		return
	_kill(_stroke_tw)
	_stroking = false
	_kill(_act_tw)
	_kill(_eyes_tw)
	_kill(_flash_tw)
	_kill(_glow_tw)
	_blade_color(Color.WHITE)
	_clear_fx()
	_dying = true
	_acting = false
	_weapon_free = true
	_weapon_planted = false
	if eyes != null:
		eyes.visible = false
	figure.visible = true
	_tint = Color.WHITE
	_set_flash(Color.WHITE)
	_set_alpha(1.0)
	stand.scale = Vector2.ONE
	var fall: float = float(anims.get("death", {}).get("fall", -86.0))
	var dur := 0.42
	_act_tw = create_tween()
	_act_tw.tween_property(stand, "rotation", deg_to_rad(fall), dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	if parts.has("arm_w"):      # 握刀的手松开，往外撇
		_act_tw.parallel().tween_property(parts["arm_w"]["node"], "rotation", deg_to_rad(-26.0), dur * 0.8)
	if parts.has("arm_o"):      # 另一只手甩起来
		_act_tw.parallel().tween_property(parts["arm_o"]["node"], "rotation", deg_to_rad(30.0), dur)
	if parts.has("beard"):
		_act_tw.parallel().tween_property(parts["beard"]["node"], "rotation", deg_to_rad(14.0), dur)
	_act_tw.tween_property(stand, "rotation", deg_to_rad(fall + 7.0), 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_act_tw.tween_property(stand, "rotation", deg_to_rad(fall), 0.09)
	for i in 4:                 # 闪几下
		_act_tw.tween_callback(figure.hide).set_delay(0.065)
		_act_tw.tween_callback(figure.show).set_delay(0.065)
	_act_tw.tween_method(_set_alpha, 1.0, 0.0, 0.18)
	_act_tw.tween_callback(on_done)


## 回到站立姿势：停掉所有动作和特效。换人、重新布阵、重新开一局时调
func reset() -> void:
	for tw in [_stroke_tw, _act_tw, _eyes_tw, _flash_tw, _glow_tw]:
		_kill(tw)
	_blade_color(Color.WHITE)
	_stroking = false
	_acting = false
	_dying = false
	_weapon_free = false
	_weapon_planted = false
	_weapon_swing = 0.0
	_clear_fx()
	figure.visible = true
	_tint = Color.WHITE
	_set_flash(Color.WHITE)
	_set_alpha(1.0)
	if not is_rig:
		return
	stand.position = feet
	stand.rotation = 0.0
	stand.scale = Vector2.ONE
	for key in parts:
		parts[key]["node"].rotation = 0.0
	if eyes != null:
		eyes.visible = false
	_update_weapon()


func _process(delta: float) -> void:
	if figure == null or not is_visible_in_tree():
		return
	_t += delta
	if not is_rig:
		# 没拆件的：每 1.2 秒上下浮 2 个像素
		single.position.y = _single_y + (-2.0 / single.scale.y if fmod(_t, 1.2) < 0.6 else 0.0)
		return
	if not _dying and not _acting:
		var b := 0.5 - 0.5 * cos(TAU * _t / 2.4)      # 呼吸：2.4 秒一个来回
		stand.scale = Vector2(1.0, 1.0 + 0.012 * b)
		if not _stroking and _t >= _next_stroke:
			_stroke()
	_update_weapon()


# ---------- 搭节点 ----------


func _setup(p_id: String, p_box: Vector2, p_flipped: bool) -> void:
	for tw in [_stroke_tw, _act_tw, _eyes_tw, _flash_tw, _glow_tw]:
		_kill(tw)
	id = p_id
	box = p_box
	flipped = p_flipped
	rig = Sprites.rig_for(id)
	anims = rig.get("anims", {})
	for child in get_children():
		remove_child(child)
		child.queue_free()
	figure = Node2D.new()
	add_child(figure)
	parts.clear()
	single = null
	stand = null
	weapon = null
	weapon_tail = null
	eyes = null
	fx_back = null
	fx_front = null
	_t = 0.0
	_next_stroke = randf_range(2.0, 4.0)
	_stroking = false
	_acting = false
	_dying = false
	_weapon_free = false
	_weapon_planted = false
	_weapon_swing = 0.0
	is_rig = not rig.is_empty()
	if is_rig:
		_build_rig()
	else:
		_build_single()


## 没拆件：一整张图
func _build_single() -> void:
	single = Sprite2D.new()
	single.centered = false
	single.texture = Sprites.texture_for(id)
	single.texture_filter = Sprites.filter_for(id)
	single.flip_h = flipped
	var fit: float = Sprites.fit_scale(single.texture, box)
	single.scale = Vector2(fit, fit)
	single.position = ((box - Vector2(single.texture.get_size()) * fit) * 0.5).floor()
	_single_y = single.position.y                   # 记下摆正中的位置：呼吸时在这个位置上上下浮动
	_t = randf_range(0.0, 1.2)                      # 各个武将错开呼吸的相位，别整齐划一
	figure.add_child(single)
	scale = Vector2.ONE


## 拆了件：按 rig.json 一层层搭起来。
## rig.json 里的坐标都是部件画布上的位置（左上角是原点）；而 stand 的原点在脚底，
## 所以挂在 stand 底下的节点，位置要减去脚底
func _build_rig() -> void:
	canvas = float(rig.get("canvas", 256))
	var points: Dictionary = rig.get("points", {})
	feet = _v(points.get("feet", [canvas / 2.0, canvas]))
	fx_back = Node2D.new()
	fx_front = Node2D.new()
	stand = Node2D.new()
	stand.position = feet
	weapon = Node2D.new()
	weapon_tail = Node2D.new()
	var shadow: Node2D = null
	for e in rig.get("parts", []):
		var name: String = e["name"]
		var tex: Texture2D = Sprites.part_texture(id, name)
		if tex == null:
			continue                                  # 缺哪层就不画哪层，别的照常
		if name == "weapon" or name == "weapon_tail":
			_grip = _v(e.get("pivot", feet))
			_attach(weapon if name == "weapon" else weapon_tail, tex, _grip)
		elif name == "shadow":
			shadow = Node2D.new()                     # 影子留在地上：不属于 stand，人倒下它不转
			shadow.position = feet
			_attach(shadow, tex, feet)
		elif name == "face_closed":
			eyes = Sprite2D.new()
			eyes.centered = false
			eyes.texture = tex
			eyes.texture_filter = Sprites.filter_for(id)
			var rect: Array = e.get("rect", [0, 0, 0, 0])
			eyes.position = Vector2(float(rect[0]), float(rect[1])) - feet
			eyes.visible = false
			stand.add_child(eyes)
		else:
			var pivot := _v(e.get("pivot", feet))
			var node := Node2D.new()                  # 转轴节点：部件绕它转
			node.position = pivot - feet
			_attach(node, tex, pivot)                 # 图还是按画布上的位置摆：pivot 点对准转轴节点
			stand.add_child(node)
			if e.has("pivot"):
				parts[name] = {"node": node, "sprite": node.get_child(0)}
	# 叠放顺序就是添加顺序：人后面的特效、影子、刀杆尾、人、刀、人前面的特效
	figure.add_child(fx_back)
	if shadow != null:
		figure.add_child(shadow)
	figure.add_child(weapon_tail)
	figure.add_child(stand)
	figure.add_child(weapon)
	figure.add_child(fx_front)
	var s := box.x / canvas
	scale = Vector2(s, s)
	if flipped:
		# 镜像：横向缩放取负，再给 figure 一个负的横向位置——负的位置乘上负的缩放，
		# 人就往右挪了一个方框的宽度。这样翻过来的这个人还落在方框里，不会跑到左边外面
		scale.x = -s
		figure.position.x = -canvas
	_update_weapon()


## 给节点 node 挂一张图：图的 pivot 点对准 node 的原点，于是 node 转起来就是绕 pivot 转
func _attach(node: Node2D, tex: Texture2D, pivot: Vector2) -> void:
	var sprite := Sprite2D.new()
	sprite.centered = false
	sprite.texture = tex
	sprite.texture_filter = Sprites.filter_for(id)
	sprite.offset = -pivot
	node.add_child(sprite)


func _entry(name: String) -> Dictionary:
	for e in rig.get("parts", []):
		if e["name"] == name:
			return e
	return {}


func _v(p) -> Vector2:
	if p is Array and p.size() >= 2:
		return Vector2(float(p[0]), float(p[1]))
	return Vector2.ZERO


func _kill(tw: Tween) -> void:
	if tw != null and tw.is_valid():
		tw.kill()


func _clear_fx() -> void:
	if fx_back == null:
		return
	for node in [fx_back, fx_front]:
		for child in node.get_children():
			child.queue_free()


# ---------- 刀跟着手 ----------


## 每帧把刀摆到手上：握点跟着持刀手臂走；刀自己的角度 = 人倒下的角度 + 挥刀的角度（手腕不让刀跟着手臂转）
func _update_weapon() -> void:
	if weapon == null or _weapon_free:
		return
	var grip := _grip - feet                    # 握点以脚底为原点（手臂的转轴用的也是这个坐标系）
	var hand := grip
	if parts.has("arm_w"):
		var arm: Node2D = parts["arm_w"]["node"]
		hand = arm.position + (grip - arm.position).rotated(arm.rotation)
	var p: Vector2 = stand.transform * hand      # 回到画布坐标：刀不在 stand 底下，所以位置要自己换算
	if _weapon_planted:
		p.y = (stand.transform * grip).y         # 刀立在地上：只跟手的左右，不跟手的上下
	weapon.position = p
	weapon.rotation = stand.rotation + _weapon_swing
	weapon_tail.transform = weapon.transform


# ---------- 动作 ----------


## 待机时摸一下胡子：手抬到胡梢顿一小拍，顺着胡子往下捋，接着收回。
## 三段首尾相接（每段收尾和下一段起手都是零速），中间不留空档，看着才不会卡一下
func _stroke() -> void:
	var a: Dictionary = anims.get("idle", {})
	var arm: Node2D = parts["arm_o"]["node"] if parts.has("arm_o") else null
	var beard: Node2D = parts["beard"]["node"] if parts.has("beard") else null
	if arm == null and beard == null:
		_next_stroke = _t + 8.0
		return
	_stroking = true
	_kill(_stroke_tw)
	_stroke_tw = create_tween()
	var raise := 0.34                       # 抬手到胡梢
	var stroke := 0.4                       # 顺着胡子往下捋
	var back := 0.46                        # 收回来
	if arm != null:
		_stroke_tw.tween_property(arm, "rotation", deg_to_rad(float(a.get("arm_o", -60.0))), raise).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	if beard != null:
		if arm == null:
			_stroke_tw.tween_interval(0.0)         # 先占一步，下面的 parallel() 才有可以并行的对象
		# 胡子慢半拍弯下去，和手同时到位
		_stroke_tw.parallel().tween_property(beard, "rotation", deg_to_rad(float(a.get("beard", -9.0))), raise * 0.75).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT).set_delay(raise * 0.25)
	_stroke_tw.tween_interval(0.05)         # 指尖搭上胡梢的一小拍
	if arm != null:
		_stroke_tw.tween_property(arm, "rotation", deg_to_rad(float(a.get("arm_o_stroke", -52.0))), stroke).set_trans(Tween.TRANS_SINE)
	if beard != null:
		if arm == null:
			_stroke_tw.tween_interval(0.0)
		_stroke_tw.parallel().tween_property(beard, "rotation", deg_to_rad(float(a.get("beard_end", -2.0))), stroke).set_trans(Tween.TRANS_SINE)
	if arm != null:
		_stroke_tw.tween_property(arm, "rotation", 0.0, back).set_trans(Tween.TRANS_SINE)
	if beard != null:
		if arm == null:
			_stroke_tw.tween_interval(0.0)
		_stroke_tw.parallel().tween_property(beard, "rotation", 0.0, back).set_trans(Tween.TRANS_SINE)
	_stroke_tw.tween_callback(_stroke_done)


func _stroke_done() -> void:
	_stroking = false
	_next_stroke = _t + randf_range(3.0, 4.0)


## 摸到一半要出手了：手和胡子快速归位。返回 true = 已经安排了往回送的动作（别再同时转这条手臂）
func _end_stroke() -> bool:
	if not _stroking:
		return false
	_kill(_stroke_tw)
	_stroking = false
	_next_stroke = _t + randf_range(3.0, 4.0)
	_stroke_tw = create_tween()
	var first := true
	for key in ["arm_o", "beard"]:
		if parts.has(key):
			if first:
				_stroke_tw.tween_property(parts[key]["node"], "rotation", 0.0, 0.12)
				first = false
			else:
				_stroke_tw.parallel().tween_property(parts[key]["node"], "rotation", 0.0, 0.12)
	return true


## 怒斩：刀向后蓄力，再向前劈下并出一道刀光，停一拍，收刀
func _attack() -> void:
	if not parts.has("arm_w") or weapon == null:
		return
	_end_stroke()
	_kill(_act_tw)
	_weapon_planted = false
	var a: Dictionary = anims.get("attack", {})
	var arm: Node2D = parts["arm_w"]["node"]
	_acting = true
	_act_tw = create_tween()
	_act_tw.tween_property(self, "_weapon_swing", deg_to_rad(float(a.get("windup", -28.0))), 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_act_tw.parallel().tween_property(arm, "rotation", deg_to_rad(float(a.get("arm_windup", -7.0))), 0.12)
	_act_tw.tween_callback(_spawn_slash).set_delay(0.05)
	_act_tw.tween_property(self, "_weapon_swing", deg_to_rad(float(a.get("strike", 100.0))), 0.13).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_act_tw.parallel().tween_property(arm, "rotation", deg_to_rad(float(a.get("arm_strike", 22.0))), 0.15)
	_act_tw.tween_interval(0.14)
	_act_tw.tween_property(self, "_weapon_swing", 0.0, 0.36).set_trans(Tween.TRANS_SINE)
	_act_tw.parallel().tween_property(arm, "rotation", 0.0, 0.36)
	_act_tw.tween_callback(func(): _acting = false)


## 刀光：一道以握点为圆心的弧。前锋贴着刀刃，和刀同一步调从头顶扫到身前；
## 劈到头以后再往前带一点，边放大边淡出。挂在人前面的特效层里，扫完自己销毁
func _spawn_slash() -> void:
	var a: Dictionary = anims.get("attack", {})
	var from := deg_to_rad(float(a.get("windup", -28.0)) - Fx.SLASH_HALF)
	var to := deg_to_rad(float(a.get("strike", 100.0)) - Fx.SLASH_HALF)
	var tip := _v(_entry("weapon").get("tip", _grip + Vector2(0, -canvas * 0.37)))
	var s := Sprite2D.new()
	s.texture = Fx.slash_texture(_grip, tip, SLASH_EDGE, int(canvas))
	s.centered = false
	s.offset = -_grip
	s.material = Fx.add_material()
	s.position = weapon.position
	s.rotation = from
	fx_front.add_child(s)
	s.modulate.a = 0.12                    # 刚出刀时弧还搭在头上，先暗着；离开头顶的过程中亮起来
	var tw := s.create_tween()
	tw.tween_property(s, "rotation", to, 0.13).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(s, "modulate:a", 0.7, 0.13)
	tw.tween_property(s, "rotation", to + deg_to_rad(26.0), 0.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(s, "scale", Vector2(1.1, 1.1), 0.34)
	tw.parallel().tween_property(s, "modulate:a", 0.0, 0.34)
	tw.tween_callback(s.queue_free)
	_glow_blade()


## 出刀的一瞬间刀身泛一下青光，然后褪回去
func _glow_blade() -> void:
	_kill(_glow_tw)
	_blade_color(Color(1.5, 1.9, 1.6))
	_glow_tw = create_tween()
	for node in [weapon, weapon_tail]:
		_glow_tw.parallel().tween_property(node.get_child(0), "self_modulate", Color.WHITE, 0.45)


func _blade_color(c: Color) -> void:
	for node in [weapon, weapon_tail]:
		if node != null and node.get_child_count() > 0:
			node.get_child(0).self_modulate = c


## 武圣：手向下滑、闭上眼，周身红气绕一圈，然后睁开眼、手回到原位
func _cast() -> void:
	if not parts.has("arm_w") or weapon == null:
		return
	var returning := _end_stroke()
	_kill(_act_tw)
	_kill(_eyes_tw)
	var c: Dictionary = anims.get("cast", {})
	var arm: Node2D = parts["arm_w"]["node"]
	_acting = true
	_weapon_planted = true
	if eyes != null:
		eyes.visible = true
	_act_tw = create_tween()
	_act_tw.tween_property(arm, "rotation", deg_to_rad(float(c.get("arm", 30.0))), 0.26).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if parts.has("arm_o") and not returning:
		_act_tw.parallel().tween_property(parts["arm_o"]["node"], "rotation", deg_to_rad(float(c.get("arm_o", -9.0))), 0.26)
	_act_tw.tween_callback(_start_aura)
	_act_tw.tween_interval(CAST_HOLD - 0.26)
	_act_tw.tween_callback(_cast_done)                 # 气息绕完一圈：从这里算"动作做完了"，手往回送不用人等
	_act_tw.tween_property(arm, "rotation", 0.0, 0.3).set_trans(Tween.TRANS_SINE)
	if parts.has("arm_o"):
		_act_tw.parallel().tween_property(parts["arm_o"]["node"], "rotation", 0.0, 0.3)
	_act_tw.tween_callback(func(): _weapon_planted = false)
	_eyes_tw = create_tween()
	_eyes_tw.tween_interval(CAST_HOLD + 0.06)
	_eyes_tw.tween_callback(_open_eyes)


func _cast_done() -> void:
	_acting = false
	_next_stroke = maxf(_next_stroke, _t + 2.0)      # 刚施法完，缓一会儿再摸胡子


func _open_eyes() -> void:
	if eyes != null:
		eyes.visible = false


func _start_aura() -> void:
	var aura := FxAura.new()
	aura.back = fx_back
	aura.front = fx_front
	aura.center = _v(rig.get("points", {}).get("center", feet - Vector2(0, canvas * 0.42)))
	aura.ground = feet
	aura.radii = Vector2(canvas * 0.25, canvas * 0.43)
	aura.color = AURA_COLOR
	fx_back.add_child(aura)                      # 挂在人后面的特效层里：清特效时一起清掉
	flash(Color(1.12, 0.88, 0.86), 0.45, 0.35)   # 人被红气映得微微发红
