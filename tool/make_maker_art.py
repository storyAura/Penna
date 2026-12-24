"""把小人的素材图切成一件件,算好戴在哪,写进 assets/maker/art/ 和 assets/maker/art.tsv。

用法:python tool/make_maker_art.py <素材文件夹>   (清单和画法见 design/character-studio/brief/)

- 大图 `hat_01-06.png`:1536×1024 的整数倍,横 3 竖 2,从左到右、从上到下,编号照词库里
  同一项的先后(「不戴」这类不算)。单张 `hat_03.png` 优先于大图里的那一件。
- 「素材」里没有的,用旁边「占位」文件夹里同名的那张(程序画的样子);真图放进来就用真图。
- 位置用「格」:小人正中是 x=0,头发顶 y=8,眼睛 y=27,手臂 y=39–46,腰 y=50,脚底 y=71。
- 每张原图的比例都不一样,所以先在图上量出袖口、腰、开口、左右脚,再拉到同一组尺寸上(下面的常量):
  袖子一样粗、裤腰一样宽、鞋对着腿,怎么搭都接得上。
- 「画面」那一格的小图、姿势的关节在「素材」旁边的「第四批交付」里,写成 assets/maker/scene/ 和 poses.json。
- art.tsv 每行:文件 哪一项 中文 英文 层 x y 宽 高 主色 记号
  层:数字小的在后面。主色:整件都是固定颜色时,用户选了颜色就换掉这个颜色。
  记号:`split` 前襟从中间分开,`cap` 扣在头上的帽子(高过它的头发不画),`arms` 袖子盖得住里面那件的,`loose=<y>` 宽袖垂到哪,
  `legs` 裤腿分得开(摆姿势时一条条转),
  `pair=<x>` 左右一对,内沿离正中多远,`spot=<x>,<y>,<r>` 眼珠在哪、多大(眼型)或虎牙长在哪(表情),
  `on=mouth` 跟着嘴放、`on=lid` 跟着上眼皮放(y 从那里算起)。文件是 `-` 的词没有图,由程序画。
"""

import json
import sys
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter, ImageOps

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets/maker/art"

# 身子上的尺寸(格)。外面的总比里面的大一圈,才不会从旁边漏出来。
INNER = dict(arm=(39.0, 46.4), end=23.6, torso=9.0)
OUTER = dict(arm=(38.3, 47.1), end=24.6, torso=10.8)
WAIST = 9.2           # 裤腰、裙腰的一半
LEG = (0.5, 7.3)      # 袜子:一条腿从哪到哪
FOOT = (0.35, 8.3)    # 鞋:一只从哪到哪
HAND = (39.0, 46.6)   # 手套的上沿、下沿
HAIR = 15.3           # 鬓发根部的外沿,和刘海齐

# 不用素材的词(程序自己画)
SKIP = {
    ("hair.tie", "披散"), ("eyes.pupil", "渐变瞳"), ("eyes.pupil", "透明瞳"),
    ("eyes.pupil", "无高光"), ("legs.kind", "光腿"), ("shoes.kind", "赤脚"),
}
# 不照词库先后编号的几张:编号 → 它属于哪个词(分前后两片的后片、姿势带的道具、闭着的眼睛)
EXTRA = {
    "behind": [("hat.kind", "兜帽"), ("hat.kind", "头纱"), ("hat.kind", "修女头巾"), ("outer.kind", "长斗篷"), ("outer.kind", "燕尾服")],
    "prop": [("scene.pose", "坐在椅子上"), ("scene.pose", "靠着墙"), ("scene.pose", "拔剑"), ("scene.pose", "拔剑"),
             ("scene.pose", "举枪"), ("scene.pose", "施法")],
    "shut": [("scene.gaze", "闭眼")],
}

# 画在「内搭」那几张图里、后来归进「全身」的:图的编号 → 词
MOVED = {15: "旗袍", 16: "和服", 17: "连衣裙", 18: "礼服长裙", 19: "哥特洋装", 20: "女仆装", 21: "修女服",
         22: "护士服", 26: "连体工装", 27: "驾驶服"}

# 主要颜色数出来不对的:换颜色时该换的是这个(空的是只染灰色部分)
MAIN = {"waist_12": "#3FA37C", "neck_14": "#E0B84C", "neck_15": "#E0B84C", "hold_08": "#E0B84C",
        "hold_09": "", "hold_12": "", "hold_18": "", "hold_27": "", "eyes_shape_07": "", "face_mark_10": "", "inner_20": ""}

FACE = dict(frame=16.56, at=(0, 27.1))

# 姿势图:头比我们的小人小,一格 6.8 像素,正中(256, 256)是小人身上的哪里。
POSE = dict(frame=6.8, at=(0, 40.4))
# 手臂画在哪(左、右,照画面):0 身子前面、头后面,1 头前面,2 身子后面,3 只有手在后面(插兜)
REACH = {2: (0, 3), 5: (0, 1), 10: (0, 1), 18: (1, 1)}
# 站直时两条腿的胯、膝、脚踝
STAND = {"left_leg": [(237, 353), (231, 394), (231, 434)], "right_leg": [(276, 353), (282, 394), (282, 434)]}

