"""Рисует иконку приложения: чёрный кот с глазами «^ ^» на градиенте (как в Android-приложении).
Запуск: python3 scripts/make-icon.py  (нужен Pillow). Результат: build/icon.png, icon.ico, tray.png, renderer/logo.png"""
from PIL import Image, ImageDraw, ImageFilter
import os
ROOT = os.path.join(os.path.dirname(__file__), '..')
N, S = 1024, 2                      # итоговый размер, суперсэмплинг
W = N * S
A, B = (59, 142, 243), (124, 108, 250)

def q(p0, p1, p2, n=24):
    return [((1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t * t * p2[0], (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t * t * p2[1]) for t in [i / n for i in range(1, n + 1)]]

# контур головы из ic_launcher_foreground.xml (сетка 108×108)
pts = [(27, 57.6), (27, 26.1), (43.2, 38.7)] + q((43.2, 38.7), (54, 35.1), (64.8, 38.7)) + [(81, 26.1), (81, 57.6)] + q((81, 57.6), (81, 81.9), (54, 81.9)) + q((54, 81.9), (27, 81.9), (27, 57.6))
k = 0.62 * W / 54
tr = lambda p: (W / 2 + (p[0] - 54) * k, W / 2 + (p[1] - 54) * k)

# фон: диагональный градиент
bg = Image.new('RGB', (W, W)); d = ImageDraw.Draw(bg)
for i in range(2 * W):
    t = i / (2 * W); d.line([(i, 0), (0, i)], fill=tuple(int(A[j] + (B[j] - A[j]) * t) for j in range(3)), width=3)
tile = bg.convert('RGBA')
# мягкий блик сверху слева
gl = Image.new('RGBA', (W, W), (0, 0, 0, 0)); ImageDraw.Draw(gl).ellipse([-W * .2, -W * .35, W * .75, W * .45], fill=(255, 255, 255, 46))
tile.alpha_composite(gl.filter(ImageFilter.GaussianBlur(W * .06)))

# тень под котом
sh = Image.new('RGBA', (W, W), (0, 0, 0, 0)); ImageDraw.Draw(sh).polygon([(x, y + W * .02) for x, y in map(tr, pts)], fill=(10, 10, 40, 120))
tile.alpha_composite(sh.filter(ImageFilter.GaussianBlur(W * .018)))
d = ImageDraw.Draw(tile)
d.polygon([tr(p) for p in pts], fill=(11, 11, 13, 255))
# глаза
w = 3.1 * k
for a, b, c in [((36, 60.3), (41.4, 53.1), (46.8, 60.3)), ((61.2, 60.3), (66.6, 53.1), (72, 60.3))]:
    P = [tr(a), tr(b), tr(c)]
    d.line(P, fill='white', width=int(w), joint='curve')
    for x, y in (P[0], P[2]): d.ellipse([x - w / 2, y - w / 2, x + w / 2, y + w / 2], fill='white')
    x, y = P[1]; d.ellipse([x - w / 2, y - w / 2, x + w / 2, y + w / 2], fill='white')

# скруглённый квадрат (иконка Windows)
mask = Image.new('L', (W, W), 0); ImageDraw.Draw(mask).rounded_rectangle([0, 0, W - 1, W - 1], radius=int(W * .225), fill=255)
out = Image.new('RGBA', (W, W), (0, 0, 0, 0)); out.paste(tile, (0, 0), mask)
big = out.resize((N, N), Image.LANCZOS)

big.resize((512, 512), Image.LANCZOS).save(os.path.join(ROOT, 'build', 'icon.png'))
big.save(os.path.join(ROOT, 'build', 'icon.ico'), sizes=[(s, s) for s in (16, 24, 32, 48, 64, 128, 256)])
big.resize((64, 64), Image.LANCZOS).save(os.path.join(ROOT, 'build', 'tray.png'))
os.makedirs(os.path.join(ROOT, 'renderer'), exist_ok=True)
big.resize((128, 128), Image.LANCZOS).save(os.path.join(ROOT, 'renderer', 'logo.png'))
print('готово')
