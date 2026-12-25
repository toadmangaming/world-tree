"""The villagers, built from code.

Run: python tools/blender/people.py <out_dir> [name ...]
(needs the `bpy` module, or use: blender --background --python tools/blender/people.py -- <out_dir>)

Sizes match the old in-game bodies: about 1.45 m tall, hands near x=0.25, z=0.72, so the things
villagers carry still sit in their hands.
"""
import math
import os
import sys


sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import Model, Tint, V, shade, mix, clear_scene, export_glb  # noqa: E402 (imports bpy first)
from mathutils import Vector  # noqa: E402

LEATHER = (0.36, 0.23, 0.13)
BOOT = (0.22, 0.14, 0.09)
WOOD = (0.52, 0.37, 0.21)
IRON = (0.42, 0.43, 0.47)
STEEL = (0.66, 0.68, 0.72)
LINEN = (0.88, 0.84, 0.74)
STRAW = (0.86, 0.71, 0.38)
BRASS = (0.80, 0.62, 0.26)


def ring(z, rx, ry, n=16, y=0.0, x=0.0, fold=0.0, folds=7, phase=0.0):
    pts = []
    for k in range(n):
        a = 2 * math.pi * k / n
        w = 1.0 + fold * math.sin(a * folds + phase)
        pts.append(V(x + math.cos(a) * rx * w, y + math.sin(a) * ry * w, z))
    return pts


def legs(m, p):
    hose = p["hose"]
    for s in (-1, 1):
        x = s * 0.075
        if not p["long"]:
            m.tube([V(x, 0.0, 0.66), V(x * 1.05, -0.01, 0.37), V(x * 1.05, 0.012, 0.2), V(x * 1.05, 0.005, 0.09)],
                   [0.072, 0.05, 0.052, 0.04], hose, n=8)
        # Boot: a rounded foot with a sole and a turned-down top.
        bx = x * 1.1
        m.loft([ring(0.0, 0.056, 0.105, 12, -0.028, bx), ring(0.018, 0.058, 0.108, 12, -0.028, bx)],
               shade(BOOT, 0.6))
        m.loft([ring(0.018, 0.055, 0.104, 12, -0.028, bx), ring(0.055, 0.053, 0.098, 12, -0.027, bx),
                ring(0.085, 0.047, 0.06, 12, -0.002, bx), ring(0.17, 0.049, 0.053, 12, 0.005, bx)],
               BOOT, cap_start=False)
        if not p["long"]:
            m.loft([ring(0.155, 0.056, 0.06, 12, 0.005, bx), ring(0.185, 0.057, 0.061, 12, 0.005, bx)],
                   shade(BOOT, 1.35))


