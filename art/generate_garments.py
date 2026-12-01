"""
สร้างเสื้อ 3D หลายทรง + รูปเสื้อ (หน้า/หลัง) ของทุกแบบ

    python art/generate_garments.py

ผลลัพธ์
    art/shirts/mesh/<Shape>.obj          โมเดล 1 ไฟล์ต่อทรง (Tee / LongSleeve / Hoodie / Jacket)
    art/shirts/garment/<prefix>_<id>.png รูปเสื้อ 1024x512: ซ้าย = ด้านหน้า, ขวา = ด้านหลัง
                                          (ใช้เป็น texture ของโมเดล และรูปบนการ์ด = ครึ่งซ้าย)
    art/shirts/garment_preview.png       ภาพตัวอย่าง render 3D ทุกแบบ

หลักการ: 1 ทรง = 1 โมเดล ใช้ร่วมกันทุกลาย / 1 แบบเสื้อ = 1 รูป
ลายหน้าอกมาจาก art/shirts/png (สร้างด้วย generate_shirts.py)
"""

import math
import os
import random
import sys
import tempfile

import numpy as np
from PIL import Image
from scipy.spatial import Delaunay

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import generate_shirts as gs  # noqa: E402

ROOT = os.path.dirname(os.path.abspath(__file__))
OUT_MESH = os.path.join(ROOT, "shirts", "mesh")
OUT_TEX = os.path.join(ROOT, "shirts", "garment")
STUDS_PER_PX = 0.0066
# ทรงที่ใช้โมเดลจาก Blender แทน (สคริปต์นี้จะไม่เขียนทับ .obj ของทรงเหล่านี้)
BLENDER_SHAPES = {"Tee", "Hoodie", "LongSleeve", "Jacket"}  # art/blender/build_garment.py

# ---------------------------------------------------------------------------
# รูปทรง (พิกัดพิกเซลในกรอบ 512x512, y ชี้ลง) — ใช้ทั้งสร้าง mesh และวาด texture ให้ตรงกันเป๊ะ
# ---------------------------------------------------------------------------


