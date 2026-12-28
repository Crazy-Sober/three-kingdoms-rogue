"""姿势预览：不开游戏，用拆好的部件离线渲染几个关键姿势，用来调角度。
渲染的算法和游戏里 scripts/actor.gd 的做法一致（部件绕各自的转轴转，刀跟着握点走）。

运行（在工程根目录）：python -P tools/portrait/poseview.py <武将id>
输出 .shots/rig/<id>_poses.png

角度约定和游戏一致：度，顺时针为正（画布上人物朝右）。
姿势字典里可以写：stand（全身绕脚底转）、arm_w、arm_o、beard、weapon（刀绕握点转）、
weapon_planted（刀立在地上、只跟着手的左右位置——武圣"双手向下"用）、eyes_closed、shift（整体平移）。
"""
import json
import math
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from rig import from_pm, over_pm, to_pm      # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PAD = 1          # 每个部件四周留几倍画布的空位：挥刀、倒地不会出界


def rot(p, deg):
    a = math.radians(deg)
    c, s = math.cos(a), math.sin(a)
    return np.array([p[0] * c - p[1] * s, p[0] * s + p[1] * c])


def load(gid):
    d = os.path.join(ROOT, "assets", "portraits", gid + "_parts")
    rig = json.load(open(os.path.join(d, "rig.json"), encoding="utf-8"))
    canvas = rig["canvas"]
    n = canvas * (PAD * 2 + 1)
    off = canvas * PAD
    parts = {}
    for e in rig["parts"]:
        im = Image.open(os.path.join(d, e["name"] + ".png")).convert("RGBA")
        big = Image.new("RGBA", (n, n), (0, 0, 0, 0))
        big.alpha_composite(im, dest=(off, off) if "rect" not in e else (e["rect"][0] + off, e["rect"][1] + off),
                            source=(0, 0, im.width, im.height))
        parts[e["name"]] = big
        for key in ("pivot", "hand", "tip", "pole_bottom", "pole_top"):
            if key in e:
                e[key] = [e[key][0] + off, e[key][1] + off]
    for key in rig["points"]:
        rig["points"][key] = [rig["points"][key][0] + off, rig["points"][key][1] + off]
    return parts, rig


def render(parts, rig, pose):
    n = parts["body"].width
    feet = np.array(rig["points"]["feet"], float)
    s = float(pose.get("stand", 0.0))
    shift = np.array(pose.get("shift", [0.0, 0.0]), float)
    out = np.zeros((n, n, 4), np.float32)

    def place(im, pivot, angle, new_pivot):
        """im 绕 pivot 转 angle（顺时针），再挪到 new_pivot，叠到 out 上"""
        moved = im.rotate(-angle, resample=Image.BICUBIC, center=(pivot[0] - 0.5, pivot[1] - 0.5))
        off = new_pivot - pivot + shift
        ox, oy = int(round(off[0])), int(round(off[1]))
        tile = np.zeros_like(out)
        x0, y0 = max(0, ox), max(0, oy)
        x1, y1 = min(n, ox + n), min(n, oy + n)
        if x1 > x0 and y1 > y0:
            src = np.asarray(moved)
            tile[y0:y1, x0:x1] = src[y0 - oy:y1 - oy, x0 - ox:x1 - ox]
        return to_pm(tile)

    by = {e["name"]: e for e in rig["parts"]}
    grip = np.array(by["weapon"]["pivot"], float)
    sh = np.array(by["arm_w"]["pivot"], float)

    def stand_map(p):
        return feet + rot(p - feet, s)

    grip_new = sh + rot(grip - sh, float(pose.get("arm_w", 0.0)))
    for e in sorted(rig["parts"], key=lambda q: q["z"]):
        name = e["name"]
        if name == "face_closed" and not pose.get("eyes_closed"):
            continue
        im = parts[name]
        if name == "shadow":                          # 影子留在地上，不跟着人转
            tile = place(im, feet, 0.0, feet)
        elif name in ("weapon", "weapon_tail"):
            if pose.get("weapon_detached"):          # 人倒下了，刀原地立着
                tile = place(im, grip, 0.0, grip)
            else:
                ang = float(pose.get("weapon", 0.0)) + s
                p = stand_map(grip_new)
                if pose.get("weapon_planted"):       # 刀立在地上：杆底不动，只跟着手的左右位置
                    p = np.array([p[0], stand_map(grip)[1]])
                tile = place(im, grip, ang, p)
        else:
            pivot = np.array(e.get("pivot", feet), float)      # 没有自己转轴的部件（身体、肩甲）绕脚底转
            tile = place(im, pivot, float(pose.get(name, 0.0)) + s, stand_map(pivot))
        out = over_pm(out, tile)
    return np.round(from_pm(out) * 255).astype(np.uint8)


def sheet(frames, path, cols=3, bg=(58, 87, 79)):
    h, w = frames[0].shape[:2]
    rows = (len(frames) + cols - 1) // cols
    board = np.zeros(((h + 8) * rows + 8, (w + 8) * cols + 8, 4), np.uint8)
    board[..., :3] = bg
    board[..., 3] = 255
    for i, f in enumerate(frames):
        r0, c0 = 8 + (i // cols) * (h + 8), 8 + (i % cols) * (w + 8)
        dst = board[r0:r0 + h, c0:c0 + w].astype(np.float32)
        board[r0:r0 + h, c0:c0 + w] = np.round(from_pm(over_pm(to_pm(dst), to_pm(f.astype(np.float32)))) * 255).astype(np.uint8)
    im = Image.fromarray(board, "RGBA")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    im.save(path)
    print("已保存", path, im.size)


def crop(frames, box):
    return [f[box[1]:box[3], box[0]:box[2]] for f in frames]


if __name__ == "__main__":
    gid = sys.argv[1] if len(sys.argv) > 1 else "guanyu"
    parts, rig = load(gid)
    an = rig.get("anims", {})
    a, c, i, d = an.get("attack", {}), an.get("cast", {}), an.get("idle", {}), an.get("death", {})
    poses = [
        ("站立", {}),
        ("怒斩·蓄力", {"weapon": a.get("windup", -28), "arm_w": a.get("arm_windup", -7)}),
        ("怒斩·劈下", {"weapon": a.get("strike", 76), "arm_w": a.get("arm_strike", 15), "shift": [14, 0]}),
        ("武圣", {"arm_w": c.get("arm", 30), "weapon_planted": True, "arm_o": c.get("arm_o", -9), "eyes_closed": True}),
        ("摸胡子", {"arm_o": i.get("arm_o", -60), "beard": i.get("beard", -9)}),
        ("阵亡", {"stand": d.get("fall", -86), "weapon_detached": True}),
    ]
    canvas = rig["canvas"]
    frames = [render(parts, rig, p) for _, p in poses]
    mid = canvas * (PAD + 0.5)
    half = canvas * 1.25
    box = (int(mid - half), int(mid - half), int(mid + half), int(mid + half))
    sheet(crop(frames, box), os.path.join(ROOT, ".shots", "rig", gid + "_poses.png"), cols=3)
    print("姿势顺序：", "、".join(n for n, _ in poses))
