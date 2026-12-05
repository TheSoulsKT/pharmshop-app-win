"""Рисует картинки установщика в стиле приложения (тёмный фон, синий→фиолетовый акцент).
Запуск: python3 scripts/make-installer-art.py  (нужен Pillow). Результат — build/*.bmp"""
from PIL import Image, ImageDraw, ImageFilter, ImageFont
import os
OUT = os.path.join(os.path.dirname(__file__), '..', 'build')
BG, A, B, TXT, MUTE = (18, 18, 20), (59, 142, 243), (124, 108, 250), (242, 242, 244), (154, 157, 163)
BOLD = '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'
REG = '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'
S = 4  # рисуем в 4× и уменьшаем: гладкие края

def grad(w, h):
    g = Image.new('RGB', (w, h)); d = ImageDraw.Draw(g)
    for i in range(w + h):
        t = i / (w + h); c = tuple(int(A[k] + (B[k] - A[k]) * t) for k in range(3))
        d.line([(i, 0), (0, i)], fill=c, width=2)
    return g

def logo(canvas, x, y, size):
    """Иконка приложения (build/icon.png, рисуется scripts/make-icon.py)."""
    ic = Image.open(os.path.join(OUT, 'icon.png')).convert('RGBA').resize((size * S, size * S), Image.LANCZOS)
    canvas.alpha_composite(ic, (x * S, y * S))

def glow(canvas, cx, cy, r, col, a):
    layer = Image.new('RGBA', canvas.size, (0, 0, 0, 0)); d = ImageDraw.Draw(layer)
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=col + (a,))
    canvas.alpha_composite(layer.filter(ImageFilter.GaussianBlur(r * .6)))

def finish(img, name, size):
    img = img.resize(size, Image.LANCZOS).convert('RGB')
    img.save(os.path.join(OUT, name), format='BMP')

def sidebar(name):
    w, h = 164, 314
    c = Image.new('RGBA', (w * S, h * S), BG + (255,))
    glow(c, w * S // 2, 70 * S, 90 * S, A, 120); glow(c, 150 * S, 250 * S, 80 * S, B, 80)
    logo(c, (w - 72) // 2, 40, 72)
    d = ImageDraw.Draw(c)
    f1, f2 = ImageFont.truetype(BOLD, 17 * S), ImageFont.truetype(REG, 10 * S)
    d.text((w * S // 2, 142 * S), 'PharmShop', font=f1, fill=TXT, anchor='mm')
    d.text((w * S // 2, 162 * S), 'VPN', font=f1, fill=A, anchor='mm')
    d.text((w * S // 2, 190 * S), 'Быстро и безопасно', font=f2, fill=MUTE, anchor='mm')
    # тонкая линия-акцент внизу
    for x in range(w * S):
        t = x / (w * S); col = tuple(int(A[k] + (B[k] - A[k]) * t) for k in range(3))
        d.line([(x, (h - 4) * S), (x, h * S)], fill=col)
    finish(c, name, (w, h))

def header(name):
    w, h = 150, 57
    c = Image.new('RGBA', (w * S, h * S), BG + (255,))
    glow(c, 120 * S, 28 * S, 36 * S, A, 90)
    logo(c, 82, 9, 38)
    finish(c, name, (w, h))

os.makedirs(OUT, exist_ok=True)
sidebar('installerSidebar.bmp'); sidebar('uninstallerSidebar.bmp'); header('installerHeader.bmp')
print('готово')