# 每一类:素材名 → (哪一项, 默认摆法, {编号: 单独的摆法})
# 摆法:w/h 宽高(只给一个就等比),sx/sy 每格多少像素,cx 中心,t 上沿 / b 下沿 / m 中间,
#   frame 按整格对位(脸上的),pair 左右两半分开摆(out 外沿、mid 中心、inn 内沿),sleeve 袖子对齐手臂。
PLACE = {
    "hat": ("hat.kind", dict(layer=90), {
        1: dict(w=42, h=24.5, b=17, cap=1), 2: dict(w=40, h=22, b=17, cap=1), 3: dict(w=34, h=25, b=18.5, cap=1),
        4: dict(w=35, h=25, b=19, cap=1), 5: dict(w=43, h=23.5, b=17, cap=1), 6: dict(w=36, h=26, b=19, cap=1),
        7: dict(w=40, h=25, b=16, cap=1), 8: dict(w=14, cx=9, b=11), 9: dict(w=39, h=24.5, b=17.5, cap=1),
        10: dict(w=36, h=20, b=17, cap=1), 11: dict(w=34.5, h=23, b=16.5, cap=1), 12: dict(w=50, h=25, b=18.5, cap=1),
        13: dict(w=44, b=16, cap=1), 14: dict(w=44, h=27.5, b=16.5, cap=1),
        15: dict(hole=13.0, w=38, t=2.5, top=10.5, b=40, cap=1), 16: dict(w=42, b=17.5, cap=1), 17: dict(w=48, t=-6, h=30, cap=1),
        18: dict(w=20, b=12.5), 19: dict(w=41, h=25, b=15.5, cap=1), 20: dict(w=17, cx=9.5, m=9.5), 21: dict(w=32, t=6.6, h=17),
        22: dict(w=17, cx=14.5, t=9), 23: dict(w=32, t=3.5), 24: dict(w=20, cx=11, m=8),
        25: dict(w=14, cx=10.5, m=12), 26: dict(w=34, t=3.5), 27: dict(w=24, b=12), 28: dict(w=23, b=13.5),
        29: dict(hole=13.4, w=41, t=3, top=8.5, b=41, cap=1), 30: dict(hole=12.6, w=40, t=2, top=12.5, b=40, cap=1),
        31: dict(w=36.5, t=4.6), 32: dict(w=26, t=-7), 33: dict(w=6, cx=10, m=16), 34: dict(w=13, cx=12.5, b=14),
        35: dict(w=29, t=13.6), 36: dict(w=16, cx=11.5, m=9), 37: dict(hole=13.2, w=38, t=1, top=12.5, b=35, cap=1),
        38: dict(w=37.5, h=15.5, cx=2.1, b=18.5, cap=1),
    }),
    "hair_bangs": ("hair.bangs", dict(layer=84, w=30.6, sy=13.4, t=7.4), {
        2: dict(sy=12.8), 10: dict(w=31), 11: dict(sy=11.8), 12: dict(sy=10.6), 13: dict(sy=14),
        14: dict(sy=12), 19: dict(w=33.5), 20: dict(sy=13),
    }),
    "hair_side": ("hair.side", dict(layer=82, pair=1, sx=16, sy=10.8, t=11.4, root=HAIR), {
        3: dict(root=14.6), 4: dict(sx=14.5), 7: dict(sy=10), 8: dict(sx=12, sy=9.4), 9: dict(sx=16.5), 10: dict(sx=14.5, sy=10),
        12: dict(sx=17),
    }),
    "hair_back": ("hair.back", dict(layer=24, sx=10.5, sy=10.5, t=7.2), {i: dict(sy=8.2) for i in (4, 5, 6, 8, 9)}),
    "hair_tie": ("hair.tie", dict(layer=22), {
        1: dict(w=54, t=5), 2: dict(w=47, t=29), 3: dict(h=35, cx=20, t=15, layer=70),
        4: dict(h=38, cx=11, t=1), 5: dict(h=27, cx=15, t=33, layer=70), 6: dict(w=11, t=-5, layer=86),
        7: dict(h=26, cx=12.5, t=34, layer=70), 8: dict(w=29, t=34, layer=70), 9: dict(w=33, t=4.6, layer=86),
        10: dict(h=27, cx=12.5, t=34, layer=70), 11: dict(w=35, t=-1.5), 12: dict(w=32, t=-5.5),
        13: dict(w=18, t=-6.5),
    }),
    # 插在刘海后面,看不见根
    "hair_ahoge": ("hair.ahoge", dict(layer=80, b=10.5), {
        1: dict(h=8), 2: dict(h=10.5), 3: dict(h=10.5), 4: dict(h=9.5), 5: dict(w=19, h=11),
        6: dict(w=24, h=12.5, b=11.5), 7: dict(w=22, h=12, b=11.5),
    }),
    "eyes_shape": ("eyes.shape", dict(layer=62, **FACE), {}),
    # 眼珠里能放下的圆是 1,瞳孔占多大
    "eyes_pupil": ("eyes.pupil", dict(layer=63, inside=0.84), {1: dict(inside=1.06)}),
    "face_look": ("face.look", dict(layer=64, **FACE), {
        # 皱眉、认真、挑眉的眉毛画在刘海上面;害羞的红晕在眼睛后面
        5: dict(layer=86), 6: dict(layer=61), 8: dict(layer=86), 9: dict(layer=86),
    }),
    "face_mark": ("face.mark", dict(layer=65), {
        1: dict(w=1.5, cx=8.2, m=33.6), 2: dict(w=1.5, cx=3.6, m=35), 3: dict(w=15, m=31.4),
        4: dict(w=4, cx=9.2, m=32.4), 5: dict(h=13, cx=-6.2, m=26.6, layer=66), 6: dict(w=5.4, cx=8.6, m=33),
        7: dict(w=18, m=31.8), 8: dict(w=4, m=18.6, layer=87), 9: dict(w=19.5, b=0.5, on="lid"), 10: dict(w=1.7, h=1.75, t=0, layer=66, on="mouth"),
    }),
    "face_glasses": ("face.glasses", dict(layer=68, sx=16.7, m=27.1), {
        3: dict(sx=16.7, m=26), 5: dict(w=9.6, cx=6.4, t=22.4), 7: dict(w=28), 8: dict(sx=16.6, m=27.4),
        9: dict(w=29, m=33), 10: dict(w=13.2, h=17.8, cx=-6, t=20.3, layer=61),
    }),
    "face_ear": ("face.ear", dict(layer=88, pair=1, sx=15, sy=15, mid=14.4, t=33), {
        1: dict(sx=16, sy=16), 6: dict(sx=16, sy=16), 7: dict(pair=0, h=13, cx=-14.4), 8: dict(pair=0, h=5.5, cx=-14.6, t=26.5),
        9: dict(sx=13, sy=13, mid=17, t=23.5, layer=83), 10: dict(sx=16, sy=16, mid=9.2, t=-1.5, layer=26),
        11: dict(sx=16, sy=16, mid=9.4, t=-3, layer=26), 12: dict(sx=15.5, sy=15.5, mid=7, t=-8, layer=26),
        13: dict(sx=17, sy=17, mid=15, t=10, layer=87), 14: dict(sx=18, sy=18, mid=9.5, t=-5, layer=26),
        15: dict(sx=18, sy=18, mid=9.8, t=-1.5, layer=26),
    }),
    "neck": ("neck.kind", dict(layer=56), {
        1: dict(h=18.5, t=36.4), 2: dict(w=11, t=38), 3: dict(w=13, t=37.4), 4: dict(w=11, t=36.8),
        5: dict(w=17.5, t=35.6), 6: dict(w=19, t=35.4, h=20), 7: dict(w=22, cx=2, t=35.4), 8: dict(w=14, t=37),
        9: dict(w=12.5, t=36.6), 10: dict(w=12.5, t=36.6), 11: dict(w=14.5, t=36.6), 12: dict(w=12.5, t=36.6),
        13: dict(w=6, t=38.6), 14: dict(h=8, t=38.4), 15: dict(w=9.5, cx=3.2, t=39), 16: dict(w=9.5, cx=5.6, t=41.5),
        17: dict(w=13, cx=5, t=37.6), 18: dict(w=5.4, cx=5.6, t=41.5), 19: dict(h=14.5, cx=1, t=36.6),
        20: dict(w=14, t=36.8), 21: dict(w=21, t=29.5, layer=58), 22: dict(w=7.6, cx=5.4, t=42.5),
        23: dict(w=7, cx=5.6, t=40.6), 24: dict(w=13.5, t=37),
    }),
    "outer": ("outer.kind", dict(layer=52, body=OUTER), {
        5: dict(sy=9.2), 14: dict(torso=11.6),
        # 宽袖、斗篷、护甲:不照袖口对
        19: dict(body=0, w=40, t=36.6), 20: dict(body=0, w=36, t=32.4, b=69.5), 21: dict(body=0, w=42, t=35.6),
        22: dict(body=0, w=50, t=35.6, b=69, arms=1, loose=1), 23: dict(loose=1), 24: dict(loose=1), 26: dict(loose=1),
        28: dict(body=0, w=42, t=36.4), 29: dict(torso=10.6), 30: dict(body=0, w=24, h=19, t=36.6),
        31: dict(body=0, w=22, h=18, t=37), 32: dict(body=0, w=54, h=23, t=36.6), 33: dict(body=0, w=22.6, t=36.6, b=57.4),
    }),
    "inner": ("inner.kind", dict(layer=30, body=INNER), {
        13: dict(loose=1), 15: dict(layer=42, sy=10.4), 16: dict(layer=42, loose=1, torso=10),
        **{i: dict(layer=42, torso=8.6) for i in (17, 19, 20, 21, 22)},
        18: dict(layer=42, body=0, w=42, t=38.6, b=70), 26: dict(layer=31), 27: dict(layer=31),
        30: dict(body=0, w=18.8, t=38, b=54.6), 31: dict(body=0, w=19.2, t=37.4, b=54.4), 39: dict(body=0, w=18.6, t=36, b=54.6),
    }),
    # 裙装在下装外面,连裤的在下装里面;没袖子、泡泡袖的照宽和上下沿摆
    "dress": ("dress.kind", dict(layer=42, body=INNER, torso=8.6), {
        1: dict(body=0, w=27.4, t=36.8, b=61), 4: dict(body=0, w=26.2, t=37.6, b=61), 6: dict(body=0, w=32.4, t=37.4, b=61.6),
        7: dict(body=0, w=42, t=37.2, b=68.6), 8: dict(body=0, w=30.8, t=40, b=69.4), 10: dict(body=0, w=23.8, t=39.8, b=58.6),
        11: dict(body=0, w=33.2, t=41, b=68), 12: dict(body=0, w=23, t=37.6, b=68.6),
        13: dict(body=0, w=34.2, t=36.6, b=61.4), 15: dict(body=0, w=32.4, t=36.6, b=58.4),
        16: dict(body=0, w=29.8, t=37.6, b=57.8), 17: dict(body=0, w=32.4, t=37, b=57.8),
        **{i: dict(loose=1, torso=8.8) for i in (18, 19, 20, 21, 22, 23)},
        **{i: dict(layer=31, torso=9) for i in (25, 26, 27, 28, 29, 31, 32, 33, 34, 35, 36)},
        40: dict(layer=31, torso=9, sy=12), 41: dict(layer=31, body=0, w=19.6, t=37.4, b=69), 42: dict(body=0, w=27, t=35.6, b=63.4),
    }),
    "gloves": ("gloves.kind", dict(layer=46, pair=1, hand=HAND, out=30.7), {
        3: dict(out=28.6), 7: dict(layer=54, hand=(38.4, 47.0)), 8: dict(layer=54),
        9: dict(layer=54, hand=(37.8, 47.6), out=24.4), 11: dict(pair=0, w=6.4, cx=-21.6, m=42.7, layer=54),
        12: dict(hand=(37.9, 47.5), out=23.9, layer=54), 13: dict(pair=0, h=10, cx=-21.6, m=44, layer=54),
        14: dict(hand=0, sx=14, sy=14, m=42.8, out=30, layer=54), 15: dict(pair=0, w=5, h=9.6, cx=-15, m=42.7, layer=54),
        16: dict(hand=(37.9, 47.5), out=16.4, layer=54), 17: dict(pair=0, w=23.5, h=9.8, cx=19.4, m=42.8, layer=54),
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
    "waist": ("waist.kind", dict(layer=48, waist=WAIST + 0.3, sy=16, t=48.2), {
        2: dict(h=7.5, t=46.2), 3: dict(h=10.5, t=44.6),
    }),
    # 长裤都到脚踝;裙子在连衣裙里面
    "bottom": ("bottom.kind", dict(layer=41, waist=WAIST, sy=18.4, t=48.2), {
        **{i: dict(layer=34, b=67.6) for i in (12, 14, 15, 18, 20)}, 13: dict(b=69.4, legs=1), 16: dict(layer=34), 19: dict(layer=34),
        10: dict(t=45.3), 11: dict(layer=44, t=47),
        # 第四批的裙子:下摆到哪都写明,图画多大都行
        **{i: dict(b=b) for i, b in zip(range(22, 46), (
            56.6, 63, 60.9, 60, 57.2, 57.7, 60, 62.6, 59.8, 57, 58.8, 61, 69.3, 68.8, 61, 61, 67.4, 66.4, 58.4, 68.8, 60.6, 59.2, 69.2, 60.6))},
        24: dict(t=45.3, b=60.9), 25: dict(waist=0, w=26, t=36.8, b=60), 40: dict(t=46.2, b=58.4), 17: dict(layer=34, waist=0, sx=14.2, t=43.4, b=67.6), 21: dict(layer=36, t=50.5, b=68),
        46: dict(layer=34, b=67.4), 47: dict(layer=34, b=67.8), 48: dict(b=69.4, legs=1), 49: dict(b=60.6), 50: dict(layer=34, b=65.4), 51: dict(b=57.8),
    }),
    "legs": ("legs.kind", dict(layer=28, pair=1, span=LEG, sy=21.5, b=69), {
        1: dict(sy=18), 2: dict(sy=19), 3: dict(sy=19, span=(0.35, 7.8)), 6: dict(span=(0.35, 7.4), t=50),
        9: dict(sy=18), 10: dict(one=1), 11: dict(one=1, sy=19),
        12: dict(b=62, layer=36, span=(0.4, 8.2)), 13: dict(b=66.5, sy=20, layer=36, span=(0.4, 8.0)),
    }),
    "shoes": ("shoes.kind", dict(layer=40, pair=1, span=FOOT, sy=19, b=71.8), {
        5: dict(h=15, span=(0.35, 7.9)), 7: dict(h=15, span=(0.35, 7.9)), 9: dict(span=(0.5, 7.6)), 10: dict(h=11), 18: dict(h=10.5),
        19: dict(h=12.5), 21: dict(h=15, span=(0.35, 7.9)), 22: dict(h=12.5),
    }),
    "behind": (None, dict(layer=12), {
        1: dict(w=40, t=5, b=41), 2: dict(w=42, t=5, b=52), 3: dict(w=41, t=5, b=46), 4: dict(w=46, t=37, b=71),
        5: dict(w=25, t=48, b=69),
    }),
    "prop": (None, dict(layer=5, **POSE), {3: dict(layer=9), **{i: dict(layer=96) for i in (4, 5, 6)}}),
    "shut": (None, dict(layer=64, w=19.1, m=27.9), {}),
}


def words():
    out = {}
    for line in (ROOT / "assets/maker/words.tsv").read_text("utf-8").splitlines():
        r = line.split("\t")
        if line and line[0] != "#" and len(r) > 3 and r[3] != "-" and (r[0], r[2]) not in SKIP:
            out.setdefault(r[0], []).append((r[0], r[2], r[3]))
    # 图的编号照画的时候的先后,不照现在归在哪一格。
    whole = {zh: (dim, zh, en) for dim, zh, en in out["dress.kind"]}
    rest = iter(out["inner.kind"])
    out["inner.kind"] = [whole[MOVED[i]] if i in MOVED else next(rest) for i in range(1, len(MOVED) + len(out["inner.kind"]) + 1)]
    out["dress.kind"] = [w for w in out["dress.kind"] if w[1] not in MOVED.values()]
    return out


def cells(src, name, count):
    """一类的每一件:裁成格子那么大的图。"""
    got = {}
    for folder in (src.parent / "占位", src):
        for f in sorted(folder.glob(f"{name}_[0-9][0-9]-[0-9][0-9].png")):
            first = int(f.stem[-5:-3])
            im = Image.open(f).convert("RGBA")
            cw, ch = im.width // 3, im.height // 2
            for i in range(int(f.stem[-2:]) - first + 1):
                x, y = i % 3 * cw, i // 3 * ch
                got[first + i] = im.crop((x, y, x + cw, y + ch))
        for f in folder.glob(f"{name}_[0-9][0-9].png"):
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


def run(line):
    """一行(列)里从哪到哪有东西。"""
    i = np.flatnonzero(line)
    return (int(i[0]), int(i[-1]) + 1) if len(i) else None


# 褶裙的褶子之间是镂空的(百褶短裙、百褶长裙、和风短裙、百迭裙)。
FOLDS = {"bottom_01", "bottom_02", "bottom_40", "bottom_41"}


def lining(im):
    """褶子之间垫一层深色,里面的衬衫、腿、袜子才不会从缝里漏出来;下摆留一点高低。"""
    a = np.array(im)
    under = np.zeros_like(a)
    for y in range(int(im.height * 0.97)):
        if at := run(a[y, :, 3] > 128):
            under[y, at[0] + 1 : at[1] - 1] = (138, 138, 138, 255)
    return Image.alpha_composite(Image.fromarray(under), im)


def warp(im, xs, ys):
    """照 (图上的像素, 小人身上的格) 一一对应的点把图拉过去,点和点之间匀着拉。返回(图, x, y, 宽, 高)。"""
    (px, gx), (py, gy) = zip(*xs), zip(*ys)
    fine = min(24, max((px[-1] - px[0]) / (gx[-1] - gx[0]), (py[-1] - py[0]) / (gy[-1] - gy[0])))
    k = [min(1, fine * (g[-1] - g[0]) / (p[-1] - p[0]) * 1.2) for g, p in ((gx, px), (gy, py))]
    if min(k) < 0.8:  # 缩得多时先缩小,边才不毛
        size = [max(1, round(n * f)) for n, f in zip(im.size, k)]
        im, px, py = im.resize(size, Image.LANCZOS), np.array(px) * size[0] / im.width, np.array(py) * size[1] / im.height
    a = np.asarray(im, float).copy()
    a[..., :3] *= a[..., 3:] / 255
    a = np.pad(a, ((1, 1), (1, 1), (0, 0)))
    n = [max(1, round((g[-1] - g[0]) * fine)) for g in (gx, gy)]

    def at(count, g, p, limit):
        where = np.interp(g[0] + (np.arange(count) + 0.5) / fine, g, p) + 0.5
        where = where.clip(0, limit - 1.001)
        return where.astype(int), where % 1

    (x, fx), (y, fy) = at(n[0], gx, px, a.shape[1]), at(n[1], gy, py, a.shape[0])
    fx, fy = fx[None, :, None], fy[:, None, None]
    out = ((a[y][:, x] * (1 - fx) + a[y][:, x + 1] * fx) * (1 - fy)
           + (a[y + 1][:, x] * (1 - fx) + a[y + 1][:, x + 1] * fx) * fy)
    out[..., :3] *= 255 / np.maximum(out[..., 3:], 1)
    return Image.fromarray(out.round().clip(0, 255).astype("uint8")), gx[0], gy[0], gx[-1] - gx[0], gy[-1] - gy[0]


def height(o, size, scale):
    """上沿、下沿在哪;[scale] 是没写高时一格多少像素。"""
    h = o.get("h") or (o["b"] - o["t"] if "b" in o and "t" in o else size / (o.get("sy") or scale))
    top = o["t"] if "t" in o else o["b"] - h if "b" in o else o["m"] - h / 2
    return top, top + h


def clothes(im, o):
    """衣服:袖子的上下沿、袖口、腋下的身宽对到身子上。"""
    a = np.asarray(im)[..., 3] > 60
    h, w = a.shape
    size, k = o["body"], o.get("sy", 9.8)

    def sleeve(x):  # 这一列最上面那一段;不是从肩上开始的(裙摆)不算
        top = run(a[:, x])[0]
        end = np.argmin(a[top:, x])
        return (top, top + end if end else h) if top < h * 0.35 else None

    ends = [s for x in range(int(w * 0.05), int(w * 0.2)) if (s := sleeve(x))]
    st, sb = (int(np.median([e[i] for e in ends])) for i in (0, 1))
    rows = [run(a[y]) for y in range(min(h - 2, sb + int(h * 0.03)), min(h - 1, sb + int(h * 0.12) + 2))]
    tl, tr = min(rows, key=lambda r: r[1] - r[0])
    half = o.get("torso", size["torso"])
    end = size["end"] if w > 360 else w / 17.2  # 图窄的是短袖,照原来的长
    if o.get("loose"):  # 宽袖:只对上沿,袖子照原来的宽
        sb = st + round((size["arm"][1] - size["arm"][0]) * k)
    top, bottom = size["arm"][0] - st / k, min(size["arm"][1] + (h - sb) / k, 70)
    return warp(im, [(0, -end), (tl, -half), (tr, half), (w, end)],
                [(0, top), (st, size["arm"][0]), (sb, size["arm"][1]), (h, bottom)])


def pair(im, cell, box, o):
    """左右一对:两半各自对好,拼成左右对称的一张。"""
    mid = cell.width // 2 - box[0]
    halves = []
    for side, part in ((-1, im.crop((0, 0, mid, im.height))), (1, im.crop((mid, 0, im.width, im.height)))):
        a = np.asarray(part)[..., 3] > 24
        got = run(a.any(0))
        if not got:
            continue
        l, r = got
        inner, outer = (r, l) if side < 0 else (l, r)
        y0, y1 = run(a.any(1))
        k = o.get("sx") or o.get("sy")
        ys = None
        if "span" in o:
            near, far = o["span"]
        else:
            if o.get("hand"):  # 手套:照手那一截的粗细整个缩放
                w = r - l
                cols = range(l, l + max(2, w // 4)) if side < 0 else range(r - max(2, w // 4), r)
                spans = [run(a[:, x]) for x in cols if a[:, x].any()]
                s0, s1 = max(spans, key=lambda s: s[1] - s[0])
                t, b = o["hand"]
                k = (s1 - s0) / (b - t)
                ys = [(0, t - s0 / k), (part.height, b + (part.height - s1) / k)]
            if "root" in o:  # 鬓发:根的外沿和刘海齐
                root = run(a[y0 + max(1, (y1 - y0) // 20)])
                far = o["root"] + abs(outer - (root[0] if side < 0 else root[1])) / k
            elif "mid" in o:
                far = o["mid"] + (r - l) / k / 2
            else:
                far = o["out"]
            near = far - (r - l) / k
        if ys is None:
            top, bottom = height(o, part.height, k)
            ys = [(0, top), (part.height, bottom)]
        xs = [(l, -far), (r, -near)] if side < 0 else [(l, near), (r, far)]
        halves.append(warp(part, xs, ys))
    fine = max(i.width / w for i, x, y, w, h in halves)
    y, h = halves[0][2], halves[0][4]
    e = max(max(-x, x + w) for i, x, y, w, h in halves)
    new = Image.new("RGBA", (round(2 * e * fine), round(h * fine)), (0, 0, 0, 0))
    for i, x, _, w, _ in halves:
        i = i.resize((max(1, round(w * fine)), new.height), Image.LANCZOS) if i.height != new.height else i
        new.paste(i, (round((x + e) * fine), 0))
    return new, -e, y, 2 * e, h


def fit(im, cell, o):
    """照摆法算出(图, x, y, 宽, 高)。"""
    box = solid(cell).getbbox()
    w, h = im.size
    if "frame" in o:
        s, (cx, cy) = o["frame"], o["at"]
        x, y = cx + (box[0] - cell.width / 2) / s, cy + (box[1] - cell.height / 2) / s
        return warp(im, [(0, x), (w, x + w / s)], [(0, y), (h, y + h / s)])
    if "inside" in o:  # 瞳孔:左右一样,只留一只,照外接圆的大小缩到 1
        one = im.crop((w // 2, 0, w, h))
        one = one.crop(solid(one).getbbox())
        a = np.argwhere(np.asarray(one)[..., 3] > 128) - (np.array(one.size[::-1]) - 1) / 2
        k = o["inside"] / np.hypot(*a.T).max()
        return one, -one.width / 2 * k, -one.height / 2 * k, one.width * k, one.height * k
    if o.get("body"):
        return clothes(im, o)
    if o.get("pair") and not o.get("one"):
        return pair(im, cell, box, o)
    a = np.asarray(im)[..., 3] > 60
    if "hole" in o:  # 兜帽、头盔:开口对着脸
        row = a[int(h * 0.7)]
        mid = w // 2
        l, r = mid - np.argmax(row[:mid][::-1]), mid + np.argmax(row[mid:])
        top = h - np.argmax(a[:, mid][::-1])
        half = o["w"] / 2
        return warp(im, [(0, -half), (l, -o["hole"]), (r, o["hole"]), (w, half)], [(0, o["t"]), (top, o["top"]), (h, o["b"])])
    if o.get("one"):  # 只有一条腿的,对着那条腿
        near, far = o["span"]
        side = -1 if box[0] + box[2] < cell.width else 1
        top, bottom = height(o, h, o["sy"])
        return warp(im, [(0, min(side * near, side * far)), (w, max(side * near, side * far))], [(0, top), (h, bottom)])
    if o.get("waist"):  # 裤子、裙子、腰带:腰一样宽
        rows = [run(a[y]) for y in range(max(1, h // 50), max(3, h // 14))]
        l, r = rows[len(rows) // 2]
        if o["layer"] == 48:  # 腰带:挂的东西不算,对着图的正中
            l, r = run(a[:max(3, h // 3)].any(0))
            half = min(cell.width / 2 - box[0] - l, box[0] + r - cell.width / 2)
            l, r = cell.width / 2 - box[0] - half, cell.width / 2 - box[0] + half
        s = (r - l) / 2 / o["waist"]
        mid = (l + r) / 2
        top, bottom = height(o, h, s)
        return warp(im, [(0, -mid / s), (w, (w - mid) / s)], [(0, top), (h, bottom)])
    k = o.get("sx") or (w / o["w"] if "w" in o else h / o["h"])
    wide = o.get("w", w / k)
    x = o.get("cx", 0) - wide / 2
    top, bottom = height(o, h, w / wide)
    return warp(im, [(0, x), (w, x + wide)], [(0, top), (h, bottom)])


def ink(a):
    """每个点有多黑(眼线)、是不是米白、是不是灰。"""
    top, low = a[..., :3].max(-1), a[..., :3].min(-1)
    seen = a[..., 3] > 128
    dark = np.clip((190 - top) / (190 - 60), 0, 1)
    gray = seen & (top - low <= 0.06 * top) & (top > 150)
    return dark, seen & ~gray & (top > 235), gray


def spot(on, x, y, w, h):
    """[on] 这一块里放得下的最大的圆:中心、半径(格)。一样大的挑最靠近正中的。"""
    ys, xs = np.nonzero(on)
    cut = np.pad(on, 1)
    edge = np.argwhere(~cut & (np.roll(cut, 1, 0) | np.roll(cut, -1, 0) | np.roll(cut, 1, 1) | np.roll(cut, -1, 1))) - 1
    sx, sy = w / on.shape[1], h / on.shape[0]
    far = np.min(np.hypot((ys[:, None] - edge[:, 0]) * sy, (xs[:, None] - edge[:, 1]) * sx), 1)
    off = np.hypot((ys - ys.mean()) * sy, (xs - xs.mean()) * sx)
    i = np.argmin(np.where(far > far.max() * 0.94, off, 99))
    return x + (xs[i] + 0.5) * sx, y + (ys[i] + 0.5) * sy, far[i]


def eyes(im, x, y, w, h):
    """眼睛拆成两层,瞳孔夹在中间:眼珠(高光补成灰的)、眼线加高光。返回(眼珠, 眼线, 右眼的眼珠在哪)。"""
    a = np.asarray(im).astype(float)
    dark, cream, gray = ink(a)
    if not gray.any():
        return None, im, None
    shine = cream.copy()
    if cream.sum() > gray.sum() * 0.8:  # 三白眼:眼珠左右两边的是眼白,不是高光
        shine[:] = False
        for half in (slice(0, im.width // 2), slice(im.width // 2, None)):
            for r in range(im.height):
                got = run(gray[r, half])
                if got:
                    shine[r, half][got[0]:got[1]] = cream[r, half][got[0]:got[1]]
    soft = Image.fromarray(shine.astype("uint8") * 255)
    wide = np.asarray(soft.filter(ImageFilter.MaxFilter(5))) > 0
    base = a.copy()
    # 高光压着眼线的那一截,照另一只眼睛补上。
    other = (np.asarray(dark[:, ::-1]) > 0.5) & (a[:, ::-1, 3] > 128)
    base[wide & (dark < 0.3)] = (200, 200, 200, 255)
    base[wide & other] = (43, 36, 56, 255)
    lid = np.zeros_like(a)
    lid[..., :3] = (43, 36, 56)
    lid[..., 3] = dark * a[..., 3]
    lid[shine] = (255, 243, 224, 255)
    ball = (gray | wide) & (dark < 0.3)
    ball[:, :im.width // 2] = False
    back = lambda v: Image.fromarray(v.round().astype("uint8"))
    return back(base), back(lid), spot(ball, x, y, w, h)


def fang(im, x, y, w, h):
    """虎牙长在哪:嘴的右半边;张着嘴的从上沿(有牙的从牙的下沿)往下,闭着的从嘴缝往下。"""
    a = np.asarray(im).astype(int)
    lip = (np.abs(a[..., :3] - (217, 143, 134)).sum(-1) < 60) & (a[..., 3] > 128)
    teeth = ink(a)[1]
    gx, gy = x + (np.arange(im.width) + 0.5) * w / im.width, y + (np.arange(im.height) + 0.5) * h / im.height
    lip[(gy < 30.5)[:, None] | (np.abs(gx) > 5)[None]] = False
    right = gx[np.flatnonzero(lip.any(0))[-1]]
    col = np.argmin(abs(gx - right * 0.5))
    top, end = run(lip[:, col])
    if teeth[top:end, col].any():
        return gx[col], gy[top + run(teeth[top:end, col])[1]] - 0.35, 0
    if gy[end - 1] - gy[top] > 1.6:
        return right * 0.2, gy[top] + 0.1, 0
    return gx[col], gy[end - 1] - 0.45, 0


def rim(im, n):
    """描一圈嘴唇的颜色,不然米白的牙在皮肤上看不见。"""
    im = ImageOps.expand(im, n)
    edge = im.getchannel("A").filter(ImageFilter.MaxFilter(n * 2 - 1)).filter(ImageFilter.GaussianBlur(1))
    out = Image.new("RGBA", im.size, (217, 143, 134, 0))
    out.putalpha(edge)
    return Image.alpha_composite(out, im)


def scenes(src):
    """「画面」那一格:选项的小图(编号照词库的先后),和每个姿势的关节(格)。"""
    out = ROOT / "assets/maker/scene"
    out.mkdir(exist_ok=True)
    for dim, files, box in (
            ("scene.pose", "身体动作/单款参考/pose_[0-9][0-9].png", (40, 36, 472, 468)),
            ("scene.gaze", "身体动作/单款参考/gaze_[0-9][0-9].png", (80, 69, 432, 421))):
        for f in src.glob(files):
            im = Image.open(f).convert("RGBA").crop(box).resize((200, 200), Image.LANCZOS)
            im.save(out / f"{dim}_{f.stem[-2:]}.webp", quality=88, method=6)

    k, (cx, cy) = POSE["frame"], POSE["at"]
    at = lambda p: [round(cx + (p[0] - 256) / k, 2), round(cy + (p[1] - 256) / k, 2)]
    off = lambda p, q: [round((p[0] - q[0]) / k, 2), round((p[1] - q[1]) / k, 2)]
    poses = {}
    for p in json.loads((src / "身体动作/动作锚点.json").read_text("utf-8"))["poses"]:
        bones, front = p["bones"], p["foreground_arms"]
        reach = REACH.get(p["id"], (0, 0))
        arms = [[at(j) for j in bones[s]["joints"]] for s in ("left", "right")]
        # 侧着身的,两肩画得近;我们的衣服是正面的,照正面的肩宽(离正中 7.06)往两边让。
        mid = (arms[0][0][0] + arms[1][0][0]) / 2
        for s, arm in zip((-1, 1), arms):
            by = mid + s * 7.06 - arm[0][0]
            for j in arm:
                j[0] = round(j[0] + by, 2)
        poses[p["name"]] = dict(
            head=[*off(p["head_center"], (256, 143)), p["head_rotation"]],
            body=[off(p["torso_top"], (256, 238)), off(p["hip_center"], (256, 347))],
            arms=arms,
            reach=[reach[i] if front[s] else 2 for i, s in enumerate(("left", "right"))],
            legs=[[off(j, was) for j, was in zip(bones[s]["joints"], STAND[s])] for s in STAND],
        )
    (ROOT / "assets/maker/poses.json").write_text(
        "{\n" + ",\n".join(f'"{zh}": {json.dumps(v)}' for zh, v in poses.items()) + "\n}\n", "utf-8", newline="\n")


def main():
    src = Path(sys.argv[1])
    lib = words()
    OUT.mkdir(parents=True, exist_ok=True)
    for f in OUT.glob("*.webp"):
        f.unlink()
    rows, todo = [], []
    for name, (dim, base, own) in PLACE.items():
        items = lib[dim] if dim else [next(w for w in lib[d] if w[1] == zh) for d, zh in EXTRA[name]]
        got = cells(src, name, len(items))
        for i, (dim, zh, en) in enumerate(items, 1):
            o = {**base, **own.get(i, {})}
            cell = got[i]
            im = cell.crop(solid(cell).getbbox())
            if f"{name}_{i:02d}" in FOLDS:
                im = lining(im)
            if o.get("on") == "mouth":
                im = rim(im, 5)
            im, x, y, w, h = fit(im, cell, o)
            if name == "hold":  # 别伸到旁边的名牌上
                x = min(x, 36 - w)
            flags = []
            mid = im.width // 2
            if name == "outer" and not solid(im).crop((mid - 1, 0, mid + 2, im.height)).getbbox():
                flags.append("split")
            flags += [k for k in ("cap", "arms") if o.get(k)]
            if o.get("loose"):  # 袖子垂到哪:在小臂那一列往下量
                col = np.asarray(im)[:, round((18 - x) / w * im.width), 3] > 60
                top = np.argmax(col)
                end = np.argmin(col[top:])
                flags.append("loose=%.1f" % (y + (top + end if end else im.height) / im.height * h))
            if name in ("bottom", "dress") and (o["layer"] < 40 or o.get("legs")):
                flags.append("legs")
            if o.get("pair") and not o.get("one"):
                near = np.argmax((np.asarray(im)[:, mid:, 3] > 24).any(0)) / im.width * w
                flags.append(f"pair={near:.2f}")
            if o.get("body") and name == "outer":
                flags.append("arms")
            file = f"{name}_{i:02d}"
            if "on" in o:
                flags.append(f"on={o['on']}")
            layers = [(file, im, o["layer"])]
            at = None
            if name == "eyes_shape":
                ball, lid, at = eyes(im, x, y, w, h)
                # 先写眼珠;眼线在瞳孔上面
                layers = [(f, m, z) for f, m, z in ((file, ball, 62), (f"eyes_lid_{i:02d}", lid, 64)) if m]
            elif name == "face_look":
                at = fang(im, x, y, w, h)
            if at:
                flags.append("spot=%.2f,%.2f,%.2f" % at)
            for file, im, layer in layers:
                todo.append((im, OUT / f"{file}.webp"))
                rows.append([file, dim, zh, en, layer, *(f"{v:.2f}" for v in (x, y, w, h)),
                             "" if name == "eyes_shape" else MAIN.get(file, main_color(im)), " ".join(flags)])
    # 没有图的词也写上:别的词才不会错配过来(「无高光」配成「圆环瞳」)。
    every = [line.split("\t") for line in (ROOT / "assets/maker/words.tsv").read_text("utf-8").splitlines()]
    rows += [["-", r[0], r[2], r[3], 0, 0, 0, 0, 0, "", ""] for r in every
             if len(r) > 2 and ((r[0], r[2]) in SKIP or r[0] in ("scene.pose", "scene.gaze"))]
    scenes(src.parent / "第四批交付")
    with ThreadPoolExecutor() as pool:
        list(pool.map(lambda t: t[0].save(t[1], lossless=True, quality=50, method=4), todo))
    head = "# 小人的素材:由 tool/make_maker_art.py 生成,别手改。文件 哪一项 中文 英文 层 x y 宽 高 主色 记号"
    (ROOT / "assets/maker/art.tsv").write_text(
        "\n".join([head, *("\t".join(map(str, r)) for r in rows)]) + "\n", "utf-8", newline="\n")
    size = sum(f.stat().st_size for f in OUT.glob("*.webp"))
    print(f"{len(todo)} 张,{size / 1024:.0f} KB")


if __name__ == "__main__":
    main()
