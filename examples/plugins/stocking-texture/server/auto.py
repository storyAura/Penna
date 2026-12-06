# 丝袜纹理的自动版:丝袜纹理工具要人涂出丝袜、在每条腿上画走向线,这里两步都自动做,再交给工具自己的渲染器。
#   1. 找丝袜:CLIPSeg 按文字("stockings" 等)给出大致位置,SAM(工具自带的点选模型)在每块上点几下修出边。
#   2. 走向线:每块沿腿的走向量出主轴,在 20% / 50% / 80% 处各画一条横穿过腿的线(横纹绕着腿走)。
#   3. 渲染:stocking.document 求出横纹,stocking.look 按样式画出来。
# 在丝袜纹理工具的 .venv 里跑;main.py 已把工具文件夹加进 sys.path。
import os
import threading

import cv2
import numpy as np

TEXTS = ['stockings', 'pantyhose', 'thighhighs']
CLIPSEG = 'CIDAS/clipseg-rd64-refined'
# ponytail: 固定阈值和最小块,认不准的图用「在丝袜纹理工具中打开」手动涂;要更准再换专门的服装分割模型。
THRESHOLD = 0.4             # 整张图最高分不到它就当没有丝袜
RELATIVE = 0.65             # 高于最高分的这个比例才算丝袜
MIN_PART = 0.004            # 占整张图的比例,更小的块不要
FRACS = (0.2, 0.5, 0.8)     # 走向线放在腿长的哪几处
STYLES = {'细线': 'knit', '针织': 'loops', '线圈': 'coil', '斜单线': 'lines', '加濑风': 'grain', '油光': 'oily'}

_models = {}
_lock = threading.Lock()    # 模型在显卡上只有一份,一次处理一张


# ---------------------------------------------------------------- 走向线(只用 numpy,不碰模型)

def _axis(P):
    """点集的主方向(单位向量)。"""
    w, v = np.linalg.eigh(np.cov((P - P.mean(0)).T))
    return v[:, -1]


def _frame(mask):
    """(像素 xy, 主轴 e, 沿主轴的坐标 t, 横过主轴的坐标 s);像素太少是 None。"""
    ys, xs = np.nonzero(mask)
    if len(xs) < 50:
        return None
    P = np.stack([xs, ys], 1).astype(np.float64)
    e = _axis(P)
    d = P - P.mean(0)
    return P, e, d @ e, d @ np.array([-e[1], e[0]])


def is_pair(mask):
    """像不像并在一起的两条腿:横切、竖切(沿主轴和垂直主轴)有一种三成以上的地方切到两段分开的。
    两条大腿并排坐着时整块比腿长还宽,主轴是横的,要竖着切才看得出。弯折的一条腿也会算进来,
    切开成大腿、小腿两块,正好各画各的走向。"""
    f = _frame(mask)
    if f is None:
        return False
    _, _, t, s = f
    for a, b in ((t, s), (s, t)):
        lo, span = a.min(), np.ptp(a)
        gap = max(4.0, 0.01 * span)
        cuts = two = 0
        for k in np.linspace(0.1, 0.9, 17):
            bb = np.sort(b[np.abs(a - (lo + k * span)) < 1.0])
            if len(bb) >= 3:
                cuts += 1
                two += bool((np.diff(bb) > gap).any())
        if cuts and two >= 0.3 * cuts:
            return True
    return False


def centres(mask, fracs=FRACS):
    """沿腿长的几处:[(中心点 xy, 那一段腿的走向)]。中心点取那一截里离边最远的像素(弯腿也落在腿里),
    走向取前后两截中点的连线(腿的中线)。"""
    f = _frame(mask)
    if f is None:
        return []
    P, e, t, _ = f
    lo, span = t.min(), np.ptp(t)
    band = max(2.0, 0.03 * span)
    dist = cv2.distanceTransform(mask.astype(np.uint8), cv2.DIST_L2, 5)[P[:, 1].astype(int), P[:, 0].astype(int)]

    def mid(t0):
        sel = np.abs(t - t0) < band
        return P[sel].mean(0) if sel.any() else None

    out = []
    for k in fracs:
        t0 = lo + k * span
        slab = np.abs(t - t0) < band
        if not slab.any():
            continue
        a, b = mid(t0 - 0.1 * span), mid(t0 + 0.1 * span)
        d = None if a is None or b is None else b - a
        local = e if d is None or np.linalg.norm(d) < 1 else d / np.linalg.norm(d)
        i = np.flatnonzero(slab)[np.argmax(dist[slab])]
        out.append((P[i], local))
    return out


