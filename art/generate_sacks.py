"""
สร้างโมเดลกระสอบเสื้อมือสอง (ก้อนอัดแน่น + สายรัด + ฟิล์มพลาสติก) และ texture ของทุกชนิดกระสอบ

    python art/generate_sacks.py

ผลลัพธ์
    art/sacks/Bale.obj               โมเดล 1 ไฟล์ ใช้ร่วมกันทุกชนิดกระสอบ (หน่วย = stud)
    art/sacks/texture/<SackId>.png   texture 1024x1024 ต่อชนิดกระสอบ (ห่อรอบโมเดลแบบกล่อง 6 ด้าน)
    art/sacks/sack_preview.png       ภาพตัวอย่าง render 3D ทุกชนิด

แนวคิด
  - ทรง: กล่องขอบมน บวมพองเป็นหมอนระหว่างสายรัด สายรัดกดเนื้อผ้าให้ยุบเป็นร่อง + ผิวขรุขระเหมือนผ้ายัดแน่น
  - texture: เสื้อพับยัดเบียดกันหลายสิบตัว (สีพื้น / ลายทาง / สก็อต / ยีนส์ / ลายพราง / ลายสกรีนจากเสื้อในเกม)
             ทับด้วยฟิล์มพลาสติกยับมันวาว แล้วสายรัด PP ตรงกับร่องบนโมเดลพอดี
  - แต่ละชนิดต่างกันที่ สีสายรัด / โทนผ้า / ความแรร์ของลายสกรีนที่โผล่ / ป้ายหน้ากระสอบ
"""

import glob
import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(ROOT, "sacks")
OUT_TEX = os.path.join(OUT, "texture")
PRINTS_DIR = os.path.join(ROOT, "shirts", "png")

# ---------------------------------------------------------------------------
# รูปทรง (stud) — ต้องตรงกับ GameConfig.Sacks.BaleSize
# ---------------------------------------------------------------------------
SIZE = np.array([2.8, 2.3, 2.2])  # กว้าง (X) / สูง (Y) / ลึก (Z)
HALF = SIZE / 2
RADIUS = 0.40  # ความมนของขอบ
N = 34  # ความละเอียดต่อด้าน (6*N*N*2 สามเหลี่ยม)
BULGE = 0.10  # หน้ากระสอบพองออก
V_STRAPS = [-0.96, -0.32, 0.32, 0.96]  # สายรัดแนวตั้ง (ตำแหน่ง X) พันรอบ หน้า-บน-หลัง-ล่าง
H_STRAPS = [-0.5, 0.5]  # สายรัดแนวนอน (ตำแหน่ง Y) พันรอบ หน้า-ขวา-หลัง-ซ้าย
STRAP_HALF = 0.05  # ครึ่งความกว้างสายรัด
PINCH = 0.075  # สายรัดกดผ้าลึกแค่ไหน
PINCH_W = 0.20

TEX = 1024
PAD = 6  # px กันสีซึมข้ามช่อง

AX = np.eye(3)
X, Y, Z = AX
# (ชื่อ, normal ออกนอก, แกนขวา, แกนขึ้น)  ขวา x ขึ้น = normal → มองจากด้านนอกไม่กลับด้าน
FACES = [
    ("front", Z, X, Y),
    ("back", -Z, -X, Y),
    ("right", X, -Z, Y),
    ("left", -X, Z, Y),
    ("top", Y, X, -Z),
    ("bottom", -Y, X, Z),
]


def face_dims(a, b):
    return float(np.abs(a) @ SIZE), float(np.abs(b) @ SIZE)


