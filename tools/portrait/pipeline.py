"""武将立绘处理管线：白底原图 → 透明底单张立绘（+ 可选：拆成能动的部件）。

游戏运行不需要 Python，这里只在做素材时用。需要 Python 3.11+、numpy、Pillow。
运行（在工程根目录）：
    python -P tools/portrait/pipeline.py build <武将id>

输入  assets/portraits/src/<id>.jpg|png        豆包生成的白底图
     tools/portrait/<id>.json                  这个武将的拆件说明（没有就只出单张立绘）
输出  assets/portraits/<id>.png                单张立绘（透明底，朝右）
     assets/portraits/<id>_parts/*.png         各部件（同一张画布，叠起来 = 单张立绘）
     assets/portraits/<id>_parts/rig.json      部件的转轴、层级等，游戏运行时读
     .shots/rig/<id>_*.png                     检查用的预览图
"""
import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC_DIR = os.path.join(ROOT, "assets", "portraits", "src")
OUT_DIR = os.path.join(ROOT, "assets", "portraits")
SHOTS = os.path.join(ROOT, ".shots", "rig")

CANVAS = 256          # 输出画布边长
PAD_RATIO = 12.0 / 1260.0   # 内容包围盒四周留白占画布的比例

# 抠背景：足够亮、足够不饱和的像素算背景
BG_MIN, BG_SAT = 180, 26
# 残边：贴着透明区、还算浅的像素，反复清几轮（jpeg 压缩留下的白边）
FRINGE_MIN, FRINGE_SAT, FRINGE_PASSES = 140, 32, 3
# 封闭白洞：被人物包住的白底（刀杆和腋下之间那种），泛洪够不着，单独找出来清掉
HOLE_MIN, HOLE_SAT = 222, 22
HOLE_AREA, HOLE_WHITE = 1500, 236.0
# 原图自带的地面影子（脚下一片偏蓝的浅灰）：压成半透明
SHADOW_MIN, SHADOW_SAT, SHADOW_BLUE = 160, 45, 12
SHADOW_KEEP = 0.32


# ---------- 基础工具 ----------


def _mn_mx(rgb):
    rgb = rgb.astype(np.int16)
    return rgb.min(axis=2), rgb.max(axis=2)


def _rgba8(rgb, alpha):
    return np.concatenate([rgb.astype(np.uint8), alpha.astype(np.uint8)[..., None]], axis=2)


def _neighbors_transparent(alpha):
    """alpha 的四邻里有透明像素的地方"""
    t = alpha == 0
    h, w = t.shape
    out = np.zeros_like(t)
    out[1:, :] |= t[:-1, :]
    out[:-1, :] |= t[1:, :]
    out[:, 1:] |= t[:, :-1]
    out[:, :-1] |= t[:, 1:]
    return out


def poly_mask(shape, polys):
    """多边形（原图像素坐标）栅格化成布尔遮罩"""
    m = Image.new("L", (shape[1], shape[0]), 0)
    d = ImageDraw.Draw(m)
    for p in polys:
        d.polygon([tuple(pt) for pt in p], fill=255)
    return np.asarray(m) > 0


def rect_mask(shape, rect):
    x0, y0, x1, y1 = rect
    m = np.zeros(shape, bool)
    m[max(0, y0):max(0, y1), max(0, x0):max(0, x1)] = True
    return m


def dilate(m, r=1):
    out = m.copy()
    for _ in range(r):
        n = out.copy()
        n[1:, :] |= out[:-1, :]
        n[:-1, :] |= out[1:, :]
        n[:, 1:] |= out[:, :-1]
        n[:, :-1] |= out[:, 1:]
        out = n
    return out


def premul_resize(rgba, w, h):
    """预乘 alpha 再缩放：透明像素的颜色不会在边缘拉出黑边/白边"""
    a = rgba[..., 3:4].astype(np.float32) / 255.0
    pm = np.concatenate([rgba[..., :3].astype(np.float32) * a, rgba[..., 3:4].astype(np.float32)], axis=2)
    im = Image.fromarray(np.clip(pm, 0, 255).astype(np.uint8), "RGBA").resize((w, h), Image.LANCZOS)
    arr = np.asarray(im).astype(np.float32)
    a2 = arr[..., 3:4] / 255.0
    rgb = np.where(a2 > 0.0, arr[..., :3] / np.maximum(a2, 1e-6), 0.0)
    out = np.concatenate([np.clip(rgb, 0, 255), arr[..., 3:4]], axis=2)
    return out.astype(np.uint8)