def _reach(mask, p, d):
    """从 p 沿 d 走多远还在 mask 里(像素)。"""
    h, w = mask.shape
    k = 0
    while True:
        x, y = p + (k + 1) * d
        if not (0 <= x < w and 0 <= y < h) or not mask[int(y), int(x)]:
            return k
        k += 1


def strokes_for(mask):
    """一块丝袜的走向线:每条横穿过腿、占腿宽的八成,和那一段腿的走向垂直。"""
    out = []
    for p, e in centres(mask):
        n = np.array([-e[1], e[0]])
        a, b = -_reach(mask, p, -n), _reach(mask, p, n)
        if b - a < 6:
            continue
        s = np.linspace(a + 0.1 * (b - a), b - 0.1 * (b - a), 9)
        out.append(p + s[:, None] * n)
    return out


# ---------------------------------------------------------------- 找丝袜

def _clipseg_dir():
    """CLIPSeg 的本地文件夹:第一次从 Hugging Face 下载,连不上换国内镜像;下过的直接用缓存。"""
    from huggingface_hub import snapshot_download
    err = None
    for kw in ({'local_files_only': True}, {}, {'endpoint': 'https://hf-mirror.com'}):
        try:
            return snapshot_download(CLIPSEG, allow_patterns=['*.json', '*.txt', '*.safetensors'], **kw)
        except Exception as e:
            err = e
    raise RuntimeError(f'CLIPSeg 模型下载不了({type(err).__name__})')


def _clipseg():
    if 'clipseg' not in _models:
        import torch
        from stocking.sam import pick_device
        from transformers import CLIPSegForImageSegmentation, CLIPSegProcessor
        dev, _ = pick_device(torch)
        src = _clipseg_dir()
        _models['clipseg'] = (CLIPSegProcessor.from_pretrained(src),
                              CLIPSegForImageSegmentation.from_pretrained(src).to(dev).eval(), dev, torch)
    return _models['clipseg']


def _sam():
    if 'sam' not in _models:
        import torch
        from segment_anything import SamPredictor, sam_model_registry
        from stocking import sam
        ck = sam.checkpoint_path()
        if ck is None:
            raise RuntimeError('找不到 SAM 模型,先运行丝袜纹理工具的 install.bat')
        dev, _ = sam.pick_device(torch)
        _models['sam'] = (SamPredictor(sam_model_registry['vit_b'](checkpoint=ck).to(dev).eval()), torch)
    return _models['sam']


def heat(rgb):
    """每个像素像丝袜的程度 0..1(几个说法取最大)。"""
    proc, model, dev, torch = _clipseg()
    inp = proc(text=TEXTS, images=[rgb] * len(TEXTS), padding=True, return_tensors='pt').to(dev)
    with torch.inference_mode():
        logits = model(**inp).logits
    p = torch.sigmoid(logits).reshape(len(TEXTS), *logits.shape[-2:]).amax(0).float().cpu().numpy()
    return cv2.resize(p, (rgb.shape[1], rgb.shape[0]), interpolation=cv2.INTER_LINEAR)


def find_parts(rgb):
    """丝袜一块一块的蒙版(互不重叠,并在一起的两条腿分开),没找到是 []。"""
    from stocking import split
    h = heat(rgb)
    if h.max() < THRESHOLD:
        return []
    # 相对这张图最像丝袜的地方取:裙子、靴子常有一半的分数,腿有八九成
    rough = (h > max(THRESHOLD, RELATIVE * h.max())).astype(np.uint8)
    n, lab, stats, _ = cv2.connectedComponentsWithStats(rough, connectivity=8)
    keep = [i for i in range(1, n) if stats[i, cv2.CC_STAT_AREA] >= MIN_PART * rough.size]
    if not keep:
        return []
    pred, torch = _sam()
    grow = np.ones((2 * int(0.02 * max(rgb.shape[:2])) + 1,) * 2, np.uint8)
    pieces, taken = [], np.zeros(rough.shape, bool)
    with torch.inference_mode():
        pred.set_image(rgb)
        for i in keep:
            comp = lab == i
            pts = np.array([p for p, _ in centres(comp)], np.float32)
            m = comp
            if len(pts):
                masks, _, _ = pred.predict(point_coords=pts, point_labels=np.ones(len(pts)), multimask_output=True)
                iou = [(c & comp).sum() / max((c | comp).sum(), 1) for c in masks]
                k = int(np.argmax(iou))
                if iou[k] > 0.3:            # SAM 修的边和大致位置对不上时,还用大致位置(工具会按颜色再修)
                    m = masks[k] & (cv2.dilate(comp.astype(np.uint8), grow) > 0)   # 只修边,不往外扩到裙子上
            m = m & ~taken
            taken |= m
            cut = split.split_mask(m, rgb) if is_pair(m) else None
            pieces += [cut[0], cut[1]] if cut else [m]
    return [m for m in pieces if m.sum() >= MIN_PART * rough.size]


