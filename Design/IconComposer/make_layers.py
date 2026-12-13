"""Calques de l'icône de Vestora pour Icon Composer (macOS 26).

Tous sur le même canevas de 1024 × 1024 : ils se superposent sans réglage.
Écrit les SVG ici, copie dans swift/Vestora/AppIcon.icon/Assets ceux qu'utilise l'icône,
et assemble Design/Vestora-icon.svg (icône complète, pour le README).

    python3 Design/IconComposer/make_layers.py
"""
import math
import shutil
from pathlib import Path

HERE = Path(__file__).parent
ICON_ASSETS = HERE.parent.parent / "swift" / "Vestora" / "AppIcon.icon" / "Assets"
C, R, W = 512, 412, 44
HEAD = '<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">\n'


def arc(r, a0, a1):
    """Arc de cercle centré, angles en degrés (0 = droite, sens horaire)."""
    x0, y0 = C + r * math.cos(math.radians(a0)), C + r * math.sin(math.radians(a0))
    x1, y1 = C + r * math.cos(math.radians(a1)), C + r * math.sin(math.radians(a1))
    large = 1 if (a1 - a0) % 360 > 180 else 0
    return f"M {x0:.1f} {y0:.1f} A {r} {r} 0 {large} 1 {x1:.1f} {y1:.1f}"


LAYERS = {}

# Fond : référence seulement (dans l'icône, c'est le dégradé de fond d'Icon Composer)
LAYERS["1-fond.svg"] = HEAD + """  <defs>
    <linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="#4F46E5"/><stop offset="0.45" stop-color="#9333EA"/><stop offset="0.75" stop-color="#C85A9A"/><stop offset="1" stop-color="#F97316"/>
    </linearGradient>
  </defs>
  <rect width="1024" height="1024" fill="url(#bg)"/>
</svg>
"""

# Anneau en quatre quarts : vendues, détenues, en conservation, à venir
ring = HEAD + f'  <g fill="none" stroke-width="{W}" stroke-linecap="round">\n'
for a0, a1, color in [(180, 270, "#E6DCFB"), (270, 360, "#22C55E"), (0, 90, "#F59E0B"), (90, 180, "#3B82F6")]:
    ring += f'    <path d="{arc(R, a0, a1)}" stroke="{color}"/>\n'
ring += "  </g>\n"
ring += f'  <circle cx="{C}" cy="{C - R}" r="{W / 2}" fill="#9EE6C0"/>\n'
ring += f'  <circle cx="{C - R}" cy="{C}" r="{W / 2}" fill="#A9C8FB"/>\n</svg>\n'
LAYERS["2-anneau.svg"] = ring

# Pattes de la puce
pins = HEAD + '  <g fill="#FFF4D6">\n'
for x in (362, 437, 512, 587, 662):
    pins += f'    <rect x="{x - 11}" y="248" width="22" height="70" rx="11"/>\n'
    pins += f'    <rect x="{x - 11}" y="706" width="22" height="70" rx="11"/>\n'
    pins += f'    <rect x="248" y="{x - 11}" width="70" height="22" rx="11"/>\n'
    pins += f'    <rect x="706" y="{x - 11}" width="70" height="22" rx="11"/>\n'
pins += "  </g>\n</svg>\n"
LAYERS["3-pattes.svg"] = pins

# Corps de la puce, doré
LAYERS["4-puce.svg"] = HEAD + """  <defs>
    <linearGradient id="gold" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="#FEEBA0"/><stop offset="0.5" stop-color="#F4C445"/><stop offset="1" stop-color="#D9922A"/>
    </linearGradient>
  </defs>
  <rect x="290" y="290" width="444" height="444" rx="64" fill="url(#gold)"/>
  <rect x="324" y="324" width="376" height="376" rx="44" fill="none" stroke="#FFF1C2" stroke-opacity="0.85" stroke-width="8"/>
</svg>
"""

# Flèche de tendance
LAYERS["5-fleche.svg"] = HEAD + """  <g fill="none" stroke="#6B3A0E" stroke-width="50" stroke-linecap="round" stroke-linejoin="round">
    <polyline points="384,622 474,534 536,582 640,456"/>
    <polyline points="572,452 650,446 644,522"/>
  </g>
</svg>
"""

def composite():
    """Icône complète en un seul SVG (README) : calques superposés, coins arrondis comme sur macOS."""
    def inner(svg):
        body = svg.split("\n", 1)[1]
        return body.rsplit("</svg>", 1)[0]
    parts = [inner(LAYERS[name]) for name in ("1-fond.svg", "2-anneau.svg", "3-pattes.svg", "4-puce.svg", "5-fleche.svg")]
    return (HEAD + '  <clipPath id="squircle"><rect width="1024" height="1024" rx="229"/></clipPath>\n'
            + '  <g clip-path="url(#squircle)">\n' + "".join(parts) + "  </g>\n</svg>\n")


if __name__ == "__main__":
    (HERE.parent / "Vestora-icon.svg").write_text(composite(), encoding="utf-8")
    ICON_ASSETS.mkdir(parents=True, exist_ok=True)
    for name, svg in LAYERS.items():
        (HERE / name).write_text(svg, encoding="utf-8")
        if name != "1-fond.svg":
            shutil.copy(HERE / name, ICON_ASSETS / name)
