"""Новогодние украшения из макета: вырезаем, увеличиваем вдвое и делаем прозрачный фон."""
import sys
import numpy as np
from PIL import Image, ImageFilter

SRC = sys.argv[1]
OUT = sys.argv[2]
im = Image.open(SRC).convert('RGB')
BG = np.array([3, 28, 18], dtype=float)


def feather(h, w, left=0, right=0, top=0, bottom=0):
    """Плавное исчезание к краям (в долях стороны)."""
    m = np.ones((h, w))
    xs = np.linspace(0, 1, w)
    ys = np.linspace(0, 1, h)
    def ramp(t, edge):
        return np.clip(t / edge, 0, 1) if edge > 0 else np.ones_like(t)
    fx = ramp(xs, left) * ramp(1 - xs, right)
    fy = ramp(ys, top) * ramp(1 - ys, bottom)
    m *= fy[:, None] * fx[None, :]
    return m ** 1.2


def cut(name, box, lo=14, hi=58, edges=None, keyed=True, keep=None):
    c = im.crop(box)
    c = c.resize((c.width * 2, c.height * 2), Image.LANCZOS)
    c = c.filter(ImageFilter.UnsharpMask(radius=1.6, percent=60, threshold=2))
    a = np.array(c).astype(float)
    if keyed:
        d = np.sqrt(((a - BG) ** 2).sum(-1))
        alpha = np.clip((d - lo) / (hi - lo), 0, 1) ** 0.85
    else:
        alpha = np.ones(a.shape[:2])
    if edges:
        alpha *= feather(a.shape[0], a.shape[1], **edges)
    if keep is not None:
        # Убираем чужое (остролист у пики, буквы заголовка): оставляем только нужную область.
        ys, xs = np.mgrid[0:a.shape[0], 0:a.shape[1]]
        x0, y0 = box[0], box[1]
        mask = keep(x0 + xs / 2.0, y0 + ys / 2.0).astype(float)
        mask = np.array(Image.fromarray((mask * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(5))) / 255.0
        alpha *= mask
    safe = np.maximum(alpha, 0.04)[..., None]
    fg = np.clip(BG + (a - BG) / safe, 0, 255) if keyed else a
    rgba = np.dstack([fg, alpha * 255]).astype(np.uint8)
    out = Image.fromarray(rgba, 'RGBA')
    out.save(f'{OUT}/{name}.png', optimize=True)
    print(name, out.size)


# Ветки с шарами и огоньками в верхних углах (без остролиста у пики и без букв заголовка).
cut('corner_tl', (18, 18, 214, 170), edges=dict(right=0.12, bottom=0.12),
    keep=lambda x, y: (y < 54) | ((x < 84) & (y < 166)) | ((x < 124) & (y < 138)))
cut('corner_tr', (318, 18, 494, 170), edges=dict(left=0.14, bottom=0.12),
    keep=lambda x, y: ((y < 54) & (x > 334)) | ((x > 384) & (y < 166)))
# Снежные ветки в нижних углах (без рамки экрана и кнопки над ними).
cut('bottom_l', (18, 962, 214, 1003), edges=dict(right=0.3, top=0.35))
cut('bottom_r', (300, 962, 494, 1003), edges=dict(left=0.3, top=0.35))
# Пика с остролистом над «Свой стол».
cut('spade_holly', (128, 52, 384, 142), lo=18, hi=60, edges=dict(left=0.08, right=0.08, top=0.08, bottom=0.08),
    keep=lambda x, y: ~(((x < 172) & (y < 76)) | ((x > 346) & (y < 82))))
# Лавровые веточки у года.
cut('laurel_l', (146, 280, 182, 308), lo=20, hi=70)
cut('laurel_r', (334, 280, 370, 308), lo=20, hi=70)
# Праздничная картинка: карты, фишки, ночной город, салют (без рамки экрана и кнопки под ней).
cut('scene', (18, 312, 494, 786), keyed=False, edges=dict(left=0.06, right=0.06, top=0.22, bottom=0.12))
