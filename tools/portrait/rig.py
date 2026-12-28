"""拆件：把抠干净的立绘按说明（tools/portrait/<id>.json）拆成能各自转动的部件。

部件的切法：
  - 每个不透明像素归到第一个罩住它的部件（说明里 parts 的顺序就是优先级），剩下的全归 body
  - weapon：刀杆被拳头挡住的那一段，用下面的刀杆纹理沿杆补全——这样刀绕握点转动、
    或者人倒下刀留在原地时，刀杆是完整的一根
  - arm_*：肩膀转轴周围在肩甲底下补一小圆片袖子的颜色（cap），手臂转动时露出来的是袖子而不是空洞
  - body：被手臂、胡子盖住的地方用周围颜色向里延展补底（这些地方转开后会被看到）
  - face_closed：眼睛那一小块的"闭眼"版本，单独存一张小图
所有部件输出到同一张画布上（叠起来 = 单张立绘），转轴等几何信息写进 rig.json。
"""
import json
import math
import os

import numpy as np
from PIL import Image, ImageDraw

from pipeline import CANVAS, OUT_DIR, SHOTS, premul_resize, preview, save_png


def dump_compact(obj, indent=0):
    """存成好读的 JSON：数、点的列表写成一行（多边形一个点一行也不写），字典和列表的层次保留"""
    pad = "\t" * indent
    if isinstance(obj, dict):
        if not obj:
            return "{}"
        items = []
        for k, v in obj.items():
            items.append("%s\t%s: %s" % (pad, json.dumps(k, ensure_ascii=False), dump_compact(v, indent + 1)))
        return "{\n" + ",\n".join(items) + "\n" + pad + "}"
    if isinstance(obj, list):
        if not obj:
            return "[]"
        if all(isinstance(v, (int, float)) for v in obj):
            return "[" + ", ".join(dump_compact(v) for v in obj) + "]"
        one_line = all(isinstance(v, (int, float, str)) for v in obj) or \
            all(isinstance(v, list) and all(isinstance(x, (int, float)) for x in v) for v in obj)
        if one_line:
            return "[" + ", ".join(dump_compact(v) for v in obj) + "]"
        return "[\n" + ",\n".join(pad + "\t" + dump_compact(v, indent + 1) for v in obj) + "\n" + pad + "]"
    return json.dumps(obj, ensure_ascii=False)


def disc_mask(shape, cx, cy, r):
    yy, xx = np.mgrid[0:shape[0], 0:shape[1]]
    return (xx + 0.5 - cx) ** 2 + (yy + 0.5 - cy) ** 2 <= r * r


def poly_mask_one(shape, poly):
    im = Image.new("L", (shape[1], shape[0]), 0)
    ImageDraw.Draw(im).polygon([tuple(p) for p in poly], fill=255)
    return np.asarray(im) > 0


