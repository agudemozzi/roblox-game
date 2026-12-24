# Kit de torres en ruinas para Roblox. Uso:
#   blender --background --python kit_ruinas.py -- <carpeta_salida>
# 1 unidad = 1 stud. Tapa en z = 0. Las tapas son poligonos regulares de area = lado^2.
import bpy, sys, math, random, os
import numpy as np
from mathutils import Vector

OUT = sys.argv[sys.argv.index("--") + 1]
os.makedirs(OUT, exist_ok=True)
SIZE, TILE = 1024, 8.8
nrng = np.random.default_rng(7)

# ---------- texturas ----------
def noise(beta):
    f = np.fft.fft2(nrng.standard_normal((SIZE, SIZE)))
    k = np.hypot(*np.meshgrid(np.fft.fftfreq(SIZE), np.fft.fftfreq(SIZE))); k[0, 0] = 1
    n = np.real(np.fft.ifft2(f / k ** beta))
    return (n - n.mean()) / n.std()

def save(name, rgb):
    im = bpy.data.images.new(name, SIZE, SIZE, alpha=True)
    a = np.ones((SIZE, SIZE, 4), np.float32); a[..., :3] = np.clip(rgb, 0, 1)
    im.pixels.foreach_set(a.ravel())
    im.filepath_raw = os.path.join(OUT, name + ".png"); im.file_format = "PNG"; im.save()

def wall_layout():
    y, x = np.mgrid[0:SIZE, 0:SIZE].astype(float)
    gap = np.full((SIZE, SIZE), 1e9); tone = np.ones((SIZE, SIZE)); rh = SIZE / 8
    for r in range(8):
        band = (y >= r * rh) & (y < (r + 1) * rh)
        cuts = np.cumsum(nrng.uniform(0.7, 1.3, 5)); xs = np.sort((cuts / cuts[-1] * SIZE + nrng.uniform(0, SIZE)) % SIZE)
        dx = np.min([np.minimum(np.abs(x - c), SIZE - np.abs(x - c)) for c in xs], axis=0)
        gap[band] = np.minimum(dx, np.minimum(y - r * rh, (r + 1) * rh - y))[band]
        tone[band] = nrng.uniform(0.82, 1.18, len(xs))[np.searchsorted(xs, x) % len(xs)][band]
    return gap, tone

def slab_layout():
    y, x = np.mgrid[0:SIZE, 0:SIZE].astype(float)
    d1 = np.full((SIZE, SIZE), 1e9); d2 = d1.copy(); tone = np.ones((SIZE, SIZE))
    for i in range(7):
        for j in range(7):
            px, py = (i + .5 + nrng.uniform(-.3, .3)) * SIZE / 7, (j + .5 + nrng.uniform(-.3, .3)) * SIZE / 7
            d = np.hypot(np.minimum(np.abs(x - px), SIZE - np.abs(x - px)), np.minimum(np.abs(y - py), SIZE - np.abs(y - py)))
            near = d < d1
            d2 = np.where(near, d1, np.minimum(d2, d)); tone = np.where(near, nrng.uniform(.85, 1.15), tone); d1 = np.where(near, d, d1)
    return (d2 - d1) / 2, tone

def textures():
    layouts = {"pared": wall_layout(), "tapa": slab_layout()}
    fine, big, patch = noise(1.0), noise(2.0), noise(1.8)
    for part, (gap, tone) in layouts.items():
        height = np.clip(gap / 14, 0, 1) + fine * 0.05 + big * 0.06
        gx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * 4.0
        gy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * 4.0
        n = np.dstack([-gx, -gy, np.ones_like(gx)]); n /= np.linalg.norm(n, axis=2, keepdims=True)
        save(f"{part}_normal", n * 0.5 + 0.5)
        # zona: color de piedra, color de cobertura, cantidad en pared y en tapa
        for zone, (stone, cover, cw, ct) in enumerate((
                ((134, 128, 117), (88, 122, 56), .10, .45),     # dia: musgo
                ((172, 132, 100), (150, 136, 70), .08, .40),    # atardecer: pasto seco
                ((106, 108, 124), (228, 234, 244), .12, .80),   # anochecer: nieve
                ((78, 86, 112), (170, 206, 236), .12, .70),     # estratosfera: hielo
                ((92, 86, 108), (110, 120, 170), .02, .08)), 1):  # espacio
            amount = cw if part == "pared" else ct
            col = np.array(stone) / 255 * (tone * (1 + fine * 0.07 + big * 0.06))[..., None]
            col *= (0.55 + 0.45 * np.clip(gap / 7, 0, 1))[..., None]
            m = np.clip((patch - (1.6 - amount * 2.4)) * 1.5 + (gap < 10) * amount, 0, 1)[..., None]
            col = col * (1 - m) + np.array(cover) / 255 * (1 + fine * 0.14)[..., None] * m
            save(f"{part}_{zone}", col)

