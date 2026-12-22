from PIL import Image, ImageDraw, ImageFont
import os

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'AutoBoot', 'Assets')
os.makedirs(OUT, exist_ok=True)
FONT = r'C:/Windows/Fonts/arialbd.ttf'

def make(size):
    S = size * 4
    im = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    grad = Image.new('RGBA', (S, S))
    gd = ImageDraw.Draw(grad)
    for y in range(S):
        t = y / (S - 1)
        r = int(15 + (40 - 15) * t)
        g = int(33 + (110 - 33) * t)
        b = int(72 + (245 - 72) * t)
        gd.line([(0, y), (S, y)], fill=(r, g, b, 255))
    mask = Image.new('L', (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, S - 1, S - 1], radius=int(S * 0.225), fill=255)
    im.paste(grad, (0, 0), mask)
    d = ImageDraw.Draw(im)
    # lightning bolt
    cx, cy, u = S / 2, S * 0.36, S / 100.0
    bolt = [(cx + 7 * u, cy - 26 * u), (cx - 15 * u, cy + 3 * u), (cx - 1 * u, cy + 3 * u),
            (cx - 9 * u, cy + 26 * u), (cx + 16 * u, cy - 5 * u), (cx + 2 * u, cy - 5 * u)]
    d.polygon(bolt, fill=(255, 255, 255, 255))
    # text
    txt = 'AutoBoot'
    fs = int(S * 0.20)
    try:
        font = ImageFont.truetype(FONT, fs)
    except Exception:
        font = ImageFont.load_default()
    bb = d.textbbox((0, 0), txt, font=font)
    tw, th = bb[2] - bb[0], bb[3] - bb[1]
    d.text(((S - tw) / 2 - bb[0], S * 0.70 - bb[1]), txt, font=font, fill=(255, 255, 255, 255))
    return im.resize((size, size), Image.LANCZOS)

base = make(1024)
base.save(os.path.join(OUT, 'Icon-1024.png'))
SIZES = {
    'AppIcon60x60@2x.png': 120,
    'AppIcon60x60@3x.png': 180,
    'AppIcon76x76.png': 76,
    'AppIcon76x76@2x~ipad.png': 152,
    'AppIcon83.5x83.5@2x~ipad.png': 167,
    'AppIcon40x40@2x.png': 80,
    'AppIcon40x40@3x.png': 120,
    'AppIcon29x29@2x.png': 58,
    'AppIcon29x29@3x.png': 87,
    'AppIcon20x20@2x.png': 40,
    'AppIcon20x20@3x.png': 60,
}
for name, px in SIZES.items():
    base.resize((px, px), Image.LANCZOS).save(os.path.join(OUT, name))
print('generated', len(SIZES) + 1)
