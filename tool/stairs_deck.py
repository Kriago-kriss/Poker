"""Колода «Бесконечная лестница» из листа 13x4: режем карты, приводим к пропорции 5:7.
Картинки лиц сжимаем по ширине совсем чуть-чуть. Числовые карты в листе узкие: растягиваем
только дерево между индексом, большой мастью и узором рамки, сами знаки не искажаем."""
import os
import sys
import numpy as np
from PIL import Image

SRC = sys.argv[1]
BACK = sys.argv[2]
OUT = sys.argv[3]
W_OUT, H_OUT = 240, 336
os.makedirs(OUT, exist_ok=True)

im = Image.open(SRC).convert('RGB')
COLS = [(6, 174), (182, 342), (349, 507), (515, 673), (684, 804), (814, 934), (943, 1064),
        (1073, 1193), (1202, 1314), (1322, 1430), (1438, 1545), (1553, 1659), (1668, 1767)]
ROWS = [(6, 219), (227, 439), (447, 657), (668, 877)]
RANKS = ['K', 'J', 'A', 'Q', '2', '3', '4', '5', '6', '7', '8', '9', 'T']
SUITS = ['h', 'd', 'c', 's']


def content_mask(a):
    R, G, B = a[..., 0], a[..., 1], a[..., 2]
    gold = (R > 165) & (G > 105) & (B < 130)
    red = (R > 165) & (R - G > 95)
    glow = (R + G + B) / 3 > 105  # свечение и тень по краю знака
    m = gold | red | glow
    # Расширяем на пару пикселей вбок: края знаков не растягиваем.
    out = m.copy()
    for d in (1, 2, 3):
        out[:, d:] |= m[:, :-d]
        out[:, :-d] |= m[:, d:]
    return out


def runs(flags):
    out, start = [], None
    for i, f in enumerate(flags):
        if f and start is None:
            start = i
        if not f and start is not None:
            out.append((start, i))
            start = None
    if start is not None:
        out.append((start, len(flags)))
    return out


def stretch_number(card):
    """Числовая карта в листе узкая. Делаем её шире, не трогая знаков: каждый знак (индексы,
    большая масть, узоры рамки) - отдельное пятно; пятна слева остаются у левого края, справа -
    у правого, посередине - встают ровно по центру. Тянется только дерево между ними."""
    from scipy import ndimage
    a = np.asarray(card).astype(np.float32)
    h, w = a.shape[:2]
    target = int(round(h * W_OUT / H_OUT))
    extra = float(target - w)
    FR, FT = 6, 9  # толщина рамки по бокам и сверху/снизу
    mask = content_mask(a.astype(int))
    mask = ndimage.binary_dilation(mask, iterations=1)
    mask[:, :FR] = False
    mask[:, w - FR:] = False
    mask[:FT, :] = False
    mask[h - FT:, :] = False
    labels, n = ndimage.label(mask)
    spans = [[] for _ in range(h)]  # по строкам: (x0, x1, сдвиг)
    for i in range(1, n + 1):
        ys, xs_ = np.nonzero(labels == i)
        if len(ys) < 12:
            continue  # искорки в дереве
        cx = xs_.mean()
        o = 0.0 if cx < 0.34 * w else (extra if cx > 0.66 * w else extra / 2)
        y_lo, y_hi = ys.min(), ys.max()
        for y in range(max(0, y_lo - 4), min(h, y_hi + 5)):
            yy = min(max(y, y_lo), y_hi)  # строки рядом со знаком - как его край
            row = xs_[ys == yy]
            if len(row) == 0:
                continue
            spans[y].append((float(row.min()), float(row.max() + 1), o))
    xs = np.arange(w + 1, dtype=np.float32)
    offsets = np.zeros((h, w + 1), np.float32)
    for y in range(h):
        pts = [(0.0, 0.0), (float(FR), 0.0)]
        last = 0.0
        for x0, x1, o in sorted(spans[y]):
            o = max(o, last)
            last = o
            x0 = max(x0, pts[-1][0])
            x1 = max(x1, x0)
            pts += [(x0, o), (x1, o)]
        pts += [(float(w - FR), extra), (float(w), extra)]
        px = np.array([p[0] for p in pts])
        po = np.maximum.accumulate(np.array([p[1] for p in pts]))
        px = np.maximum.accumulate(px)
        offsets[y] = np.interp(xs, px, po)
    # Плавно по вертикали, чтобы узор дерева не рвался между строками.
    k = np.exp(-0.5 * (np.arange(-4, 5) / 1.6) ** 2)
    k /= k.sum()
    pad = np.pad(offsets, ((4, 4), (0, 0)), mode='edge')
    smooth = sum(kv * pad[i:i + h] for i, kv in enumerate(k))
    out = np.zeros((h, target, 3), np.float32)
    out_x = np.arange(target, dtype=np.float32) + 0.5
    for y in range(h):
        fwd = np.maximum.accumulate(xs + smooth[y])
        src = np.interp(out_x, fwd, xs) - 0.5
        x0 = np.clip(np.floor(src).astype(int), 0, w - 1)
        x1 = np.clip(x0 + 1, 0, w - 1)
        f = (src - np.floor(src))[:, None]
        out[y] = a[y, x0] * (1 - f) + a[y, x1] * f
    return Image.fromarray(np.clip(out, 0, 255).astype(np.uint8))


for ri, (y0, y1) in enumerate(ROWS):
    for ci, (x0, x1) in enumerate(COLS):
        code = RANKS[ci] + SUITS[ri]
        card = im.crop((x0, y0, x1 + 1, y1 + 1))
        if RANKS[ci] in 'KJAQ':
            res = card  # лица: только приводим к размеру
        else:
            res = stretch_number(card)
        res = res.resize((W_OUT, H_OUT), Image.LANCZOS)
        res.save(f'{OUT}/{code}.webp', quality=88, method=6)

back = Image.open(BACK).convert('RGB').resize((400, 560), Image.LANCZOS)
back.save(f'{OUT}/back.webp', quality=88, method=6)
print('ok')
