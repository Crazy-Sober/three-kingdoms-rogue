"""从连拍的照片里挑几张，裁同一块区域，拼成一张图（看细节用）。

用法：python -P tools/portrait/pick.py <输出.png> <每行几张> <放大倍数> <x0> <y0> <x1> <y1> <照片名> [<照片名> ……]

照片名是 tests/screenshot_actor.gd 存在 frames/ 里的文件名（相对 .shots/rig/frames）。
"""
import os
import sys

from PIL import Image

FRAMES = os.path.join(".shots", "rig", "frames")


def main():
    out, cols, zoom = sys.argv[1], int(sys.argv[2]), float(sys.argv[3])
    box = tuple(int(x) for x in sys.argv[4:8])
    names = sys.argv[8:]
    ims = []
    for n in names:
        im = Image.open(os.path.join(FRAMES, n)).convert("RGB").crop(box)
        if zoom != 1.0:
            im = im.resize((int(im.width * zoom), int(im.height * zoom)), Image.LANCZOS)
        ims.append(im)
    w, h = ims[0].size
    rows = (len(ims) + cols - 1) // cols
    canvas = Image.new("RGB", (cols * w + (cols - 1) * 4, rows * h + (rows - 1) * 4), (60, 60, 70))
    for i, im in enumerate(ims):
        canvas.paste(im, ((i % cols) * (w + 4), (i // cols) * (h + 4)))
    os.makedirs(os.path.dirname(out), exist_ok=True)
    canvas.save(out)
    print(out, canvas.size)


if __name__ == "__main__":
    main()
