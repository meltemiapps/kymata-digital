#!/usr/bin/env python3
"""Writes the colour sets and the app icon into the asset catalogue."""
import json, math, pathlib
from PIL import Image, ImageDraw, ImageFilter
A = pathlib.Path(__file__).parent.parent / "App/Resources/Assets.xcassets"
INFO = {"author": "xcode", "version": 1}
def write(d, o): d.mkdir(parents=True, exist_ok=True); (d / "Contents.json").write_text(json.dumps(o, indent=2) + "\n")
write(A, {"info": INFO})
# light, dark, light high contrast, dark high contrast
C = {
 "abyss": ("#062335",) * 4, "deepAegean": ("#0A4F70", "#0A4F70", "#083F5A", "#0A4F70"), "midAegean": ("#1278A8",) * 4,
 "foam": ("#59C7EB", "#59C7EB", "#8ADBF5", "#8ADBF5"),
 "canvas": ("#E9F2F7", "#041A28", "#FFFFFF", "#000000"), "canvasTop": ("#CFE4EF", "#0A3A54", "#FFFFFF", "#000000"),
 "surface": ("#FFFFFF", "#0B3044", "#FFFFFF", "#062335"), "ink": ("#062335", "#F1F9FD", "#000000", "#FFFFFF"),
 "inkSoft": ("#3D5D70", "#A9C9D9", "#1C3A4B", "#DDEFF7"), "accent": ("#0A5F88", "#59C7EB", "#083F5A", "#8ADBF5"),
 "onAir": ("#FF6B5E",) * 4, "onAirDeep": ("#B3261E",) * 4,
}
def comp(h): return {"color-space": "srgb", "components": {"alpha": "1.000", **{k: f"0x{h[i:i+2]}" for k, i in (("red", 1), ("green", 3), ("blue", 5))}}}
DARK = {"appearance": "luminosity", "value": "dark"}; HIGH = {"appearance": "contrast", "value": "high"}
for n, v in C.items():
    cols = []
    for h, a in zip(v, ([], [DARK], [HIGH], [DARK, HIGH])):
        c = {"idiom": "universal", "color": comp(h)}
        if a: c["appearances"] = a
        cols.append(c)
    write(A / f"{n}.colorset", {"colors": cols, "info": INFO})

# Icon: a voice wave that rises out of the sea and settles back into it.
S = 2048
def lerp(a, b, t): return tuple(round(x + (y - x) * t) for x, y in zip(a, b))
def rgb(h): return tuple(int(h[i:i+2], 16) for i in (1, 3, 5))
def wave(phase, amp, base):
    pts = []
    for x in range(-60, S + 61, 4):
        u = (x - S / 2) / (S / 2)
        env = math.exp(-(u * 1.75) ** 2)
        pts.append((x, base + amp * env * math.sin(u * 8.2 + phase)))
    return pts
def icon(top, bottom, strokes, name):
    im = Image.new("RGB", (S, S)); d = ImageDraw.Draw(im)
    for y in range(S): d.line([(0, y), (S, y)], fill=lerp(rgb(top), rgb(bottom), y / S))
    for phase, amp, w, col, op in strokes:
        layer = Image.new("L", (S, S), 0); ld = ImageDraw.Draw(layer); pts = wave(phase, amp, S / 2)
        ld.line(pts, fill=round(255 * op), width=w, joint="curve")
        for p in pts: ld.ellipse([p[0] - w / 2, p[1] - w / 2, p[0] + w / 2, p[1] + w / 2], fill=round(255 * op))
        im.paste(Image.new("RGB", (S, S), rgb(col)), mask=layer)
    d = A / "AppIcon.appiconset"; d.mkdir(parents=True, exist_ok=True)
    im.resize((1024, 1024), Image.LANCZOS).save(d / name)
icon("#1278A8", "#062335", [(1.57 + 0.9, 420, 46, "#59C7EB", .35), (1.57 - 0.45, 520, 54, "#59C7EB", .6), (1.57, 620, 92, "#FFFFFF", 1)], "icon.png")
icon("#0A3A54", "#03111B", [(1.57 + 0.9, 420, 46, "#59C7EB", .3), (1.57 - 0.45, 520, 54, "#59C7EB", .5), (1.57, 620, 92, "#D9F3FC", 1)], "icon-dark.png")
icon("#000000", "#000000", [(1.57 + 0.9, 420, 46, "#FFFFFF", .3), (1.57 - 0.45, 520, 54, "#FFFFFF", .5), (1.57, 620, 92, "#FFFFFF", 1)], "icon-tinted.png")
im = lambda f, a=None: {"filename": f, "idiom": "universal", "platform": "ios", "size": "1024x1024", **({"appearances": [{"appearance": "luminosity", "value": a}]} if a else {})}
write(A / "AppIcon.appiconset", {"images": [im("icon.png"), im("icon-dark.png", "dark"), im("icon-tinted.png", "tinted")], "info": INFO})