def tile_rects():
    """แบ่ง atlas 2 แถว แต่ละแถว 3 ช่อง กว้างตามขนาดจริงของด้านนั้น (ความละเอียดใกล้เคียงกันทุกด้าน)"""
    rects = []
    for row in range(2):
        faces = FACES[row * 3:row * 3 + 3]
        widths = [face_dims(a, b)[0] for _, _, a, b in faces]
        total = sum(widths)
        x = 0.0
        for w in widths:
            x1 = x + TEX * w / total
            rects.append((round(x), row * TEX // 2, round(x1), (row + 1) * TEX // 2))
            x = x1
    return rects


RECTS = tile_rects()


def u_to_px(u, x0, x1):
    """พิกัดบนผิวด้าน (-1..1) → พิกเซลใน atlas (เว้นขอบ PAD)"""
    return x0 + PAD + (u + 1) / 2 * (x1 - x0 - 2 * PAD)


# ---------------------------------------------------------------------------
# Mesh
# ---------------------------------------------------------------------------

rng_noise = np.random.default_rng(7)
NOISE = []
for amp, fmin, fmax, count in [(0.022, 1.6, 3.2, 6), (0.010, 5.0, 8.0, 8), (0.004, 11, 16, 8)]:
    for _ in range(count):
        d = rng_noise.normal(size=3)
        d /= np.linalg.norm(d)
        NOISE.append((amp, d * rng_noise.uniform(fmin, fmax), rng_noise.uniform(0, 2 * math.pi)))


def displacement(pos, A, B):
    """ระยะดันออกตาม normal: พองกลางหน้า + ร่องสายรัด + ผิวขรุขระ (คำนวณจากค่าที่ใช้ร่วมกันตรงรอยต่อ → โมเดลไม่แตก)"""
    d = BULGE * (1 - A ** 2) * (1 - B ** 2)
    for xs in V_STRAPS:
        dist = pos[..., 0] - xs
        d -= PINCH * np.exp(-(dist / PINCH_W) ** 2)
        d += 0.012 * np.exp(-(dist / STRAP_HALF) ** 8)  # ตัวสายนูนขึ้นมานิดนึงจากก้นร่อง
    for ys in H_STRAPS:
        dist = pos[..., 1] - ys
        d -= PINCH * np.exp(-(dist / PINCH_W) ** 2)
        d += 0.012 * np.exp(-(dist / STRAP_HALF) ** 8)
    for amp, k, ph in NOISE:
        d += amp * np.sin(pos @ k + ph)
    return d


def build_mesh():
    t = np.linspace(-1, 1, N + 1)
    g = np.sin(t * math.pi / 2)  # จุดถี่ขึ้นใกล้ขอบมน
    inner = HALF - RADIUS
    verts, uvs, faces, face_id = [], [], [], []
    offset = 0
    for fi, (_name, n, a, b) in enumerate(FACES):
        A, B = np.meshgrid(g, g, indexing="xy")
        c = n[None, None, :] + A[..., None] * a + B[..., None] * b
        p = c * HALF
        q = np.clip(p, -inner, inner)
        d = p - q
        dn = d / np.linalg.norm(d, axis=-1, keepdims=True)
        pos = q + RADIUS * dn
        P = pos + dn * displacement(pos, A, B)[..., None]

        u = (pos @ a) / float(np.abs(a) @ HALF)
        v = (pos @ b) / float(np.abs(b) @ HALF)
        x0, y0, x1, y1 = RECTS[fi]
        px = u_to_px(u, x0, x1)
        py = u_to_px(-v, y0, y1)
        uv = np.stack([px / TEX, 1 - py / TEX], axis=-1)

        verts.append(P.reshape(-1, 3))
        uvs.append(uv.reshape(-1, 2))
        for j in range(N):
            for i in range(N):
                k00 = offset + j * (N + 1) + i
                k10 = k00 + 1
                k01 = k00 + N + 1
                k11 = k01 + 1
                faces.append((k00, k10, k11))
                faces.append((k00, k11, k01))
                face_id += [fi, fi]
        offset += (N + 1) ** 2
    V = np.vstack(verts)
    UV = np.vstack(uvs)
    F = np.array(faces)

    # normal เฉลี่ยข้ามรอยต่อ (จุดซ้ำตำแหน่งเดียวกันได้ normal เดียวกัน → ไม่เห็นตะเข็บแสง)
    fn = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]])
    keys = {}
    group = np.empty(len(V), dtype=int)
    for i, v in enumerate(np.round(V, 5)):
        group[i] = keys.setdefault(tuple(v), len(keys))
    acc = np.zeros((len(keys), 3))
    for corner in range(3):
        np.add.at(acc, group[F[:, corner]], fn)
    Nrm = acc[group]
    Nrm /= np.linalg.norm(Nrm, axis=1, keepdims=True)
    return {"verts": V, "uv": UV, "faces": F, "normals": Nrm}


def write_obj(mesh, path):
    V, UV, F, Nrm = mesh["verts"], mesh["uv"], mesh["faces"], mesh["normals"]
    lines = ["# Thrift Sack Tycoon - clothing bale (units = studs)", "o Bale"]
    lines += [f"v {v[0]:.4f} {v[1]:.4f} {v[2]:.4f}" for v in V]
    lines += [f"vt {u[0]:.5f} {u[1]:.5f}" for u in UV]
    lines += [f"vn {n[0]:.4f} {n[1]:.4f} {n[2]:.4f}" for n in Nrm]
    lines += [f"f {a + 1}/{a + 1}/{a + 1} {b + 1}/{b + 1}/{b + 1} {c + 1}/{c + 1}/{c + 1}" for a, b, c in F]
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    ext = V.max(axis=0) - V.min(axis=0)
    print(f"mesh Bale: {len(F)} tris, size {ext[0]:.2f} x {ext[1]:.2f} x {ext[2]:.2f} studs")


# ---------------------------------------------------------------------------
# Texture
# ---------------------------------------------------------------------------

