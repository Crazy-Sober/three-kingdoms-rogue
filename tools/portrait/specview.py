"""调试用：把某个武将拆件说明（tools/portrait/<id>.json）里的多边形和关键点，叠画在原图的放大图上，
用来校准部件边界。运行（在工程根目录）：
    python -P tools/portrait/specview.py <武将id> <输出png> <x> <y> <w> <h> [放大倍数=2] [网格间距=50]
原图坐标。每个部件一种颜色的细线，关键点画小十字并标名字。"""
import json
import os
import sys

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
gid, dst = sys.argv[1], sys.argv[2]
x, y, w, h = (int(v) for v in sys.argv[3:7])
zoom = int(sys.argv[7]) if len(sys.argv) > 7 else 2
step = int(sys.argv[8]) if len(sys.argv) > 8 else 50
spec = {}
with open(os.path.join(ROOT, "tools", "portrait", gid + ".json"), encoding="utf-8") as f:
    spec = json.load(f)
COLORS = [(255, 60, 60), (80, 200, 255), (255, 230, 40), (255, 80, 255), (120, 255, 120), (255, 150, 40), (200, 160, 255)]
im = Image.open(os.path.join(ROOT, "assets", "portraits", "src", gid + ".jpg")).convert("RGBA")
crop = im.crop((x, y, x + w, y + h))
big = crop.resize((w * zoom, h * zoom), Image.BILINEAR)
d = ImageDraw.Draw(big)
font = ImageFont.load_default(size=14)
fine = max(1, step // 5)
for gx in range((x // fine + 1) * fine, x + w, fine):
    px = (gx - x) * zoom
    d.line([(px, 0), (px, big.height)], fill=(255, 90, 90, 200) if gx % step == 0 else (255, 190, 190, 70), width=1)
    if gx % step == 0:
        d.text((px + 2, 2), str(gx), fill=(255, 255, 0, 255), font=font)
for gy in range((y // fine + 1) * fine, y + h, fine):
    py = (gy - y) * zoom
    d.line([(0, py), (big.width, py)], fill=(255, 90, 90, 200) if gy % step == 0 else (255, 190, 190, 70), width=1)
    if gy % step == 0:
        d.text((2, py + 2), str(gy), fill=(255, 255, 0, 255), font=font)
for i, part in enumerate(spec.get("parts", [])):
    col = COLORS[i % len(COLORS)] + (255,)
    for poly in part.get("polys", []):
        pts = [((px - x) * zoom, (py - y) * zoom) for px, py in poly]
        d.line(pts + pts[:1], fill=col, width=2)
    cap = part.get("cap")
    if cap:
        cx, cy, r = cap["center"][0], cap["center"][1], cap["r"]
        d.ellipse([(cx - r - x) * zoom, (cy - r - y) * zoom, (cx + r - x) * zoom, (cy + r - y) * zoom], outline=col, width=2)
for name, (px, py) in spec.get("points", {}).items():
    sx, sy = (px - x) * zoom, (py - y) * zoom
    d.line([(sx - 10, sy), (sx + 10, sy)], fill=(0, 255, 255, 255), width=2)
    d.line([(sx, sy - 10), (sx, sy + 10)], fill=(0, 255, 255, 255), width=2)
    d.text((sx + 8, sy + 4), name, fill=(0, 255, 255, 255), font=font)
big.save(dst)
print("已保存", dst, big.size)
