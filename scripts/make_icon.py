"""Draws the GRAFT app icon: the Kemer mark (last photo as a thin arch, today as the solid arch) on green.
Run: python3 scripts/make_icon.py  ->  Graft/Assets.xcassets/AppIcon.appiconset/AppIcon.png (1024x1024, no alpha)."""
from pathlib import Path
from PIL import Image, ImageDraw

S = 4                      # supersampling
N = 1024 * S
GREEN = (47, 75, 60)       # #2F4B3C
PAPER = (245, 242, 236)    # #F5F2EC
GHOST = tuple(round(p * 0.55 + g * 0.45) for p, g in zip(PAPER, GREEN))
K = 11 * S                 # mark units -> pixels
OX, OY = 512 * S - 31 * K, 512 * S - 33 * K


def arch(draw, left, top, right, bottom, fill):
    """An arch in mark units: a semicircle on top of a rectangle."""
    r = (right - left) / 2
    x0, x1 = OX + left * K, OX + right * K
    ytop, ybot = OY + top * K, OY + bottom * K
    draw.pieslice([x0, ytop, x1, ytop + 2 * r * K], 180, 360, fill=fill)
    draw.rectangle([x0, ytop + r * K, x1, ybot], fill=fill)


img = Image.new("RGB", (N, N), GREEN)
d = ImageDraw.Draw(img)
h = 1.7  # half stroke width in mark units
arch(d, 10 - h, 10 - h, 46 + h, 52 + h, GHOST)   # ghost arch outline: outer
arch(d, 10 + h, 10 + h, 46 - h, 52 - h, GREEN)   # ...inner cut
arch(d, 18, 16, 54, 58, PAPER)                   # today's arch, solid
out = Path(__file__).resolve().parent.parent / "Graft/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
img.resize((1024, 1024), Image.LANCZOS).save(out, optimize=True)
print(out)