def quad(p0, p1, p2, n=10):
    pts = []
    for i in range(1, n):
        t = i / n
        pts.append(((1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t * t * p2[0],
                    (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t * t * p2[1]))
    return pts


def mirror_right(left_half):
    """สร้างรูปทรงสมมาตรจากครึ่งขวา (จากคอขวาวนลงไปชายเสื้อกลาง) → ทั้งตัว"""
    return left_half


def symmetric(neck, right_side):
    """neck = จุดคอซ้าย→ขวา, right_side = จากไหล่ขวาวนลงถึงชายเสื้อกึ่งกลาง (ไม่รวมจุดกลาง)"""
    left_side = [(512 - x, y) for x, y in reversed(right_side)]
    return neck + right_side + [(256, right_side[-1][1] + 12)] + left_side


SHAPES = {}

# เสื้อยืด: แขนสั้นเฉียงลง
SHAPES["Tee"] = symmetric(
    [(212, 22), *quad((212, 22), (256, 62), (300, 22)), (300, 22)],
    [(362, 40), (438, 150), (400, 188), (368, 152), (372, 290), (376, 428), *quad((376, 428), (330, 438), (300, 440), 4)],
)

# แขนยาว (สเวตเตอร์ / ไหมพรม): ไหล่ตก แขนกว้างห้อยข้างตัว ผ้าย่นพองเหนือปลายแขนยาง
# (ต้องตรงกับ SHAPES["LongSleeve"]["right"] ใน art/blender/build_garment.py)
SHAPES["LongSleeve"] = symmetric(
    [(206, 26), *quad((206, 26), (256, 64), (306, 26)), (306, 26)],
    [(366, 46), (398, 62), (430, 110), (448, 200), (456, 300), (460, 372), (454, 392), (452, 424), (408, 428),
     (404, 394), (396, 382), (390, 290), (386, 196), (375, 192), (376, 436),
     *quad((376, 436), (330, 444), (300, 446), 4)],
)

# ฮู้ด: หมวกห้อยอยู่ด้านหลังเหนือไหล่ ตัวยาวกว่า ไหล่ตก แขนกว้างห้อยข้างตัว ผ้าย่นพองเหนือปลายแขนยาง
# (ต้องตรงกับ SHAPES["Hoodie"]["right"] ใน art/blender/build_garment.py)
SHAPES["Hoodie"] = symmetric(
    [(198, 74), (178, 44), (190, 16), (222, 4), (256, 2), (290, 4), (322, 16), (334, 44), (314, 74)],
    [(370, 84), (404, 100), (438, 150), (454, 240), (462, 340), (466, 404), (460, 422), (458, 452), (412, 456),
     (408, 422), (400, 410), (394, 300), (390, 222), (379, 218), (382, 464),
     *quad((382, 464), (332, 472), (300, 474), 4)],
)
# ฮู้ดมีจุดคอซ้ายขวาสลับลำดับ (ซ้าย→ขวาผ่านหมวก) แก้ให้เป็นเส้นวนต่อเนื่อง
SHAPES["Hoodie"] = SHAPES["Hoodie"]

# แจ็กเก็ต: ทรงกล่อง ปกตั้ง ชายตรง
# (ไหล่มน แขนกว้าง ผ้าพองเหนือปลายแขนยาง — ต้องตรงกับ SHAPES["Jacket"]["right"] ใน art/blender/build_garment.py)
SHAPES["Jacket"] = symmetric(
    [(198, 30), (222, 12), (256, 34), (290, 12), (314, 30)],
    [(374, 46), (404, 64), (436, 116), (452, 220), (460, 330), (462, 382), (456, 396), (454, 426), (410, 430),
     (406, 398), (398, 386), (392, 290), (388, 192), (377, 188), (378, 440), (330, 442)],
)

# แต่ละแบบเสื้อใช้ทรงไหน + สไตล์ texture
STYLE = {
    "plain_white": {"shape": "Tee"},
    "plain_black": {"shape": "Tee"},
    "striped_polo": {"shape": "Tee", "stripes": "#f2efe6", "polo": True},
    "souvenir_tee": {"shape": "Tee"},
    "faded_band": {"shape": "Tee"},
    "retro_jersey": {"shape": "Tee", "sleeve": "#c8323a"},
    "vintage_band_a": {"shape": "Tee"},
    "racing_jacket_90s": {"shape": "Jacket", "print": "back", "sleeve_stripes": "#ffd23f", "zip": True},
    "tour_tee_1985": {"shape": "Tee", "back_text": "WORLD TOUR '85"},
    "anime_promo": {"shape": "Tee"},
    "bootleg_rap": {"shape": "Tee"},
    "rock_legend_tour": {"shape": "Tee", "back_text": "FAREWELL '93"},
    "first_print_band": {"shape": "Tee"},
    "college_hoodie": {"shape": "Hoodie"},
    "single_stitch": {"shape": "Tee"},
    "varsity_jacket": {"shape": "Jacket", "print": "back", "sleeve": "#efe6d2", "snaps": True},
    "prototype_sample": {"shape": "LongSleeve"},
    "cable_knit": {"shape": "LongSleeve", "knit": "cable"},
    "nordic_sweater": {"shape": "LongSleeve", "knit": "nordic"},
}

EXTRA_FABRIC = {
    "cable_knit": "#d97a2b",
    "nordic_sweater": "#1f4a36",
}

# เสื้อแบบใหม่ที่ไม่มีลายหน้าอก (ลายอยู่ที่เนื้อผ้า) — เพิ่มใน DESIGNS ของ generate_shirts ด้วย
NEW_DESIGNS = [
    ("cable_knit", "Uncommon", "Cable Knit Sweater"),
    ("nordic_sweater", "Rare", "Nordic Wool Sweater"),
]

# จุดที่ควรวาดขอบยาง/ปลายแขน: (x0,y0)-(x1,y1) ของแต่ละทรง (ฝั่งขวา, ฝั่งซ้ายสะท้อนเอง)
CUFFS = {
    "Tee": [((438, 150), (400, 188))],
    "LongSleeve": [((452, 424), (408, 428))],
    "Hoodie": [((458, 452), (412, 456))],
    "Jacket": [((454, 426), (410, 430))],
}
HEM_Y = {"Tee": 428, "LongSleeve": 436, "Hoodie": 462, "Jacket": 440}
BODY_X = {"Tee": (136, 376), "LongSleeve": (138, 374), "Hoodie": (132, 380), "Jacket": (134, 378)}
PRINT_BOX = {"Tee": (151, 92, 210), "LongSleeve": (158, 102, 196), "Hoodie": (172, 150, 168), "Jacket": (300, 112, 64)}


def path_d(points, dx=0):
    return "M" + " L".join(f"{x + dx:.1f},{y:.1f}" for x, y in points) + " Z"


# ---------------------------------------------------------------------------
# Mesh
# ---------------------------------------------------------------------------


def point_in_poly(px, py, poly):
    x = np.asarray(px, dtype=float)
    y = np.asarray(py, dtype=float)
    inside = np.zeros(x.shape, dtype=bool)
    n = len(poly)
    for i in range(n):
        x0, y0 = poly[i]
        x1, y1 = poly[(i + 1) % n]
        cond = (y0 > y) != (y1 > y)
        xin = (x1 - x0) * (y - y0) / ((y1 - y0) + 1e-12) + x0
        inside ^= cond & (x < xin)
    return inside


def dist_to_boundary(px, py, poly):
    p = np.stack([px, py], axis=1)
    best = np.full(len(p), np.inf)
    n = len(poly)
    for i in range(n):
        a = np.array(poly[i], dtype=float)
        b = np.array(poly[(i + 1) % n], dtype=float)
        ab = b - a
        t = np.clip(((p - a) @ ab) / (ab @ ab + 1e-12), 0, 1)
        proj = a + t[:, None] * ab
        best = np.minimum(best, np.linalg.norm(p - proj, axis=1))
    return best


def resample(poly, step):
    out = []
    n = len(poly)
    for i in range(n):
        a = np.array(poly[i], dtype=float)
        b = np.array(poly[(i + 1) % n], dtype=float)
        seg = np.linalg.norm(b - a)
        k = max(1, int(seg // step))
        for j in range(k):
            out.append(tuple(a + (b - a) * j / k))
    return out


def build_mesh(shape):
    poly = SHAPES[shape]
    boundary = resample(poly, 6)
    xs, ys = np.meshgrid(np.arange(0, 512, 9.0), np.arange(0, 512, 9.0))
    xs, ys = xs.ravel(), ys.ravel()
    inside = point_in_poly(xs, ys, poly)
    interior = np.stack([xs[inside], ys[inside]], axis=1)
    d_int = dist_to_boundary(interior[:, 0], interior[:, 1], poly)
    interior = interior[d_int > 4]
    pts = np.vstack([np.array(boundary), interior])
    tri = Delaunay(pts)
    simplices = tri.simplices
    centroids = pts[simplices].mean(axis=1)
    keep = point_in_poly(centroids[:, 0], centroids[:, 1], poly)
    simplices = simplices[keep]

    d = dist_to_boundary(pts[:, 0], pts[:, 1], poly)
    t = np.clip(d / 36.0, 0, 1)
    bulge = 0.18 * (1 - (1 - t) ** 2)  # ป่องตรงกลาง บางที่ขอบ
    # รอยยับแนวตั้งช่วงล่างของตัวเสื้อ
    lower = np.clip((pts[:, 1] - 220) / 200, 0, 1)
    fold = 0.04 * np.sin(pts[:, 0] / 512 * math.pi * 7 + 0.8) * lower * t

    cy = (pts[:, 1].min() + pts[:, 1].max()) / 2
    X = (pts[:, 0] - 256) * STUDS_PER_PX
    Y = (cy - pts[:, 1]) * STUDS_PER_PX
    z_front = -(bulge + fold)
    z_back = bulge + fold * 0.5
    return pts, simplices, X, Y, z_front, z_back


def vertex_normals(V, F):
    n = np.zeros_like(V)
    fn = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]])
    for k in range(3):
        np.add.at(n, F[:, k], fn)
    n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12
    return n


def oriented(V, F, want_negative_z):
    """จัดลำดับจุดของสามเหลี่ยมให้ normal ชี้ด้านที่ต้องการ"""
    fn = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]])
    flip = (fn[:, 2] > 0) if want_negative_z else (fn[:, 2] < 0)
    F = F.copy()
    F[flip] = F[flip][:, [0, 2, 1]]
    return F


