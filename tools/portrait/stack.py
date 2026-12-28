"""把 tests/screenshot_battle_actor.gd 连拍的照片（战场中排 + 展示区）挑几张，上下摞成一张图。

用法：python -P tools/portrait/stack.py <照片目录> <输出.png> <放大倍数> <照片名> [<照片名> ……]

每张照片是 1000×320：上面 1000×198 是战场中排那一条（我方在左、敌方在右，两边的关羽都在这一排），
下面 500×116 是展示区缩一半。想看细节可以只裁上半条：
    python -P tools/portrait/stack.py <照片目录> <输出.png> <倍数> --cells <x0> <x1> <照片名> ……
"""
import os
import sys

from PIL import Image


def main():
    src, out, zoom = sys.argv[1], sys.argv[2], float(sys.argv[3])
    rest = sys.argv[4:]
    box = (0, 0, 1000, 320)
    if rest and rest[0] == "--cells":
        x0, x1 = int(rest[1]), int(rest[2])
        box = (x0, 0, x1, 198)
        rest = rest[3:]
    ims = []
    for n in rest:
        im = Image.open(os.path.join(src, n)).convert("RGB").crop(box)
        if zoom != 1.0:
            im = im.resize((int(im.width * zoom), int(im.height * zoom)), Image.LANCZOS)
        ims.append(im)
    w = max(im.width for im in ims)
    h = sum(im.height for im in ims) + 4 * (len(ims) - 1)
    canvas = Image.new("RGB", (w, h), (60, 60, 70))
    y = 0
    for im in ims:
        canvas.paste(im, (0, y))
        y += im.height + 4
    os.makedirs(os.path.dirname(out), exist_ok=True)
    canvas.save(out)
    print(out, canvas.size)


if __name__ == "__main__":
    main()