# ---------- mallas ----------
class Mesh:
    def __init__(s): s.v, s.f, s.uv = [], [], []
    def face(s, pts, uvs=None):
        o = len(s.v); s.v += [tuple(p) for p in pts]; s.f.append(tuple(range(o, o + len(pts))))
        s.uv += uvs or [(0, 0)] * len(pts)
    def build(s, name, parent):
        if not s.f: return 0
        me = bpy.data.meshes.new(name); me.from_pydata(s.v, [], s.f); me.update()
        me.uv_layers.new(name="UVMap").data.foreach_set("uv", [c for uv in s.uv for c in uv])
        mat = bpy.data.materials.new(name); me.materials.append(mat)
        ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob); ob.parent = parent
        return sum(len(p.vertices) - 2 for p in me.polygons)

class Poly:
    def __init__(s, n, side):
        s.n = n; s.R = math.sqrt(2 / (n * math.sin(2 * math.pi / n))) * side
        s.perim = 2 * n * s.R * math.sin(math.pi / n); s.repeat = max(1, round(s.perim / TILE))
    def c(s, i, k, z):
        a = 2 * math.pi * i / s.n
        return (s.R * k * math.cos(a), s.R * k * math.sin(a), z)
    def u(s, i): return i / s.n * s.repeat
    def face_radius(s, a):
        sec = 2 * math.pi / s.n
        return s.R * math.cos(sec / 2) / math.cos(a % sec - sec / 2)
    def quad(s, m, i, z0, z1, k0, k1):
        m.face([s.c(i, k0, z0), s.c(i + 1, k0, z0), s.c(i + 1, k1, z1), s.c(i, k1, z1)],
               [(s.u(i), z0 / TILE), (s.u(i + 1), z0 / TILE), (s.u(i + 1), z1 / TILE), (s.u(i), z1 / TILE)])
    def band(s, m, z0, z1, k0, k1):
        for i in range(s.n): s.quad(m, i, z0, z1, k0, k1)

def crown(p, side):
    m = Mesh(); w = side * 1.5
    m.face([p.c(i, 1, 0) for i in range(p.n)], [(.5 + p.c(i, 1, 0)[0] / w, .5 + p.c(i, 1, 0)[1] / w) for i in range(p.n)])
    return m

def cornice(p):
    m = Mesh()
    p.band(m, -.55, 0, 1, 1); p.band(m, -.55, -.55, .95, 1)
    p.band(m, -1.05, -.55, .985, .985); p.band(m, -1.05, -1.05, .93, .985)
    return m

def wall_rows(p, rng, body, dark, z, rows, k, hole_chance):
    uvs = [(0, 0), (.12, 0), (.12, .05), (0, .05)]
    for row in range(rows):
        z0 = z - 1.1
        holes = {rng.randrange(p.n)} if row and rng.random() < hole_chance else set()
        for i in range(p.n):
            if i not in holes: p.quad(body, i, z0, z, k, k); continue
            ki, j = k - .45 / p.R, i + 1
            dark.face([p.c(i, ki, z0), p.c(j, ki, z0), p.c(j, ki, z), p.c(i, ki, z)])
            body.face([p.c(i, k, z0), p.c(j, k, z0), p.c(j, ki, z0), p.c(i, ki, z0)], uvs)
            body.face([p.c(i, ki, z), p.c(j, ki, z), p.c(j, k, z), p.c(i, k, z)], uvs)
            body.face([p.c(i, k, z0), p.c(i, ki, z0), p.c(i, ki, z), p.c(i, k, z)], uvs)
            body.face([p.c(j, ki, z0), p.c(j, k, z0), p.c(j, k, z), p.c(j, ki, z)], uvs)
        z = z0
    return z

def greenery(p, rng, side):
    g = Mesh()
    base = rng.uniform(0, 6.28)
    for start in (base, base + rng.uniform(1.7, 2.5), base + rng.uniform(3.8, 4.6)):
        a, z, length = start, -.1, rng.uniform(.5, 1.1) * side
        while z > -length:
            for _ in range(3):
                aa = a + rng.uniform(-.18, .18)
                r = p.face_radius(aa) * (1.0 if z > -1.1 else .95) + .04
                s = rng.uniform(.3, .55)
                c = Vector((math.cos(aa) * r, math.sin(aa) * r, z)); t = Vector((-math.sin(aa), math.cos(aa), 0)) * s * .7
                g.face([c - t, c - Vector((0, 0, s * 1.3)), c + t])
            z -= .4; a += rng.uniform(-.05, .05)
    for _ in range(int(side * 5)):
        a = rng.uniform(0, 6.283); r = p.face_radius(a) * rng.uniform(.6, .95)
        x, y = r * math.cos(a), r * math.sin(a)
        for _ in range(2):
            t = rng.uniform(0, 3.14); w = Vector((math.cos(t), math.sin(t), 0)) * .07
            c = Vector((x, y, 0)); tip = c + Vector((rng.uniform(-.18, .18), rng.uniform(-.18, .18), rng.uniform(.2, .45)))
            g.face([c - w, c + w, tip]); g.face([tip, c + w, c - w])
    return g