# ---------------------------------------------------------------- 渲染

def look_params(style, preset='', sparkle=False):
    """工具的纹理设置:写了预设名就用工具里存的那个预设,否则按样式。"""
    if preset:
        from stocking import presets
        for p in presets.listing():
            if p['name'] == preset and p['params']:
                return p['params']
        raise ValueError(f'丝袜纹理工具里没有叫「{preset}」的预设')
    return {'style': STYLES.get(style, 'knit'), 'sparkle_on': bool(sparkle)}


def render(rgb, parts, params, depth=True):
    """按 parts 和自动走向线渲染,返回 RGB uint8。depth:用深度模型找一条腿挡住另一条的地方。"""
    from stocking import document, look
    doc = document.Document(rgb, 'penna')
    try:
        with doc.lock:
            for i, m in enumerate(parts, 1):
                doc._new_region(f'部位 {i}', m)     # 不写左右:工具按位置判断斜纹往哪边倒
            doc._touch()
        for m in parts:
            for pts in strokes_for(m):
                doc.add_stroke(pts.tolist())
        if depth:
            from stocking import depth as depth_mod
            depth_mod.service.disparity(doc)
        if not doc.wait_idle(120):
            raise RuntimeError('走向求解超时')
        scene = look.scene_from_doc(doc, disparity=lambda: getattr(doc, 'disparity', None))
        out, _ = scene.render(params)
        return np.ascontiguousarray(out[..., ::-1])
    finally:
        doc.close()


def texture(src, dst, params):
    """给 src 里的丝袜加纹理,存成 dst(PNG)。没找到丝袜返回 False,不写文件。"""
    from PIL import Image
    rgb = np.asarray(Image.open(src).convert('RGB'))
    with _lock:
        parts = find_parts(rgb)
        if not parts:
            return False
        out = render(rgb, parts, params)
    Image.fromarray(out).save(dst)
    return True


if __name__ == '__main__':
    # 自检(不用模型):一条斜着的「腿」自动画走向线,渲染后腿上有纹理、腿外一个像素都不变。
    # 用法:python auto.py <丝袜纹理工具文件夹>
    import sys
    sys.path.insert(0, sys.argv[1])
    h, w = 600, 400
    yy, xx = np.mgrid[0:h, 0:w]
    leg = np.abs((xx - 120) - (yy - 50) * 0.3) < 45
    leg &= (yy > 50) & (yy < 560)
    rgb = np.full((h, w, 3), 235, np.uint8)
    rgb[leg] = (40, 40, 48)                                     # 黑丝
    pair = (np.abs(xx - 150) < 40) | (np.abs(xx - 250) < 40)            # 两条腿,上面并在一起
    pair &= (yy > 50) & (yy < 560)
    pair |= (np.abs(xx - 200) < 90) & (yy > 50) & (yy < 150)
    assert not is_pair(leg) and is_pair(pair)
    lines = strokes_for(leg)
    assert len(lines) == 3, len(lines)
    for L in lines:
        d = L[-1] - L[0]
        d /= np.linalg.norm(d)
        assert abs(d @ np.array([0.3, 1.0]) / np.hypot(0.3, 1.0)) < 0.1, d    # 和腿的走向垂直
        assert all(leg[int(y), int(x)] for x, y in L)                         # 整条在腿里
    out = render(rgb, [leg], look_params('细线'), depth=False)
    changed = np.abs(out.astype(int) - rgb).max(-1) > 0
    assert changed[leg].mean() > 0.3, changed[leg].mean()
    assert not changed[~cv2.dilate(leg.astype(np.uint8), np.ones((5, 5))).astype(bool)].any()
    import tempfile
    shot = os.path.join(tempfile.gettempdir(), 'stocking-check.png')
    cv2.imwrite(shot, out[..., ::-1])
    print('ok', f'{changed[leg].mean():.0%} of the leg textured ->', shot)