def body(m, p):
    """Tunic or gown, shoulders, belt and collar."""
    cloth = p["cloth"]
    trim = p.get("trim", shade(cloth, 0.72))
    wide = p.get("wide", 1.0)
    if p["long"]:
        hem, rx, ry, fold = 0.1, 0.215, 0.17, 0.07
        rings = [ring(hem, rx, ry, 20, fold=fold), ring(hem + 0.045, rx * 0.98, ry * 0.98, 20, fold=fold),
                 ring(0.42, 0.175, 0.138, 20, fold=fold * 0.7), ring(0.66, 0.145, 0.112, 20, fold=0.02),
                 ring(0.76, 0.122 * wide, 0.093 * wide, 20)]
    else:
        hem, rx, ry, fold = 0.47, 0.178, 0.135, 0.06
        rings = [ring(hem, rx, ry, 20, fold=fold), ring(hem + 0.04, rx * 0.97, ry * 0.97, 20, fold=fold),
                 ring(0.62, 0.15, 0.115, 20, fold=fold * 0.5), ring(0.7, 0.138, 0.107, 20, fold=0.02),
                 ring(0.76, 0.134 * wide, 0.102 * wide, 20)]
    m.loft(rings, [trim] + [cloth] * (len(rings) - 2), cap_end=False)
    chest = 1.0 if not p["female"] else 0.93
    m.loft([ring(0.76, rings[-1][0].x, rings[-1][5].y, 20),
            ring(0.90, 0.148 * wide * chest, 0.11 * wide, 20, -0.004),
            ring(0.99, 0.168 * wide * chest, 0.116 * wide, 20, -0.006),
            ring(1.06, 0.172 * wide * chest, 0.102 * wide, 20),
            ring(1.105, 0.13 * wide, 0.082, 20),
            ring(1.13, 0.062, 0.058, 20)], cloth, cap_start=False)
    # Collar.
    m.loft([ring(1.112, 0.075, 0.07, 14), ring(1.142, 0.06, 0.058, 14)], p.get("collar", trim), cap_start=False)
    # Belt with a buckle.
    brx = 0.142 if p["long"] else 0.15
    belt = p.get("belt", LEATHER)
    m.loft([ring(0.722, brx * wide, 0.112 * wide, 20), ring(0.772, (brx - 0.01) * wide, 0.104 * wide, 20)],
           belt, cap_start=False, cap_end=False)
    m.box(V(0, -0.117 * wide, 0.747), (0.05, 0.018, 0.045), BRASS, bevel=0.006)
    m.box(V(0, -0.127 * wide, 0.747), (0.024, 0.01, 0.022), shade(belt, 0.7))
    m.box(V(0.012, -0.12 * wide, 0.69), (0.028, 0.012, 0.085), belt, bevel=0.004)


def arm_points(s, p):
    wide = p.get("wide", 1.0)
    shoulder = V(s * 0.11 * wide, 0.0, 1.052)
    upper = V(s * 0.182 * wide, 0.003, 1.035)
    elbow = V(s * 0.23 * wide, 0.018, 0.875)
    wrist = V(s * 0.248 * wide, -0.052, 0.755)
    if p.get("raised") == s:  # Holding something up.
        elbow = V(s * 0.29 * wide, -0.02, 0.96)
        wrist = V(s * 0.285 * wide, -0.11, 1.13)
    return shoulder, upper, elbow, wrist


def arms(m, p):
    cloth = p.get("sleeve", shade(p["cloth"], 0.9))
    skin = p["skin"]
    for s in (-1, 1):
        sh, up, el, wr = arm_points(s, p)
        if p.get("bare_arms"):
            m.tube([sh, up, up.lerp(el, 0.45), el], [0.05, 0.06, 0.052, 0.047], cloth, n=10, cap_start=False)
            m.tube([el + V(s * 0.001, 0, 0.012), el + V(s * 0.002, -0.006, -0.015)], [0.054, 0.052],
                   shade(cloth, 1.15), n=10)  # Rolled cuff.
            m.tube([el, el.lerp(wr, 0.35), wr], [0.042, 0.043, 0.029], skin, n=9)
        else:
            flare = 1.5 if p["long"] and p.get("wide_sleeves") else 1.0
            m.tube([sh, up, up.lerp(el, 0.45), el, el.lerp(wr, 0.55), wr], [0.05, 0.06, 0.05, 0.046, 0.043 * flare, 0.035 * flare],
                   cloth, n=10, cap_start=False)
            m.tube([wr.lerp(el, 0.14), wr.lerp(el, -0.02)], [0.042 * flare, 0.042 * flare], p.get("trim", shade(cloth, 0.75)), n=10)
        hand(m, wr, (wr - el).normalized(), s, skin)


def hand(m, wrist, d, s, skin):
    """Palm, curled fingers and a thumb."""
    c = wrist + d * 0.033
    rot = d.to_track_quat('-Z', 'Y').to_matrix()
    m.box(c, (0.032, 0.056, 0.06), skin, rot=rot, bevel=0.012)
    tip = c + d * 0.036
    m.box(tip + V(-s * 0.009, 0, 0), (0.026, 0.052, 0.034), shade(skin, 0.95), rot=rot, bevel=0.009)
    m.tube([c + V(-s * 0.008, -0.022, 0.012), c + V(-s * 0.018, -0.036, -0.012), c + V(-s * 0.022, -0.034, -0.032)],
           [0.014, 0.012, 0.009], skin, n=6)


