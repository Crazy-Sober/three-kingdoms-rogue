extends Node2D
## "气息环绕"特效（关羽的武圣是红气）：一条气息带沿着绕身体一圈的椭圆轨道跑一周——
## 最前头是一团亮的核心，后面拖着一串渐暗的气息；跑到人身后的那半圈画在人后面（小一点、暗一点），
## 跑到身前的画在人前面。同时脚下冒火星、地上闪两圈光。
## 自己计时，放完自己销毁。只管好看，不知道是谁在放什么技能。
## 用法：挂到人身上，给它 back / front 两个容器和 center / ground 两个点，见 scripts/actor.gd 的 _cast。
## 气息、火星不挂在这个节点底下，而是直接挂到 back / front 里（这样才能时前时后），所以放完由这里负责带走它们。

const Fx = preload("res://scripts/fx.gd")

const COUNT := 22                 # 气息团数：头 1 团 + 身后拖的 21 团，连成一条带
const SPACING := 0.13             # 相邻两团在轨道上隔多少弧度
const START := -0.9               # 从哪里出发：身前偏上（胸口前面）
const EMBERS := 16                # 火星数

var back: Node2D                  # 画在人身后的容器
var front: Node2D                 # 画在人前面的容器
var center := Vector2.ZERO        # 轨道椭圆的中心：脚底到头顶的正中
var radii := Vector2(69, 115)     # 轨道椭圆的半轴：横（身前身后）、竖
var ground := Vector2.ZERO        # 脚底：火星和地上的光圈从这里出
var color := Color("ff5a3c")
var head_color := Color("ffb27a") # 气息带最前头那团的颜色：偏亮，像烧得更旺
var life := 0.95                  # 跑一周用几秒

var _t := 0.0
var _wisps: Array = []            # {node, size, jitter}
var _embers: Array = []           # {node, from, vel, born, span, size}
var _second_ring := false
var _finished := false


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	for i in COUNT:
		var s := Sprite2D.new()
		s.texture = Fx.streak_texture()
		s.material = Fx.add_material()
		s.visible = false
		front.add_child(s)
		var size: float = rng.randf_range(0.95, 1.3)
		if i == 0:
			size = 1.7
		_wisps.append({"node": s, "size": size,
			"jitter": Vector2(rng.randf_range(-3, 3), rng.randf_range(-4, 4))})
	for i in EMBERS:
		var e := Sprite2D.new()
		e.texture = Fx.wisp_texture()
		e.material = Fx.add_material()
		e.modulate = Color(color.lightened(0.4), 0.0)
		e.visible = false
		front.add_child(e)
		_embers.append({"node": e, "from": Vector2(rng.randf_range(-60, 60), rng.randf_range(-5, 3)),
			"vel": Vector2(rng.randf_range(-18, 18), -rng.randf_range(55, 105)),
			"born": rng.randf_range(0.0, life * 0.6), "span": rng.randf_range(0.45, 0.8),
			"size": rng.randf_range(0.28, 0.5)})
	_ring()


## 轨道上跑一圈要多走一点：让最后一团也跑回出发点
func _travel() -> float:
	return TAU + SPACING * (COUNT - 1)


func _process(delta: float) -> void:
	_t += delta
	var k := clampf(_t / life, 0.0, 1.0)
	var head := START + _travel() * k
	var fade := 1.0 - smoothstep(0.82, 1.0, k)
	for i in _wisps.size():
		var w: Dictionary = _wisps[i]
		var phi: float = head - i * SPACING
		var s: Sprite2D = w["node"]
		if phi < START:                 # 前锋还没走到这儿
			s.visible = false
			continue
		s.visible = true
		var side := cos(phi)            # 大于 0 在身前，小于 0 在身后
		s.position = center + Vector2(radii.x * cos(phi), radii.y * sin(phi)) + Vector2(w["jitter"])
		var want: Node2D = front if side >= 0.0 else back
		if s.get_parent() != want:
			s.get_parent().remove_child(s)
			want.add_child(s)
		# 顺着轨道的方向拉长；在身前的大一点、亮一点，在身后的退到人背后去
		s.rotation = atan2(radii.y * cos(phi), -radii.x * sin(phi))
		s.scale = Vector2(0.8, 1.0) * float(w["size"]) * (0.72 + 0.4 * maxf(0.0, side))
		var born := clampf((phi - START) / 0.25, 0.0, 1.0)
		var tail := 1.0 - 0.8 * float(i) / float(COUNT - 1)
		var tint: Color = head_color if i == 0 else color
		s.modulate = Color(tint.r, tint.g, tint.b, born * tail * fade)
	for e in _embers:
		var age: float = _t - float(e["born"])
		var node: Sprite2D = e["node"]
		if age < 0.0:
			continue
		var u := age / float(e["span"])
		if u >= 1.0:
			node.visible = false
			continue
		node.visible = true
		node.position = ground + Vector2(e["from"]) + Vector2(e["vel"]) * age
		node.modulate.a = (1.0 - u) * 0.95
		node.scale = Vector2.ONE * float(e["size"]) * (1.0 - 0.5 * u)
	if not _second_ring and k >= 0.55:
		_second_ring = true
		_ring()
	if _t > life + 0.9:
		_finish()


## 放完了：气息和火星挂在 back / front 上，不在这个节点底下，得自己带走
func _finish() -> void:
	if _finished:
		return
	_finished = true
	for w in _wisps:
		w["node"].queue_free()
	for e in _embers:
		e["node"].queue_free()
	queue_free()


## 脚下闪一圈光：从小到大、越来越淡
func _ring() -> void:
	var r := Sprite2D.new()
	r.texture = Fx.ring_texture()
	r.material = Fx.add_material()
	r.modulate = Color(color, 0.95)
	r.position = ground + Vector2(0, -2)
	front.add_child(r)
	var tw := r.create_tween()
	tw.set_parallel(true)
	tw.tween_property(r, "scale", Vector2(1.7, 1.7), 0.5).from(Vector2(0.5, 0.5)).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(r, "modulate:a", 0.0, 0.5)
	tw.chain().tween_callback(r.queue_free)
