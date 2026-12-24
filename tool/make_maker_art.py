"""把小人的素材图切成一件件,算好戴在哪,写进 assets/maker/art/ 和 assets/maker/art.tsv。

用法:python tool/make_maker_art.py <素材文件夹>   (清单和画法见 design/character-studio/brief/)

- 大图 `hat_01-06.png`:1536×1024 的整数倍,横 3 竖 2,从左到右、从上到下,编号照词库里
  同一项的先后(「不戴」这类不算)。单张 `hat_03.png` 优先于大图里的那一件。
- 位置用「格」:小人正中是 x=0,头发顶 y=8,眼睛 y=27,手臂 y=39–46,腰 y=50,脚底 y=71。
- art.tsv 每行:文件 哪一项 中文 英文 层 x y 宽 高 主色 记号
  层:数字小的在后面。主色:整件都是固定颜色时,用户选了颜色就换掉这个颜色。
  记号:`split` 前襟从中间分开,`cap=<y>` 帽子,这条线以上的头发不画。
"""

import sys
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets/maker/art"
SLEEVE = 38.4  # 袖子上沿

# 不用素材的词(程序自己画)
SKIP = {
    ("hair.tie", "披散"), ("eyes.pupil", "渐变瞳"), ("eyes.pupil", "异色瞳"),
    ("eyes.pupil", "无高光"), ("legs.kind", "光腿"), ("shoes.kind", "赤脚"),
}
# 分前后两片的:后片的编号 → 它属于哪一件
BEHIND = [("hat.kind", "兜帽"), ("hat.kind", "头纱"), ("hat.kind", "修女头巾"),
          ("outer.kind", "长斗篷"), ("outer.kind", "燕尾服")]

# 主要颜色数出来不对的:换颜色时该换的是这个(空的是只染灰色部分)
MAIN = {"waist_12": "#3FA37C", "neck_14": "#E0B84C", "neck_15": "#E0B84C", "hold_08": "#E0B84C",
        "hold_09": "", "hold_12": "", "hold_18": "", "hold_27": "", "eyes_shape_07": "", "eyes_shape_08": ""}

FACE = dict(frame=16.56, at=(0, 27.1))

