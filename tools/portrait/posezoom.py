"""把某个姿势的某个区域放大保存，看细节。
运行：python -P tools/portrait/posezoom.py <武将id> <姿势名> <输出名> x y w h [放大倍数=6]
坐标是画布像素（256 见方，人物朝右）。姿势名：rest / windup / strike / cast / stroke / dead"""
import os
import sys

from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import poseview as PV      # noqa: E402

gid, pose_name, out_name = sys.argv[1], sys.argv[2], sys.argv[3]
x, y, w, h = (int(v) for v in sys.argv[4:8])
zoom = int(sys.argv[8]) if len(sys.argv) > 8 else 6
parts, rig = PV.load(gid)
an = rig.get("anims", {})
a, c, i, d = an.get("attack", {}), an.get("cast", {}), an.get("idle", {}), an.get("death", {})
poses = {
    "rest": {},
    "windup": {"weapon": a.get("windup", -28), "arm_w": a.get("arm_windup", -7)},
    "strike": {"weapon": a.get("strike", 76), "arm_w": a.get("arm_strike", 15), "shift": [14, 0]},
    "cast": {"arm_w": c.get("arm", 30), "weapon_planted": True, "arm_o": c.get("arm_o", -9), "eyes_closed": True},
    "stroke": {"arm_o": i.get("arm_o", -60), "beard": i.get("beard", -9)},
    "dead": {"stand": d.get("fall", -86), "weapon_detached": True},
}
f = PV.render(parts, rig, poses[pose_name])
off = rig["canvas"]
x0, y0 = max(0, x + off), max(0, y + off)
c = Image.fromarray(f[y0:y0 + h, x0:x0 + w], "RGBA")
bg = Image.new("RGBA", c.size, (58, 87, 79, 255))
bg.alpha_composite(c)
path = os.path.join(PV.ROOT, ".shots", "rig", out_name + ".png")
bg.resize((c.width * zoom, c.height * zoom), Image.NEAREST).save(path)
print("已保存", path)
