"""把 AI 概念图加工成游戏标题背景（assets/title/title_bg.png）和木牌小图（title_btn.png）。

用法（在工程根目录跑；-P 不能换成 -I，理由见 tools/portrait/说明.txt）：
  python -P tools/title/prep_title_bg.py <概念图.png> <背景输出.png> <木牌输出.png>

五步加工，前四步都是为了让背景贴合游戏的整体风格：
  1. 裁掉底部一条 —— 生成图自带的假 UI 条（小图标、进度条、盾牌）和
     "豆包AI生成"水印都在这里，和我们的游戏无关；
  2. 居中裁成 16:9 —— 和游戏画面 1280×720 同比例，铺满不变形不露边；
  3. 缩到 640×360 —— 游戏分辨率的一半。引擎里按最近邻放大两倍显示，
     颗粒大小和游戏里的像素小人一个数量级，整体才像"一张皮"；
  4. 颜色量化 —— 把照片式的渐变吸附到 96 色调色板（不做抖动，要平涂的
     色块感），贴图像素游戏的着色方式；
  5. 顺手把背景里「开始游戏」的木牌单独裁一张小图 —— 游戏里悬停放大的是
     这一张：它和背景同源、同坐标，叠回原位一像素不差，放大时正好把背景里
     那块盖住，不会露出第二块边。坐标要和 main.gd _build_title 里的
     plaque_img 保持一致（两边都有注释提醒）。
"""
import sys
from PIL import Image

CROP_BOTTOM = 100        # 裁掉的底部像素数：假 UI 条 + 水印都在这一条里
OUT_SIZE = (640, 360)    # 输出尺寸 = 游戏画面（1280×720）的一半
COLORS = 96              # 量化后的调色板大小：再少天空会出彩带，再多像素感变弱
PLAQUE = (237, 241, 173, 58)   # 木牌（含金框和四角饰件）在 640×360 成图里的格子（左，上，宽，高）。
                               # 必须把整个金框都包进来：游戏里悬停放大的是这一张，框不全就会出现
                               # "只有脸放大、金框不动"的错位感。改了这里要同步 main.gd 的 plaque_img


def main() -> None:
    src, dst, plaque_dst = sys.argv[1], sys.argv[2], sys.argv[3]
    img = Image.open(src).convert("RGB")
    w, h = img.size

    # 1) 裁掉底部（假 UI 条和水印）
    img = img.crop((0, 0, w, h - CROP_BOTTOM))
    w, h = img.size

    # 2) 居中裁成 16:9：哪边富余就裁哪边，两边均匀裁
    target = 16 / 9
    if w / h > target:                          # 太宽：裁左右
        new_w = round(h * target)
        x0 = (w - new_w) // 2
        img = img.crop((x0, 0, x0 + new_w, h))
    else:                                       # 太高：裁上下
        new_h = round(w / target)
        y0 = (h - new_h) // 2
        img = img.crop((0, y0, w, y0 + new_h))

    # 3) 高质量缩到一半分辨率（锯齿感交给引擎的最近邻放大来补）
    img = img.resize(OUT_SIZE, Image.LANCZOS)

    # 4) 量化到有限调色板；关掉抖动，要平涂色块而不是噪点
    img = img.quantize(colors=COLORS, dither=Image.Dither.NONE).convert("RGB")
    img.save(dst, optimize=True)

    # 5) 单独裁出木牌小图（悬停放大用的那张，见文件头第 5 步说明）。
    #    PLAQUE 存的是（左，上，宽，高），PIL 的 crop 要（左，上，右，下），换算一下
    l, t, w, h = PLAQUE
    plaque = img.crop((l, t, l + w, t + h))
    plaque.save(plaque_dst, optimize=True)
    print("已生成 %s（%dx%d）" % (dst, img.size[0], img.size[1]))
    print("已生成 %s（%dx%d）" % (plaque_dst, plaque.size[0], plaque.size[1]))


if __name__ == "__main__":
    main()
