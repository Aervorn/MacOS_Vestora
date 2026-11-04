"""Fond de la fenêtre du DMG de Vestora (660 × 400 points, en 1x et 2x).

Mêmes dimensions et même placement que celui de Flux : icône de l'app centrée en (180, 200),
raccourci Applications en (480, 200), flèche entre les deux. Couleurs de l'icône de Vestora.

    python3 Design/dmg/make_background.py
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

W, H = 660, 400
HERE = Path(__file__).parent
VIOLET = (128, 52, 226)
BLUE = (52, 128, 240)
INK = (30, 22, 64)
FONTS = [
    "/System/Library/Fonts/SFNSRounded.ttf",
    "/System/Library/Fonts/SFNS.ttf",
    "/usr/share/fonts/truetype/google-fonts/Poppins-Bold.ttf",
]


def lerp(a, b, t):
    return tuple(round(x + (y - x) * t) for x, y in zip(a, b))


def glow(size, center, radius, color, alpha):
    layer = Image.new("RGBA", size, color + (0,))
    mask = Image.new("L", size, 0)
    ImageDraw.Draw(mask).ellipse(
        [center[0] - radius, center[1] - radius, center[0] + radius, center[1] + radius], fill=alpha
    )
    layer.putalpha(mask.filter(ImageFilter.GaussianBlur(radius * 0.6)))
    return layer


def render(scale):
    s = scale * 2  # suréchantillonnage, réduit à la fin
    size = (W * s, H * s)
    top, bottom = (250, 249, 255), (240, 237, 255)
    img = Image.new("RGBA", size)
    draw = ImageDraw.Draw(img)
    for y in range(size[1]):
        draw.line([(0, y), (size[0], y)], fill=lerp(top, bottom, y / size[1]) + (255,))

    img.alpha_composite(glow(size, (int(0.06 * size[0]), int(0.96 * size[1])), 220 * s, VIOLET, 46))
    img.alpha_composite(glow(size, (int(0.96 * size[0]), int(0.04 * size[1])), 220 * s, BLUE, 40))

    # Motif discret : barres montantes, rappel d'un graphique de cours
    bars = Image.new("RGBA", size, (0, 0, 0, 0))
    bd = ImageDraw.Draw(bars)
    for i, h in enumerate([34, 52, 44, 70, 92]):
        x = (548 + i * 18) * s
        bd.rounded_rectangle([x, (128 - h) * s, x + 11 * s, 128 * s], radius=4 * s,
                             fill=lerp(BLUE, VIOLET, i / 4) + (26,))
    img.alpha_composite(bars)

    # Nom en haut
    font = next((ImageFont.truetype(f, 30 * s) for f in FONTS if Path(f).exists()), ImageFont.load_default())
    draw = ImageDraw.Draw(img)
    draw.text((W * s / 2, 58 * s), "Vestora", font=font, fill=INK + (255,), anchor="ms")

    # Flèche de l'app vers Applications : courbe de Bézier quadratique, dégradé bleu → violet
    p0, p1, p2 = (262, 200), (330, 172), (398, 200)
    pts = []
    for k in range(121):
        t = k / 120
        x = (1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t * t * p2[0]
        y = (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t * t * p2[1]
        pts.append((x * s, y * s, t))
    r = 3 * s
    for x, y, t in pts:
        draw.ellipse([x - r, y - r, x + r, y + r], fill=lerp(BLUE, VIOLET, t) + (255,))
    for a, b in [((385.8, 184.2), (398, 200)), ((398, 200), (378.2, 202.7))]:
        n = 40
        for k in range(n + 1):
            t = k / n
            x = (a[0] + (b[0] - a[0]) * t) * s
            y = (a[1] + (b[1] - a[1]) * t) * s
            draw.ellipse([x - r, y - r, x + r, y + r], fill=VIOLET + (255,))

    final = img.resize((W * scale, H * scale), Image.LANCZOS).convert("RGB")
    name = "background.png" if scale == 1 else f"background@{scale}x.png"
    final.save(HERE / name, dpi=(72 * scale, 72 * scale))


if __name__ == "__main__":
    render(1)
    render(2)