S = 2  # วาดใหญ่ 2 เท่าแล้วย่อ (ขอบเนียน)


def hexc(h):
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)], dtype=float)


STYLES = {
    "Basic": {
        "strap": "#1c1c1e", "film": 0.10, "print_chance": 0.10, "tiers": ["cm_", "uc_"],
        "palette": ["#2b2b2e", "#3d3f45", "#5a5d63", "#7a7c80", "#c9c6bd", "#2c3a52", "#4a3b2e",
                    "#5e6b45", "#7d2f2f", "#a89c80", "#e6e2d8", "#1f2a3a"],
        "patterns": {"solid": 6, "stripes": 2, "denim": 1, "plaid": 1, "camo": 0.5},
        "label": "#d8d2bf",
    },
    "RawCotton": {
        "strap": "#2f9a4c", "film": 0.12, "print_chance": 0.20, "tiers": ["cm_", "uc_", "r_"],
        "palette": ["#efe9dc", "#d9cdb4", "#c23b3b", "#2f6fd6", "#f2c230", "#1e1e22", "#3fa06a",
                    "#e87a2b", "#7a4fc2", "#f4f4f4", "#3b475e", "#e05c8a"],
        "patterns": {"solid": 5, "stripes": 2.5, "denim": 0.7, "plaid": 1.5, "camo": 0.5},
        "label": "#f1ead6",
    },
    "Import": {
        "strap": "#2d63d8", "film": 0.12, "print_chance": 0.32, "tiers": ["uc_", "r_", "e_"],
        "palette": ["#f7f7f7", "#1a1a1d", "#d63a3a", "#1f5fd1", "#ffd23b", "#27a35a", "#ff7f2a",
                    "#8b4fd6", "#29b7c9", "#e8e0cc", "#263652", "#f05d97"],
        "patterns": {"solid": 4, "stripes": 2.5, "denim": 0.7, "plaid": 1.5, "camo": 1},
        "label": "#ffffff",
    },
    "Japan": {
        "strap": "#d0303e", "film": 0.11, "print_chance": 0.34, "tiers": ["r_", "e_", "lgd_"],
        "palette": ["#f5f1e8", "#1b2440", "#c9333f", "#e8b9c1", "#7fa7c9", "#2d2d30", "#d9c27a",
                    "#5c7f5e", "#efe3cf", "#3e5f8a", "#a63d40", "#8a8f99"],
        "patterns": {"solid": 4, "stripes": 3, "denim": 1, "plaid": 2.5, "camo": 0.3},
        "label": "#fbf6ea",
    },
    "VintageUSA": {
        "strap": "#e3b02a", "film": 0.12, "print_chance": 0.55, "tiers": ["e_", "lgd_", "mt_", "r_"],
        "palette": ["#2a2826", "#3a3633", "#7b2f2a", "#a8823c", "#4e6a8c", "#d9cfb8", "#5b6b4a",
                    "#8a3d2c", "#33465e", "#c7b48f", "#1f1f21", "#6f5b4a"],
        "patterns": {"solid": 4, "stripes": 1.5, "denim": 1.3, "plaid": 1.5, "camo": 1},
        "label": "#efe2c2",
        "faded": True,
    },
}


def load_prints():
    prints = {}
    for path in glob.glob(os.path.join(PRINTS_DIR, "*.png")):
        name = os.path.basename(path)
        prefix = name.split("_")[0] + "_"
        prints.setdefault(prefix, []).append(Image.open(path).convert("RGBA"))
    return prints


def rotated_coords(h, w, ang):
    yy, xx = np.mgrid[0:h, 0:w].astype(float)
    c, s = math.cos(ang), math.sin(ang)
    return xx * c + yy * s, -xx * s + yy * c