# 每一类:素材名 → (哪一项, 默认摆法, {编号: 单独的摆法})
# 摆法:w/h 宽高(只给一个就等比),sx/sy 每格多少像素,cx 中心,t 上沿 / b 下沿 / m 中间,
#   frame 按整格对位(脸上的),pair 左右两半分开摆(out 外沿、mid 中心、inn 内沿),sleeve 袖子对齐手臂。
PLACE = {
    "hat": ("hat.kind", dict(layer=90, b=15), {
        1: dict(w=42, h=24.5, b=17, cap=13.5), 2: dict(w=37, b=16, cap=13, cx=1), 3: dict(w=33.5, h=25, b=18.5, cap=15),
        4: dict(w=34, h=25, b=19, cap=15), 5: dict(w=39, b=17, cap=14), 6: dict(w=35, h=26, b=19, cap=15),
        7: dict(w=38, h=25, b=16, cap=13), 8: dict(w=14, cx=9, b=11), 9: dict(w=38, b=17, cap=13),
        10: dict(w=33, b=14.5, cap=11), 11: dict(w=32.5, b=15.5, cap=12), 12: dict(w=48, b=18.5, cap=9.5),
        13: dict(w=43, b=15.5, cap=12.5), 14: dict(w=43, h=27.5, b=16.5, cap=13), 15: dict(w=39, t=2.5, cap=5),
        16: dict(w=41, b=17, cap=12.5), 17: dict(w=47, t=-6, cap=11), 18: dict(w=20, b=12.5),
        19: dict(w=33, h=23, b=15, cap=11.5), 20: dict(w=17, cx=9.5, m=9.5), 21: dict(w=32, t=6.6, h=17),
        22: dict(w=17, cx=14.5, t=9), 23: dict(w=32, t=3.5), 24: dict(w=20, cx=11, m=8),
        25: dict(w=14, cx=10.5, m=12), 26: dict(w=34, t=3.5), 27: dict(w=24, b=12), 28: dict(w=23, b=13.5),
        29: dict(w=41, t=3, cap=6), 30: dict(w=40, t=2.5, cap=5), 31: dict(w=36, t=4.6), 32: dict(w=26, t=-7),
        33: dict(w=6, cx=10, m=16), 34: dict(w=13, cx=12.5, b=14), 35: dict(w=29, t=13.6),
        36: dict(w=16, cx=11.5, m=9), 37: dict(w=36, t=2, cap=6), 38: dict(w=35, h=15, cx=1.4, b=18.5, cap=9),
    }),
    "hair_bangs": ("hair.bangs", dict(layer=84, w=30.6, sy=13.4, t=7.4), {
        2: dict(sy=12.8), 10: dict(w=31), 11: dict(sy=11.8), 12: dict(sy=10.6), 13: dict(sy=14),
        14: dict(sy=12), 19: dict(w=33.5), 20: dict(sy=13),
    }),
    "hair_side": ("hair.side", dict(layer=82, pair=1, sx=17, sy=10.8, t=13, inn=10.4), {
        3: dict(sx=16, inn=10.6), 4: dict(inn=8.4), 6: dict(sx=18, inn=10.4), 7: dict(sx=17, sy=10),
        8: dict(sx=14, sy=9.2, inn=11.6), 9: dict(inn=10.4), 10: dict(sx=14, sy=10), 12: dict(sx=17, inn=10.2),
    }),
    "hair_back": ("hair.back", dict(layer=24, sx=10.5, sy=10.5, t=7.2), {i: dict(sy=8.2) for i in (4, 5, 6, 8, 9)}),
    "hair_tie": ("hair.tie", dict(layer=22), {
        1: dict(w=54, t=5), 2: dict(w=47, t=29), 3: dict(h=35, cx=20, t=15, layer=70),
        4: dict(h=38, cx=11, t=1), 5: dict(h=27, cx=15, t=33, layer=70), 6: dict(w=11, t=-5, layer=86),
        7: dict(h=26, cx=12.5, t=34, layer=70), 8: dict(w=29, t=34, layer=70), 9: dict(w=33, t=4.6, layer=86),
        10: dict(h=27, cx=12.5, t=34, layer=70), 11: dict(w=35, t=-1.5), 12: dict(w=32, t=-5.5),
        13: dict(w=18, t=-6.5),
    }),
    "hair_ahoge": ("hair.ahoge", dict(layer=85, b=9), {
        1: dict(h=8), 2: dict(h=10.5), 3: dict(h=10.5), 4: dict(h=9.5), 5: dict(w=19, h=11),
        6: dict(w=25, h=11, b=11), 7: dict(w=22, h=11, b=10.5),
    }),
    "eyes_shape": ("eyes.shape", dict(layer=62, **FACE), {}),
    "eyes_pupil": ("eyes.pupil", dict(layer=63, **FACE), {}),
    "face_look": ("face.look", dict(layer=64, **FACE), {
        # 皱眉、认真、挑眉的眉毛画在刘海上面;害羞的红晕在眼睛后面
        5: dict(layer=86), 6: dict(layer=61), 8: dict(layer=86), 9: dict(layer=86),
    }),
    "face_mark": ("face.mark", dict(layer=65), {
        1: dict(w=1.5, cx=8.2, m=33.6), 2: dict(w=1.5, cx=3.6, m=35), 3: dict(w=15, m=31.4),
        4: dict(w=4, cx=9.2, m=32.4), 5: dict(h=13, cx=-6.2, m=26.6, layer=66), 6: dict(w=5.4, cx=8.6, m=33),
        7: dict(w=18, m=31.8), 8: dict(w=4, m=18.6, layer=87), 9: dict(w=19.5, m=22.6), 10: dict(w=1.7, cx=1.7, m=33.4, layer=66),
    }),
    "face_glasses": ("face.glasses", dict(layer=68, sx=16.7, m=27.1), {
        3: dict(sx=16.7, m=26), 5: dict(w=9.6, cx=6.4, t=22.4), 7: dict(w=28), 8: dict(sx=16.6, m=27.4),
        9: dict(w=29, m=33), 10: dict(w=12.5, cx=-6.8, m=28),
    }),
    "face_ear": ("face.ear", dict(layer=88, pair=1, sx=15, sy=15, mid=14.4, t=33), {
        1: dict(sx=16, sy=16), 6: dict(sx=16, sy=16), 7: dict(pair=0, h=13, cx=-14.4), 8: dict(pair=0, h=7, cx=-14.4, t=27),
        9: dict(sx=13, sy=13, mid=17, t=23.5, layer=83), 10: dict(sx=16, sy=16, mid=9.2, t=-1.5, layer=26),
        11: dict(sx=16, sy=16, mid=9.4, t=-3, layer=26), 12: dict(sx=15.5, sy=15.5, mid=7, t=-8, layer=26),
        13: dict(sx=17, sy=17, mid=15, t=10, layer=87), 14: dict(sx=18, sy=18, mid=9.5, t=-5, layer=26),
        15: dict(sx=18, sy=18, mid=9.8, t=-1.5, layer=26),
    }),
    "neck": ("neck.kind", dict(layer=56), {
        1: dict(h=18.5, t=36.4), 2: dict(w=11, t=38), 3: dict(w=13, t=37.4), 4: dict(w=11, t=36.8),
        5: dict(w=17.5, t=35.6), 6: dict(w=19, t=35.4, h=20), 7: dict(w=22, cx=2, t=35.4), 8: dict(w=14, t=37),
        9: dict(w=12.5, t=36.6), 10: dict(w=12.5, t=36.6), 11: dict(w=14.5, t=36.6), 12: dict(w=12.5, t=36.6),
        13: dict(w=6, t=38.6), 14: dict(h=8, t=38.4), 15: dict(w=12, cx=3.5, t=39), 16: dict(w=9.5, cx=5.6, t=41.5),
        17: dict(w=13, cx=5, t=37.6), 18: dict(w=5.4, cx=5.6, t=41.5), 19: dict(h=14.5, cx=1, t=36.6),
        20: dict(w=14, t=36.8), 21: dict(w=21, t=29.5, layer=58), 22: dict(w=7.6, cx=5.4, t=42.5),
        23: dict(w=7, cx=5.6, t=40.6), 24: dict(w=13.5, t=37),
    }),
    "outer": ("outer.kind", dict(layer=52, sleeve=1, sx=8.6, sy=9.8), {
        5: dict(sy=9.2), 19: dict(sleeve=0, w=40, t=36.6), 20: dict(sleeve=0, w=36, t=32.4, b=69.5),
        21: dict(sleeve=0, w=42, t=35.6), 22: dict(sleeve=0, w=50, t=35.6, b=69), 24: dict(sy=10), 26: dict(sy=9.8),
        28: dict(sleeve=0, w=42, t=36.4), 30: dict(sleeve=0, w=24, h=19, t=36.6),
        31: dict(sleeve=0, w=22, h=18, t=37), 32: dict(sleeve=0, w=54, h=23, t=36.6),
    }),
    "inner": ("inner.kind", dict(layer=30, sleeve=1, sx=8.6, sy=9.8), {
        **{i: dict(layer=42) for i in range(15, 23)}, 15: dict(layer=42, sy=10.4),
        18: dict(layer=42, sleeve=0, w=32, t=39.4, b=70),
    }),
    "gloves": ("gloves.kind", dict(layer=46, pair=1, sx=11.6, sy=11.6, out=31, m=42.8), {
        3: dict(out=28.6), 7: dict(layer=54, sx=11.4), 8: dict(layer=54, sx=11.4),
        9: dict(layer=54, out=23.6), 11: dict(pair=0, w=6.4, cx=-21.6, layer=54),
        12: dict(out=23.6, layer=54, sy=10.5), 13: dict(pair=0, h=10, cx=-21.6, m=44, layer=54),
        14: dict(out=30, sx=14, sy=14, layer=54), 15: dict(pair=0, w=4.6, h=8.6, cx=-14, layer=54),
        16: dict(out=15.4, sx=9, sy=9, layer=54), 17: dict(pair=0, w=23.5, cx=19.6, layer=54),
    }),
    "hold": ("hold.kind", dict(layer=95, cx=26.5), {
        1: dict(w=12, t=42), 2: dict(h=31, t=39, cx=27), 3: dict(w=25, b=47, cx=26), 4: dict(w=17, t=43, cx=26),
        5: dict(h=20, b=51), 6: dict(h=13, m=42.5), 7: dict(h=17, t=43), 8: dict(w=11, t=43), 9: dict(h=13, m=41),
        10: dict(w=14, m=43), 11: dict(w=18, b=47), 12: dict(w=17, m=43), 13: dict(h=23, m=40, cx=27),
        14: dict(h=27, m=44, cx=25), 15: dict(h=16, b=49), 16: dict(h=17, b=50), 17: dict(h=17, b=50),
        18: dict(w=16, m=40.5), 19: dict(w=15, b=47), 20: dict(h=36, b=49.5), 21: dict(h=36, b=49), 22: dict(h=36, b=52),
        23: dict(h=17, b=48), 24: dict(h=56, b=70, cx=27), 25: dict(h=54, b=70, w=26, cx=18.5), 26: dict(h=50, b=69, cx=27),
        27: dict(w=17, b=43, cx=26), 28: dict(h=38, m=42.8, cx=25.5), 29: dict(w=20, m=41, cx=26), 30: dict(w=15, t=37, cx=29),
        31: dict(w=16, t=36.5, cx=28.5), 32: dict(h=36, m=42), 33: dict(w=17, m=45, cx=25.5), 34: dict(h=20, m=42),
        35: dict(h=18, b=47), 36: dict(h=26, b=51), 37: dict(h=24, t=41),
    }),
    "back": ("back.kind", dict(layer=10), {
        1: dict(w=35, t=37), 2: dict(w=33, t=38), 3: dict(w=25, t=37.6, cx=1.5, layer=55), 4: dict(h=52, t=18),
        5: dict(h=54, t=15), 6: dict(h=36, t=20, cx=18.5), 7: dict(w=64, t=12), 8: dict(w=64, t=14),
        9: dict(w=62, t=11), 10: dict(w=64, t=14), 11: dict(w=44, t=38), 12: dict(h=27, cx=17, b=68),
        13: dict(h=30, cx=19.5, b=69), 14: dict(w=66, b=64), 15: dict(h=28, cx=18.5, b=69), 16: dict(w=62, b=57, cx=2),
        17: dict(w=66, t=11),
    }),
    "waist": ("waist.kind", dict(layer=48, sx=16, t=48.4), {
        2: dict(h=8, t=46), 3: dict(h=10.5, t=44.5), 6: dict(sx=16.6), 9: dict(cx=2),
    }),
    "bottom": ("bottom.kind", dict(layer=44, sx=13.4, sy=18.4, t=48.4), {
        **{i: dict(layer=34) for i in range(12, 22)}, 11: dict(t=47), 10: dict(t=45.5), 17: dict(t=43.4),
        5: dict(sx=14), 21: dict(layer=34, t=50),
    }),
    "legs": ("legs.kind", dict(layer=28, sx=16.4, sy=21.5, b=69), {
        1: dict(sy=16, b=67), 2: dict(sy=19, b=68), 3: dict(sy=19, b=68), 9: dict(sy=16, b=67),
        11: dict(cx=3.9, sy=19), 12: dict(b=62, layer=36), 13: dict(b=66.5, sy=20, layer=36),
    }),
    "shoes": ("shoes.kind", dict(layer=40, sx=17, sy=19, b=71.8), {
        5: dict(h=15), 7: dict(h=15), 10: dict(h=11), 18: dict(h=10.5), 19: dict(h=12.5), 21: dict(h=15), 22: dict(h=12.5),
    }),
    "behind": (None, dict(layer=12), {
        1: dict(w=40, t=5, b=41), 2: dict(w=42, t=5, b=52), 3: dict(w=41, t=5, b=46), 4: dict(w=46, t=37, b=71),
        5: dict(w=25, t=48, b=69),
    }),
}