def write_obj(shape, path):
    pts, simp, X, Y, zf, zb = build_mesh(shape)
    n = len(pts)
    Vf = np.stack([X, Y, zf], axis=1)
    Vb = np.stack([X, Y, zb], axis=1)
    # ใช้ convention เดียวกับ tee.obj เดิม: ด้านหน้าอยู่ฝั่ง -Z
    Ff = oriented(Vf, simp, want_negative_z=True)
    Fb = oriented(Vb, simp, want_negative_z=False)
    Nf = vertex_normals(Vf, Ff)
    Nb = vertex_normals(Vb, Fb)
    uv_f = np.stack([pts[:, 0] / 1024, 1 - pts[:, 1] / 512], axis=1)
    uv_b = np.stack([(1024 - pts[:, 0]) / 1024, 1 - pts[:, 1] / 512], axis=1)

    lines = [f"# Thrift Sack Tycoon - {shape} garment (front = -Z, texture left half = front, right half = back)", f"o {shape}"]
    for v in np.vstack([Vf, Vb]):
        lines.append(f"v {v[0]:.5f} {v[1]:.5f} {v[2]:.5f}")
    for uv in np.vstack([uv_f, uv_b]):
        lines.append(f"vt {uv[0]:.5f} {uv[1]:.5f}")
    for nv in np.vstack([Nf, Nb]):
        lines.append(f"vn {nv[0]:.5f} {nv[1]:.5f} {nv[2]:.5f}")
    for a, b, c in Ff:
        lines.append(f"f {a + 1}/{a + 1}/{a + 1} {b + 1}/{b + 1}/{b + 1} {c + 1}/{c + 1}/{c + 1}")
    for a, b, c in Fb:
        a, b, c = a + n, b + n, c + n
        lines.append(f"f {a + 1}/{a + 1}/{a + 1} {b + 1}/{b + 1}/{b + 1} {c + 1}/{c + 1}/{c + 1}")
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    size = (X.max() - X.min(), Y.max() - Y.min(), (zb.max() - zf.min()))
    return {"verts": np.vstack([Vf, Vb]), "uv": np.vstack([uv_f, uv_b]), "faces": np.vstack([Ff, Fb + n]), "size": size,
            "tris": len(Ff) + len(Fb)}


# ---------------------------------------------------------------------------
# Texture (หน้า + หลัง)
# ---------------------------------------------------------------------------


