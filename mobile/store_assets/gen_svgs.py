#!/usr/bin/env python3
"""Generate the Play Store / launcher SVG sources for Quay Là Dzô (CKH-23).

Geometry and colours mirror mobile/lib/ui/wheel.dart + theme.dart.
Usage: python3 gen_svgs.py <out_dir>
"""
import math
import sys
from pathlib import Path

NAVY = "#10172A"
LIME = "#C8F05A"
CORAL = "#FF6B6B"
TEXT = "#F7F9FC"
MUTED = "#A9B5CC"
YELLOW = "#FFD60A"
SURFACE = "#1C2740"
SLATE = "#3A4766"
CYAN = "#58D6E7"
SLICES = ["#FF7A1A", "#FFD60A", "#FF5470", "#2EC4B6",
          "#4D8BFF", "#3DDC84", "#F15BB5", "#A8E063"]


def f(v):
    return f"{v:.2f}".rstrip("0").rstrip(".")


def wheel(cx, cy, r, s=1.0):
    """Wheel like _WheelPainter; s scales stroke widths (app values at r~150)."""
    n = len(SLICES)
    slice_ = 2 * math.pi / n
    out = []
    for i, col in enumerate(SLICES):
        mid = -math.pi / 2 + i * slice_
        a0, a1 = mid - slice_ / 2, mid + slice_ / 2
        x0, y0 = cx + r * math.cos(a0), cy + r * math.sin(a0)
        x1, y1 = cx + r * math.cos(a1), cy + r * math.sin(a1)
        out.append(
            f'<path d="M{f(cx)} {f(cy)} L{f(x0)} {f(y0)} A{f(r)} {f(r)} 0 0 1 {f(x1)} {f(y1)} Z" '
            f'fill="{col}" stroke="{NAVY}" stroke-width="{f(2.5 * s)}" stroke-linejoin="round"/>')
    out.append(f'<circle cx="{f(cx)}" cy="{f(cy)}" r="{f(r - 4 * s)}" fill="none" stroke="{LIME}" stroke-width="{f(8 * s)}"/>')
    out.append(f'<circle cx="{f(cx)}" cy="{f(cy)}" r="{f(r)}" fill="none" stroke="{NAVY}" stroke-width="{f(2 * s)}"/>')
    out.append(f'<circle cx="{f(cx)}" cy="{f(cy)}" r="{f(r * 0.13)}" fill="{TEXT}" stroke="{NAVY}" stroke-width="{f(4 * s)}"/>')
    return "\n  ".join(out)


def pointer(cx, top, w, h, s=1.0):
    """Coral triangle pointing down at 12 o'clock, like _PointerPainter."""
    return (f'<path d="M{f(cx - w / 2)} {f(top)} L{f(cx + w / 2)} {f(top)} L{f(cx)} {f(top + h)} Z" '
            f'fill="{CORAL}" stroke="{TEXT}" stroke-width="{f(3 * s)}" stroke-linejoin="round"/>')


def burst(cx, cy, r_in, r_out, rays, color, opacity, colors=None, skip_top=False):
    out = []
    for k in range(rays):
        a = 2 * math.pi * k / rays
        if skip_top and abs(math.sin(a) + 1) < 1e-6:
            continue
        da = math.pi / rays * 0.45
        pts = [(cx + r_in * math.cos(a - da / 3), cy + r_in * math.sin(a - da / 3)),
               (cx + r_out * math.cos(a - da), cy + r_out * math.sin(a - da)),
               (cx + r_out * math.cos(a + da), cy + r_out * math.sin(a + da)),
               (cx + r_in * math.cos(a + da / 3), cy + r_in * math.sin(a + da / 3))]
        d = "M" + " L".join(f"{f(x)} {f(y)}" for x, y in pts) + " Z"
        fill = f' fill="{colors[k % len(colors)]}"' if colors else ""
        out.append(f'<path d="{d}"{fill}/>')
    return f'<g fill="{color}" opacity="{opacity}">\n    ' + "\n    ".join(out) + "\n  </g>"


