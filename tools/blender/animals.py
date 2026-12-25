"""Deer, boar, sheep, wolf and ox, built in the same style as the people.

Run: python tools/blender/animals.py [out_dir]   (default: assets/models/animals)
Animals face -Y (Godot +Z) with their feet at z = 0.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import Model, V, shade, mix, clear_scene, export_glb  # noqa: E402 (imports bpy first)

DARK = (0.14, 0.1, 0.08)
HORN = (0.72, 0.62, 0.45)


def hide(m, stations, colour, n=16, fur=0.0):
    """A body skinned over cross-sections along the spine. Each station is (y, z, half width,
    half height); `colour(point)` paints each face, so bellies and rumps can be paler."""
    rings = []
    for i, (y, z, rx, rz) in enumerate(stations):
        ring = []
        for k in range(n):
            a = 2 * math.pi * k / n
            f = 1.0 + fur * math.sin(a * 7 + i * 2.3) * math.sin(i * 1.7 + k)
            ring.append(V(math.cos(a) * rx * f, y, z + math.sin(a) * rz * f))
        rings.append(ring)
    verts = [p for r in rings for p in r]
    faces, cols = [], []
    for i in range(len(rings) - 1):
        for k in range(n):
            f = [i * n + k, i * n + (k + 1) % n, (i + 1) * n + (k + 1) % n, (i + 1) * n + k]
            faces.append(f)
            cols.append(colour(sum((verts[j] for j in f), V(0, 0, 0)) / 4))
    for end, row in ((0, 0), (len(rings) - 1, (len(rings) - 1) * n)):
        f = [row + k for k in range(n)]
        faces.append(f)
        cols.append(colour(sum((verts[j] for j in f), V(0, 0, 0)) / n))
    m.add(verts, faces, cols)


def leg(m, path, radii, colour, hoof, hoof_size=1.0, paw=False):
    pts = [V(*p) for p in path]
    m.tube(pts, radii, colour, n=8)
    foot = pts[-1]
    if paw:
        m.blob(V(foot.x, foot.y - 0.025 * hoof_size, 0.028 * hoof_size),
               (0.038 * hoof_size, 0.058 * hoof_size, 0.03 * hoof_size), hoof, nu=10, nv=6)
        return
    for s in (-1, 1):  # A cloven hoof.
        x = foot.x + s * 0.017 * hoof_size
        m.loft([[V(x + dx * 0.018 * hoof_size, foot.y - 0.012 + dy * 0.042 * hoof_size, 0.0) for dx, dy in
                 ((-1, -1), (1, -1), (1, 0.6), (-1, 0.6))],
                [V(x + dx * 0.012 * hoof_size, foot.y + dy * 0.026 * hoof_size, 0.065 * hoof_size) for dx, dy in
                 ((-1, -1), (1, -1), (1, 0.8), (-1, 0.8))]], hoof)


def eyes(m, x, y, z, r, iris=DARK):
    m.casts = False
    for s in (-1, 1):
        m.keep_small = True
        m.blob(V(s * x, y, z), (r * 0.7, r, r), iris, nu=8, nv=6)
        m.keep_small = False
        m.blob(V(s * (x + r * 0.55), y - r * 0.3, z + r * 0.35), (r * 0.2, r * 0.3, r * 0.3), (0.95, 0.95, 0.95), nu=6, nv=4)
    m.casts = True


def ear(m, base, tip, width, colour, inner):
    b, t = V(*base), V(*tip)
    mid = b.lerp(t, 0.5)
    m.tube([b, mid, t], [width * 0.55, width, 0.004], colour, n=8, squash=0.4)
    m.casts = False
    m.tube([b.lerp(t, 0.2) + V(0, -width * 0.42, 0), mid + V(0, -width * 0.42, 0), b.lerp(t, 0.85) + V(0, -width * 0.2, 0)],
           [width * 0.25, width * 0.55, 0.003], inner, n=6, squash=0.2)
    m.casts = True


def deer(m):
    coat, pale, dark = (0.64, 0.43, 0.24), (0.9, 0.83, 0.68), (0.38, 0.25, 0.15)

    def paint(p):
        if p.y > 0.4 and p.z > 0.5:
            return pale  # The white rump.
        if p.z < 0.57:
            return mix(coat, pale, 0.75)
        return shade(coat, 0.85) if p.z > 0.82 else coat

    hide(m, [(-0.46, 0.7, 0.07, 0.1), (-0.38, 0.69, 0.15, 0.18), (-0.22, 0.68, 0.17, 0.19), (0.0, 0.69, 0.145, 0.15),
             (0.2, 0.71, 0.155, 0.16), (0.36, 0.72, 0.16, 0.17), (0.47, 0.72, 0.1, 0.12), (0.5, 0.73, 0.03, 0.04)],
         paint)
    for s in (-1, 1):
        x = s * 0.1
        leg(m, [(x, -0.33, 0.66), (x * 1.1, -0.34, 0.42), (x * 1.1, -0.315, 0.36), (x * 1.1, -0.33, 0.12),
                (x * 1.1, -0.34, 0.05)], [0.075, 0.035, 0.035, 0.022, 0.028], coat, DARK)
        leg(m, [(x, 0.3, 0.72), (x * 1.15, 0.27, 0.5), (x * 1.15, 0.42, 0.33), (x * 1.15, 0.37, 0.12),
                (x * 1.15, 0.36, 0.05)], [0.11, 0.06, 0.032, 0.023, 0.028], coat, DARK)
    # Neck and head.
    m.tube([V(0, -0.33, 0.73), V(0, -0.47, 0.9), V(0, -0.52, 1.08), V(0, -0.55, 1.17)], [0.13, 0.085, 0.065, 0.06],
           coat, n=12)
    m.tube([V(0, -0.51, 1.19), V(0, -0.6, 1.185), V(0, -0.7, 1.12), V(0, -0.77, 1.085)], [0.075, 0.074, 0.043, 0.032],
           coat, n=12)
    m.blob(V(0, -0.78, 1.083), (0.034, 0.028, 0.028), DARK, nu=10, nv=6)
    m.blob(V(0, -0.69, 1.095), (0.043, 0.06, 0.03), pale, nu=10, nv=6)
    eyes(m, 0.062, -0.615, 1.2, 0.018)
    for s in (-1, 1):
        ear(m, (s * 0.05, -0.54, 1.22), (s * 0.17, -0.5, 1.33), 0.042, coat, pale)
        beam = [V(s * 0.035, -0.56, 1.24), V(s * 0.09, -0.52, 1.38), V(s * 0.19, -0.54, 1.5), V(s * 0.2, -0.6, 1.62)]
        m.tube(beam, [0.02, 0.018, 0.015, 0.004], HORN, n=6)
        m.tube([beam[1], beam[1] + V(s * 0.01, -0.11, 0.08)], [0.013, 0.003], HORN, n=5)
        m.tube([beam[2], beam[2] + V(s * 0.04, 0.06, 0.12)], [0.012, 0.003], HORN, n=5)
    m.tube([V(0, 0.47, 0.8), V(0, 0.55, 0.76), V(0, 0.57, 0.68)], [0.04, 0.035, 0.008], pale, n=8, squash=0.6)


def boar(m):
    coat, dark, snout = (0.3, 0.23, 0.18), (0.16, 0.12, 0.1), (0.5, 0.33, 0.29)

    def paint(p):
        return dark if p.z > 0.54 and abs(p.x) < 0.09 else (shade(coat, 0.8) if p.z < 0.27 else coat)

    hide(m, [(-0.3, 0.4, 0.13, 0.15), (-0.2, 0.44, 0.22, 0.24), (-0.05, 0.43, 0.24, 0.25), (0.13, 0.4, 0.215, 0.21),
             (0.28, 0.39, 0.18, 0.18), (0.4, 0.4, 0.09, 0.11)], paint, fur=0.08)
    for s in (-1, 1):
        x = s * 0.12
        leg(m, [(x, -0.2, 0.34), (x * 1.1, -0.21, 0.16), (x * 1.1, -0.22, 0.05)], [0.085, 0.045, 0.033], coat, DARK, 1.0)
        leg(m, [(x, 0.25, 0.37), (x * 1.1, 0.29, 0.18), (x * 1.1, 0.27, 0.05)], [0.095, 0.045, 0.033], coat, DARK, 1.0)
    # The head is one heavy wedge running into the shoulders.
    m.tube([V(0, -0.22, 0.45), V(0, -0.38, 0.4), V(0, -0.52, 0.33), V(0, -0.64, 0.28)], [0.19, 0.15, 0.09, 0.062],
           coat, n=14)
    m.tube([V(0, -0.635, 0.282), V(0, -0.675, 0.265)], [0.066, 0.068], snout, n=14)
    m.casts = False
    for s in (-1, 1):
        m.blob(V(s * 0.025, -0.68, 0.266), (0.013, 0.008, 0.018), DARK, nu=8, nv=5)
    m.casts = True
    eyes(m, 0.108, -0.43, 0.46, 0.017)
    for s in (-1, 1):
        ear(m, (s * 0.1, -0.29, 0.56), (s * 0.19, -0.27, 0.72), 0.05, dark, snout)
        m.tube([V(s * 0.055, -0.55, 0.27), V(s * 0.095, -0.6, 0.285), V(s * 0.108, -0.59, 0.36)], [0.018, 0.014, 0.003],
               HORN, n=7)
    for i in range(22):  # A crest of bristles.
        t = i / 21
        y = -0.36 + t * 0.66
        top = 0.45 + 0.25 * math.sin(math.pi * (0.15 + 0.7 * min(1.0, t * 1.5))) - 0.06 * t
        h = 0.1 * math.sin(math.pi * (0.1 + 0.85 * t))
        for x in (-0.022, 0.022):
            m.tube([V(x * 0.6, y, top - 0.05), V(x * 1.5, y + 0.035, top + h * (0.8 + 0.3 * m.rng.random()))],
                   [0.018, 0.002], dark, n=4)
    m.tube([V(0, 0.38, 0.47), V(0.01, 0.47, 0.4), V(0.02, 0.48, 0.3)], [0.022, 0.014, 0.008], coat, n=6)
    m.tube([V(0.02, 0.48, 0.32), V(0.025, 0.485, 0.23)], [0.02, 0.003], dark, n=6)


def sheep(m):
    wool, face = (0.84, 0.8, 0.7), (0.23, 0.19, 0.16)

    golden = math.pi * (3 - math.sqrt(5))
    curls = []
    for i in range(70):
        z = 1 - 2 * (i + 0.5) / 70
        r = math.sqrt(1 - z * z)
        curls.append(V(math.cos(golden * i) * r, math.sin(golden * i) * r, z))

    def fleece(d):  # One surface that swells into a soft mound around each curl.
        n = d.normalized()
        near = min((n - c).length for c in curls)
        k = 1.0 + 0.13 * max(0.0, 1.0 - (near / 0.24) ** 2) - 0.03
        return V(k, k, k)

    m.blob(V(0, 0.04, 0.58), (0.27, 0.42, 0.26), wool, nu=34, nv=24, deform=fleece)
    for s in (-1, 1):
        for y in (-0.24, 0.27):
            x = s * 0.13
            leg(m, [(x, y, 0.45), (x, y - 0.005, 0.22), (x, y, 0.05)], [0.055, 0.034, 0.03], face, DARK, 0.9)
    m.blob(V(0, -0.33, 0.67), (0.13, 0.14, 0.15), wool, nu=12, nv=9)
    m.blob(V(0, -0.4, 0.73), (0.1, 0.1, 0.1), wool, nu=10, nv=8)
    m.tube([V(0, -0.4, 0.76), V(0, -0.5, 0.73), V(0, -0.6, 0.64), V(0, -0.65, 0.61)], [0.075, 0.08, 0.052, 0.038], face, n=12)
    for i in range(7):  # Topknot.
        a = i * 0.9
        m.blob(V(math.cos(a) * 0.045, -0.42 + math.sin(a) * 0.035, 0.825), (0.055, 0.055, 0.045), wool, nu=8, nv=6)
    eyes(m, 0.067, -0.52, 0.755, 0.017, (0.05, 0.03, 0.02))
    m.casts = False
    for s in (-1, 1):
        m.blob(V(s * 0.017, -0.682, 0.615), (0.008, 0.008, 0.008), (0.45, 0.3, 0.28), nu=6, nv=4)
    m.casts = True
    for s in (-1, 1):
        ear(m, (s * 0.065, -0.43, 0.77), (s * 0.2, -0.45, 0.72), 0.038, face, (0.55, 0.36, 0.33))
    m.blob(V(0, 0.47, 0.6), (0.075, 0.07, 0.1), wool, nu=10, nv=8)


def wolf(m, coat=(0.44, 0.44, 0.47)):
    pale, dark = mix(coat, (0.86, 0.83, 0.76), 0.65), shade(coat, 0.55)

    def paint(p):
        if p.z < 0.46:
            return pale
        return dark if p.z > 0.63 and abs(p.x) < 0.1 else coat

    hide(m, [(-0.36, 0.55, 0.09, 0.12), (-0.26, 0.54, 0.145, 0.175), (-0.1, 0.53, 0.14, 0.16), (0.08, 0.54, 0.105, 0.11),
             (0.24, 0.55, 0.115, 0.12), (0.36, 0.55, 0.11, 0.11), (0.43, 0.56, 0.05, 0.05)], paint, fur=0.07)
    for s in (-1, 1):
        x = s * 0.085
        leg(m, [(x, -0.25, 0.52), (x * 1.1, -0.23, 0.3), (x * 1.1, -0.27, 0.08), (x * 1.1, -0.29, 0.035)],
            [0.07, 0.036, 0.024, 0.026], coat, pale, paw=True)
        leg(m, [(x, 0.28, 0.55), (x * 1.15, 0.22, 0.36), (x * 1.15, 0.38, 0.2), (x * 1.15, 0.33, 0.035)],
            [0.09, 0.05, 0.027, 0.026], coat, pale, paw=True)
    m.tube([V(0, -0.27, 0.57), V(0, -0.43, 0.66), V(0, -0.51, 0.71)], [0.14, 0.11, 0.09], coat, n=14)
    m.tube([V(0, -0.29, 0.51), V(0, -0.43, 0.6), V(0, -0.52, 0.66)], [0.105, 0.085, 0.06], pale, n=12)  # Ruff.
    m.blob(V(0, -0.55, 0.73), (0.098, 0.11, 0.092), coat, nu=14, nv=10)
    m.tube([V(0, -0.6, 0.72), V(0, -0.69, 0.69), V(0, -0.77, 0.675)], [0.062, 0.04, 0.027], coat, n=10)
    m.tube([V(0, -0.59, 0.69), V(0, -0.69, 0.665), V(0, -0.755, 0.655)], [0.05, 0.032, 0.02], pale, n=10)
    m.blob(V(0, -0.78, 0.682), (0.022, 0.02, 0.018), DARK, nu=8, nv=6)
    eyes(m, 0.064, -0.63, 0.755, 0.014, (0.85, 0.62, 0.12))
    for s in (-1, 1):
        ear(m, (s * 0.055, -0.52, 0.79), (s * 0.095, -0.5, 0.93), 0.038, dark, pale)
    m.tube([V(0, 0.4, 0.58), V(0, 0.54, 0.5), V(0, 0.66, 0.38), V(0, 0.76, 0.28)], [0.045, 0.085, 0.075, 0.006], coat, n=10)
    m.tube([V(0, 0.68, 0.36), V(0, 0.77, 0.27)], [0.06, 0.004], dark, n=8)


def ox(m):
    """Big enough to pull the wagon: the body sits where the old ox did when placed at y = -3.4."""
    coat, pale, dark = (0.55, 0.38, 0.23), (0.8, 0.67, 0.48), (0.3, 0.2, 0.13)

    def paint(p):
        if p.z < 0.75:
            return pale
        return shade(coat, 0.82) if p.z > 1.35 and abs(p.x) < 0.2 else coat

    hide(m, [(-0.72, 1.1, 0.24, 0.32), (-0.58, 1.1, 0.4, 0.46), (-0.3, 1.09, 0.44, 0.47), (0.05, 1.01, 0.42, 0.4),
             (0.38, 1.05, 0.4, 0.4), (0.66, 1.07, 0.37, 0.39), (0.84, 1.08, 0.2, 0.25)], paint, fur=0.025)
    m.blob(V(0, -0.42, 1.44), (0.28, 0.3, 0.2), shade(coat, 0.85), nu=14, nv=10)  # Hump.
    for s in (-1, 1):
        x = s * 0.25
        leg(m, [(x, -0.48, 0.95), (x * 1.05, -0.5, 0.5), (x * 1.05, -0.5, 0.14), (x * 1.05, -0.52, 0.08)],
            [0.18, 0.09, 0.075, 0.085], coat, DARK, 2.3)
        leg(m, [(x, 0.6, 1.0), (x * 1.1, 0.55, 0.66), (x * 1.1, 0.72, 0.45), (x * 1.1, 0.66, 0.08)],
            [0.21, 0.11, 0.08, 0.08], coat, DARK, 2.3)
    m.tube([V(0, -0.6, 1.18), V(0, -0.86, 1.18), V(0, -1.02, 1.17)], [0.32, 0.23, 0.2], coat, n=16)
    m.tube([V(0, -0.62, 0.95), V(0, -0.82, 0.86), V(0, -0.98, 0.98)], [0.06, 0.1, 0.05], pale, n=8, squash=0.4)  # Dewlap.
    m.tube([V(0, -0.98, 1.22), V(0, -1.16, 1.14), V(0, -1.32, 0.98), V(0, -1.4, 0.92)], [0.2, 0.19, 0.13, 0.11], coat, n=14)
    m.tube([V(0, -1.33, 0.97), V(0, -1.44, 0.89)], [0.125, 0.11], (0.82, 0.72, 0.6), n=14)
    m.casts = False
    for s in (-1, 1):
        m.blob(V(s * 0.05, -1.468, 0.9), (0.025, 0.015, 0.03), DARK, nu=8, nv=5)
    m.casts = True
    eyes(m, 0.165, -1.17, 1.19, 0.033)
    for s in (-1, 1):
        ear(m, (s * 0.15, -0.96, 1.26), (s * 0.43, -0.95, 1.2), 0.075, coat, (0.7, 0.45, 0.4))
        m.tube([V(s * 0.11, -1.03, 1.34), V(s * 0.3, -1.05, 1.4), V(s * 0.42, -1.12, 1.52), V(s * 0.4, -1.18, 1.66)],
               [0.055, 0.046, 0.03, 0.005], HORN, n=8)
    m.blob(V(0, -1.05, 1.34), (0.11, 0.09, 0.07), dark, nu=10, nv=7)  # Forelock.
    wood = (0.4, 0.28, 0.17)
    m.tube([V(-0.45, -0.74, 1.4), V(-0.22, -0.74, 1.46), V(0, -0.74, 1.48), V(0.22, -0.74, 1.46), V(0.45, -0.74, 1.4)],
           [0.055] * 5, wood, n=8)  # Yoke.
    for s in (-1, 1):  # Its bows, round the neck.
        m.tube([V(s * 0.27, -0.74, 1.46), V(s * 0.31, -0.76, 1.15), V(s * 0.16, -0.76, 0.93), V(0, -0.76, 0.89)],
               [0.022] * 4, shade(wood, 0.8), n=6)
    m.tube([V(0, 0.82, 1.3), V(0, 0.93, 1.05), V(0, 0.95, 0.65)], [0.045, 0.03, 0.025], coat, n=8)
    m.blob(V(0, 0.95, 0.55), (0.055, 0.055, 0.13), dark, nu=8, nv=7)


ANIMALS = {"deer": deer, "boar": boar, "sheep": sheep, "wolf": wolf, "ox": ox}


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    out = os.path.abspath(argv[0]) if argv else os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "models", "animals")
    os.makedirs(out, exist_ok=True)
    for name, make in ANIMALS.items():
        sizes = []
        for lo in (False, True):
            clear_scene()
            m = Model(seed=sum(map(ord, name)), lo=lo)
            make(m)
            full = name + ("_lo" if lo else "")
            ob = m.to_object(full)
            ob.data.calc_loop_triangles()
            sizes.append(len(ob.data.loop_triangles))
            export_glb(ob, os.path.join(out, full + ".glb"))
        print("%-6s %5d triangles, %5d light" % (name, sizes[0], sizes[1]))


if __name__ == "__main__":
    main()