def knit_defs(kind, fabric):
    if kind == "cable":
        return (
            '<pattern id="knit" width="44" height="40" patternUnits="userSpaceOnUse">'
            f'<rect width="44" height="40" fill="{fabric}"/>'
            '<path d="M8,0 Q22,10 8,20 Q22,30 8,40 M22,0 Q8,10 22,20 Q8,30 22,40" fill="none" stroke="#000" stroke-opacity="0.35" stroke-width="5"/>'
            '<path d="M8,0 Q22,10 8,20 Q22,30 8,40 M22,0 Q8,10 22,20 Q8,30 22,40" fill="none" stroke="#fff" stroke-opacity="0.18" stroke-width="2"/>'
            '<path d="M34,0 V40 M40,0 V40" stroke="#000" stroke-opacity="0.25" stroke-width="2"/>'
            "</pattern>"
        )
    # nordic: ลายแถบซิกแซก/จุด สีครีมบนเขียว
    return (
        '<pattern id="knit" width="12" height="12" patternUnits="userSpaceOnUse">'
        f'<rect width="12" height="12" fill="{fabric}"/>'
        '<path d="M0,6 L6,0 L12,6 M0,12 L6,6 L12,12" fill="none" stroke="#000" stroke-opacity="0.15" stroke-width="1.5"/></pattern>'
        '<pattern id="nordic" width="40" height="40" patternUnits="userSpaceOnUse">'
        '<path d="M0,20 L10,8 L20,20 L30,8 L40,20 L30,32 L20,20 L10,32 Z" fill="#efe6d2"/>'
        '<circle cx="20" cy="4" r="3" fill="#c23b3b"/><circle cx="0" cy="36" r="3" fill="#c23b3b"/><circle cx="40" cy="36" r="3" fill="#c23b3b"/>'
        "</pattern>"
    )