def save_png(rgba, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    Image.fromarray(rgba, "RGBA").save(path)


def preview(rgba_list, path, bg=(58, 87, 79), zoom=2, gap=16):
    """把几张 RGBA 摆在深色底上存成预览图（透明处露出底色，方便看边缘）"""
    h, w = rgba_list[0].shape[:2]
    n = len(rgba_list)
    board = np.zeros((h * zoom + gap * 2, (w * zoom + gap) * n + gap, 4), np.uint8)
    board[..., :3] = bg
    board[..., 3] = 255
    im = Image.fromarray(board, "RGBA")
    for i, r in enumerate(rgba_list):
        small = Image.fromarray(r, "RGBA").resize((w * zoom, h * zoom), Image.NEAREST)
        im.alpha_composite(small, (gap + i * (w * zoom + gap), gap))
    os.makedirs(os.path.dirname(path), exist_ok=True)
    im.save(path)


# ---------- 第一步：抠背景 ----------


def _spread(reach, passable, iters=None):
    """四邻膨胀，直到不再变化（或达到 iters 次）。只在 passable 里蔓延"""
    while True:
        n = reach.copy()
        n[1:, :] |= reach[:-1, :]
        n[:-1, :] |= reach[1:, :]
        n[:, 1:] |= reach[:, :-1]
        n[:, :-1] |= reach[:, 1:]
        n &= passable
        if iters is None:
            if (n == reach).all():
                return reach
        else:
            iters -= 1
            if iters <= 0 or (n == reach).all():
                return n
        reach = n


def _pool(m, f, how):
    h, w = m.shape
    ch, cw = h // f, w // f
    blocks = m[:ch * f, :cw * f].reshape(ch, f, cw, f)
    return blocks.all(axis=(1, 3)) if how == "min" else blocks.any(axis=(1, 3))


def _unpool(m, f, shape):
    out = np.zeros(shape, bool)
    hh, ww = m.shape[0] * f, m.shape[1] * f
    out[:hh, :ww] = np.repeat(np.repeat(m, f, axis=0), f, axis=1)
    return out


def flood_from_border(passable, f=4):
    """passable 里连着画面边缘的部分。先在缩小 f 倍的图上泛洪（快），再回原图补细节"""
    coarse = _pool(passable, f, "min")
    reach = np.zeros_like(coarse)
    reach[0, :] = coarse[0, :]
    reach[-1, :] = coarse[-1, :]
    reach[:, 0] |= coarse[:, 0]
    reach[:, -1] |= coarse[:, -1]
    reach = _spread(reach, coarse)
    full = _unpool(reach, f, passable.shape) & passable
    full[0, :] = passable[0, :]
    full[-1, :] = passable[-1, :]
    full[:, 0] |= passable[:, 0]
    full[:, -1] |= passable[:, -1]
    return _spread(full, passable)


def flood_from_seed(passable, seed, f=4):
    """passable 里和 seed 连通的部分（seed 是 (y, x)）"""
    coarse = _pool(passable, f, "max")
    cy, cx = seed[0] // f, seed[1] // f
    if not coarse[cy, cx]:
        ys, xs = np.nonzero(coarse)
        k = np.argmin((ys - cy) ** 2 + (xs - cx) ** 2)
        cy, cx = int(ys[k]), int(xs[k])
    reach = np.zeros_like(coarse)
    reach[cy, cx] = True
    reach = _spread(reach, coarse)
    full = _unpool(reach, f, passable.shape) & passable
    return _spread(full, passable)


def label_components(m):
    """连通块标记：0 = 不在 m 里，1,2,3… = 块号。只在 m 的像素上走，适合小块多的图"""
    from collections import deque
    h, w = m.shape
    lab = np.zeros((h, w), np.int32)
    flat, lf = m.ravel(), lab.ravel()      # 两个视图：原地读写
    n = 0
    for start in np.nonzero(flat)[0]:
        if lf[start] != 0:
            continue
        n += 1
        q = deque()
        lf[start] = n
        q.append(int(start))
        while q:
            i = q.popleft()
            x = i % w
            for j in ((i - 1) if x > 0 else -1, (i + 1) if x < w - 1 else -1, i - w, i + w):
                if 0 <= j < flat.size and flat[j] and lf[j] == 0:
                    lf[j] = n
                    q.append(j)
    return lab, n


def clean_image(path, protect=()):
    """白底原图 → 透明底。protect：不许当白洞清掉的区域（比如眼睛的高光）"""
    rgb = np.asarray(Image.open(path).convert("RGB"))
    h, w = rgb.shape[:2]
    mn, mx = _mn_mx(rgb)

    # 1) 背景：连着画面边缘的浅色低饱和区域
    opaque = ~flood_from_border((mn >= BG_MIN) & (mx - mn <= BG_SAT))

    # 2) 只留最大的一块（水印、星星这类小装饰就掉了）：种子取最靠近画面中心的那个点
    ys, xs = np.nonzero(opaque)
    k = int(np.argmin((ys - h / 2.0) ** 2 + (xs - w / 2.0) ** 2))
    opaque &= flood_from_seed(opaque, (int(ys[k]), int(xs[k])))

    # 3) 封闭白洞：被人物轮廓包住的白底。只清"够大、够白、不在保护范围内"的块
    keep = poly_mask(opaque.shape, list(protect)) if protect else np.zeros(opaque.shape, bool)
    hole_cand = (mn >= HOLE_MIN) & (mx - mn <= HOLE_SAT) & opaque & ~keep
    lab, n = label_components(hole_cand)
    holes = 0
    if n:
        idx = np.nonzero(hole_cand.ravel())[0]
        l = lab.ravel()[idx]
        counts = np.bincount(l, minlength=n + 1)
        sums = np.bincount(l, weights=mn.ravel()[idx].astype(np.float64), minlength=n + 1)
        bad = np.nonzero((counts >= HOLE_AREA) & (sums / np.maximum(counts, 1) >= HOLE_WHITE))[0]
        bad = bad[bad > 0]
        if bad.size:
            opaque &= ~np.isin(lab, bad)
            holes = int(bad.size)

    rgb = rgb.copy()
    alpha = np.where(opaque, 255, 0).astype(np.uint8)

    # 4) 残边：贴着透明区的浅色像素，反复清几轮
    fringe = (mn >= FRINGE_MIN) & (mx - mn <= FRINGE_SAT)
    for _ in range(FRINGE_PASSES):
        kill = fringe & (alpha > 0) & _neighbors_transparent(alpha)
        if not kill.any():
            break
        alpha[kill] = 0

    # 5) 原图自带的地面影子（脚下一片偏蓝的浅灰）：压成半透明
    yy = np.arange(h)[:, None]
    shadow = (alpha > 0) & (yy > int(h * 0.78)) & (mn >= SHADOW_MIN) & (mx - mn <= SHADOW_SAT) & \
             (rgb[:, :, 2].astype(np.int16) - rgb[:, :, 0].astype(np.int16) >= SHADOW_BLUE)
    alpha[shadow] = int(255 * SHADOW_KEEP)
    return _rgba8(rgb, alpha), holes


# ---------- 画布摆放 ----------


class Frame:
    """原图坐标 → 画布坐标的换算。画布是正方形：脚踩底边、左右居中，整体镜像成朝右"""

    def __init__(self, clean):
        a = clean[..., 3] > 0
        ys, xs = np.nonzero(a)
        self.x0, self.y0, self.x1, self.y1 = int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1
        self.bw, self.bh = self.x1 - self.x0, self.y1 - self.y0
        self.pad = max(1, round(max(self.bw, self.bh) * PAD_RATIO))
        self.side = max(self.bw, self.bh) + self.pad * 2
        self.k = CANVAS / self.side

    def place(self, rgba):
        """把整张原图里的内容摆到画布上（画布分辨率 = side × side），并镜像"""
        out = np.zeros((self.side, self.side, 4), np.uint8)
        oy = self.side - self.pad - self.bh
        ox = (self.side - self.bw) // 2
        out[oy:oy + self.bh, ox:ox + self.bw] = rgba[self.y0:self.y1, self.x0:self.x1]
        return out[:, ::-1]

    def pt(self, x, y):
        """原图坐标（连续）→ 画布像素坐标（CANVAS 见方，已镜像）"""
        ox = (self.side - self.bw) / 2.0
        oy = self.side - self.pad - self.bh
        u = ox + (x + 0.5 - self.x0)
        v = oy + (y + 0.5 - self.y0)
        return [round((self.side - u) * self.k, 2), round(v * self.k, 2)]


def build(general_id):
    spec_path = os.path.join(ROOT, "tools", "portrait", general_id + ".json")
    spec = {}
    if os.path.exists(spec_path):
        with open(spec_path, encoding="utf-8") as f:
            spec = json.load(f)
    src = None
    for ext in (".jpg", ".jpeg", ".png"):
        if os.path.exists(os.path.join(SRC_DIR, general_id + ext)):
            src = os.path.join(SRC_DIR, general_id + ext)
            break
    if src is None:
        raise SystemExit("找不到原图：" + os.path.join(SRC_DIR, general_id + ".*"))

    clean, holes = clean_image(src, spec.get("protect_holes", []))
    fr = Frame(clean)
    os.makedirs(SHOTS, exist_ok=True)
    print("抠图完成：清掉 %d 个封闭白洞；内容 %d×%d，画布 %d" % (holes, fr.bw, fr.bh, fr.side))

    whole = premul_resize(fr.place(clean), CANVAS, CANVAS)
    save_png(whole, os.path.join(OUT_DIR, general_id + ".png"))
    print("已保存", os.path.join("assets", "portraits", general_id + ".png"))
    preview([whole], os.path.join(SHOTS, general_id + "_single.png"), zoom=3)

    if spec.get("parts"):
        import rig
        rig.build_parts(general_id, spec, clean, fr)


if __name__ == "__main__":
    if len(sys.argv) >= 3 and sys.argv[1] == "build":
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # 只加本工具自己的目录
        build(sys.argv[2])
    else:
        raise SystemExit(__doc__)