def icon_svg():
    # 512x512 full-bleed (Play adds its own mask/shadow). Wheel r=184 => s ~ 2.
    s = 2.2
    cx, cy, r = 256, 286, 196
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 512 512">
  <!-- Quay Là Dzô — Play Store icon. Original artwork for LuckyDrink (CKH-23). -->
  <rect width="512" height="512" fill="{NAVY}"/>
  {wheel(cx, cy, r, s)}
  {pointer(cx, 40, 76, 92, s)}
</svg>
'''


def foreground_svg():
    # Adaptive icon foreground: 108x108 dp canvas, everything inside the
    # central 66 dp circle (r=33 around 54,54). Transparent background.
    s = 0.36
    cx, cy, r = 54, 56.5, 27.5
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="432" height="432" viewBox="0 0 108 108">
  <!-- Quay Là Dzô — adaptive launcher foreground (108dp, safe zone r=33). CKH-23. -->
  {wheel(cx, cy, r, s)}
  {pointer(cx, 25.5, 11, 13.5, s)}
</svg>
'''


def legacy_svg():
    # Pre-API-26 launcher icon: square, navy, wheel only (no text/slot icons).
    s = 0.42
    cx, cy, r = 24, 25.6, 17.6
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="192" height="192" viewBox="0 0 48 48">
  <!-- Quay Là Dzô — legacy launcher icon (48dp). CKH-23. -->
  <rect width="48" height="48" rx="6" fill="{NAVY}"/>
  {wheel(cx, cy, r, s)}
  {pointer(cx, 4.6, 7.5, 9, s)}
</svg>
'''


def chip(x, y, label, w, fg, border):
    return (f'<rect x="{x}" y="{y}" width="{w}" height="48" rx="24" fill="{SURFACE}" stroke="{border}" stroke-width="2.5"/>\n'
            f'  <text x="{x + w / 2}" y="{y + 32}" text-anchor="middle" font-family="Roboto" font-weight="700" '
            f'font-size="22" fill="{fg}">{label}</text>')


def feature_svg():
    s = 1.9
    cx, cy, r = 262, 272, 168
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="500" viewBox="0 0 1024 500">
  <!-- Quay Là Dzô — Play Store feature graphic. Original artwork for LuckyDrink (CKH-23). Font: Roboto (Apache 2.0). -->
  <rect width="1024" height="500" fill="{NAVY}"/>
  {burst(cx, cy, r + 16, r + 150, 20, CORAL, 0.16)}
  {wheel(cx, cy, r, s)}
  {pointer(cx, 52, 66, 80, s)}
  <text x="500" y="168" font-family="Roboto" font-weight="900" font-size="88" fill="{TEXT}" letter-spacing="1">QUAY LÀ</text>
  <text x="500" y="268" font-family="Roboto" font-weight="900" font-size="104" fill="{LIME}" letter-spacing="2">DZÔ!</text>
  <text x="502" y="316" font-family="Roboto" font-weight="500" font-size="28" fill="{MUTED}">Vòng quay thử thách cho nhóm bạn</text>
  {chip(500, 344, "Chơi 1 máy", 170, TEXT, LIME)}
  {chip(684, 344, "Chung Wi-Fi · Quét QR", 270, TEXT, CYAN)}
  <text x="502" y="440" font-family="Roboto" font-weight="700" font-size="22" fill="{YELLOW}">18+ · Chơi có trách nhiệm</text>
</svg>
'''


def main():
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    (out / "icon.svg").write_text(icon_svg())
    (out / "ic_launcher_foreground.svg").write_text(foreground_svg())
    (out / "ic_launcher_legacy.svg").write_text(legacy_svg())
    (out / "feature_graphic.svg").write_text(feature_svg())


if __name__ == "__main__":
    main()