HEAD = V(0, -0.006, 1.265)


def head(m, p):
    skin = p["skin"]
    child = p.get("child")
    m.tube([V(0, 0.004, 1.11), V(0, -0.002, 1.19)], [0.047, 0.045], skin, n=10, cap_start=False)

    def jaw(d):
        low = max(0.0, -d.z)
        narrow = 1.0 - (0.34 if p["female"] or child else 0.2) * low ** 1.6
        front = 1.0 - (0.08 if d.y < 0 else 0.0) * max(0.0, d.z)
        return V(narrow, front * (1.0 - 0.1 * low ** 2), 1.0)

    m.blob(HEAD, (0.108, 0.112, 0.128), skin, nu=18, nv=14, deform=jaw)
    face_y = HEAD.y - 0.104
    m.casts = False  # Features are tiny: baked shadow from them reads as dirt.
    for s in (-1, 1):
        x = s * 0.04
        m.blob(V(x, face_y + 0.002, 1.277), (0.016, 0.008, 0.01), (0.88, 0.84, 0.79), nu=10, nv=6)
        m.blob(V(x * 0.97, face_y - 0.006, 1.276), (0.009, 0.006, 0.0095), p.get("eyes", (0.2, 0.13, 0.08)), nu=8, nv=6)
        m.tube([V(x - s * 0.022, face_y - 0.004, 1.298), V(x, face_y - 0.009, 1.305), V(x + s * 0.024, face_y + 0.002, 1.299)],
               [0.0042, 0.005, 0.0028], p.get("brow", shade(p["hair"], 0.85)), n=5)
        # Ears.
        m.blob(V(s * 0.107, 0.004, 1.262), (0.016, 0.022, 0.033), shade(skin, 0.95), nu=8, nv=6)
    # Nose: bridge and tip.
    m.tube([V(0, face_y - 0.002, 1.283), V(0, face_y - 0.018, 1.247)], [0.0075, 0.012], skin, n=8)
    m.blob(V(0, face_y - 0.019, 1.244), (0.0155, 0.012, 0.0115), mix(skin, (0.85, 0.45, 0.38), 0.12), nu=9, nv=6)
    m.tube([V(-0.024, face_y + 0.006, 1.213), V(0, face_y - 0.004, 1.208), V(0.024, face_y + 0.006, 1.213)],
           [0.0035, 0.0065, 0.0035], mix(skin, (0.62, 0.25, 0.22), 0.55), n=5)
    m.casts = True
    hair(m, p)
    if p.get("beard"):
        beard(m, p)