def rib_band(x0, y0, x1, y1, depth, color):
    """แถบยาง (ปลายแขน/ชายเสื้อ) ตามเส้น (x0,y0)-(x1,y1) ลึกเข้าไป depth พิกเซล"""
    dx, dy = x1 - x0, y1 - y0
    length = math.hypot(dx, dy) or 1
    nx, ny = -dy / length, dx / length
    # ให้ความลึกชี้เข้าหาตัวเสื้อ (ขึ้นด้านบน)
    if ny > 0:
        nx, ny = -nx, -ny
    p = [(x0, y0), (x1, y1), (x1 + nx * depth, y1 + ny * depth), (x0 + nx * depth, y0 + ny * depth)]
    s = f'<polygon points="{" ".join(f"{a:.1f},{b:.1f}" for a, b in p)}" fill="{color}"/>'
    for i in range(1, int(length // 6)):
        t = i / (length // 6)
        ax, ay = x0 + dx * t, y0 + dy * t
        s += f'<line x1="{ax:.1f}" y1="{ay:.1f}" x2="{ax + nx * depth:.1f}" y2="{ay + ny * depth:.1f}" stroke="#000" stroke-opacity="0.25" stroke-width="1.5"/>'
    return s


def side_details(shape, style, fabric, seam, front):
    """รายละเอียดที่วาดเหมือนกันทั้งหน้า-หลัง (พิกัดของ 'ด้านหน้า'; ด้านหลังจะถูกสะท้อนทั้งกลุ่ม)"""
    s = ""
    bx0, bx1 = BODY_X[shape]
    rib = "#000000"
    # แขนคนละสี (varsity / jersey)
    if style.get("sleeve"):
        s += f'<rect x="0" y="0" width="{bx0}" height="512" fill="{style["sleeve"]}"/>'
        s += f'<rect x="{bx1}" y="0" width="{512 - bx1}" height="512" fill="{style["sleeve"]}"/>'
    if style.get("sleeve_stripes"):
        for side in (-1, 1):
            for off in (0, 14):
                x0 = 256 + side * (bx1 - 256 + 28 + off)
                s += f'<line x1="{x0}" y1="90" x2="{x0 + side * 22}" y2="440" stroke="{style["sleeve_stripes"]}" stroke-width="7"/>'
    # ปลายแขนแบบยาง (แขนยาว) / ขอบพับ (แขนสั้น)
    for (x0, y0), (x1, y1) in CUFFS[shape]:
        for mx in (False, True):
            ax0, ax1 = (512 - x0, 512 - x1) if mx else (x0, x1)
            if shape == "Tee":
                s += f'<line x1="{ax0}" y1="{y0 - 10}" x2="{ax1}" y2="{y1 - 10}" stroke="{seam}" stroke-opacity="0.45" stroke-width="2.5" stroke-dasharray="6 4"/>'
            else:
                depth = 32 if shape in ("Hoodie", "LongSleeve") else 30 if shape == "Jacket" else 26
                s += rib_band(ax0, y0, ax1, y1, depth, fabric) + rib_band(ax0, y0, ax1, y1, depth, "rgba(0,0,0,0.18)")
    # ชายเสื้อ
    hy = HEM_Y[shape]
    if shape in ("LongSleeve", "Hoodie", "Jacket"):
        s += f'<rect x="{bx0}" y="{hy - 26}" width="{bx1 - bx0}" height="40" fill="{rib}" fill-opacity="0.18"/>'
        for x in range(bx0 + 4, bx1, 7):
            s += f'<line x1="{x}" y1="{hy - 26}" x2="{x}" y2="{hy + 14}" stroke="#000" stroke-opacity="0.22" stroke-width="1.5"/>'
    else:
        s += f'<path d="M{bx0},{hy - 12} Q256,{hy} {bx1},{hy - 12}" stroke="{seam}" stroke-opacity="0.45" stroke-width="2.5" stroke-dasharray="6 4" fill="none"/>'
    # ตะเข็บไหล่/แขน
    s += f'<path d="M{bx0 + 8},{60 if shape != "Hoodie" else 90} L{bx0},{190}" stroke="{seam}" stroke-opacity="0.35" stroke-width="2" stroke-dasharray="6 4" fill="none"/>'
    s += f'<path d="M{bx1 - 8},{60 if shape != "Hoodie" else 90} L{bx1},{190}" stroke="{seam}" stroke-opacity="0.35" stroke-width="2" stroke-dasharray="6 4" fill="none"/>'
    return s


def front_details(shape, style, fabric, seam):
    s = ""
    if shape == "Tee" or shape == "LongSleeve":
        neck = SHAPES[shape][: len(SHAPES[shape])]
        x0, y0 = (212, 22) if shape == "Tee" else (206, 26)
        x1 = 512 - x0
        s += f'<path d="M{x0},{y0} Q256,{y0 + 40 + (6 if shape == "LongSleeve" else 0)} {x1},{y0} Q256,{y0 + 10} {x0},{y0} Z" fill="#000" fill-opacity="0.45"/>'
        s += f'<path d="M{x0 - 4},{y0 + 2} Q256,{y0 + 46} {x1 + 4},{y0 + 2}" stroke="{fabric}" stroke-width="12" fill="none"/>'
        s += f'<path d="M{x0 - 4},{y0 + 2} Q256,{y0 + 46} {x1 + 4},{y0 + 2}" stroke="#000" stroke-opacity="0.3" stroke-width="12" fill="none"/>'
    if style.get("polo"):
        s += (f'<path d="M214,24 L256,62 L240,100 L204,42 Z" fill="{fabric}" stroke="#000" stroke-opacity="0.5" stroke-width="3"/>'
              f'<path d="M298,24 L256,62 L272,100 L308,42 Z" fill="{fabric}" stroke="#000" stroke-opacity="0.5" stroke-width="3"/>'
              '<rect x="246" y="58" width="20" height="80" fill="#000" fill-opacity="0.18"/>'
              '<circle cx="256" cy="82" r="4" fill="#f2efe6"/><circle cx="256" cy="112" r="4" fill="#f2efe6"/>')
    if shape == "Hoodie":
        # ด้านในหมวก + เชือก + กระเป๋าจิงโจ้
        s += '<path d="M198,74 Q256,118 314,74 Q300,30 256,26 Q212,30 198,74 Z" fill="#000" fill-opacity="0.5"/>'
        s += f'<path d="M198,74 Q256,118 314,74" stroke="{fabric}" stroke-width="10" fill="none"/>'
        for x, sway in ((236, -6), (276, 6)):
            s += f'<path d="M{x},98 Q{x + sway},150 {x + sway * 0.5},196" stroke="#f2efe6" stroke-width="5" fill="none" stroke-linecap="round"/>'
            s += f'<rect x="{x + sway * 0.5 - 3}" y="194" width="6" height="14" rx="2" fill="#bfbfbf"/>'
        s += f'<path d="M184,310 L328,310 L352,402 L160,402 Z" fill="{fabric}" stroke="#000" stroke-opacity="0.35" stroke-width="3"/>'
        s += '<path d="M184,310 Q170,356 160,402 M328,310 Q342,356 352,402" stroke="#000" stroke-opacity="0.45" stroke-width="6" fill="none"/>'
        s += f'<path d="M190,318 L322,318" stroke="{seam}" stroke-opacity="0.4" stroke-width="2" stroke-dasharray="6 4"/>'
    if shape == "Jacket":
        # ปกตั้ง + ซิป/กระดุมแป๊ก + กระเป๋า
        s += '<path d="M198,30 L222,12 L256,34 L290,12 L314,30 L292,64 L256,46 L220,64 Z" fill="#000" fill-opacity="0.35"/>'
        # (ตำแหน่งสาบ/ซิป/กระดุม/กระเป๋า ต้องตรงกับ JACKET_* ใน art/blender/build_garment.py)
        if style.get("zip"):
            # เทปซิป + ฟันซิป + หัวซิป
            s += '<rect x="250" y="40" width="12" height="400" fill="#000" fill-opacity="0.45"/>'
            s += '<line x1="256" y1="40" x2="256" y2="440" stroke="#c9c9c9" stroke-width="4" stroke-dasharray="2 2"/>'
            s += '<rect x="250" y="70" width="12" height="22" rx="3" fill="#d9d9d9" stroke="#333" stroke-width="2"/>'
            s += '<rect x="253" y="90" width="6" height="12" rx="2" fill="#bdbdbd" stroke="#333" stroke-width="1.5"/>'
        else:
            # สาบกระดุม: แถบผ้าทับซ้อน + ตะเข็บสองข้าง
            s += '<rect x="244" y="40" width="24" height="400" fill="#000" fill-opacity="0.22"/>'
            s += f'<path d="M247,40 V440 M265,40 V440" stroke="{seam}" stroke-opacity="0.5" stroke-width="1.5" stroke-dasharray="5 3"/>'
            s += '<line x1="268" y1="40" x2="268" y2="440" stroke="#000" stroke-opacity="0.5" stroke-width="2"/>'
        if style.get("snaps"):
            for y in range(90, 430, 64):
                s += f'<circle cx="256" cy="{y}" r="7" fill="#d9c27a" stroke="#333" stroke-width="2"/>'
        # กระเป๋าเฉียง (welt): แถบผ้าปิดปากกระเป๋า + ช่องเงา
        trim = style.get("sleeve", "#000")
        for sx in (1, -1):
            pts = [(172, 292), (186, 290), (208, 370), (194, 372)]
            pts = [(x if sx == 1 else 512 - x, y) for x, y in pts]
            d = "M" + " L".join(f"{x},{y}" for x, y in pts) + " Z"
            s += f'<path d="{d}" fill="{trim}" fill-opacity="{0.85 if style.get("sleeve") else 0.3}" stroke="#000" stroke-opacity="0.5" stroke-width="2"/>'
            ox = 2 if sx == 1 else -2
            s += f'<line x1="{pts[1][0] + ox}" y1="{pts[1][1]}" x2="{pts[2][0] + ox}" y2="{pts[2][1]}" stroke="#000" stroke-opacity="0.6" stroke-width="3"/>'
            if style.get("zip"):
                s += f'<line x1="{(pts[0][0] + pts[1][0]) / 2}" y1="291" x2="{(pts[2][0] + pts[3][0]) / 2}" y2="371" stroke="#c9c9c9" stroke-width="2" stroke-dasharray="2 2"/>'
    return s


def back_details(shape, style, fabric, seam):
    s = ""
    if shape == "Hoodie":
        # หมวกด้านหลังเต็มใบ + ตะเข็บกลาง
        s += f'<path d="M198,74 L178,44 L190,16 L222,4 L256,2 L290,4 L322,16 L334,44 L314,74 Q300,150 256,170 Q212,150 198,74 Z" fill="{fabric}" stroke="#000" stroke-opacity="0.35" stroke-width="3"/>'
        s += '<path d="M256,4 L256,168" stroke="#000" stroke-opacity="0.3" stroke-width="2.5" stroke-dasharray="6 4"/>'
        s += '<path d="M198,74 Q256,200 314,74" fill="none" stroke="#000" stroke-opacity="0.25" stroke-width="10"/>'
    elif shape == "Jacket":
        s += '<path d="M150,120 Q256,140 362,120" stroke="#000" stroke-opacity="0.3" stroke-width="2.5" stroke-dasharray="6 4" fill="none"/>'
        s += '<path d="M198,30 L222,12 L256,22 L290,12 L314,30 L290,40 L222,40 Z" fill="#000" fill-opacity="0.3"/>'
    else:
        x0 = 212 if shape == "Tee" else 206
        s += f'<path d="M{x0 - 4},{24} Q256,{40} {512 - x0 + 4},{24}" stroke="#000" stroke-opacity="0.3" stroke-width="10" fill="none"/>'
    return s


def garment_html(template_id, rarity):
    style = STYLE.get(template_id, {"shape": "Tee"})
    shape = style["shape"]
    fabric = EXTRA_FABRIC.get(template_id) or gs.FABRIC.get(template_id, "#2b2a2d")
    light = template_id in gs.LIGHT_FABRIC
    seam = "#8a8270" if light else "#000000"
    poly = SHAPES[shape]
    d = path_d(poly)
    print_file = os.path.join(gs.OUT_PNG, gs.png_name(template_id, rarity))
    has_print = os.path.isfile(print_file) and template_id not in gs.NO_PRINT
    print_href = "../png/" + gs.png_name(template_id, rarity)

    defs = f'<clipPath id="g"><path d="{d}"/></clipPath>'
    defs += (
        '<filter id="wash" x="0" y="0" width="100%" height="100%">'
        f'<feTurbulence type="fractalNoise" baseFrequency="0.012" numOctaves="4" seed="{len(template_id) * 7}"/>'
        '<feColorMatrix values="0 0 0 0 1  0 0 0 0 1  0 0 0 0 1  1.6 0 0 0 -0.62"/></filter>'
        '<filter id="grain" x="0" y="0" width="100%" height="100%">'
        '<feTurbulence type="fractalNoise" baseFrequency="0.9" numOctaves="2" seed="3"/>'
        '<feColorMatrix values="0 0 0 0 0  0 0 0 0 0  0 0 0 0 0  0 0 0 0.35 -0.08"/></filter>'
        '<linearGradient id="side" x1="0" x2="1"><stop offset="0" stop-color="#000" stop-opacity="0.35"/>'
        '<stop offset="0.2" stop-color="#000" stop-opacity="0"/><stop offset="0.8" stop-color="#000" stop-opacity="0"/>'
        '<stop offset="1" stop-color="#000" stop-opacity="0.35"/></linearGradient>'
        '<linearGradient id="vsh" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity="0.08"/>'
        '<stop offset="1" stop-color="#000" stop-opacity="0.25"/></linearGradient>'
        f'<pattern id="stripes" width="512" height="30" patternUnits="userSpaceOnUse"><rect width="512" height="12" fill="{style.get("stripes", "#fff")}" opacity="0.9"/></pattern>'
    )
    if style.get("knit"):
        defs += knit_defs(style["knit"], fabric)

    def base_layers(is_front):
        s = f'<rect width="512" height="512" fill="{fabric}"/>'
        if style.get("knit"):
            s += '<rect width="512" height="512" fill="url(#knit)"/>'
            if style["knit"] == "nordic":
                s += '<rect x="0" y="120" width="512" height="44" fill="url(#nordic)"/>'
                s += '<rect x="0" y="380" width="512" height="44" fill="url(#nordic)"/>'
                s += '<rect x="0" y="116" width="512" height="4" fill="#efe6d2"/><rect x="0" y="164" width="512" height="4" fill="#efe6d2"/>'
        if style.get("stripes"):
            s += '<rect width="512" height="512" fill="url(#stripes)"/>'
        s += side_details(shape, style, fabric, seam, is_front)
        s += f'<rect width="512" height="512" filter="url(#wash)" opacity="{0.08 if light else 0.2}"/>'
        s += '<rect width="512" height="512" fill="url(#side)"/><rect width="512" height="512" fill="url(#vsh)"/>'
        # รอยยับ (ตรงกับคลื่นบน mesh)
        for k in range(7):
            x = (k + 0.5) / 7 * 512 - (0.8 / (math.pi * 7)) * 512
            s += f'<path d="M{x:.0f},230 Q{x + 6:.0f},360 {x - 4:.0f},490" stroke="#000" stroke-opacity="0.10" stroke-width="16" fill="none"/>'
        return s

    # ด้านหน้า
    front = f'<g clip-path="url(#g)">{base_layers(True)}'
    front += front_details(shape, style, fabric, seam)
    if has_print:
        px, py, pw = PRINT_BOX[shape]
        if style.get("print") == "back":
            front += f'<image href="{print_href}" x="{px}" y="{py}" width="{pw}" height="{pw}" opacity="0.95"/>'
        else:
            front += f'<image href="{print_href}" x="{px}" y="{py}" width="{pw}" height="{pw}" opacity="0.95"/>'
    front += '<rect width="512" height="512" filter="url(#grain)"/></g>'
    front += f'<path d="{d}" fill="none" stroke="#000" stroke-opacity="0.5" stroke-width="3"/>'

    # ด้านหลัง: วาดรูปทรงแบบสะท้อนซ้ายขวา (มองจากด้านหลัง)
    back = f'<g transform="translate(1024,0) scale(-1,1)"><g clip-path="url(#g)">{base_layers(False)}{back_details(shape, style, fabric, seam)}'
    back += '<rect width="512" height="512" filter="url(#grain)"/></g>'
    back += f'<path d="{d}" fill="none" stroke="#000" stroke-opacity="0.5" stroke-width="3"/></g>'
    # ลายด้านหลัง (วาดนอกกลุ่มสะท้อน ตัวหนังสือจะได้ไม่กลับด้าน)
    if has_print and style.get("print") == "back":
        back += f'<g clip-path="url(#gb)"><image href="{print_href}" x="{768 - 115}" y="96" width="230" height="230" opacity="0.95"/></g>'
    if style.get("back_text"):
        back += (f'<text x="768" y="150" font-family="Impact" font-size="34" fill="#f2efe6" fill-opacity="0.85" '
                 f'text-anchor="middle">{style["back_text"]}</text>')
        for i, city in enumerate(["TOKYO", "LONDON", "BANGKOK", "L.A.", "BERLIN", "PARIS"]):
            back += (f'<text x="768" y="{192 + i * 26}" font-family="Courier New" font-weight="bold" font-size="17" '
                     f'fill="#f2efe6" fill-opacity="0.7" text-anchor="middle">{city} · {11 + i}.0{i + 1}</text>')
    defs += f'<clipPath id="gb"><path d="{path_d([(1024 - x, y) for x, y in poly])}"/></clipPath>'

    svg = f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="512" viewBox="0 0 1024 512"><defs>{defs}</defs>{front}{back}</svg>'
    return f"<html><body style='margin:0;background:transparent'>{svg}</body></html>"


# ---------------------------------------------------------------------------
# พรีวิว 3D (เรนเดอร์เองด้วย numpy เพื่อตรวจหน้าตา)
# ---------------------------------------------------------------------------


def render_preview(mesh, tex, yaw_deg, w=300, h=340, back=False):
    V = mesh["verts"].copy()
    V[:, 2] *= -1  # จำลองการนำเข้าของ Roblox (กลับแกน Z) → ด้านลายหันมาทาง +Z
    yaw = math.radians(yaw_deg + (180 if back else 0))
    c, s = math.cos(yaw), math.sin(yaw)
    x = V[:, 0] * c + V[:, 2] * s
    z = -V[:, 0] * s + V[:, 2] * c
    y = V[:, 1]
    scale = min(w, h) / 3.6
    sx = w / 2 + x * scale  # มองจากฝั่ง +Z (ฝั่งที่เห็นลาย)
    sy = h / 2 - y * scale
    img = np.zeros((h, w, 3))
    alpha = np.zeros((h, w))
    zbuf = np.full((h, w), np.inf)
    T = np.asarray(tex, dtype=float)[:, :, :3] / 255.0
    th, tw = T.shape[:2]
    L = np.array([-0.4, 0.6, -0.7])
    L /= np.linalg.norm(L)
    for f in mesh["faces"]:
        a, b, cc = f
        xs = np.array([sx[a], sx[b], sx[cc]])
        ys = np.array([sy[a], sy[b], sy[cc]])
        x0, x1 = int(max(xs.min(), 0)), int(min(xs.max() + 1, w))
        y0, y1 = int(max(ys.min(), 0)), int(min(ys.max() + 1, h))
        if x0 >= x1 or y0 >= y1:
            continue
        gx, gy = np.meshgrid(np.arange(x0, x1) + 0.5, np.arange(y0, y1) + 0.5)
        den = (ys[1] - ys[2]) * (xs[0] - xs[2]) + (xs[2] - xs[1]) * (ys[0] - ys[2])
        if abs(den) < 1e-9:
            continue
        l0 = ((ys[1] - ys[2]) * (gx - xs[2]) + (xs[2] - xs[1]) * (gy - ys[2])) / den
        l1 = ((ys[2] - ys[0]) * (gx - xs[2]) + (xs[0] - xs[2]) * (gy - ys[2])) / den
        l2 = 1 - l0 - l1
        m = (l0 >= 0) & (l1 >= 0) & (l2 >= 0)
        if not m.any():
            continue
        zz = -(l0 * z[a] + l1 * z[b] + l2 * z[cc])  # กล้องอยู่ฝั่ง +Z: z มาก = ใกล้กล้อง
        region = zbuf[y0:y1, x0:x1]
        m &= zz < region
        if not m.any():
            continue
        uv = mesh["uv"]
        u = l0 * uv[a, 0] + l1 * uv[b, 0] + l2 * uv[cc, 0]
        v = l0 * uv[a, 1] + l1 * uv[b, 1] + l2 * uv[cc, 1]
        tx = np.clip((u * tw).astype(int), 0, tw - 1)
        ty = np.clip(((1 - v) * th).astype(int), 0, th - 1)
        p0 = np.array([x[a], y[a], z[a]])
        p1 = np.array([x[b], y[b], z[b]])
        p2 = np.array([x[cc], y[cc], z[cc]])
        nrm = np.cross(p1 - p0, p2 - p0)
        nrm /= np.linalg.norm(nrm) + 1e-12
        shade = 0.45 + 0.65 * abs(float(nrm @ L))
        col = T[ty, tx] * shade
        region[m] = zz[m]
        img[y0:y1, x0:x1][m] = col[m]
        alpha[y0:y1, x0:x1][m] = 1
    out = np.dstack([np.clip(img, 0, 1) * 255, alpha * 255]).astype(np.uint8)
    return Image.fromarray(out, "RGBA")


# ---------------------------------------------------------------------------


def main():
    os.makedirs(OUT_MESH, exist_ok=True)
    os.makedirs(OUT_TEX, exist_ok=True)
    chrome = gs.find_chrome()

    meshes = {}
    for shape in SHAPES:
        # ทรงที่ปั้นใน Blender แล้ว (art/blender/build_garment.py) ห้ามเขียนทับ ใช้ตัวเดิมแค่ทำภาพพรีวิว
        path = os.path.join(OUT_MESH, shape + ".obj")
        if shape in BLENDER_SHAPES:
            path = os.path.join(tempfile.gettempdir(), "_preview_" + shape + ".obj")
        meshes[shape] = write_obj(shape, path)
        sx, sy, sz = meshes[shape]["size"]
        print(f"mesh {shape}: {meshes[shape]['tris']} tris, size {sx:.2f} x {sy:.2f} x {sz:.2f} studs")

    designs = [(t, r, n) for t, r, n, _ in gs.DESIGNS] + NEW_DESIGNS
    textures = {}
    # python generate_garments.py college_hoodie ...  → วาด texture ใหม่เฉพาะแบบที่ระบุ (แบบอื่นใช้ไฟล์เดิม)
    only = set(sys.argv[1:])
    for template_id, rarity, _name in designs:
        out = os.path.join(OUT_TEX, gs.png_name(template_id, rarity))
        if only and template_id not in only:
            textures[template_id] = out
            continue
        html = os.path.join(OUT_TEX, "_render.html")
        with open(html, "w", encoding="utf-8") as f:
            f.write(garment_html(template_id, rarity))
        gs.screenshot(chrome, html, out, 1024, 512)
        textures[template_id] = out
        print("ok texture", template_id)
    if os.path.exists(os.path.join(OUT_TEX, "_render.html")):
        os.remove(os.path.join(OUT_TEX, "_render.html"))

    # พรีวิว: ทุกแบบ มุมเฉียงด้านหน้า + ตัวอย่างด้านหลังของแต่ละทรง
    cols = 6
    tile_w, tile_h = 260, 300
    rows = math.ceil(len(designs) / cols) + 1
    sheet = Image.new("RGBA", (cols * tile_w, rows * tile_h), (40, 35, 32, 255))
    for i, (template_id, rarity, _name) in enumerate(designs):
        shape = STYLE.get(template_id, {"shape": "Tee"})["shape"]
        tex = Image.open(textures[template_id]).convert("RGB")
        img = render_preview(meshes[shape], tex, 25, tile_w, tile_h)
        sheet.alpha_composite(img, ((i % cols) * tile_w, (i // cols) * tile_h))
    # แถวสุดท้าย: ด้านหลังของแต่ละทรง
    samples = {"Tee": "tour_tee_1985", "LongSleeve": "nordic_sweater", "Hoodie": "college_hoodie", "Jacket": "varsity_jacket"}
    for j, (shape, template_id) in enumerate(samples.items()):
        tex = Image.open(textures[template_id]).convert("RGB")
        img = render_preview(meshes[shape], tex, 20, tile_w, tile_h, back=True)
        sheet.alpha_composite(img, (j * tile_w, (rows - 1) * tile_h))
    sheet.save(os.path.join(ROOT, "shirts", "garment_preview.png"))
    print("ok preview")


if __name__ == "__main__":
    main()