def bezier(p0, p1, p2, n=40):
    out = []
    for i in range(n + 1):
        t = i / n
        out.append(((1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t * t * p2[0],
                    (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t * t * p2[1]))
    return out


def part_masks(spec, clean):
    """每个部件的布尔遮罩（原图坐标）。一个像素只归一个部件"""
    opaque = clean[..., 3] > 0
    shape = opaque.shape
    masks, caps = {}, {}
    assigned = np.zeros(shape, bool)
    for part in spec.get("parts", []):
        name = part["name"]
        if name == "body":
            continue
        m = np.zeros(shape, bool)
        for poly in part.get("polys", []):
            m |= poly_mask_one(shape, poly)
        m &= opaque & ~assigned
        r, g, b = (clean[..., i].astype(np.int16) for i in range(3))
        if part.get("exclude_green"):      # 胡子和绿袍交界处：偏绿的像素留给身体
            m &= ~((g > r + 20) & (g > b + 20) & (g > 55))
        if part.get("exclude_gold"):       # 胡子下端从腰带前面垂过去：金色留给身体
            m &= ~((r > 150) & (g > 105) & (b < 110) & (r - b > 75))
        if part.get("drop_shadow"):         # 刀杆底下压着的一点地面影子（半透明、偏蓝的浅灰）不要跟着刀走
            soft = m & (clean[..., 3] <= 200)
            m &= ~(soft & (r >= 120) & (b - r >= 8))
        cap = part.get("cap")
        if cap:
            d = disc_mask(shape, cap["center"][0], cap["center"][1], cap["r"]) & opaque & ~assigned
            caps[name] = d
            m |= d
        masks[name] = m
        assigned |= m
    # 长柄武器：握点以下那段（杆尾）单独成一层，画在身体后面——刀挥起来时杆尾藏在身体和披风后面，
    # 不会横穿胸前。两层的转轴、动作完全一样，只是叠放顺序不同
    for part in spec.get("parts", []):
        tail = part.get("tail")
        if tail and part["name"] in masks:
            yy = np.arange(shape[0])[:, None]
            below = masks[part["name"]] & (yy > float(tail["y"]))
            masks[part["name"]] &= ~below
            masks[tail["name"]] = below
            caps[tail["name"]] = None
    masks["body"] = opaque & ~assigned
    for name in list(masks):
        if name not in [p["name"] for p in spec["parts"]]:
            masks["body"] &= ~masks[name]
    # 轮廓外侧的碎像素：多边形不可能贴着抗锯齿的边一丝不差，挨着透明背景的那几像素残留在身体上的话，
    # 部件一转走就会看到几个小点浮在原地。所以凡是紧挨透明背景、离可动部件不超过 FRINGE 的身体像素，
    # 一律划给那个部件（部件之间挨着身体的地方不受影响）
    near_gap = dilate(~opaque, 3)
    for part in reversed(spec.get("parts", [])):
        name = part["name"]
        if name not in masks or not (part.get("pivot") or part.get("tail")):
            continue
        take = dilate(masks[name], FRINGE) & masks["body"] & near_gap
        masks[name] |= take
        masks["body"] &= ~take
    return masks, caps


FRINGE = 6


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


def pole_axis(points):
    """刀杆轴线：折线，返回 y → x 中心的函数（两头按最近的线段延长）"""
    pts = sorted(points, key=lambda p: p[1])

    def xc(y):
        if y <= pts[0][1]:
            p0, p1 = pts[0], pts[1]
        elif y >= pts[-1][1]:
            p0, p1 = pts[-2], pts[-1]
        else:
            p0, p1 = pts[-2], pts[-1]
            for i in range(len(pts) - 1):
                if pts[i][1] <= y <= pts[i + 1][1]:
                    p0, p1 = pts[i], pts[i + 1]
                    break
        t = (y - p0[1]) / float(p1[1] - p0[1])
        return p0[0] + (p1[0] - p0[0]) * t

    return xc


def fill_pole(layer, pole, clean):
    """weapon：把拳头后面那段刀杆补出来（连着原来的杆：粗细、边缘、明暗都照原样）。
    pole 是说明文件顶上的 "pole" 那一节"""
    p = pole
    xc = pole_axis(p["axis"])
    half = float(p["half_width"])
    copy_half, margin = half + 4, 28
    gap0, gap1, shift = p["gap"][0], p["gap"][1], int(p["copy_shift"])
    for y in range(gap0, gap1):
        c = xc(y)
        xa, xb = int(math.floor(c - margin)), int(math.ceil(c + margin))
        layer[y, xa:xb + 1] = 0                 # 先清空这一段（拳头边缘漏过来的碎像素一起清掉）
        sy = y + shift
        dx = xc(sy) - c
        for x in range(int(math.floor(c - copy_half)), int(math.ceil(c + copy_half)) + 1):
            sx = int(round(x + dx))
            if 0 <= sy < clean.shape[0] and 0 <= sx < clean.shape[1]:
                layer[y, x] = clean[sy, sx]     # 四个通道照搬：杆多宽就是多宽
        # 这一行的最左、最右两个不透明像素是杆的描边，描边外面不该再有东西（jpeg 白边碎点）
        row = layer[y, max(0, xa):xb + 1]
        nz = np.nonzero(row[:, 3] > 60)[0]
        if nz.size >= 2:
            row[:int(nz[0])] = 0
            row[int(nz[-1]) + 1:] = 0
        row[row[:, 3] <= 60] = 0
    return layer


def sample_color(clean, rect):
    x0, y0, x1, y1 = rect
    reg = clean[y0:y1, x0:x1, :3].astype(np.float32)
    a = clean[y0:y1, x0:x1, 3] > 0
    return (reg * a[..., None]).sum(axis=(0, 1)) / max(1, int(a.sum()))


def make_face_closed(clean, face):
    """闭眼补丁：眼睛区域当作未知，只用周围"是肤色"的像素向里抹平（眉毛、头发不参与），
    这样填出来的颜色和脸上的明暗、腮红都接得上；再各画一条弯弯的闭眼线"""
    x0, y0, x1, y1 = face["rect"]
    w, h = x1 - x0, y1 - y0
    out = clean[y0:y1, x0:x1].copy()
    r, g, b = (out[..., i].astype(np.int16) for i in range(3))
    skin = (r > 200) & (g > 135) & (b > 95) & (r - b > 25) & (out[..., 3] > 200)
    pm_all = np.zeros((h, w), bool)
    for eye in face["eyes"]:
        pm_all |= poly_mask_one(clean.shape[:2], eye["poly"])[y0:y1, x0:x1]
    # 扩散：已知 = 肤色且不在眼睛里
    img = out[..., :3].astype(np.float32).copy()
    unknown = ~skin | pm_all
    mean = img[skin & ~pm_all].mean(axis=0)
    img[unknown] = mean
    u = unknown.copy()
    for _ in range(500):
        p = np.pad(img, ((1, 1), (1, 1), (0, 0)), mode="edge")
        avg = (p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:]) * 0.25
        img[u] = avg[u]
    out[pm_all, :3] = np.clip(img[pm_all], 0, 255).astype(np.uint8)
    out[pm_all, 3] = 255

    # 闭眼线：在 4 倍大的画布上画，缩回来是平滑的
    scale = 4
    lid = Image.new("L", (w * scale, h * scale), 0)
    d = ImageDraw.Draw(lid)
    for eye in face["eyes"]:
        pts = [((px - x0) * scale, (py - y0) * scale) for px, py in bezier(*eye["lid"])]
        lw = int(eye.get("lid_width", 8) * scale)
        d.line(pts, fill=255, width=lw, joint="curve")
        for tip in (pts[0], pts[-1]):
            d.ellipse([tip[0] - lw / 2, tip[1] - lw / 2, tip[0] + lw / 2, tip[1] + lw / 2], fill=255)
    a = np.asarray(lid.resize((w, h), Image.LANCZOS)).astype(np.float32) / 255.0
    a = np.clip(a * 1.5, 0, 1)[..., None]
    ink = np.array(face.get("lid_color", [40, 26, 22]), np.float32)
    rgb = out[..., :3].astype(np.float32)
    out[..., :3] = np.clip(rgb * (1 - a) + ink * a, 0, 255).astype(np.uint8)
    # 补丁只保留眼睛周围一小圈：别的地方透明，贴上去不会盖出一张"方脸"
    grow = pm_all.copy()
    for _ in range(int(face.get("pad", 10))):
        n = grow.copy()
        n[1:, :] |= grow[:-1, :]
        n[:-1, :] |= grow[1:, :]
        n[:, 1:] |= grow[:, :-1]
        n[:, :-1] |= grow[:, 1:]
        grow = n
    out[..., 3] = np.where(grow & (out[..., 3] > 0), out[..., 3], 0)
    return out


def _diffuse(img, u, iters):
    for _ in range(iters):
        p = np.pad(img, ((1, 1), (1, 1), (0, 0)), mode="edge")
        avg = (p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:]) * 0.25
        img[u] = avg[u]
    return img