def pattern(kind, h, w, base, accent, rng, faded):
    rx, ry = rotated_coords(h, w, rng.uniform(0, math.pi))
    img = np.empty((h, w, 3))
    img[:] = base
    if kind == "stripes":
        period = rng.uniform(10, 34) * S
        duty = rng.uniform(0.25, 0.6)
        m = ((rx / period) % 1.0) < duty
        img[m] = accent
        if rng.random() < 0.4:  # เส้นเล็กคั่น
            m2 = np.abs(((rx / period) % 1.0) - duty - 0.12) < 0.03
            img[m2] = accent * 0.5 + 255 * 0.5
    elif kind == "plaid":
        period = rng.uniform(26, 50) * S
        bx = ((rx / period) % 1.0) < 0.38
        by = ((ry / period) % 1.0) < 0.38
        img = img * (1 - 0.45 * bx[..., None]) + accent * 0.45 * bx[..., None]
        img = img * (1 - 0.45 * by[..., None]) + accent * 0.45 * by[..., None]
        thin = (np.abs(((rx / period) % 1.0) - 0.7) < 0.035) | (np.abs(((ry / period) % 1.0) - 0.7) < 0.035)
        img[thin] = img[thin] * 0.4 + 255 * 0.6
    elif kind == "denim":
        tone = rng.uniform(0.55, 1.1)
        img[:] = np.array([52, 84, 138]) * tone
        twill = np.sin((rx + ry) * 1.3 / S) * 0.5 + 0.5
        img *= (0.85 + 0.2 * twill)[..., None]
        fade = rng.normal(0, 1, (max(h // 24, 2), max(w // 24, 2)))
        fade = np.asarray(Image.fromarray(((fade - fade.min()) / (np.ptp(fade) + 1e-6) * 255).astype(np.uint8)).resize((w, h), Image.BICUBIC)) / 255.0
        img = img * (1 - 0.35 * fade[..., None]) + np.array([170, 190, 215]) * 0.35 * fade[..., None]
    elif kind == "camo":
        cols = [base, accent, base * 0.55, (base + accent) / 2 * 0.8]
        noise = rng.normal(0, 1, (max(h // 18, 2), max(w // 18, 2)))
        noise = np.asarray(Image.fromarray(((noise - noise.min()) / (np.ptp(noise) + 1e-6) * 255).astype(np.uint8)).resize((w, h), Image.BICUBIC)) / 255.0
        idx = np.clip((noise * 4).astype(int), 0, 3)
        for i, col in enumerate(cols):
            img[idx == i] = col
    # เนื้อผ้า: เสี้ยนผ้า + ทอ
    img *= (1 + rng.normal(0, 0.035, (h, w)))[..., None]
    weave = np.sin(rx * 2.2 / S) * np.sin(ry * 2.2 / S)
    img *= (1 + 0.025 * weave)[..., None]
    if faded:  # ซีดแบบวินเทจ
        img = img * 0.82 + np.array([200, 190, 170]) * 0.18
    return img


def paste_print(img, mask, prints, rng, faded):
    """แปะลายสกรีน (บางส่วน) ลงบนเสื้อพับ"""
    h, w = img.shape[:2]
    src = prints[rng.integers(len(prints))]
    size = int(min(h, w) * rng.uniform(0.9, 1.5))
    if size < 16:
        return img
    art = src.resize((size, size), Image.LANCZOS).rotate(rng.uniform(-35, 35), resample=Image.BICUBIC, expand=False)
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ox = int(rng.uniform(-size * 0.35, w - size * 0.65))
    oy = int(rng.uniform(-size * 0.35, h - size * 0.65))
    layer.alpha_composite(art, (max(ox, 0), max(oy, 0)), (max(-ox, 0), max(-oy, 0)))
    arr = np.asarray(layer).astype(float)
    alpha = arr[..., 3:4] / 255.0
    if faded:  # หมึกแตกลายงา
        crack = rng.random((h, w)) > 0.18
        alpha = alpha * crack[..., None] * 0.85
    return img * (1 - alpha) + arr[..., :3] * alpha


def blob_polygon(cx, cy, w, h, ang, rng):
    """เสื้อพับ: สี่เหลี่ยมมนบิดๆ (+ แขนเสื้อโผล่บางตัว)"""
    pts = []
    e = rng.uniform(3.5, 7)
    n = 40
    for i in range(n):
        t = 2 * math.pi * i / n
        ct, st = math.cos(t), math.sin(t)
        x = w / 2 * math.copysign(abs(ct) ** (2 / e), ct)
        y = h / 2 * math.copysign(abs(st) ** (2 / e), st)
        r = 1 + rng.normal(0, 0.025)
        pts.append((x * r, y * r))
    if rng.random() < 0.35:  # แขนเสื้อ
        side = rng.choice([-1, 1])
        sy = rng.uniform(-0.3, 0.3) * h
        sleeve = [(side * w / 2 * 0.9, sy - h * 0.18), (side * (w / 2 + h * 0.35), sy - h * 0.05),
                  (side * (w / 2 + h * 0.3), sy + h * 0.2), (side * w / 2 * 0.9, sy + h * 0.15)]
        pts = pts + [pts[0]] + sleeve
    c, s = math.cos(ang), math.sin(ang)
    return [(cx + x * c - y * s, cy + x * s + y * c) for x, y in pts]


def cloth_piece(canvas, style, prints, rng):
    H, W = canvas.shape[:2]
    pw = rng.uniform(0.22, 0.55) * W * (1 if rng.random() < 0.7 else 1.3)
    ph = rng.uniform(0.14, 0.32) * H
    ang = rng.normal(0, 0.35) + (math.pi / 2 if rng.random() < 0.25 else 0)
    cx = rng.uniform(-0.08, 1.08) * W
    cy = rng.uniform(-0.08, 1.08) * H
    poly = blob_polygon(cx, cy, pw, ph, ang, rng)
    xs = [p[0] for p in poly]
    ys = [p[1] for p in poly]
    margin = 14 * S
    x0, y0 = int(max(min(xs) - margin, 0)), int(max(min(ys) - margin, 0))
    x1, y1 = int(min(max(xs) + margin, W)), int(min(max(ys) + margin, H))
    if x1 - x0 < 4 or y1 - y0 < 4:
        return
    h, w = y1 - y0, x1 - x0
    mimg = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mimg).polygon([(x - x0, y - y0) for x, y in poly], fill=255)
    mask = np.asarray(mimg).astype(float) / 255.0

    # เงาใต้เสื้อ (ผ้ายัดซ้อนกันลึก)
    shadow = np.asarray(mimg.filter(ImageFilter.GaussianBlur(7 * S))).astype(float) / 255.0
    shadow = np.roll(shadow, (3 * S, 2 * S), axis=(0, 1))
    region = canvas[y0:y1, x0:x1]
    region *= (1 - 0.55 * shadow)[..., None]

    palette = style["palette"]
    base = hexc(palette[rng.integers(len(palette))]) * rng.uniform(0.85, 1.08)
    accent = hexc(palette[rng.integers(len(palette))])
    kinds = list(style["patterns"].keys())
    weights = np.array(list(style["patterns"].values()), dtype=float)
    kind = kinds[rng.choice(len(kinds), p=weights / weights.sum())]
    img = pattern(kind, h, w, base, accent, rng, style.get("faded", False))

    if kind in ("solid", "camo") and rng.random() < style["print_chance"] * 1.6:
        tier = style["tiers"][rng.integers(len(style["tiers"]))]
        pool = prints.get(tier) or prints.get("cm_")
        if pool:
            img = paste_print(img, mask, pool, rng, style.get("faded", False))

    # แสงเงา: ตรงกลางนูนสว่าง ขอบยุบเข้าไปมืด
    soft = np.asarray(mimg.filter(ImageFilter.GaussianBlur(9 * S))).astype(float) / 255.0
    img *= (0.62 + 0.45 * np.clip(soft * 1.3, 0, 1))[..., None]
    # รอยพับ / รอยยับ
    for _ in range(rng.integers(1, 4)):
        lx, ly = rng.uniform(0, w), rng.uniform(0, h)
        la = rng.uniform(0, math.pi)
        dist = (np.mgrid[0:h, 0:w][1] - lx) * math.sin(la) - (np.mgrid[0:h, 0:w][0] - ly) * math.cos(la)
        width = rng.uniform(2.5, 6) * S
        img *= (1 - 0.38 * np.exp(-(dist / width) ** 2))[..., None]
        img += (255 - img) * (0.16 * np.exp(-((dist - width * 1.8) / (width * 1.2)) ** 2))[..., None]
    # ตะเข็บ/ชายผ้า: ขอบเข้มนิดๆ
    edge = np.clip((np.asarray(mimg.filter(ImageFilter.GaussianBlur(1.5 * S))).astype(float) / 255.0 - 0.5) * 3, 0, 1)
    img *= (0.78 + 0.22 * edge)[..., None]

    region[:] = region * (1 - mask[..., None]) + img * mask[..., None]


def film_overlay(canvas, style, rng):
    """ฟิล์มพลาสติกห่อ: ฝ้าขาวบางๆ + รอยยับมันวาว"""
    H, W = canvas.shape[:2]
    canvas[:] = canvas * (1 - style["film"]) + np.array([228, 234, 240]) * style["film"]
    glow = Image.new("L", (W, H), 0)
    sharp = Image.new("L", (W, H), 0)
    dark = Image.new("L", (W, H), 0)
    gd, sd, dd = ImageDraw.Draw(glow), ImageDraw.Draw(sharp), ImageDraw.Draw(dark)
    for _ in range(int(14 * W * H / (700 * 900 * S * S) * 4) + 6):
        x, y = rng.uniform(0, W), rng.uniform(0, H)
        ang = rng.normal(-0.9, 0.6)
        pts = [(x, y)]
        for _ in range(rng.integers(3, 7)):
            ang += rng.normal(0, 0.35)
            step = rng.uniform(25, 70) * S
            x += math.cos(ang) * step
            y += math.sin(ang) * step
            pts.append((x, y))
        gd.line(pts, fill=int(rng.uniform(120, 220)), width=int(rng.uniform(5, 14) * S), joint="curve")
        sd.line(pts, fill=int(rng.uniform(150, 255)), width=max(1, int(rng.uniform(0.8, 2.2) * S)), joint="curve")
        off = [(px + 4 * S, py + 3 * S) for px, py in pts]
        dd.line(off, fill=int(rng.uniform(60, 140)), width=int(rng.uniform(2, 5) * S), joint="curve")
    for _ in range(rng.integers(2, 5)):  # จุดสะท้อนแสง
        x, y = rng.uniform(0, W), rng.uniform(0, H * 0.6)
        rw, rh = rng.uniform(10, 40) * S, rng.uniform(4, 10) * S
        gd.ellipse((x - rw, y - rh, x + rw, y + rh), fill=200)
    g = np.asarray(glow.filter(ImageFilter.GaussianBlur(5 * S))).astype(float) / 255.0 * 0.32
    s = np.asarray(sharp.filter(ImageFilter.GaussianBlur(0.7 * S))).astype(float) / 255.0 * 0.55
    d = np.asarray(dark.filter(ImageFilter.GaussianBlur(2.5 * S))).astype(float) / 255.0 * 0.18
    canvas *= (1 - d)[..., None]
    canvas += (255 - canvas) * np.clip(g + s, 0, 0.9)[..., None]


def draw_label(canvas, style, sack_color, rng, cx, cy):
    """ป้ายกระดาษใต้ฟิล์ม: แถบสีชนิดกระสอบ + บาร์โค้ด + ช่องเกรด (ไม่มีตัวอักษร จะได้ไม่กลับด้าน)"""
    lw, lh = 112 * S, 72 * S
    img = Image.new("RGBA", (lw, lh), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    paper = tuple(int(c) for c in hexc(style["label"])) + (255,)
    d.rounded_rectangle((0, 0, lw - 1, lh - 1), radius=6 * S, fill=paper, outline=(90, 80, 70, 255), width=S)
    d.rectangle((5 * S, 5 * S, lw - 5 * S, 22 * S), fill=tuple(sack_color) + (255,))
    for i in range(3):  # เส้นแทนตัวหนังสือ
        d.rectangle((8 * S, (28 + i * 8) * S, (8 + rng.uniform(30, 60)) * S, (31 + i * 8) * S), fill=(70, 64, 58, 255))
    x = 8 * S
    while x < lw - 10 * S:  # บาร์โค้ด
        bw = int(rng.choice([1, 1, 2, 3]) * S)
        d.rectangle((x, 54 * S, x + bw, 66 * S), fill=(30, 28, 26, 255))
        x += bw + int(rng.choice([1, 2]) * S)
    d.ellipse((lw - 34 * S, 27 * S, lw - 9 * S, 50 * S), outline=tuple(sack_color) + (255,), width=3 * S)
    img = img.rotate(rng.uniform(-8, 8), resample=Image.BICUBIC, expand=True)
    arr = np.asarray(img).astype(float)
    H, W = canvas.shape[:2]
    x0, y0 = int(cx - arr.shape[1] / 2), int(cy - arr.shape[0] / 2)
    x1, y1 = min(x0 + arr.shape[1], W), min(y0 + arr.shape[0], H)
    sub = arr[:y1 - y0, :x1 - x0]
    a = sub[..., 3:4] / 255.0
    canvas[y0:y1, x0:x1] = canvas[y0:y1, x0:x1] * (1 - a) + sub[..., :3] * a


def strap_bands(fi, W, H):
    """ตำแหน่งสายรัดบนด้านนี้ (พิกัด canvas): [(แนว 'v'|'h', ตำแหน่งกลาง, ครึ่งความกว้าง)]"""
    _name, n, a, b = FACES[fi]
    bands = []
    for axis, values in ((X, V_STRAPS), (Y, H_STRAPS)):
        if abs(n @ axis) > 0.5:
            continue
        half_axis = float(np.abs(axis) @ HALF)
        for value in values:
            if abs(a @ axis) > 0.5:
                u = value * float(a @ axis) / half_axis
                ka = (W - 2 * PAD * S) / 2
                bands.append(("v", W / 2 + u * ka, STRAP_HALF / half_axis * ka))
            else:
                v = value * float(b @ axis) / half_axis
                kb = (H - 2 * PAD * S) / 2
                bands.append(("h", H / 2 - v * kb, STRAP_HALF / half_axis * kb))
    # แนวตั้งก่อน แล้วแนวนอนทับ
    bands.sort(key=lambda band: band[0] == "h")
    return bands


def draw_straps(canvas, bands, color, rng, add_seal):
    H, W = canvas.shape[:2]
    yy, xx = np.mgrid[0:H, 0:W].astype(float)
    col = hexc(color)
    for orient, center, half in bands:
        dist = (xx - center) if orient == "v" else (yy - center)
        along = yy if orient == "v" else xx
        # เงาสายรัดกดผ้าลงไป
        shade = np.exp(-(np.abs(dist) / (half * 2.6)) ** 2) * 0.55
        canvas *= (1 - shade)[..., None]
        inside = np.abs(dist) <= half
        t = dist / half  # -1..1 ข้ามความกว้างสาย
        strap = np.empty((H, W, 3))
        strap[:] = col
        strap *= (1 + 0.06 * np.sin(along / (3 * S)) + rng.normal(0, 0.02, (H, W)))[..., None]
        ridges = 0.5 + 0.5 * np.cos(t * math.pi * 4)  # ร่องเส้นตามยาวของสาย PP
        strap *= (0.86 + 0.2 * ridges)[..., None]
        strap += (255 - strap) * (0.38 * np.exp(-((t + 0.35) / 0.25) ** 2))[..., None]  # ไฮไลต์
        strap *= (1 - 0.45 * np.clip(np.abs(t) - 0.8, 0, 1) * 5)[..., None]  # ขอบสายเข้ม
        canvas[inside] = strap[inside]
    if add_seal:  # ตัวล็อกสายรัด (ซีลเหล็ก)
        verticals = [band for band in bands if band[0] == "v"]
        if verticals:
            orient, center, half = verticals[len(verticals) // 2 - 1 if len(verticals) > 1 else 0]
            cy = H * rng.uniform(0.32, 0.42)
            sw, sh = half * 2.9, half * 2.2
            x0, x1, y0, y1 = int(center - sw / 2), int(center + sw / 2), int(cy - sh / 2), int(cy + sh / 2)
            sub_y, sub_x = np.mgrid[y0:y1, x0:x1].astype(float)
            g = 150 + 80 * (1 - (sub_y - y0) / max(sh, 1))
            seal = np.stack([g, g * 1.0, g * 1.03], axis=-1)
            for k in (0.3, 0.7):
                seal *= (1 - 0.45 * np.exp(-(((sub_y - y0) / sh - k) / 0.06) ** 2))[..., None]
            canvas[y0:y1, x0:x1] = np.clip(seal, 0, 255)


def make_tile(fi, style, prints, sack_color, rng):
    _name, n, a, b = FACES[fi]
    x0, y0, x1, y1 = RECTS[fi]
    W, H = (x1 - x0) * S, (y1 - y0) * S
    canvas = np.empty((H, W, 3))
    canvas[:] = np.array([24, 22, 22])  # ช่องว่างลึกระหว่างผ้า
    fw, fh = face_dims(a, b)
    count = int(30 * fw * fh / (2.8 * 2.3)) + 12
    for _ in range(count):
        cloth_piece(canvas, style, prints, rng)
    if FACES[fi][0] in ("front", "back"):
        bands = strap_bands(fi, W, H)
        vs = sorted(c for o, c, _ in bands if o == "v")
        hs = sorted(c for o, c, _ in bands if o == "h")
        if len(vs) >= 2 and len(hs) >= 2:
            draw_label(canvas, style, sack_color, rng, (vs[0] + vs[1]) / 2 + rng.uniform(-8, 8) * S,
                       (hs[0] + hs[1]) / 2 + rng.uniform(-6, 6) * S)
    if FACES[fi][0] == "bottom":  # ก้นกระสอบเลอะฝุ่น
        canvas[:] = canvas * 0.72 + np.array([92, 82, 70]) * 0.18
    film_overlay(canvas, style, rng)
    draw_straps(canvas, strap_bands(fi, W, H), style["strap"], rng, FACES[fi][0] == "front")
    tile = Image.fromarray(np.clip(canvas, 0, 255).astype(np.uint8), "RGB")
    return tile.resize((x1 - x0, y1 - y0), Image.LANCZOS)


def make_texture(sack_id, sack_color, prints, seed):
    style = STYLES[sack_id]
    rng = np.random.default_rng(seed)
    atlas = Image.new("RGB", (TEX, TEX), (30, 28, 28))
    for fi in range(6):
        x0, y0, _x1, _y1 = RECTS[fi]
        atlas.paste(make_tile(fi, style, prints, sack_color, rng), (x0, y0))
    return atlas


# ---------------------------------------------------------------------------
# Preview (ซอฟต์แวร์ render ง่ายๆ ไว้ดูก่อนอัปโหลด)
# ---------------------------------------------------------------------------


def render(mesh, tex, yaw_deg, pitch_deg, w=360, h=320):
    V, F, UV, Nv = mesh["verts"], mesh["faces"], mesh["uv"], mesh["normals"]
    yaw, pitch = math.radians(yaw_deg), math.radians(pitch_deg)
    Ry = np.array([[math.cos(yaw), 0, math.sin(yaw)], [0, 1, 0], [-math.sin(yaw), 0, math.cos(yaw)]])
    Rx = np.array([[1, 0, 0], [0, math.cos(pitch), -math.sin(pitch)], [0, math.sin(pitch), math.cos(pitch)]])
    R = Rx @ Ry
    P = V @ R.T
    Nr = Nv @ R.T
    scale = min(w, h) / 4.0
    sx = w / 2 + P[:, 0] * scale
    sy = h / 2 - P[:, 1] * scale
    depth = P[:, 2]  # กล้องอยู่ฝั่ง +Z
    T = np.asarray(tex).astype(float) / 255.0
    th, tw = T.shape[:2]
    img = np.zeros((h, w, 3))
    alpha = np.zeros((h, w))
    zbuf = np.full((h, w), -np.inf)
    L = np.array([-0.45, 0.75, 0.5])
    L /= np.linalg.norm(L)
    for a, b, c in F:
        if Nr[a, 2] + Nr[b, 2] + Nr[c, 2] < -0.3:
            continue
        xs = np.array([sx[a], sx[b], sx[c]])
        ys = np.array([sy[a], sy[b], sy[c]])
        bx0, bx1 = int(max(xs.min(), 0)), int(min(xs.max() + 1, w))
        by0, by1 = int(max(ys.min(), 0)), int(min(ys.max() + 1, h))
        if bx0 >= bx1 or by0 >= by1:
            continue
        gx, gy = np.meshgrid(np.arange(bx0, bx1) + 0.5, np.arange(by0, by1) + 0.5)
        den = (ys[1] - ys[2]) * (xs[0] - xs[2]) + (xs[2] - xs[1]) * (ys[0] - ys[2])
        if abs(den) < 1e-9:
            continue
        l0 = ((ys[1] - ys[2]) * (gx - xs[2]) + (xs[2] - xs[1]) * (gy - ys[2])) / den
        l1 = ((ys[2] - ys[0]) * (gx - xs[2]) + (xs[0] - xs[2]) * (gy - ys[2])) / den
        l2 = 1 - l0 - l1
        m = (l0 >= -1e-6) & (l1 >= -1e-6) & (l2 >= -1e-6)
        zz = l0 * depth[a] + l1 * depth[b] + l2 * depth[c]
        region = zbuf[by0:by1, bx0:bx1]
        m &= zz > region
        if not m.any():
            continue
        u = l0 * UV[a, 0] + l1 * UV[b, 0] + l2 * UV[c, 0]
        v = l0 * UV[a, 1] + l1 * UV[b, 1] + l2 * UV[c, 1]
        tx = np.clip((u * tw).astype(int), 0, tw - 1)
        ty = np.clip(((1 - v) * th).astype(int), 0, th - 1)
        nrm = l0[..., None] * Nr[a] + l1[..., None] * Nr[b] + l2[..., None] * Nr[c]
        nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
        diff = np.clip(nrm @ L, 0, 1)
        half_vec = (L + np.array([0, 0, 1])) / np.linalg.norm(L + np.array([0, 0, 1]))
        spec = np.clip(nrm @ half_vec, 0, 1) ** 40
        col = T[ty, tx] * (0.42 + 0.7 * diff)[..., None] + 0.25 * spec[..., None]
        region[m] = zz[m]
        img[by0:by1, bx0:bx1][m] = col[m]
        alpha[by0:by1, bx0:bx1][m] = 1
    out = np.dstack([np.clip(img, 0, 1) * 255, alpha * 255]).astype(np.uint8)
    return Image.fromarray(out, "RGBA")


SACK_COLORS = {  # ตรงกับ SackTypes.Color
    "Basic": (230, 225, 200),
    "RawCotton": (200, 180, 140),
    "Import": (90, 130, 200),
    "Japan": (220, 60, 70),
    "VintageUSA": (255, 200, 50),
}


def main():
    os.makedirs(OUT_TEX, exist_ok=True)
    mesh = build_mesh()
    write_obj(mesh, os.path.join(OUT, "Bale.obj"))
    prints = load_prints()
    textures = {}
    for i, (sack_id, color) in enumerate(SACK_COLORS.items()):
        tex = make_texture(sack_id, color, prints, seed=100 + i)
        path = os.path.join(OUT_TEX, sack_id + ".png")
        tex.save(path)
        textures[sack_id] = tex
        print("ok texture", sack_id)

    tile_w, tile_h = 360, 320
    sheet = Image.new("RGBA", (tile_w * len(textures), tile_h * 2 + 200), (44, 40, 37, 255))
    for i, (sack_id, tex) in enumerate(textures.items()):
        sheet.alpha_composite(render(mesh, tex, 28, 16, tile_w, tile_h), (i * tile_w, 0))
        sheet.alpha_composite(render(mesh, tex, 180 + 40, 30, tile_w, tile_h), (i * tile_w, tile_h))
        thumb = tex.resize((190, 190)).convert("RGBA")
        sheet.alpha_composite(thumb, (i * tile_w + (tile_w - 190) // 2, tile_h * 2 + 5))
    sheet.save(os.path.join(OUT, "sack_preview.png"))
    print("ok preview")


if __name__ == "__main__":
    main()