def icicles(p, rng):
    m = Mesh()
    for _ in range(int(p.perim * 1.1)):
        a = rng.uniform(0, 6.283); r = p.face_radius(a) * .97; L = rng.uniform(.35, 1.6); w = .09 + L * .05
        c = Vector((math.cos(a) * r, math.sin(a) * r, -1.0)); tip = c - Vector((0, 0, L))
        q = [c + Vector((math.cos(a + i * 2.09) * w, math.sin(a + i * 2.09) * w, 0)) for i in range(3)]
        for i in range(3): m.face([q[(i + 1) % 3], q[i], tip])
    return m

def crystals(p, rng, side, z):
    m = Mesh()
    for _ in range(7):
        a = rng.uniform(0, 6.283); L = rng.uniform(.22, .42) * side; w = L * .12
        d = Vector((math.cos(a), math.sin(a), rng.uniform(-.9, -.15))).normalized()
        base = Vector((math.cos(a) * p.R * .55, math.sin(a) * p.R * .55, z + rng.uniform(-.1, .1) * side))
        q = d.to_track_quat("Z", "Y")
        ring = lambda zz, ww: [base + q @ Vector((ww * math.cos(k * math.pi / 3), ww * math.sin(k * math.pi / 3), zz)) for k in range(6)]
        r0, r1, tip = ring(0, w), ring(L * .75, w * .9), base + q @ Vector((0, 0, L))
        for k in range(6):
            j = (k + 1) % 6
            m.face([r0[k], r0[j], r1[j], r1[k]]); m.face([r1[k], r1[j], tip])
    return m

def rock(p, rng, side, z):
    """cimiento de roca que se afina hacia abajo (torres flotantes)"""
    m = Mesh(); depth = side * 1.1; rings = []
    for step in range(7):
        t = step / 6; k = .93 * (1 - t) ** .65 + .03
        rings.append([Vector(p.c(i, k * (rng.uniform(.82, 1.12) if 0 < step < 6 else 1), z - depth * t)) +
                      Vector((0, 0, rng.uniform(-.05, .05) * depth if 0 < step < 6 else 0)) for i in range(p.n)])
    for a, b in zip(rings, rings[1:]):
        for i in range(p.n):
            j = (i + 1) % p.n
            pts = [b[i], b[j], a[j], a[i]]
            m.face(pts, [(p.u(i), pts[0].z / TILE), (p.u(i + 1), pts[1].z / TILE), (p.u(i + 1), pts[2].z / TILE), (p.u(i), pts[3].z / TILE)])
    return m

def tower(name, n, side, seed, floating):
    rng = random.Random(seed); p = Poly(n, side)
    root = bpy.data.objects.new(name, None); bpy.context.scene.collection.objects.link(root)
    body, dark = Mesh(), Mesh()
    tris = 0
    if floating:
        z = wall_rows(p, rng, body, dark, -1.05, 3, .945, .6)
        parts = [("Cuerpo", body), ("Cimiento", rock(p, rng, side, z)), ("Cristales", crystals(p, rng, side, z - side * .25))]
    else:
        z = wall_rows(p, rng, body, dark, -1.05, 9, .945, .65)
        p.band(body, -14, z, .945, .945)
        p.band(body, -14, -14, 1.04, .945); p.band(body, -15.2, -14, 1.04, 1.04); p.band(body, -15.2, -15.2, .945, 1.04)
        p.band(body, -45, -15.2, .945, .945)
        shaft = Mesh(); p.band(shaft, -445, -45, .945, .945)
        parts = [("Cuerpo", body), ("Fuste", shaft)]
    col = Mesh()
    col.face([p.c(i, 1, 0) for i in range(p.n)]); col.face([p.c(i, 1, -.5) for i in reversed(range(p.n))]); p.band(col, -.5, 0, 1, 1)
    parts += [("Tapa", col), ("Corona", crown(p, side)), ("Cornisa", cornice(p)), ("Huecos", dark),
              ("Verde", greenery(p, rng, side)), ("Hielo", icicles(p, rng))]
    for part, mesh in parts:
        t = mesh.build(f"{name}_{part}", root)
        if part not in ("Tapa", "Verde", "Hielo"): tris += t
    print("TRIS", name, tris)

bpy.ops.wm.read_factory_settings(use_empty=True)
textures()
for i, n in enumerate((12, 10, 8)):
    tower(f"Grande{i + 1}", n, 9.0, 20 + i, False)
    tower(f"Chica{i + 1}", n, 5.5, 40 + i, False)
    tower(f"Flotante{i + 1}", n, 7.0, 60 + i, True)
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "kit_ruinas.glb"), export_format="GLB", export_yup=True)