def words():
    out = {}
    for line in (ROOT / "assets/maker/words.tsv").read_text("utf-8").splitlines():
        r = line.split("\t")
        if line and line[0] != "#" and len(r) > 3 and r[3] != "-" and (r[0], r[2]) not in SKIP:
            out.setdefault(r[0], []).append((r[2], r[3]))
    return out


def cells(src, name, count):
    """一类的每一件:裁成格子那么大的图。"""
    got = {}
    for f in sorted(src.glob(f"{name}_[0-9][0-9]-[0-9][0-9].png")):
        first = int(f.stem[-5:-3])
        im = Image.open(f).convert("RGBA")
        cw, ch = im.width // 3, im.height // 2
        for i in range(int(f.stem[-2:]) - first + 1):
            x, y = i % 3 * cw, i // 3 * ch
            got[first + i] = im.crop((x, y, x + cw, y + ch))
    for f in src.glob(f"{name}_[0-9][0-9].png"):
        got[int(f.stem[-2:])] = Image.open(f).convert("RGBA")
    missing = [i for i in range(1, count + 1) if i not in got or not got[i].getbbox()]
    if missing:
        sys.exit(f"{name} 缺第 {missing} 件")
    return got


def solid(im):
    """不看几乎透明的边。"""
    return im.getchannel("A").point(lambda a: 255 if a > 24 else 0)


