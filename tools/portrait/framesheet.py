"""把 tests/screenshot_actor.gd 连拍的照片拼成连环画，方便一张张看动作。

用法：python -P tools/portrait/framesheet.py <照片目录> <输出目录> [每行几张] [几张一行……]

每段动作出两张图：<段名>_big.png（放大版）和 <段名>_small.png（战场格子里的尺寸）。
每张小图左上角写着拍到它是第几秒。
"""
import os
import sys

from PIL import Image, ImageDraw

BIG = (0, 0, 410, 310)        # 放大版在照片里的位置
SMALL = (430, 6, 594, 180)    # 格子尺寸的小人在照片里的位置
PICK = 10                     # 每段最多挑几张（时间上匀开）


def sheet(frames, box, out, cols, zoom, label_h=14):
    pics = []
    for name, index, t in frames:
        im = Image.open(name).convert("RGB").crop(box)
        if zoom != 1.0:
            im = im.resize((int(im.width * zoom), int(im.height * zoom)), Image.LANCZOS)
        ImageDraw.Draw(im).rectangle((0, 0, 44, label_h - 1), fill=(20, 18, 26))
        ImageDraw.Draw(im).text((3, 1), "%.2fs" % t, fill=(230, 182, 80))
        pics.append(im)
    if not pics:
        return None
    rows = (len(pics) + cols - 1) // cols
    w, h = pics[0].size
    canvas = Image.new("RGB", (cols * w + (cols - 1) * 4, rows * h + (rows - 1) * 4), (60, 60, 70))
    for i, im in enumerate(pics):
        canvas.paste(im, ((i % cols) * (w + 4), (i // cols) * (h + 4)))
    canvas.save(out)
    return out


def main():
    src, out = sys.argv[1], sys.argv[2]
    cols_list = [int(x) for x in sys.argv[3:]] or [10, 10]
    os.makedirs(out, exist_ok=True)
    groups = {}
    for fn in sorted(os.listdir(src)):
        if not fn.endswith(".png") or fn.startswith("_"):
            continue
        seq = fn[:-4].rsplit("_", 1)[0]
        groups.setdefault(seq, []).append(os.path.join(src, fn))
    for seq in sorted(groups):
        files = groups[seq]
        pick = [files[i] for i in sorted({round(i * (len(files) - 1) / (PICK - 1)) for i in range(min(PICK, len(files)))})] \
            if len(files) > PICK else files
        times = {}
        for line in open(os.path.join(src, "_manifest.txt"), encoding="utf-8"):
            parts = line.split()
            if len(parts) == 3 and parts[0] == seq:
                times[int(parts[1])] = float(parts[2])
        frames = [(p, int(os.path.basename(p)[:-4].rsplit("_", 1)[1]), times.get(i, -1.0))
                  for p in pick for i in [int(os.path.basename(p)[:-4].rsplit("_", 1)[1])]]
        for k, (box, zoom) in enumerate(((BIG, 0.75), (SMALL, 1.5))):
            path = os.path.join(out, "%s_%s.png" % (seq, "big" if k == 0 else "small"))
            cols = cols_list[k] if k < len(cols_list) else cols_list[-1]
            sheet(frames, box, path, cols, zoom)
            print(path)


if __name__ == "__main__":
    main()
