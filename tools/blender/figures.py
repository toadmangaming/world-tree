"""The other people of the story: the church's zealots, the tree's levies and root wardens, and
the folk who trouble the young tree. Same size and style as the villagers (people.py).

Run: python tools/blender/figures.py [out_dir]   (default: assets/models/figures)
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import people as P  # noqa: E402 (imports bpy first)
from kit import Model, V, shade, mix, clear_scene, export_glb  # noqa: E402
from mathutils import Vector  # noqa: E402

LO = False  # Building the light versions.

PURPLE = (0.38, 0.2, 0.47)  # The church's colours, as in TownKit.
GOLD = (0.85, 0.68, 0.3)
GREEN = (0.2, 0.42, 0.22)


def folk(**kw):
    p = dict(female=False, long=False, skin=(0.86, 0.66, 0.52), hair=(0.2, 0.13, 0.08), hair_style="short",
             hose=(0.33, 0.27, 0.21), cloth=(0.6, 0.5, 0.3))
    p.update(kw)
    return p


def base(name, p):
    m = Model(seed=sum(map(ord, name)), lo=LO)
    P.legs(m, p)
    P.body(m, p)
    P.arms(m, p)
    P.head(m, p)
    return m


def hand_of(p, s):
    _sh, _up, el, wr = P.arm_points(s, p)
    return wr + (wr - el).normalized() * 0.035


def torch(m, p, lit=True):
    """A torch in the raised hand. Unlit ones get their flame from the game, which glows at night."""
    h = hand_of(p, 1)
    m.tube([h + V(0, 0.02, -0.14), h + V(0, -0.04, 0.34)], [0.017, 0.022], P.WOOD, n=7)
    top = h + V(0, -0.045, 0.37)
    m.tube([top + V(0, 0.004, -0.05), top], [0.03, 0.038], (0.2, 0.14, 0.1), n=8)
    if not lit:
        return
    m.casts = False
    m.loft([P.ring(top.z, 0.042, 0.042, 9, top.y, top.x), P.ring(top.z + 0.07, 0.055, 0.055, 9, top.y, top.x, 0.3, 4),
            P.ring(top.z + 0.19, 0.004, 0.004, 9, top.y + 0.012, top.x)], [(1.0, 0.5, 0.1), (1.0, 0.72, 0.2)])
    m.blob(top + V(0, -0.02, 0.05), (0.028, 0.028, 0.05), (1.0, 0.92, 0.5), nu=8, nv=6)
    m.casts = True


def hood(m, col, depth=1.0):
    def hem(x, y):
        side = -0.72
        return side + (0.62 - side) * P.smooth(0.3, 0.68, max(0.0, -y))

    m.cap(P.HEAD + V(0, 0.012, 0.014), (0.14, 0.148 * depth, 0.163), col, hem, nv=11,
          deform=lambda d: V(1, 1.0 + 0.45 * max(0.0, d.y) * max(0.0, 0.6 - abs(d.z)), 1))
    m.loft([P.ring(1.02, 0.19, 0.13, 20), P.ring(1.1, 0.16, 0.115, 20), P.ring(1.15, 0.085, 0.082, 20)],
           shade(col, 0.92), cap_start=False, cap_end=False)


def brim_hat(m, col, brim, crown, band=None):
    m.loft([P.ring(1.352, brim, brim * 1.02, 24), P.ring(1.366, brim * 0.98, brim, 24),
            P.ring(1.378, 0.13, 0.135, 24)], col)
    m.loft([P.ring(1.37, 0.124, 0.128, 24), P.ring(1.37 + crown * 0.75, 0.098, 0.102, 24),
            P.ring(1.37 + crown, 0.09, 0.094, 24)], col, cap_start=False)
    if band:
        m.loft([P.ring(1.38, 0.126, 0.13, 24), P.ring(1.41, 0.12, 0.124, 24)], band, cap_start=False, cap_end=False)


def zealot():
    p = folk(long=True, cloth=PURPLE, trim=GOLD, belt=GOLD, wide_sleeves=True, raised=1)
    m = base("zealot", p)
    hood(m, shade(PURPLE, 0.7), 1.08)
    # A gold sun-disc of the faith on a cord.
    for s in (-1, 1):
        m.tube([V(s * 0.07, -0.075, 1.11), V(0, -0.137, 0.96)], [0.008, 0.008], GOLD, n=5)
    m.blob(V(0, -0.142, 0.935), (0.035, 0.012, 0.035), GOLD, nu=12, nv=7)
    torch(m, p, lit=False)  # Its tip is where church.gd's ZEALOT_FLAME puts the fire.
    return m


def levy():
    p = folk(cloth=(0.24, 0.4, 0.24), trim=(0.17, 0.29, 0.17), hose=(0.33, 0.27, 0.2), tabard=GREEN,
             wide=1.06, beard="short")
    m = base("levy", p)
    P.guard_gear(m, p)
    P.kettle_hat(m)
    P.spear(m)
    # Round shield on the left arm, painted green with the tree in gold.
    c = hand_of(p, -1) + V(-0.06, -0.02, 0.07)
    for r, off, col in [(0.22, 0.0, P.WOOD), (0.2, -0.014, GREEN)]:
        rim = [c + V(off, math.cos(a) * r, math.sin(a) * r) for a in [2 * math.pi * k / 20 for k in range(20)]]
        m.loft([rim, [q + V(-0.016, 0, 0) for q in rim]], col)
    m.blob(c + V(-0.036, 0, 0.055), (0.012, 0.075, 0.07), GOLD, nu=10, nv=6)
    m.box(c + V(-0.034, 0, -0.06), (0.008, 0.03, 0.13), GOLD)
    return m


def gatherer():
    p = folk(cloth=(0.55, 0.46, 0.3), hose=(0.4, 0.3, 0.2), beard="short", bare_arms=True, raised=1)
    m = base("gatherer", p)
    sack = (0.72, 0.62, 0.43)
    m.blob(V(-0.05, 0.19, 0.93), (0.15, 0.11, 0.19), sack, nu=14, nv=10,
           deform=lambda d: V(1.0 + 0.08 * math.sin(d.z * 9), 1, 1))
    m.tube([V(-0.05, 0.19, 1.1), V(-0.11, 0.08, 1.14), V(-0.1, -0.11, 1.05), V(0.06, -0.12, 0.8)],
           [0.016, 0.014, 0.014, 0.014], shade(sack, 0.7), n=6)
    for k in range(5):  # Sticks poking out of the sack.
        m.tube([V(-0.09 + 0.025 * k, 0.2, 1.02), V(-0.15 + 0.06 * k, 0.21 + 0.02 * (k % 2), 1.3)],
               [0.014, 0.01], P.WOOD, n=5)
    h = hand_of(p, 1)
    m.tube([h + V(0, 0.03, -0.1), h + V(0, -0.05, 0.3)], [0.018, 0.016], P.WOOD, n=7)
    m.box(h + V(0, -0.09, 0.27), (0.035, 0.11, 0.09), P.IRON, bevel=0.008)
    brim_hat(m, (0.5, 0.4, 0.26), 0.17, 0.09)
    return m


def bandit():
    p = folk(cloth=(0.24, 0.27, 0.21), hose=(0.16, 0.16, 0.15), trim=(0.14, 0.13, 0.11), wide=1.08, raised=1)
    m = base("bandit", p)
    hood(m, (0.17, 0.2, 0.15))
    m.loft([P.ring(1.145, 0.075, 0.095, 16, -0.035), P.ring(1.2, 0.108, 0.126, 16, -0.008),
            P.ring(1.252, 0.114, 0.132, 16, -0.008)], (0.42, 0.11, 0.1), cap_start=False, cap_end=False)
    # Leather jerkin with a strap of pouches.
    m.loft([P.ring(0.74, 0.15, 0.115, 20), P.ring(0.92, 0.17, 0.128, 20, -0.005),
            P.ring(1.05, 0.183, 0.116, 20, -0.004)], P.LEATHER, cap_start=False, cap_end=False)
    m.tube([V(-0.14, -0.1, 1.07), V(0.0, -0.145, 0.92), V(0.13, -0.11, 0.78)], [0.014] * 3, shade(P.LEATHER, 0.6), n=5)
    P.pouch(m, -0.11)
    h = hand_of(p, 1)
    m.tube([h + V(0, 0.01, -0.06), h + V(0, -0.005, 0.05)], [0.017, 0.017], P.LEATHER, n=7)
    m.box(h + V(0, -0.008, 0.062), (0.075, 0.03, 0.02), P.IRON, bevel=0.005)
    m.loft([P.ring(h.z + 0.07, 0.01, 0.026, 4, h.y - 0.01, h.x), P.ring(h.z + 0.2, 0.008, 0.022, 4, h.y - 0.015, h.x),
            P.ring(h.z + 0.29, 0.001, 0.001, 4, h.y - 0.02, h.x)], P.STEEL)
    return m


def surveyor():
    p = folk(cloth=(0.62, 0.15, 0.13), trim=GOLD, hose=(0.2, 0.15, 0.1), beard=None, hair=(0.55, 0.42, 0.25))
    m = base("surveyor", p)
    brim_hat(m, (0.13, 0.1, 0.09), 0.19, 0.13, GOLD)
    for k in range(6):  # A white measuring rod with red bands.
        z0, z1 = 0.05 + k * 0.31, 0.05 + (k + 1) * 0.31
        m.tube([V(0.275, -0.09, z0), V(0.275, -0.09, z1)], [0.017, 0.017],
               (0.92, 0.88, 0.74) if k % 2 == 0 else (0.72, 0.15, 0.12), n=8)
    P.satchel(m)
    m.tube([V(0.02, -0.12, 0.98), V(0.02, -0.14, 0.9)], [0.035, 0.035], (0.93, 0.89, 0.76), n=10)  # A rolled map.
    return m


def woodsman():
    p = folk(cloth=(0.36, 0.43, 0.24), hose=(0.3, 0.22, 0.14), beard="long", hair=(0.45, 0.24, 0.1),
             wide=1.16, bare_arms=True, raised=1)
    m = base("woodsman", p)
    red = (0.58, 0.16, 0.12)
    m.cap(P.HEAD + V(0, 0.012, 0.012), (0.128, 0.133, 0.15), red,
          lambda x, y: 0.25 + 0.3 * P.smooth(0.1, 0.6, max(0.0, -y)))
    h = hand_of(p, 1)
    top = h + V(0, -0.08, 0.52)
    m.tube([h + V(0, 0.05, -0.22), top], [0.022, 0.02], P.WOOD, n=8)
    c = top + V(0, -0.04, -0.06)
    pts = [(0.016, 0.03, 0.05), (0.016, 0.03, -0.05), (0.006, -0.1, -0.11), (0.006, -0.125, 0.0), (0.006, -0.1, 0.09)]
    verts = [c + V(x, y, z) for x, y, z in pts] + [c + V(-x, y, z) for x, y, z in pts]
    m.add(verts, [[0, 1, 2, 3, 4], [9, 8, 7, 6, 5]] + [[i, i + 5, (i + 1) % 5 + 5, (i + 1) % 5] for i in range(5)],
          P.STEEL)
    P.pouch(m, -0.11)
    return m


def witch_hunter():
    black = (0.15, 0.13, 0.15)
    p = folk(long=True, cloth=black, trim=(0.45, 0.1, 0.1), collar=(0.9, 0.88, 0.82), hair=(0.55, 0.54, 0.52),
             beard="short", raised=1, wide=1.04)
    m = base("witch_hunter", p)
    brim_hat(m, black, 0.235, 0.22, (0.45, 0.1, 0.1))
    P.cloak(m, p, (0.11, 0.1, 0.12), hood=False)
    m.box(V(0, -0.145, 1.085), (0.05, 0.012, 0.05), (0.9, 0.88, 0.82))  # White bands at the throat.
    torch(m, p)
    return m


def warden():
    """A root warden, about 2.3 m: a walking knot of roots with a crown of leaves."""
    m = Model(seed=77, lo=LO)
    bark, dark, pale = (0.45, 0.31, 0.19), (0.29, 0.2, 0.12), (0.62, 0.46, 0.28)
    leaf = (0.34, 0.6, 0.24)
    rng = m.rng

    def vine(path, radii, col, n=8):
        m.tube([V(*q) for q in path], radii, col, n=n)

    for s in (-1, 1):
        # Legs: two roots twisted together, splaying into toes.
        vine([(s * 0.13, 0.02, 1.05), (s * 0.27, -0.03, 0.68), (s * 0.22, 0.03, 0.34), (s * 0.27, 0.0, 0.06)],
             [0.15, 0.115, 0.09, 0.085], bark)
        vine([(s * 0.2, 0.06, 1.0), (s * 0.18, 0.08, 0.66), (s * 0.3, -0.02, 0.36), (s * 0.24, -0.03, 0.08)],
             [0.075, 0.06, 0.05, 0.04], dark, 6)
        for dx, dy in [(0.02, -0.27), (0.2, -0.1), (0.16, 0.17), (-0.09, -0.2)]:
            vine([(s * 0.26, 0.0, 0.12), (s * (0.26 + dx * 0.6), dy * 0.6, 0.05), (s * (0.26 + dx), dy, 0.0)],
                 [0.06, 0.035, 0.008], dark, 6)
        # Arms: branches ending in long fingers.
        hand_at = (s * 0.56, -0.16, 0.86)
        vine([(s * 0.27, 0.03, 1.77), (s * 0.55, 0.05, 1.55), (s * 0.6, -0.02, 1.18), hand_at],
             [0.14, 0.085, 0.07, 0.06], bark)
        vine([(s * 0.3, 0.1, 1.68), (s * 0.5, 0.1, 1.38), (s * 0.65, -0.01, 1.12), hand_at],
             [0.05, 0.04, 0.03, 0.025], pale, 6)
        for dx, dy, dz in [(-0.05, -0.1, -0.24), (0.04, -0.12, -0.2), (0.1, -0.04, -0.22), (-0.11, -0.03, -0.17)]:
            h = hand_at
            vine([h, (h[0] + s * dx * 0.7, h[1] + dy * 0.8, h[2] + dz * 0.5), (h[0] + s * dx, h[1] + dy, h[2] + dz)],
                 [0.038, 0.024, 0.005], dark, 5)
    # Trunk with a swollen chest, and roots wound round it.
    m.loft([P.ring(0.92, 0.2, 0.17, 18, fold=0.1, folds=5), P.ring(1.2, 0.19, 0.16, 18, fold=0.12, folds=5, phase=0.7),
            P.ring(1.52, 0.31, 0.23, 18, fold=0.1, folds=5, phase=1.4), P.ring(1.8, 0.34, 0.23, 18, fold=0.09, folds=6),
            P.ring(1.95, 0.17, 0.15, 18, -0.02)], bark)
    for k in range(5):
        a0 = k * 1.26
        path = []
        for j in range(7):
            t = j / 6
            a = a0 + t * 2.3
            r = 0.22 + 0.13 * math.sin(math.pi * t * 0.9) * t + 0.015
            path.append((math.cos(a) * r, math.sin(a) * r * 0.74, 0.9 + t * 0.95))
        vine(path, [0.02, 0.035, 0.04, 0.042, 0.038, 0.028, 0.012], mix(bark, pale, 0.35) if k % 2 else dark, 6)
    # Head: a knot of wood with deep eyes that glow.
    m.blob(V(0, -0.06, 2.07), (0.17, 0.165, 0.2), bark, nu=16, nv=12,
           deform=lambda d: V(1.0 + 0.08 * math.sin(d.z * 11 + d.x * 5), 1.0 + 0.06 * math.sin(d.x * 13), 1))
    m.casts = False
    for s in (-1, 1):
        m.blob(V(s * 0.065, -0.208, 2.09), (0.04, 0.025, 0.026), (0.12, 0.08, 0.05), nu=8, nv=6)
        m.keep_small = True  # The glowing eyes show even far off.
        m.blob(V(s * 0.063, -0.228, 2.09), (0.022, 0.012, 0.013), (0.85, 1.0, 0.45), nu=8, nv=6)
        m.keep_small = False
    m.casts = True
    vine([(-0.15, -0.17, 2.15), (0.0, -0.245, 2.135), (0.15, -0.17, 2.15)], [0.02, 0.035, 0.02], dark, 6)  # Brow.
    for x in (-0.07, -0.02, 0.04, 0.085):  # A beard of rootlets.
        vine([(x * 0.8, -0.19, 1.96), (x, -0.25, 1.82), (x * 1.3, -0.24, 1.66 + abs(x))], [0.026, 0.017, 0.004], pale, 5)
    # Antler-like branches and clumps of leaves on the crown and shoulders.
    for s in (-1, 1):
        vine([(s * 0.1, -0.02, 2.2), (s * 0.24, 0.02, 2.4), (s * 0.42, -0.02, 2.5)], [0.05, 0.03, 0.008], dark, 6)
        vine([(s * 0.22, 0.02, 2.38), (s * 0.22, -0.03, 2.56)], [0.022, 0.006], dark, 5)
    for c, r in [((0, 0.07, 2.3), 0.17), ((-0.22, 0.04, 2.36), 0.11), ((0.24, 0.07, 2.42), 0.12),
                 ((-0.33, 0.1, 1.87), 0.13), ((0.34, 0.11, 1.84), 0.14), ((0.02, 0.2, 1.72), 0.15)]:
        for j in range(3 if m.lo else 7):  # Fewer, fuller clumps far off.
            off = V(rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-0.6, 1)) * r * (0.55 if m.lo else 0.75)
            wide = r * (0.75 if m.lo else 0.55)
            m.blob(V(*c) + off, (wide, wide, wide * 0.73), shade(leaf, rng.uniform(0.75, 1.2)), nu=7, nv=5,
                   deform=lambda d: V(1.0 + 0.25 * math.sin(d.x * 9 + d.z * 7), 1.0 + 0.25 * math.sin(d.y * 8), 1))
    return m


FIGURES = {"zealot": zealot, "levy": levy, "warden": warden, "gatherer": gatherer, "bandit": bandit,
           "surveyor": surveyor, "woodsman": woodsman, "witch_hunter": witch_hunter}


def main():
    global LO
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    out = os.path.abspath(argv[0]) if argv else os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "models", "figures")
    os.makedirs(out, exist_ok=True)
    for name, make in FIGURES.items():
        sizes = []
        for LO in (False, True):
            clear_scene()
            full = name + ("_lo" if LO else "")
            ob = make().to_object(full)
            ob.data.calc_loop_triangles()
            sizes.append(len(ob.data.loop_triangles))
            export_glb(ob, os.path.join(out, full + ".glb"))
        print("%-14s %5d triangles, %5d light" % (name, sizes[0], sizes[1]))


if __name__ == "__main__":
    main()
