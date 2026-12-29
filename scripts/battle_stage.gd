extends RefCounted
## 对战阵地的布局：左右对峙，武将站在一块往里延伸的场地上，近大远小。
## 所有和摆放有关的数字都从这里出，main.gd（摆格子、飘字）和 field_bg.gd（画地面）都来查它。
##
## 画面 1280×720。我方在左、敌方在右，以中线（x=640）分界，前排隔着中线遥遥相对。
## 三排的纵深：上排（row 0）最远——位置高、个子最小；下排（row 2）最近——位置低、个子最大。
## 幅度是克制的：远排约为近排的八成，看着有纵深，但不会小到看不清。

const CENTER_X := 640.0          # 中线：两军分界
const HORIZON_Y := 112.0         # 地平线：背景画到这条线，地面从这里往下铺到屏幕底
const ROW_FEET_Y := [268.0, 388.0, 505.0]   # 每一排武将脚底的 y（上排 / 中排 / 下排）
const SCALE_FAR := 0.92          # 上排武将的缩放
const SCALE_NEAR := 1.16         # 下排武将的缩放（约为远排的 1.26 倍，近大远小但不夸张）
const GAP_FAR := 70.0            # 上排：前排中心离中线的距离（远的排往中间收，透视感）
const GAP_NEAR := 96.0           # 下排：前排中心离中线的距离
const STEP_FAR := 118.0          # 上排相邻两列的间距（近的排间距也更大）
const STEP_NEAR := 148.0


## 第 row 排武将的缩放
static func row_scale(row: int) -> float:
	return lerpf(SCALE_FAR, SCALE_NEAR, float(row) / 2.0)


## 某排某列格中心的 x。col 0 是前排；side 0 我方在左，1 敌方在右
static func col_x(row: int, col: int, side: int) -> float:
	var t := float(row) / 2.0
	var offset := lerpf(GAP_FAR, GAP_NEAR, t) + lerpf(STEP_FAR, STEP_NEAR, t) * float(col)
	return CENTER_X - offset if side == 0 else CENTER_X + offset


## 格子的地面锚点：武将的脚底（屏幕坐标）
static func anchor(side: int, row: int, col: int) -> Vector2:
	return Vector2(col_x(row, col, side), ROW_FEET_Y[row])