def main_color(im):
    """灰色(会染色的)只占三分之一时,这件的主要颜色;否则空着。"""
    gray, rest = 0, Counter()
    for r, g, b, a in im.resize((max(1, im.width // 3), max(1, im.height // 3)), Image.NEAREST).getdata():
        if a < 200:
            continue
        if max(r, g, b) - min(r, g, b) <= 0.06 * max(r, g, b, 1):
            gray += 1
        else:
            rest[(r, g, b)] += 1
    total = gray + sum(rest.values())
    if not rest or gray >= total * 0.345:
        return ""
    return "#%02X%02X%02X" % rest.most_common(1)[0][0]


def fit(im, cell, o):
    """照摆法算出(图, x, y, 宽, 高)。"""
    box = solid(cell).getbbox()
    if "frame" in o:
        s, (cx, cy) = o["frame"], o["at"]
        x0, y0, x1, y1 = box
        return im, cx + (x0 - cell.width / 2) / s, cy + (y0 - cell.height / 2) / s, (x1 - x0) / s, (y1 - y0) / s
    if o.get("pair"):
        half = cell.width // 2 - box[0]
        left, right = (im.crop((0, 0, half, im.height)), im.crop((half, 0, im.width, im.height)))
        lb, rb = solid(left).getbbox(), solid(right).getbbox()
        left, right = left.crop((lb[0], 0, lb[2], im.height)), right.crop((rb[0], 0, rb[2], im.height))
        s = o["sx"]

        def edge(w):  # 外沿离正中多远(像素)
            if "inn" in o:
                return o["inn"] * s + w
            return o["mid"] * s + w / 2 if "mid" in o else o["out"] * s

        e = max(edge(left.width), edge(right.width))
        new = Image.new("RGBA", (round(2 * e), im.height), (0, 0, 0, 0))
        new.paste(left, (round(e - edge(left.width)), 0))
        new.paste(right, (round(e + edge(right.width)) - right.width, 0))
        im = new
        o = {**o, "w": im.width / s, "h": im.height / o["sy"]}
    k = o.get("sx") or (im.width / o["w"] if "w" in o else im.height / o["h"])
    w = o.get("w", im.width / k)
    h = o.get("h") or im.height / (o.get("sy") or im.width / w)
    if "t" in o and "b" in o and "sleeve" not in o or o.get("sleeve") == 0 and "b" in o and "t" in o:
        h = o["b"] - o["t"]
    if o.get("sleeve"):
        a = solid(im).crop((round(im.width * 0.03), 0, round(im.width * 0.08), im.height)).getbbox()
        y = SLEEVE - a[1] / o["sy"]
        h = min(h, 70 - y)
    elif "t" in o:
        y = o["t"]
    elif "b" in o:
        y = o["b"] - h
    else:
        y = o["m"] - h / 2
    return im, o.get("cx", 0) - w / 2, y, w, h


def main():
    src = Path(sys.argv[1])
    lib = words()
    OUT.mkdir(parents=True, exist_ok=True)
    for f in OUT.glob("*.webp"):
        f.unlink()
    rows, todo = [], []
    for name, (dim, base, own) in PLACE.items():
        items = lib[dim] if dim else [(zh, dict(lib[d])[zh]) for d, zh in BEHIND]
        got = cells(src, name, len(items))
        for i, (zh, en) in enumerate(items, 1):
            o = {**base, **own.get(i, {})}
            # 单独写了 t / b / m 的,不再用默认的那个
            mine = own.get(i, {})
            if any(k in mine for k in "tbm"):
                for k in "tbm":
                    if k in base and k not in mine:
                        o.pop(k)
            if "w" in mine or "h" in mine:
                for k in ("sx", "sy") if "w" in mine and "h" in mine else ("sx",):
                    if k not in mine and not o.get("pair"):
                        o.pop(k, None)
                if "h" in mine and "w" not in mine and "sx" in base:
                    o["sx"] = base["sx"]
            cell = got[i]
            im = cell.crop(solid(cell).getbbox())
            im, x, y, w, h = fit(im, cell, o)
            if name == "hold":  # 别伸到旁边的名牌上
                x = min(x, 36 - w)
            flags = []
            mid = im.width // 2
            if name == "outer" and not solid(im).crop((mid - 1, 0, mid + 2, im.height)).getbbox():
                flags.append("split")
            if "cap" in o:
                flags.append(f"cap={o['cap']}")
            file = f"{name}_{i:02d}"
            todo.append((im, OUT / f"{file}.webp"))
            rows.append([file, dim or BEHIND[i - 1][0], zh, en, o["layer"], *(f"{v:.2f}" for v in (x, y, w, h)),
                         MAIN.get(file, main_color(im)), " ".join(flags)])
    with ThreadPoolExecutor() as pool:
        list(pool.map(lambda t: t[0].save(t[1], lossless=True, quality=50, method=4), todo))
    head = "# 小人的素材:由 tool/make_maker_art.py 生成,别手改。文件 哪一项 中文 英文 层 x y 宽 高 主色 记号"
    (ROOT / "assets/maker/art.tsv").write_text(
        "\n".join([head, *("\t".join(map(str, r)) for r in rows)]) + "\n", "utf-8", newline="\n")
    size = sum(f.stat().st_size for f in OUT.glob("*.webp"))
    print(f"{len(rows)} 件,{size / 1024:.0f} KB")


if __name__ == "__main__":
    main()