def diffuse_fill(rgb, unknown, iters=300):
    """把 unknown 的像素用四周已知颜色抹平（解拉普拉斯方程：每处颜色是它四周的平均）。
    先在缩小 4 倍的图上算到大体收敛，再放大回原尺寸细化——这样远处（比如脸）的颜色不会渗进来，
    每一块补出来的都是它紧挨着的那些颜色之间的过渡"""
    full = rgb.astype(np.float32).copy()
    h, w = full.shape[:2]
    hh, ww = max(4, h // 4), max(4, w // 4)
    small = np.asarray(Image.fromarray(np.clip(full, 0, 255).astype(np.uint8), "RGB").resize((ww, hh), Image.BOX)).astype(np.float32)
    us = np.asarray(Image.fromarray(unknown.astype(np.uint8) * 255, "L").resize((ww, hh), Image.BOX)).astype(np.float32) / 255.0 > 0.05
    small[us] = small[~us].mean(axis=0) if (~us).any() else 0.0
    _diffuse(small, us, 60 * max(hh, ww))
    up = np.asarray(Image.fromarray(np.clip(small, 0, 255).astype(np.uint8), "RGB").resize((w, h), Image.BILINEAR)).astype(np.float32)
    full[unknown] = up[unknown]
    return _diffuse(full, unknown, iters)


def over_pm(dst, src):
    """预乘 alpha 的叠加：src 盖到 dst 上（都是 float，形状 HxWx4）"""
    da, dr = dst[..., 3:4], dst[..., :3]
    sa, sr = src[..., 3:4], src[..., :3]
    dst[..., :3] = sr + dr * (1 - sa)
    dst[..., 3:4] = sa + da * (1 - sa)
    return dst


def to_pm(rgba):
    x = rgba.astype(np.float32) / 255.0
    return np.concatenate([x[..., :3] * x[..., 3:4], x[..., 3:4]], axis=2)


def from_pm(pm):
    a = pm[..., 3:4]
    rgb = np.where(a > 0, pm[..., :3] / np.maximum(a, 1e-6), 0)
    return np.concatenate([np.clip(rgb, 0, 1), np.clip(a, 0, 1)], axis=2)


def build_parts(gid, spec, clean, fr):
    masks, caps = part_masks(spec, clean)
    spec_names = [p["name"] for p in spec["parts"]]
    out_dir = os.path.join(OUT_DIR, gid + "_parts")
    os.makedirs(out_dir, exist_ok=True)

    # 原图分辨率上整出每个部件
    layers = {}
    for name, m in masks.items():
        lay = np.zeros_like(clean)
        lay[m] = clean[m]
        src_part = spec["parts"][[p["name"] for p in spec["parts"]].index(name)] if name in spec_names else \
            next(p for p in spec["parts"] if p.get("tail", {}).get("name") == name)
        if src_part.get("pole_fill") and spec.get("pole"):
            fill_pole(lay, spec["pole"], clean)
        if "tail" in src_part and src_part["tail"]["name"] == name:
            lay[:int(src_part["tail"]["y"])] = 0
        if caps.get(name) is not None:
            lay[caps[name], :3] = sample_color(clean, spec["cap_color"][name]).astype(np.uint8)
            lay[caps[name], 3] = 255
        layers[name] = lay

    # 摆上画布、镜像、缩到输出尺寸
    order = [p["name"] for p in spec["parts"]]
    small = {name: premul_resize(fr.place(lay), CANVAS, CANVAS) for name, lay in layers.items()}
    under = [p["name"] for p in spec["parts"] if p.get("underpaint")]      # 这些部件挪开后，身体要补底

    # 身体补底：被手臂、胡子、肩甲盖住的地方。
    # 补的范围可以限定（underpaint_polys）：悬在身体外面的部分（拳头、护臂）挪开后本来就该是透明的
    body = small["body"].copy()
    holes = np.zeros((CANVAS, CANVAS), bool)
    alpha_all = np.zeros((CANVAS, CANVAS), np.float32)
    for p in spec["parts"]:
        name = p["name"]
        if name not in small:
            continue
        a = small[name][..., 3].astype(np.float32) / 255.0
        alpha_all = a + alpha_all * (1 - a)
        area = a > 0
        if p.get("underpaint_polys"):
            pm = np.zeros(masks["body"].shape, bool)
            for poly in p["underpaint_polys"]:
                pm |= poly_mask_one(pm.shape, poly)
            pm8 = pm.astype(np.uint8) * 255
            area &= np.asarray(Image.fromarray(fr.place(np.repeat(pm8[..., None], 4, axis=2))[..., 0], "L").resize(
                (CANVAS, CANVAS), Image.BOX)) > 100
        if name in under or name == "over":
            holes |= area
    holes &= alpha_all > 0
    r16, g16, b16 = (body[..., i].astype(np.int16) for i in range(3))
    gold_like = (r16 > 150) & (g16 > 105) & (b16 < 110) & (r16 - b16 > 75)      # 金饰
    red_like = (r16 > 140) & (g16 < 100) & (b16 < 100)                           # 红绳红带
    detail = gold_like | red_like
    # 能当"参照颜色"的只有身体自己的衣服底色：肩甲、金饰、红绳都不参考，免得拉出条纹
    known = (body[..., 3] > 200) & ~holes & ~detail
    body_rgb = diffuse_fill(body[..., :3], ~known)
    body[holes, :3] = np.clip(body_rgb[holes], 0, 255).astype(np.uint8)
    body[holes, 3] = np.round(alpha_all[holes] * 255).astype(np.uint8)
    small["body"] = body

    # 地面影子单独成层：人倒下、呼吸时影子留在地上
    r16, g16, b16 = (body[..., i].astype(np.int16) for i in range(3))
    a16 = body[..., 3].astype(np.int16)
    mn16 = np.minimum(r16, np.minimum(g16, b16))
    # 影子 = 半透明、并且（离实心像素 3 格以上，或者本身是偏蓝的浅灰）。紧挨着鞋底的半透明像素是轮廓的抗锯齿边，留在身体上
    soft = (a16 > 0) & (a16 < 200)
    near_solid = dilate(a16 >= 200, 3)
    sh = soft & ((~near_solid) | ((mn16 >= 110) & (b16 - r16 >= 8)))
    shadow = np.zeros_like(body)
    shadow[sh] = body[sh]
    body[sh] = 0
    small["shadow"] = shadow

    # rig.json：转轴等换算到画布坐标
    rig = {"canvas": CANVAS, "parts": [], "points": {}, "anims": spec.get("anims", {})}
    for p in spec["parts"]:
        entry = {"name": p["name"], "z": int(p.get("z", 0))}
        for key in ("pivot", "hand", "tip", "pole_bottom", "pole_top"):
            if p.get(key):
                entry[key] = fr.pt(*p[key])
        rig["parts"].append(entry)
        if p.get("tail"):
            tail = dict(entry)
            tail["name"] = p["tail"]["name"]
            tail["z"] = int(p["tail"].get("z", 5))
            for key in ("hand", "tip", "pole_bottom", "pole_top"):
                tail.pop(key, None)
            rig["parts"].append(tail)
    for key, val in spec.get("points", {}).items():
        rig["points"][key] = fr.pt(*val)
    if "shadow" in small:
        rig["parts"].append({"name": "shadow", "z": 0})

    face = None
    if spec.get("face"):
        patch = make_face_closed(clean, spec["face"])
        x0, y0, x1, y1 = spec["face"]["rect"]
        full = np.zeros_like(clean)
        full[y0:y1, x0:x1] = patch
        psmall = premul_resize(fr.place(full), CANVAS, CANVAS)
        ys, xs = np.nonzero(psmall[..., 3] > 0)
        rx, ry = int(xs.min()), int(ys.min())
        rw, rh = int(xs.max()) + 1 - rx, int(ys.max()) + 1 - ry
        face = psmall[ry:ry + rh, rx:rx + rw]
        save_png(face, os.path.join(out_dir, "face_closed.png"))
        rig["parts"].append({"name": "face_closed", "z": int(spec["face"].get("z", 9)), "rect": [rx, ry, rw, rh]})
    rig["parts"] = sorted(rig["parts"], key=lambda e: e["z"])
    with open(os.path.join(out_dir, "rig.json"), "w", encoding="utf-8") as f:
        f.write(dump_compact(rig))

    # 存盘 + 预览：每个部件单独一张（看边缘）
    tiles, names = [], []
    for e in rig["parts"]:
        name = e["name"]
        if name == "face_closed":
            t = np.zeros((CANVAS, CANVAS, 4), np.uint8)
            rx, ry, rw, rh = e["rect"]
            t[ry:ry + rh, rx:rx + rw] = face
        else:
            t = small[name]
            save_png(t, os.path.join(out_dir, name + ".png"))
        tiles.append(t)
        names.append(name)
    preview(tiles, os.path.join(SHOTS, gid + "_parts.png"), zoom=2)

    # 全部叠回去，和单张立绘比：只该在刀杆补全、补底的地方有差别
    whole = np.zeros((CANVAS, CANVAS, 4), np.float32)
    for t in tiles:
        whole = over_pm(whole, to_pm(t))
    back = np.round(from_pm(whole) * 255).astype(np.uint8)
    single = np.asarray(Image.open(os.path.join(OUT_DIR, gid + ".png")).convert("RGBA"))
    diff = np.abs(back.astype(np.int16) - single.astype(np.int16)).max(axis=2)
    changed = int((diff > 24).sum())
    print("拆件：%s；叠回去和单张立绘差得多的像素 %d 个（补刀杆、补底的地方）" % ("、".join(names), changed))
    heat = single.copy()
    heat[diff > 24, :3] = (255, 40, 200)
    preview([single, heat, back], os.path.join(SHOTS, gid + "_rebuild.png"), zoom=3)
    return small, rig