def smooth(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def hair(m, p):
    style = p.get("hair_style", "short")
    col = p["hair"]
    def hem(x, y):
        front = max(0.0, -y)  # 1 straight ahead
        back = max(0.0, y)
        if style == "bald":  # Only reached for the fringe round the back.
            return -0.45
        if style == "short":
            return -0.05 - 0.4 * back + 0.62 * smooth(0.35, 0.75, front)
        side = -0.5 - 0.25 * back
        brow = 0.72 - 0.42 * smooth(0.0, 0.75, abs(x))  # Parted in the middle, swept to the temples.
        return side + (brow - side) * smooth(0.3, 0.7, front)

    def lumpy(d):
        k = 1.0 + 0.045 * math.sin(d.x * 23 + d.z * 7) + 0.035 * math.sin(d.y * 19 - d.z * 17)
        return V(k, k, k)

    if style == "bald":
        m.tube([HEAD + V(math.cos(a) * 0.108, math.sin(a) * 0.112, -0.02) for a in
                [math.pi * (-0.05 + 1.1 * k / 10) for k in range(11)]],
               [0.006] + [0.022] * 9 + [0.006], col, n=7)
    else:
        m.cap(HEAD + V(0, 0.006, 0.006), (0.119, 0.123, 0.139), col, hem, deform=lumpy)
    if style == "long":
        for s in (-1, 1):
            m.tube([V(s * 0.095, -0.03, 1.31), V(s * 0.115, -0.015, 1.2), V(s * 0.108, -0.01, 1.08), V(s * 0.085, -0.055, 1.02)],
                   [0.03, 0.036, 0.028, 0.008], col, n=7, squash=0.7)
        m.tube([V(0, 0.08, 1.3), V(0, 0.115, 1.17), V(0, 0.105, 1.03), V(0, 0.11, 0.95)],
               [0.09, 0.098, 0.075, 0.01], col, n=12, squash=0.45)
    if style == "bun":
        m.blob(V(0, 0.125, 1.245), (0.058, 0.05, 0.056), shade(col, 0.95), nu=12, nv=8, deform=lumpy)
    if style == "short":
        m.tube([V(-0.085, -0.075, 1.345), V(-0.02, -0.112, 1.366), V(0.06, -0.098, 1.352), V(0.092, -0.06, 1.33)],
               [0.012, 0.026, 0.022, 0.008], col, n=7, squash=0.6)


def beard(m, p):
    col = p.get("beard_color", p["hair"])
    long = p.get("beard") == "long"

    def shape(d):
        k = 1.0 + 0.06 * math.sin(d.x * 21) * max(0.0, -d.z)
        drop = 1.0 + (1.1 if long else 0.25) * max(0.0, -d.z - 0.35)
        return V(k, k, drop)

    m.blob(V(0, -0.028, 1.215), (0.092, 0.096, 0.075), col, nu=18, nv=12, deform=shape,
           keep=lambda d: d.y < 0.25 and d.z < 0.12 and not (d.y < -0.7 and d.z > -0.05 and abs(d.x) < 0.3))
    for s in (-1, 1):  # Moustache.
        m.tube([V(0, -0.127, 1.226), V(s * 0.028, -0.124, 1.219), V(s * 0.052, -0.106, 1.197)],
               [0.011, 0.01, 0.003], col, n=6)


# ---- clothing extras ----

def apron(m, p, col, bib=True, top=1.02, bottom=0.34):
    wide = p.get("wide", 1.0)
    y_at = [(bottom, -0.168, 0.12), (0.5, -0.15, 0.105), (0.7, -0.122, 0.09), (0.775, -0.114, 0.088)]
    if bib:
        y_at += [(0.9, -0.124, 0.075), (top, -0.129, 0.062)]
    if not p["long"]:
        y_at = [(z, y - (0.012 if z < 0.6 else 0), w) for z, y, w in y_at]
    rings = []
    for z, y, w in y_at:
        w *= wide
        y *= wide
        front = [V(w * t, y + 0.038 * t * t, z) for t in (-1, -0.6, -0.2, 0.2, 0.6, 1)]
        back = [q + V(0, 0.013, 0) for q in reversed(front)]
        rings.append(front + back)
    m.loft(rings, col)
    if bib:
        for s in (-1, 1):
            m.tube([V(s * 0.045 * wide, -0.133 * wide, top), V(s * 0.065, -0.1, 1.11), V(s * 0.058, 0.0, 1.135)],
                   [0.01, 0.01, 0.01], shade(col, 0.85), n=5)


def cloak(m, p, col, hood=True):
    def back(z, rx, ry, fold=0.0, arc=1.28):
        pts, inner = [], []
        n = 15
        for k in range(n):
            a = math.pi * 0.5 + arc * math.pi * (k / (n - 1) - 0.5)
            w = 1.0 + fold * math.sin(k * 2.1)
            pts.append(V(math.cos(a) * rx * w, math.sin(a) * ry * w, z))
            inner.append(V(math.cos(a) * (rx * w - 0.014), math.sin(a) * (ry * w - 0.014), z))
        return pts + inner[::-1]

    m.loft([back(0.2, 0.25, 0.22, 0.09), back(0.5, 0.22, 0.18, 0.08), back(0.82, 0.19, 0.145, 0.04),
            back(1.02, 0.215, 0.135), back(1.11, 0.165, 0.115, arc=1.45), back(1.15, 0.09, 0.085, arc=1.6)], col)
    m.box(V(0, -0.115, 1.09), (0.035, 0.018, 0.035), BRASS, bevel=0.008)
    for s in (-1, 1):
        m.tube([V(0, -0.108, 1.09), V(s * 0.08, -0.095, 1.1), V(s * 0.14, -0.04, 1.105)], [0.012, 0.014, 0.016], col, n=6)
    if hood:
        def hem(x, y):
            side = -0.72
            return side + (0.66 - side) * smooth(0.3, 0.68, max(0.0, -y))

        m.cap(HEAD + V(0, 0.014, 0.012), (0.138, 0.145, 0.16), col, hem, nv=11,
              deform=lambda d: V(1, 1.0 + 0.3 * max(0.0, d.y) * max(0.0, 0.6 - abs(d.z)), 1))


def straw_hat(m):
    def brim(z, r, wob=0.0):
        return [V(math.cos(a) * r, -0.004 + math.sin(a) * r * 1.02, z + wob * math.sin(a * 3))
                for a in [2 * math.pi * k / 24 for k in range(24)]]

    m.loft([brim(1.362, 0.2, 0.008), brim(1.374, 0.196, 0.008), brim(1.384, 0.135)], STRAW)
    m.loft([brim(1.376, 0.128), brim(1.437, 0.112), brim(1.47, 0.085), brim(1.478, 0.035)], STRAW, cap_start=False)
    m.loft([brim(1.384, 0.1295), brim(1.406, 0.1235)], (0.45, 0.22, 0.14), cap_start=False, cap_end=False)


def coif(m, col=LINEN):
    def hem(x, y):
        return -0.35 * max(0.0, y) + 0.05 + 0.66 * smooth(0.25, 0.75, max(0.0, -y))

    m.cap(HEAD + V(0, 0.012, 0.014), (0.128, 0.132, 0.147), col, hem)
    m.blob(V(0, 0.118, 1.24), (0.075, 0.05, 0.085), shade(col, 0.95), nu=12, nv=8)


def pouch(m, x, col=LEATHER):
    m.blob(V(x, -0.085, 0.665), (0.043, 0.032, 0.05), col, nu=10, nv=7)
    m.box(V(x, -0.11, 0.69), (0.07, 0.014, 0.026), shade(col, 1.25), bevel=0.006)
    m.blob(V(x, -0.12, 0.682), (0.008, 0.006, 0.008), BRASS, nu=6, nv=4)


def axe(m):
    h0, h1 = V(0.27, -0.07, 0.56), V(0.255, -0.11, 1.03)
    m.tube([h0, h0.lerp(h1, 0.5), h1], [0.019, 0.016, 0.019], WOOD, n=7)
    c = h1 + V(0, -0.035, -0.035)
    pts = [(0.012, 0.02, 0.035), (0.012, 0.02, -0.035), (0.005, -0.075, -0.075), (0.005, -0.09, 0.0), (0.005, -0.075, 0.06)]
    verts = [c + V(x, y, z) for x, y, z in pts] + [c + V(-x, y, z) for x, y, z in pts]
    faces = [[0, 1, 2, 3, 4], [9, 8, 7, 6, 5]] + [[i, i + 5, (i + 1) % 5 + 5, (i + 1) % 5] for i in range(5)]
    m.add(verts, faces, IRON)


def spear(m):
    base = V(0.268, -0.085, 0.02)
    top = V(0.268, -0.085, 1.82)
    m.tube([base, top], [0.017, 0.016], WOOD, n=7)
    m.tube([top, top + V(0, 0, 0.07)], [0.024, 0.02], IRON, n=8)
    m.loft([ring(1.89, 0.016, 0.008, 4, -0.085, 0.268), ring(1.95, 0.046, 0.012, 4, -0.085, 0.268),
            ring(2.09, 0.002, 0.002, 4, -0.085, 0.268)], STEEL)


def hammer(m):
    c = V(0.262, -0.075, 0.69)
    m.tube([c + V(0, 0.01, 0.07), c + V(0, -0.02, -0.16)], [0.016, 0.018], WOOD, n=7)
    m.box(c + V(0, -0.023, -0.175), (0.06, 0.13, 0.062), IRON, bevel=0.012)


def staff(m, x):
    m.tube([V(x, -0.11, 0.01), V(x * 1.02, -0.095, 0.55), V(x * 0.98, -0.085, 1.05), V(x, -0.09, 1.42), V(x * 0.9, -0.08, 1.5)],
           [0.016, 0.02, 0.019, 0.026, 0.02], WOOD, n=8)


def kettle_hat(m):
    def r(z, rad):
        return ring(z, rad, rad * 1.03, 20, -0.004)

    m.loft([r(1.335, 0.19), r(1.348, 0.188), r(1.372, 0.128)], shade(STEEL, 0.85))
    m.loft([r(1.365, 0.127), r(1.42, 0.113), r(1.46, 0.074), r(1.474, 0.02)], STEEL, cap_start=False)
    m.loft([r(1.372, 0.13), r(1.39, 0.126)], IRON, cap_start=False, cap_end=False)
    for k in range(8):
        a = 2 * math.pi * k / 8
        m.blob(V(math.cos(a) * 0.129, math.sin(a) * 0.133, 1.381), (0.008, 0.008, 0.008), BRASS, nu=6, nv=4)


def guard_gear(m, p):
    # Quilting seams on the padded coat and a red tabard with a gold tree on it.
    red = p.get("tabard", (0.62, 0.15, 0.13))
    for z, rx, ry in [(0.55, 0.163, 0.124), (0.64, 0.149, 0.114)]:
        m.loft([ring(z, rx, ry, 20, fold=0.03), ring(z + 0.012, rx - 0.002, ry - 0.002, 20, fold=0.03)],
               shade(p["cloth"], 0.6), cap_start=False, cap_end=False)
    rings = []
    for z, y, w in [(0.52, -0.158, 0.098), (0.7, -0.13, 0.085), (0.78, -0.12, 0.088), (0.9, -0.13, 0.092),
                    (1.0, -0.134, 0.095), (1.07, -0.118, 0.085), (1.115, -0.09, 0.062)]:
        front = [V(w * t, y + 0.022 * t * t, z) for t in (-1, -0.33, 0.33, 1)]
        rings.append(front + [q + V(0, 0.014, 0) for q in reversed(front)])
    m.loft(rings, [BRASS] + [red] * 5)
    m.box(V(0, -0.143, 0.905), (0.014, 0.006, 0.09), BRASS)
    for dx, dz, sc in [(0, 0.052, 1.0), (-0.025, 0.028, 0.8), (0.025, 0.028, 0.8)]:
        m.blob(V(dx, -0.141, 0.915 + dz), (0.024 * sc, 0.008, 0.024 * sc), BRASS, nu=8, nv=5)
    m.loft([ring(0.722, 0.156, 0.14, 20, -0.006), ring(0.762, 0.146, 0.136, 20, -0.006)], LEATHER,
           cap_start=False, cap_end=False)
    m.box(V(0, -0.148, 0.742), (0.048, 0.016, 0.042), STEEL, bevel=0.006)
    for s in (-1, 1):  # Shoulder plates.
        sh, up, _el, _wr = arm_points(s, p)
        m.blob(up + V(s * 0.004, 0, 0.014), (0.06, 0.068, 0.048), shade(STEEL, 0.85), nu=12, nv=8,
               keep=lambda d: d.z > -0.25)


# ---- the people ----

# Skin, hair and clothes come from the game, so one model serves many different people.
SKIN = Tint(Tint.SKIN)
HAIR = Tint(Tint.HAIR)
CLOTH = Tint(Tint.CLOTH)
JOBS = ["farmer", "woodcutter", "herbalist", "smith", "elder", "child", "wanderer", "merchant", "guard"]


def spec(job, female, alt=False):
    """How one kind of person is dressed. `alt` is the second man of a job (beard or not)."""
    p = dict(female=female, long=female and job != "guard", skin=SKIN, hair=HAIR, cloth=CLOTH,
             hose=(0.33, 0.27, 0.21), hair_style="short", child=job == "child")
    if female:
        p["hair_style"] = "long" if job in ("herbalist", "child") else "bun"
    hose = {"farmer": (0.38, 0.29, 0.18), "woodcutter": (0.28, 0.24, 0.17), "smith": (0.2, 0.17, 0.14),
            "guard": (0.24, 0.26, 0.32), "child": (0.36, 0.3, 0.22), "merchant": (0.17, 0.17, 0.25)}
    p["hose"] = hose.get(job, p["hose"])
    eyes = [(0.2, 0.13, 0.08), (0.22, 0.34, 0.42), (0.2, 0.4, 0.2)]
    p["eyes"] = eyes[(JOBS.index(job) + (1 if female else 0) + (1 if alt else 0)) % 3]
    if job == "herbalist":
        p.update(long=True, trim=(0.82, 0.68, 0.35), wide_sleeves=True)
    elif job == "elder":
        p.update(long=True, wide_sleeves=True, hair_style=p["hair_style"] if female else "bald")
    elif job == "guard":
        p.update(cloth=(0.55, 0.51, 0.43), trim=(0.38, 0.33, 0.27), wide=1.0 if female else 1.06)
    elif job == "merchant":
        p.update(trim=(0.85, 0.66, 0.28), wide=1.0 if female else 1.1)
    elif job == "smith":
        p.update(bare_arms=True, wide=1.05 if female else 1.16, hair_style="bun" if female else "bald")
    elif job in ("farmer", "woodcutter"):
        p.update(bare_arms=True, wide=1.08 if job == "woodcutter" and not female else 1.0)
    if not female and not p["child"]:
        bearded = {"farmer": "short", "woodcutter": "short", "smith": "long", "elder": "long",
                   "wanderer": "long", "merchant": "short"}.get(job)
        if alt and job in ("farmer", "woodcutter", "merchant"):
            bearded = None
        elif alt and job == "guard":
            bearded = "short"
        if bearded:
            p["beard"] = bearded
    return p


def outfit(m, p, job):
    female = p["female"]
    if female and job not in ("herbalist", "child", "elder", "wanderer", "merchant", "guard", "woodcutter"):
        coif(m)
    if job == "farmer":
        if female:
            apron(m, p, LINEN, bib=False, bottom=0.27)
        else:
            straw_hat(m)
        pouch(m, 0.1 if not female else -0.11)
    elif job == "woodcutter":
        axe(m)
        pouch(m, -0.11)
        red = (0.6, 0.23, 0.14)
        m.cap(HEAD + V(0, 0.012, 0.012), (0.128, 0.133, 0.15), red,
              lambda x, y: 0.25 + 0.3 * smooth(0.1, 0.6, max(0.0, -y)))
        m.tube([V(0, 0.07, 1.39), V(0, 0.14, 1.37), V(0, 0.17, 1.31)], [0.055, 0.03, 0.006], red, n=8)
    elif job == "smith":
        apron(m, p, (0.45, 0.3, 0.17), bottom=0.3)
        hammer(m)
        for s in (-1, 1):
            _sh, _up, el, wr = arm_points(s, p)
            m.tube([wr.lerp(el, 0.3), wr.lerp(el, 0.02)], [0.046, 0.037], LEATHER, n=10)
    elif job == "guard":
        guard_gear(m, p)
        kettle_hat(m)
        spear(m)
    elif job == "herbalist":
        cloak(m, p, (0.24, 0.34, 0.2), hood=False)
        satchel(m)
    elif job == "elder":
        cloak(m, p, (0.33, 0.25, 0.2), hood=True)
        staff(m, 0.27)
    elif job == "wanderer":
        cloak(m, p, (0.33, 0.24, 0.16), hood=True)
        staff(m, -0.27)
        pouch(m, 0.11)
    elif job == "merchant":
        cloak(m, p, (0.2, 0.22, 0.36), hood=False)
        pouch(m, -0.1, (0.55, 0.38, 0.18))
        pouch(m, 0.11, (0.5, 0.3, 0.14))
        merchant_hat(m)


def satchel(m):
    m.box(V(-0.2, 0.015, 0.64), (0.085, 0.17, 0.13), LEATHER, bevel=0.022)
    m.box(V(-0.248, 0.015, 0.68), (0.012, 0.176, 0.065), shade(LEATHER, 1.3), bevel=0.004)
    m.tube([V(-0.2, -0.04, 0.7), V(-0.08, -0.135, 0.9), V(0.08, -0.11, 1.09), V(0.11, 0.0, 1.125)],
           [0.013, 0.013, 0.013, 0.013], LEATHER, n=5)
    for k in range(7):  # Herbs poking out.
        a = k * 0.9
        m.tube([V(-0.2 + 0.02 * math.sin(a), 0.0, 0.69), V(-0.21 + 0.04 * math.sin(a), 0.05 * math.cos(a), 0.775)],
               [0.008, 0.014], (0.36, 0.55, 0.22), n=5)


def merchant_hat(m):
    hat = (0.36, 0.12, 0.13)
    m.blob(V(0.012, 0.0, 1.385), (0.155, 0.158, 0.068), hat, nu=20, nv=9)
    m.loft([ring(1.338, 0.128, 0.133, 20, 0.002), ring(1.372, 0.132, 0.136, 20, 0.002)], BRASS,
           cap_start=False, cap_end=False)
    m.tube([V(0.12, -0.05, 1.38), V(0.17, 0.02, 1.48), V(0.16, 0.14, 1.53), V(0.13, 0.22, 1.5)],
           [0.008, 0.042, 0.034, 0.004], (0.94, 0.9, 0.78), n=8, squash=0.45)


def build(job, female, alt=False, lo=False):
    p = spec(job, female, alt)
    m = Model(seed=JOBS.index(job) * 7 + female * 3 + alt, lo=lo)
    legs(m, p)
    body(m, p)
    arms(m, p)
    head(m, p)
    outfit(m, p, job)
    if p.get("child"):
        # A child is the same build at the game's child size, with a bigger head.
        neck = 1.13
        for i, v in enumerate(m.verts):
            if v.z > neck:
                m.verts[i] = Vector((0, 0, neck)) + (v - Vector((0, 0, neck))) * 1.18
    return m


def variants():
    for job in JOBS:
        yield job + "_m", job, False, False
        yield job + "_f", job, True, False
        if job in ("farmer", "woodcutter", "merchant", "guard"):
            yield job + "_m2", job, False, True


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    out = os.path.abspath(argv[0]) if argv else os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "models", "people")
    os.makedirs(out, exist_ok=True)
    for name, job, female, alt in variants():
        sizes = []
        for lo in (False, True):
            clear_scene()
            full = name + ("_lo" if lo else "")
            ob = build(job, female, alt, lo).to_object(full)
            ob.data.calc_loop_triangles()
            sizes.append(len(ob.data.loop_triangles))
            export_glb(ob, os.path.join(out, full + ".glb"))
        print("%-16s %5d triangles, %5d light" % (name, sizes[0], sizes[1]))


if __name__ == "__main__":
    main()
