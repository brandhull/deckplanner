#!/usr/bin/env python3
"""Builds Design/deckplanner-icon-source.svg from loops.json (made by trace_hand.py): the traced hand
plus a partly drawn Stream Deck key where the reference has its tap arc."""
import json, sys, math
sys.path.insert(0, "scripts")
import importlib.util
spec = importlib.util.spec_from_file_location("trace", "scripts/trace_hand.py")
src = open("scripts/trace_hand.py").read().rsplit("main(sys.argv[1], sys.argv[2])", 1)[0]
ns = {}; exec(compile(src, "trace", "exec"), ns)
data = json.load(open(sys.argv[1]))
S = 6.2                       # reference px -> icon px
TX, TY = 96, 93           # centres the whole mark
INK = "#F4F1EA"

paths = []
for lp in data["loops"]:
    x0, y0, x1, y1 = lp["bbox"]
    if x1 < 75 and y1 < 60: continue          # the reference's tap arc: replaced by the key
    pts = ns["smooth"](ns["smooth"](ns["smooth"](lp["pts"], 6), 6), 6)
    far = max(range(len(pts)), key=lambda i: math.hypot(pts[i][0]-pts[0][0], pts[i][1]-pts[0][1]))
    a = ns["rdp"](pts[:far+1], 0.05); b = ns["rdp"](pts[far:] + [pts[0]], 0.05)
    pts = a[:-1] + b[:-1]
    paths.append(ns["closed_cubic"](pts))

# The key: left/top/right edges and the bottom-left corner, open where the finger and fingers are.
L, T, R, B, r = 24.5, 18.5, 71.0, 62.0, 12.5
key = (f"M{R},44 L{R},{T+r} A{r},{r} 0 0 0 {R-r},{T} L{L+r},{T} A{r},{r} 0 0 0 {L},{T+r} "
       f"L{L},{B-r} A{r},{r} 0 0 0 {L+r},{B} L{L+r+3},{B}")
cx, cy = (L+R)/2, (T+B)/2
svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
<!-- Tapping finger traced from the reference image, its tap arc swapped for a partly drawn Stream Deck key. Same deep blue gradient and off-white round-ended line art as Emerson, Basecomp, Jim and Relay. Regenerate with scripts/trace_hand.py + scripts/build_icon_svg.py -->
<defs><linearGradient id="bg" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="1024" y2="1024">
<stop offset="0" stop-color="#1F4090"/><stop offset="0.35" stop-color="#1A3379"/><stop offset="0.75" stop-color="#132660"/><stop offset="1" stop-color="#101B4C"/></linearGradient></defs>
<rect width="1024" height="1024" fill="url(#bg)"/>
<g transform="translate({TX},{TY}) scale({S})">
  <path d="{" ".join(paths)}" fill="{INK}" fill-rule="evenodd"/>
  <path d="{key}" transform="rotate(-7 {cx} {cy})" fill="none" stroke="{INK}" stroke-width="6.4" stroke-linecap="round" stroke-linejoin="round"/>
</g>
</svg>
'''
open("Design/deckplanner-icon-source.svg", "w").write(svg)
