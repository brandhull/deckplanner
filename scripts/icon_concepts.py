#!/usr/bin/env python3
"""Writes Design/concepts/{a,b,c}.svg and a contact sheet. Run from the project folder."""
import math
HAND = ("M100,44 A32,32 0 0 1 164,44 L164,150 A26,26 0 0 1 216,150 L216,166 A26,26 0 0 1 268,166 "
        "L268,184 A26,26 0 0 1 320,184 L320,260 C320,330 270,370 210,370 L130,370 C110,370 96,360 86,344 "
        "L28,248 A22,22 0 0 1 64,224 L100,262 Z")
LINES = "M164,150 V236 M216,168 V236 M268,186 V236"
STOPS = ('<stop offset="0" stop-color="#1F4090"/><stop offset="0.35" stop-color="#1A3379"/>'
         '<stop offset="0.75" stop-color="#132660"/><stop offset="1" stop-color="#101B4C"/>')
INK = "#F4F1EA"

def svg(n, tile, hand, extras="", sw=34, fit=(512,512,1.0)):
    """tile: (cx,cy,size,rot,filled)  hand: (tipX,tipY,scale,rot)"""
    cx, cy, size, trot, filled = tile
    X, Y, S, A = hand
    r = size * 0.22
    fill = f'fill="{INK}"' if filled else f'fill="{INK}" fill-opacity="0.08"'
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
<defs>
<linearGradient id="bg" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="1024" y2="1024">{STOPS}</linearGradient>
<linearGradient id="bgh" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="1024" y2="1024"
  gradientTransform="translate(132,8) scale({1/S:.5f}) rotate({-A}) translate({-X},{-Y})">{STOPS}</linearGradient>
</defs>
<rect width="1024" height="1024" fill="url(#bg)"/>
<g transform="translate(512,512) scale({fit[2]}) translate({-fit[0]},{-fit[1]})">
<g stroke="{INK}" stroke-width="{sw}" stroke-linecap="round" stroke-linejoin="round" fill="none">
  <rect x="{cx-size/2}" y="{cy-size/2}" width="{size}" height="{size}" rx="{r}" {fill} transform="rotate({trot} {cx} {cy})"/>
  {extras}
  <g transform="translate({X},{Y}) rotate({A}) scale({S}) translate(-132,-8)" stroke-width="{sw/S:.2f}">
    <path d="{HAND}" fill="url(#bgh)"/><path d="{LINES}"/>
  </g>
</g>
</g>
</svg>
'''

def ripples(x, y, rot, radii):
    out = ""
    for r in radii:
        a0, a1 = math.radians(rot - 90 - 55), math.radians(rot - 90 + 55)
        p = lambda a: (x + r * math.cos(a), y + r * math.sin(a))
        (x0, y0), (x1, y1) = p(a0), p(a1)
        out += f'<path d="M{x0:.1f},{y0:.1f} A{r},{r} 0 0 1 {x1:.1f},{y1:.1f}" stroke-width="26"/>'
    return out

opts = {
  # A: tilted key, hand tip in the middle of it, body hanging out the lower right
  "a": svg("a", (450, 430, 380, -9, False), (470, 455, 1.2, -17), fit=(524,540,1.0)),
  # B: pressed (solid) key, hand tip on its lower-right edge, tap arcs on the key
  "b": svg("b", (440, 420, 400, -9, True), (545, 520, 1.2, -17), fit=(536,564,0.84)),
  # C: big hand, small key peeking out behind it, hand tip on the key's corner
  "c": svg("c", (400, 390, 300, -9, False), (455, 435, 1.55, -17),
           ripples(455, 435, -17, [78, 124]), fit=(539,590,0.86)),
}
for k, v in opts.items():
    open(f"Design/concepts/deckplanner-{k}.svg", "w").write(v)

sheet = '<svg xmlns="http://www.w3.org/2000/svg" width="1560" height="540" viewBox="0 0 1560 540"><rect width="1560" height="540" fill="#ececef"/>'
for i, k in enumerate("abc"):
    body = opts[k].split("\n", 1)[1].rsplit("</svg>", 1)[0]
    sheet += f'<clipPath id="c{k}"><rect width="1024" height="1024" rx="230"/></clipPath>'
    sheet += f'<g transform="translate({30+i*510},30) scale(0.4688)"><g clip-path="url(#c{k})">{body}</g></g>'
sheet += "</svg>"
open("Design/concepts/sheet.svg", "w").write(sheet)
