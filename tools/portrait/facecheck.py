"""检查闭眼补丁：把"睁眼"和"贴上闭眼补丁"的脸各放大 10 倍，上下对照。
运行：python -P tools/portrait/facecheck.py <武将id>"""
import json
import os
import sys

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
gid = sys.argv[1]
d = os.path.join(ROOT, "assets", "portraits", gid + "_parts")
body = Image.open(os.path.join(d, "body.png")).convert("RGBA")
face = Image.open(os.path.join(d, "face_closed.png")).convert("RGBA")
rig = json.load(open(os.path.join(d, "rig.json"), encoding="utf-8"))
e = [q for q in rig["parts"] if q["name"] == "face_closed"][0]
closed = body.copy()
closed.alpha_composite(face, dest=tuple(e["rect"][:2]), source=(0, 0, face.width, face.height))
W, H = int(e["rect"][2] * 1.15 + 16), int(e["rect"][3] + 16)
cx = e["rect"][0] + e["rect"][2] / 2
cy = e["rect"][1] + e["rect"][3] / 2
box = (int(cx - W / 2), int(cy - H / 2), int(cx - W / 2) + W, int(cy - H / 2) + H)
board = Image.new("RGBA", (W * 10, H * 10 * 2 + 10), (58, 87, 79, 255))
for row, im in enumerate([body, closed]):
    crop = im.crop(box)
    bg = Image.new("RGBA", crop.size, (58, 87, 79, 255))
    bg.alpha_composite(crop)
    board.alpha_composite(bg.resize((W * 10, H * 10), Image.NEAREST), (0, row * (H * 10 + 10)))
out = os.path.join(ROOT, ".shots", "rig", gid + "_face_compare.png")
board.save(out)
print("已保存", out, board.size)
