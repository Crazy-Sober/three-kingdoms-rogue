extends SceneTree
## 动作专项截图：把关羽的待机摸胡子、怒斩、武圣、阵亡逐帧拍下来，检查动作本身。
## 会短暂弹出游戏窗口（窗口里是黑的：拍的东西在一个看不见的小画布里，大小固定，不受窗口大小影响）。
## 运行：SHOT_DIR=<输出目录> Godot --path <工程目录> -s tests/screenshot_actor.gd
## 每段动作的照片存在 SHOT_DIR/frames/ 里（文件名开头是段名），再用 tools/portrait/framesheet.py 拼成连环画。
## 顺便检查几件事（不对会在日志里写 FAIL）：拆件读得出来、每段动作放完回到站姿、阵亡放完人会消失。

const Actor = preload("res://scripts/actor.gd")
const PixelSkin = preload("res://scripts/skin.gd")

const W := 600                 # 小画布的大小
const H := 310
const STEP := 0.04             # 多久拍一张（秒）

var dir := ""
var sub: SubViewport
var big: Actor                 # 放大版：一格一像素地看动作
var small: Actor               # 战场格子里的尺寸
var fails := 0
var manifest: Array = []       # 每张照片：段名、第几张、第几秒、这一刻放大版的人看得见吗、透明度
var done := [false, false]     # 阵亡动画放完没有（放大版、格子尺寸）


func _initialize() -> void:
	dir = OS.get_environment("SHOT_DIR")
	DirAccess.make_dir_recursive_absolute(dir.path_join("frames"))
	sub = SubViewport.new()
	sub.size = Vector2i(W, H)
	sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(sub)
	var bg := ColorRect.new()
	bg.color = Color("1a1820")
	bg.size = Vector2(W, H)
	sub.add_child(bg)

	# 战场格子那么大的一块底：我方的颜色，后面再放一个小人
	var slab := ColorRect.new()
	slab.color = PixelSkin.SLAB_PLAYER
	slab.position = Vector2(444, 20)
	slab.size = Vector2(136, 144)
	sub.add_child(slab)

	big = Actor.new()
	small = Actor.new()
	sub.add_child(big)
	sub.add_child(small)
	_run()


func _check(ok: bool, what: String) -> void:
	if ok:
		return
	fails += 1
	print("FAIL：" + what)


## 摆好两个关羽：放大的在左边，格子尺寸的在右边的格子里
func _show(id: String, flipped: bool) -> void:
	big.show_unit(id, flipped, Vector2(256, 256))
	big.position = Vector2(130, 30)
	small.show_unit(id, flipped, Vector2(80, 80))
	small.position = Vector2(444 + 28, 20 + 14)


## 让两个关羽同时做同一个动作，然后连拍 seconds 秒
func _roll(name: String, seconds: float, action: Callable) -> void:
	action.call()
	var t0 := Time.get_ticks_msec() / 1000.0
	var next := 0.0
	var index := 0
	while true:
		await process_frame
		var t := Time.get_ticks_msec() / 1000.0 - t0
		if t >= seconds:
			break
		if t < next:
			continue
		var path: String = dir.path_join("frames/%s_%02d.png" % [name, index])
		sub.get_texture().get_image().save_png(path)
		manifest.append([name, index, snappedf(t, 0.01), big.figure.visible, big.figure.modulate.a])
		index += 1
		next += STEP
	print("%s：%d 张" % [name, index])


# ---------- 让两个关羽同时做同一件事 ----------


func _nothing() -> void:
	pass


func _reset_both() -> void:
	big.reset()
	small.reset()


func _stroke_both() -> void:
	big._stroke()
	small._stroke()


func _attack_both() -> void:
	big.play("damage")
	small.play("damage")


func _cast_both() -> void:
	big.play("buff_damage")
	small.play("buff_damage")


func _die_both() -> void:
	done = [false, false]
	big.die(func(): done[0] = true)
	small.die(func(): done[1] = true)


func _settle(seconds: float) -> void:
	await create_timer(seconds).timeout


## 站着的时候，人的几个关键点（脚底、握刀的手、刀尖）换算到屏幕上，是不是都落在自己的方框里
func _inside_box(a: Actor, what: String) -> void:
	var tip: Vector2 = a._v(a._entry("weapon").get("tip", a._grip))
	var worst := INF
	var best := -INF
	for p in [Vector2.ZERO, a.feet, a._grip, tip]:
		# 部件画布上的点 → 这个人自己方框里的横坐标（figure 的位置和它一样会被缩放，所以先相加、再乘上这个人的缩放）
		var x: float = (a.figure.position.x + p.x) * a.scale.x
		worst = minf(worst, x)
		best = maxf(best, x)
	_check(worst >= -0.5 and best <= a.box.x + 0.5,
		"%s：人应当落在方框里（横向 0 到 %d），实际 %.1f 到 %.1f" % [what, int(a.box.x), worst, best])


