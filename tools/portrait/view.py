"""调试用：把一张图的某个区域裁出来放大，并画上带坐标刻度的网格，方便人眼读坐标。
运行：python -P tools/portrait/view.py <图> <输出> <x> <y> <w> <h> [放大倍数=2] [网格间距=50]
坐标刻度是原图像素；另有间距 1/5 的暗色细网格。"""
import sys
from PIL import Image, ImageDraw, ImageFont

src, dst = sys.argv[1], sys.argv[2]
x, y, w, h = (int(v) for v in sys.argv[3:7])
zoom = int(sys.argv[7]) if len(sys.argv) > 7 else 2
step = int(sys.argv[8]) if len(sys.argv) > 8 else 50
im = Image.open(src).convert("RGBA")
crop = im.crop((x, y, x + w, y + h))
bg = Image.new("RGBA", crop.size, (58, 87, 79, 255))      # 深绿底：透明处看得出来
bg.alpha_composite(crop)
big = bg.resize((w * zoom, h * zoom), Image.NEAREST)
d = ImageDraw.Draw(big)
font = ImageFont.load_default(size=15)
fine = max(1, step // 5)
gx = (x // fine + 1) * fine
while gx < x + w:
    px = (gx - x) * zoom
    major = gx % step == 0
    d.line([(px, 0), (px, big.height)], fill=(255, 70, 70, 255) if major else (255, 170, 170, 110), width=1)
    if major:
        d.text((px + 2, 2), str(gx), fill=(255, 255, 0, 255), font=font)
    gx += fine
gy = (y // fine + 1) * fine
while gy < y + h:
    py = (gy - y) * zoom
    major = gy % step == 0
    d.line([(0, py), (big.width, py)], fill=(255, 70, 70, 255) if major else (255, 170, 170, 110), width=1)
    if major:
        d.text((2, py + 2), str(gy), fill=(255, 255, 0, 255), font=font)
    gy += fine
big.save(dst)
print("已保存", dst, big.size)
