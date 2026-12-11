#!/usr/bin/env python3
"""Traces the centerline of a light-on-dark line drawing (the tapping-finger reference) into SVG paths.
Usage: trace_hand.py reference.png out.json   (pure Python, no dependencies)"""
import sys, zlib, struct, json, math

def read_png(path):
    d = open(path, "rb").read()
    assert d[:8] == b"\x89PNG\r\n\x1a\n"
    pos, idat, w, h, ct = 8, b"", 0, 0, 0
    while pos < len(d):
        n, t = struct.unpack(">I4s", d[pos:pos+8]); body = d[pos+8:pos+8+n]; pos += 12 + n
        if t == b"IHDR": w, h, bd, ct = struct.unpack(">IIBB", body[:10])
        elif t == b"IDAT": idat += body
    ch = {0:1, 2:3, 4:2, 6:4}[ct]; raw = zlib.decompress(idat); stride = w*ch
    rows, prev, i = [], bytearray(stride), 0
    for _ in range(h):
        f = raw[i]; line = bytearray(raw[i+1:i+1+stride]); i += 1+stride
        for x in range(stride):
            a = line[x-ch] if x >= ch else 0; b = prev[x]; c = prev[x-ch] if x >= ch else 0
            if f == 1: line[x] = (line[x]+a) & 255
            elif f == 2: line[x] = (line[x]+b) & 255
            elif f == 3: line[x] = (line[x]+(a+b)//2) & 255
            elif f == 4:
                p = a+b-c; pa, pb, pc = abs(p-a), abs(p-b), abs(p-c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        rows.append(line); prev = line
    g = [[0]*w for _ in range(h)]
    for y in range(h):
        for x in range(w):
            px = rows[y][x*ch:(x+1)*ch]
            lum = px[0] if ch < 3 else (px[0]+px[1]+px[2])//3
            a = px[-1] if ch in (2, 4) else 255
            g[y][x] = lum * a // 255
    return w, h, g

def upsample(g, w, h, k):
    W, H = w*k, h*k
    out = [[0.0]*W for _ in range(H)]
    for Y in range(H):
        fy = min(h-1.001, max(0, (Y+0.5)/k-0.5)); y0 = int(fy); ty = fy-y0
        for X in range(W):
            fx = min(w-1.001, max(0, (X+0.5)/k-0.5)); x0 = int(fx); tx = fx-x0
            out[Y][X] = (g[y0][x0]*(1-tx)*(1-ty)+g[y0][x0+1]*tx*(1-ty)+g[y0+1][x0]*(1-tx)*ty+g[y0+1][x0+1]*tx*ty)
    return W, H, out

def contours(f, W, H, thr):
    """Marching squares with linear interpolation. Returns closed loops of (x, y) in field pixels."""
    def interp(p, q, vp, vq):
        t = (thr - vp)/(vq - vp) if vq != vp else 0.5
        return (p[0]+(q[0]-p[0])*t, p[1]+(q[1]-p[1])*t)
    segs = {}
    def key(pt): return (round(pt[0], 4), round(pt[1], 4))
    adj = {}
    def add(a, b):
        ka, kb = key(a), key(b)
        adj.setdefault(ka, []).append(kb); adj.setdefault(kb, []).append(ka)
    for y in range(H-1):
        for x in range(W-1):
            v = [f[y][x], f[y][x+1], f[y+1][x+1], f[y+1][x]]
            c = [(x, y), (x+1, y), (x+1, y+1), (x, y+1)]
            idx = sum((1 << i) for i in range(4) if v[i] > thr)
            if idx in (0, 15): continue
            e = {0: interp(c[0], c[1], v[0], v[1]), 1: interp(c[1], c[2], v[1], v[2]),
                 2: interp(c[3], c[2], v[3], v[2]), 3: interp(c[0], c[3], v[0], v[3])}
            table = {1:[(3,0)],2:[(0,1)],3:[(3,1)],4:[(1,2)],6:[(0,2)],7:[(3,2)],8:[(2,3)],9:[(0,2)],11:[(1,2)],12:[(1,3)],13:[(0,1)],14:[(3,0)]}
            if idx in (5, 10):
                avg = sum(v)/4
                if (idx == 5) == (avg > thr): pairs = [(3,0),(1,2)]
                else: pairs = [(0,1),(2,3)]
            else: pairs = table[idx]
            for a, b in pairs: add(e[a], e[b])
    loops, used = [], set()
    for start in adj:
        if start in used: continue
        loop, prev, cur = [start], None, start
        used.add(start)
        while True:
            nxt = [n for n in adj[cur] if n != prev and n not in used]
            if not nxt: break
            prev, cur = cur, nxt[0]; used.add(cur); loop.append(cur)
        if len(loop) > 12: loops.append(loop)
    return loops

def smooth(path, r=3):
    n = len(path); out = []
    for i in range(n):
        xs = [path[(i+j) % n] for j in range(-r, r+1)]
        out.append((sum(p[0] for p in xs)/len(xs), sum(p[1] for p in xs)/len(xs)))
    return out

def rdp(p, eps):
    if len(p) < 3: return p
    x1, y1 = p[0]; x2, y2 = p[-1]
    dx, dy = x2-x1, y2-y1; L = math.hypot(dx, dy) or 1
    best, idx = 0, 0
    for i in range(1, len(p)-1):
        dist = abs(dy*(p[i][0]-x1) - dx*(p[i][1]-y1))/L
        if dist > best: best, idx = dist, i
    if best > eps: return rdp(p[:idx+1], eps)[:-1] + rdp(p[idx:], eps)
    return [p[0], p[-1]]

def closed_cubic(pts):
    n = len(pts)
    s = f"M{pts[0][0]:.2f},{pts[0][1]:.2f}"
    for i in range(n):
        p0, p1, p2, p3 = pts[(i-1) % n], pts[i], pts[(i+1) % n], pts[(i+2) % n]
        c1 = (p1[0]+(p2[0]-p0[0])/6, p1[1]+(p2[1]-p0[1])/6)
        c2 = (p2[0]-(p3[0]-p1[0])/6, p2[1]-(p3[1]-p1[1])/6)
        s += f" C{c1[0]:.2f},{c1[1]:.2f} {c2[0]:.2f},{c2[1]:.2f} {p2[0]:.2f},{p2[1]:.2f}"
    return s + "Z"

def main(src, dst):
    w, h, g = read_png(src)
    K = 4
    W, H, up = upsample(g, w, h, K)
    mx = max(max(r) for r in up)
    loops = contours(up, W, H, mx*0.5)
    out = []
    for lp in loops:
        pts = [((x+0.5)/K, (y+0.5)/K) for x, y in lp]
        xs = [p[0] for p in pts]; ys = [p[1] for p in pts]
        out.append({"bbox": [min(xs), min(ys), max(xs), max(ys)], "n": len(pts), "pts": pts})
        print("loop", len(pts), [round(v, 1) for v in out[-1]["bbox"]])
    json.dump({"w": w, "h": h, "loops": out}, open(dst, "w"))

main(sys.argv[1], sys.argv[2])