func _run() -> void:
	await process_frame
	await process_frame

	_check(big.is_rig == false, "还没显示武将时不算拆件")
	_show("guanyu", false)
	await process_frame
	_check(big.is_rig and small.is_rig, "关羽应当读出拆件（assets/portraits/guanyu_parts/rig.json）")
	_check(big.parts.size() == 3 and big.parts.has("arm_w") and big.parts.has("arm_o") and big.parts.has("beard"),
		"关羽应当有 3 个会动的部件（两条手臂、胡子），实际 %d" % big.parts.size())
	_check(big.weapon != null and big.weapon_tail != null and big.eyes != null, "关羽应当有刀、刀杆尾、闭眼补丁")
	_inside_box(big, "朝右站着的关羽")
	_inside_box(small, "格子里朝右站着的关羽")
	_check(big.weapon.position.distance_to(big._grip) < 0.01, "站着时刀的握点应当在手上")

	await _roll("idle_stand", 0.3, _reset_both)
	await _roll("idle_stroke", 2.6, _stroke_both)
	await _settle(0.5)
	_check(big.parts["arm_o"]["node"].rotation == 0.0 and big.parts["beard"]["node"].rotation == 0.0, "摸完胡子和手应当回到原位")

	await _roll("attack", 1.0, _attack_both)
	await _settle(0.3)
	_check(not big.is_busy() and big._weapon_swing == 0.0, "劈完刀应当回到原位")
	_check(big.weapon.position.distance_to(big._grip) < 1.5, "劈完刀的握点应当回到手上")   # 呼吸会让手上下动不到 1.5 像素

	await _roll("cast", 2.4, _cast_both)
	await _settle(1.0)
	_check(not big.is_busy() and not big._weapon_planted, "施法放完手应当回到原位")
	_check(big.eyes == null or not big.eyes.visible, "施法放完应当睁开眼")
	_check(big.fx_front.get_child_count() == 0 and big.fx_back.get_child_count() == 0, "施法放完特效应当自己清掉")

	# 施法做"完"的时刻要和界面等的时间对得上：界面是按 Actor.CAST_HOLD 等的
	var t0 := Time.get_ticks_msec()
	_cast_both()
	while big.is_busy() and Time.get_ticks_msec() - t0 < 3000:
		await process_frame
	var cast_len := (Time.get_ticks_msec() - t0) / 1000.0
	_check(absf(cast_len - Actor.CAST_HOLD) < 0.12, "施法应当在 %.2f 秒时做完，实际 %.2f 秒" % [Actor.CAST_HOLD, cast_len])
	await _settle(2.2)
	_check(big.weapon.position.distance_to(big._grip) < 1.5, "施法完刀的握点应当回到手上")

	# 摸胡子摸到一半出手：手要能顺利归位
	_stroke_both()
	await _settle(0.3)
	await _roll("cast_mid_stroke", 1.2, _cast_both)
	await _settle(2.0)
	_check(big.parts["arm_o"]["node"].rotation == 0.0 and big.parts["beard"]["node"].rotation == 0.0, "摸胡子时被打断，施法后手和胡子应当回到原位")

	# 敌方那边：镜像，朝左。翻过来的人还要落在方框里
	_show("guanyu", true)
	await process_frame
	_inside_box(big, "镜像的关羽")
	_inside_box(small, "格子里镜像的关羽")
	await _roll("foe_stand", 0.1, _nothing)
	await _roll("foe_attack", 1.0, _attack_both)
	await _settle(0.5)

	# 阵亡（我方朝右的样子）
	_show("guanyu", false)
	await process_frame
	await _roll("death", 1.7, _die_both)
	await _settle(0.3)
	_check(done[0] and done[1], "阵亡动画放完要通知格子")
	_check(not big.figure.visible or big.figure.modulate.a < 0.01, "阵亡放完人应当消失")
	_check(not big.is_busy(), "阵亡以后不算在劈砍或施法")
	_reset_both()
	await process_frame
	_check(big.figure.visible and big.figure.modulate.a > 0.99 and big.stand.rotation == 0.0, "reset 以后应当恢复站立")

	# 没拆件的武将走老办法：一整张图、上下浮动、阵亡淡出
	_show("zhangfei", false)
	await process_frame
	_check(not big.is_rig and not small.is_rig, "张飞没有拆件，应当显示一整张图")
	await _roll("single_stand", 1.4, _nothing)
	var lowest: float = big.single.position.y      # 连看一个多呼吸周期：小人得上去过、也得下来过
	var highest: float = lowest                    # （记的是图片上的像素，最后乘回缩放换成屏幕像素）
	var until := Time.get_ticks_msec() + 1400
	while Time.get_ticks_msec() < until:
		await process_frame
		lowest = maxf(lowest, big.single.position.y)
		highest = minf(highest, big.single.position.y)
	_check((lowest - highest) * big.single.scale.y > 1.0, "没拆件的小人应当上下浮动 2 个像素")
	big.fade_out(0.1, 0.3)
	small.fade_out(0.1, 0.3)
	await _settle(0.6)
	_check(big.figure.modulate.a < 0.01 and small.figure.modulate.a < 0.01, "没拆件的小人阵亡应当淡出")

	var f := FileAccess.open(dir.path_join("frames/_manifest.txt"), FileAccess.WRITE)
	for m in manifest:
		f.store_line("%s %d %.2f %s %.2f" % [m[0], m[1], m[2], "1" if m[3] else "0", m[4]])
	f.close()
	print("RESULT: " + ("PASS" if fails == 0 else "FAIL") + "（失败 %d 项）" % fails)
	quit(0 if fails == 0 else 1)
