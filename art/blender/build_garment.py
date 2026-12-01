# build_garment.py — ปั้นโมเดลเสื้อใน Blender ด้วยสคริปต์ (รันซ้ำได้ ผลเหมือนเดิม)
#
# รันใน Blender:
#   g = {}; exec(open(r"<repo>/art/blender/build_garment.py", encoding="utf-8").read(), g)
#   g["build"]("Tee", "realistic")      → object Tee_Realistic
#   g["build"]("Hoodie", "realistic")   → object Hoodie_Realistic
#   g["export"]("Hoodie_Realistic", r"<repo>/art/shirts/mesh/Hoodie.obj")
#
# ใช้ convention เดียวกับ art/generate_garments.py เพื่อให้ texture เดิมใน art/shirts/garment/ ใช้ได้ทันที
#   * พิกัด texture 1024x512: ครึ่งซ้าย = ด้านหน้า, ครึ่งขวา = ด้านหลัง (กลับซ้ายขวา)
#   * 1 px ของ texture = 0.0066 stud, กลางเสื้อ = px 256
#   * ใน Blender: ด้านหน้าหัน -Y, ขึ้น = +Z  → ตอน export OBJ: ด้านหน้า = -Z, ขึ้น = +Y (เหมือนไฟล์เดิม)
#
# วิธีปั้น: ผ้าหน้า + ผ้าหลัง ตัดตามเส้นรอบรูปเสื้อใน texture แล้วดันให้พองเหมือนหมอน (ขอบหน้า/หลังติดกัน)
#   จากนั้นเติมรายละเอียด: รอยยับ ขอบพับ/ขอบยาง ปกคอ หมวก กระเป๋า เชือก

import math
import os

import bmesh
import bpy
import numpy as np
from mathutils import Vector, noise
from mathutils.geometry import delaunay_2d_cdt

S = 0.0066  # stud ต่อ px ของ texture
TEX_W, TEX_H = 1024.0, 512.0

# ---------------------------------------------------------------- สไตล์ (ใช้ได้ทุกทรง)
STYLES = {
    # การ์ตูน: ทรงพอง ขอบมน ไม่มีรอยยับ ขอบหนา ๆ
    "cartoon": dict(
        neck_front=40, neck_back=31, round_scale=2.0, spacing=8.0,
        bulge_top=0.21, bulge_bottom=0.18, bulge_r=62.0, wrinkles=0.0,
        collar_w=0.05, collar_d=0.042, collar_push=0.035,
        band=0.018, band_soft=5.0,
    ),
    # สมจริง: ทรงห้อยบนไม้แขวน ช่วงไหล่พอง ช่วงล่างแบน มีรอยยับผ้า
    "realistic": dict(
        neck_front=44, neck_back=28, round_scale=1.0, spacing=6.0,
        bulge_top=0.17, bulge_bottom=0.095, bulge_r=40.0, wrinkles=1.7,
        collar_w=0.034, collar_d=0.02, collar_push=0.05,
        band=0.008, band_soft=1.5,
    ),
}

# ---------------------------------------------------------------- ทรงเสื้อ (พิกัด px ใน texture, y ชี้ลง)
#   right  : เส้นรอบรูปซีกขวา (จากคอ/ยอดหมวก วนลงถึงกลางชายเสื้อ) + รัศมีมนมุมของแต่ละจุด
#   neck   : คอเสื้อเปิด (Tee) → ทำช่องคอ + ปกคอยาง / None = รูปปิด (Hoodie มีหมวกแทน)
#   bands  : (เส้น, ความกว้าง px, สะท้อนซ้ายขวา, เป็นขอบยางรัด) — ชายเสื้อ / ปลายแขน
#   folds  : รอยดึงเฉียง (จุดเริ่ม, จุดจบ, ความลึก, ความกว้าง px) ซีกขวา สะท้อนให้อัตโนมัติ
#   vertical: รอยยับแนวตั้งช่วงล่าง (ความลึก, จำนวนลอน, y เริ่ม, y เต็มที่)
#   sleeve : รอยย่นที่แขน
SHAPES = {
    "Tee": dict(
        right=[(300, 22), (362, 40), (438, 150), (400, 188), (368, 152), (371, 290), (376, 428), (256, 441)],
        radii=[0, 8, 6, 6, 12, 0, 11, 0],
        neck=dict(p0=(212, 22), p1=(300, 22)),
        bands=[([(376, 428), (256, 441), (136, 428)], 12.0, False, False),
               ([(438, 150), (400, 188)], 12.0, True, False)],
        folds=[((330, 50), (366, 175), 0.013, 8.0), ((300, 78), (346, 262), 0.010, 11.0),
               ((276, 90), (300, 200), 0.006, 9.0)],
        vertical=(0.016, 5.5, 190, 430),
        sleeve=dict(kind="diag", origin=(438, 150), dir=(0.7071, 0.7071), x0=362, x1=384, y0=170, y1=200,
                    amp=0.008, period=7.5),
        swing=dict(x0=366, x1=392, y0=60, y1=190, amt=0.07),  # แขนสั้นห้อยมาข้างหน้าเล็กน้อย
        realistic=dict(volume=1.0, open_ends=True, volume_cap=40.0, rows=(0.3, 0.9, 1.7), end_r=5.0, uv_inset=4.5,
                       bulge_top=0.06, bulge_bottom=0.03, bulge_r=60.0, spacing=6.6,
                       collar_w=0.05, collar_d=0.035, collar_push=0.17, collar_lift=0.4,
                       neck_round=0.6, neck_back_k=0.7, neck_falloff=36.0, lining=60, open_depth_cuff=0.18),
    ),
    # สเวตเตอร์คอกลม: ไหล่ตก แขนกว้าง ปลายแขน/ชายเสื้อเป็นยาง คอยางหนา
    "LongSleeve": dict(
        # ต้องตรงกับ SHAPES["LongSleeve"] ใน art/generate_garments.py
        right=[(306, 26), (366, 46), (398, 62), (430, 110), (448, 200), (456, 300), (460, 372), (454, 392),
               (452, 424), (408, 428), (404, 394), (396, 382), (390, 290), (386, 196), (375, 192), (376, 436),
               (256, 450)],
        radii=[0, 8, 12, 16, 0, 0, 10, 4, 5, 5, 4, 8, 0, 3, 3, 10, 0],
        neck=dict(p0=(206, 26), p1=(306, 26)),
        bands=[([(376, 436), (256, 450), (136, 436)], 28.0, False, True),
               ([(452, 424), (408, 428)], 32.0, True, True)],
        folds=[((366, 56), (378, 180), 0.010, 10.0), ((320, 72), (352, 220), 0.008, 12.0),
               ((404, 80), (436, 200), 0.010, 10.0)],
        vertical=(0.010, 4.0, 230, 420),
        sleeve=dict(kind="hang", x0=386, x1=398, y0=210, y1=250, amp=0.016, period=12.0,
                    blouse=(370, 16.0, 0.035)),
        swing=dict(x0=386, x1=400, y0=150, y1=430, amt=0.2),  # แขนห้อยมาข้างหน้า
        realistic=dict(neck_front=48, neck_back=34, bulge_top=0.07, bulge_bottom=0.04, bulge_r=60.0,
                       volume=1.0, open_ends=True, volume_cap=46.0, rows=(0.3, 0.9, 1.7),
                       band=0.014, band_soft=2.0, wrinkles=1.4, collar_w=0.075, collar_d=0.06, collar_push=0.2,
                       collar_lift=0.4, end_r=6.0, uv_inset=4.5,
                       neck_round=0.6, neck_back_k=0.7, neck_falloff=40.0, lining=70,
                       spacing=7.4),
    ),
    # แจ็กเก็ต: ใส่ SHAPES["Jacket"] / ["VarsityJacket"] ด้านล่าง (ใช้เส้นรอบรูปเดียวกัน ต่างกันที่ซิป/กระดุม)
    "Hoodie": dict(
        # ต้องตรงกับ SHAPES["Hoodie"] ใน art/generate_garments.py (texture วาดตามเส้นนี้)
        right=[(256, 2), (290, 4), (322, 16), (334, 44), (314, 74), (370, 84), (404, 100), (438, 150), (454, 240),
               (462, 340), (466, 404), (460, 422), (458, 452), (412, 456), (408, 422), (400, 410), (394, 300),
               (390, 222), (379, 218), (382, 464), (256, 478)],
        radii=[0, 10, 12, 14, 8, 10, 14, 18, 0, 0, 10, 4, 5, 5, 4, 8, 0, 3, 3, 10, 0],
        neck=None,
        bands=[([(382, 464), (256, 478), (132, 464)], 40.0, False, True),
               ([(458, 452), (412, 456)], 32.0, True, True)],
        folds=[((372, 92), (384, 205), 0.010, 10.0), ((330, 100), (362, 235), 0.008, 12.0),
               ((410, 110), (440, 230), 0.010, 10.0)],
        vertical=(0.011, 4.0, 240, 440),
        sleeve=dict(kind="hang", x0=388, x1=400, y0=230, y1=270, amp=0.016, period=12.0,
                    blouse=(398, 16.0, 0.035)),
        hood=dict(
            opening=[((198, 74), (256, 118), (314, 74)), ((314, 74), (300, 30), (256, 26)),
                     ((256, 26), (212, 30), (198, 74))],
            flap=[((314, 74), (300, 150), (256, 170)), ((256, 170), (212, 150), (198, 74))],
            depth=0.075, rim=0.022, volume=0.05, flap_h=0.03,
        ),
        pocket=[(184, 310), (328, 310), (352, 402), (160, 402)],
        strings=[((236, 98), (230, 150), (233, 196)), ((276, 98), (282, 150), (279, 196))],
        # spacing 6.5 → ไม่เกิน 20k สามเหลี่ยม (เพดานของ Roblox)
        swing=dict(x0=388, x1=400, y0=160, y1=450, amt=0.2),  # แขนห้อยมาข้างหน้า
        realistic=dict(volume=1.0, open_ends=True, volume_cap=46.0, rows=(0.3, 0.9, 1.7), end_r=6.0, uv_inset=4.5,
                       bulge_top=0.07, bulge_bottom=0.04, bulge_r=60.0, band=0.014, band_soft=2.0, wrinkles=1.6,
                       spacing=7.2),
    ),
}


# ---------------------------------------------------------------- แจ็กเก็ต
# ตำแหน่งปก/สาบ/ซิป/กระดุม/กระเป๋า ต้องตรงกับที่วาดใน front_details() ของ art/generate_garments.py

def _mirror(poly):
    return [(512 - x, y) for x, y in poly][::-1]


def _rect(x0, y0, x1, y1):
    return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]


JACKET_POCKET = [(172, 292), (186, 290), (208, 370), (194, 372)]
JACKET_BASE = dict(
    # ต้องตรงกับ SHAPES["Jacket"] ใน art/generate_garments.py
    right=[(256, 34), (290, 12), (314, 30), (374, 46), (404, 64), (436, 116), (452, 220), (460, 330), (462, 382), (456, 396),
           (454, 426), (410, 430), (406, 398), (398, 386), (392, 290), (388, 192), (377, 188), (378, 440), (330, 442),
           (256, 454)],
    radii=[0, 3, 4, 8, 12, 16, 0, 0, 10, 4, 5, 5, 4, 8, 0, 3, 3, 8, 0, 0],
    neck=None,
    bands=[([(378, 440), (330, 442), (256, 454), (182, 442), (134, 440)], 30.0, False, True),
           ([(454, 426), (410, 430)], 30.0, True, True)],
    folds=[((374, 56), (386, 180), 0.010, 10.0), ((322, 70), (352, 220), 0.008, 12.0),
           ((410, 80), (440, 210), 0.011, 10.0)],
    vertical=(0.008, 4.0, 230, 410),
    sleeve=dict(kind="hang", x0=388, x1=400, y0=210, y1=250, amp=0.014, period=13.0, blouse=(380, 16.0, 0.035)),
    hem_blouse=(398, 14.0, 0.03),
    swing=dict(x0=390, x1=402, y0=160, y1=430, amt=0.2),  # แขนห้อยมาข้างหน้า
    realistic=dict(volume=1.0, open_ends=True, volume_cap=46.0, rows=(0.3, 0.9, 1.7), end_r=6.0, uv_inset=4.5,
                   bulge_top=0.08, bulge_bottom=0.05, bulge_r=60.0, band=0.014, band_soft=2.0, wrinkles=1.3,
                   spacing=7.2),
)
JACKET_RAISED = [
    # ปกเสื้อพับลงบนไหล่ (ด้านหน้า) + ปกด้านหลัง
    dict(poly=[(198, 30), (222, 12), (256, 34), (290, 12), (314, 30), (292, 64), (256, 46), (220, 64)], h=0.03, side="front"),
    dict(poly=[(198, 30), (222, 12), (256, 22), (290, 12), (314, 30), (290, 40), (222, 40)], h=0.022, side="back"),
    # แถบปิดปากกระเป๋าเฉียง
    dict(poly=JACKET_POCKET, h=0.012, side="front"),
    dict(poly=_mirror(JACKET_POCKET), h=0.012, side="front"),
]

SHAPES["Jacket"] = dict(  # แจ็กเก็ตซิป (racing)
    JACKET_BASE,
    raised=JACKET_RAISED + [
        dict(poly=_rect(250, 40, 262, 440), h=0.006, side="front"),  # เทปซิป
        dict(poly=_rect(253.5, 40, 258.5, 440), h=0.01, side="front"),  # ฟันซิป
    ],
    pulls=[(256, 81, 12, 22, 0.014), (256, 96, 6, 12, 0.02)],  # แผ่นจับ + ตัวเลื่อน
)
SHAPES["VarsityJacket"] = dict(  # แจ็กเก็ตกระดุมแป๊ก (varsity)
    JACKET_BASE,
    raised=JACKET_RAISED + [dict(poly=_rect(244, 40, 268, 440), h=0.012, side="front")],  # สาบกระดุม
    studs=[(256, y, 7.0, 0.022) for y in range(90, 430, 64)],
)


# ---------------------------------------------------------------- 2D helpers

def quad_bez(p0, c, p1, n):
    out = []
    for i in range(n + 1):
        t = i / n
        a, b, d = (1 - t) ** 2, 2 * (1 - t) * t, t * t
        out.append((a * p0[0] + b * c[0] + d * p1[0], a * p0[1] + b * c[1] + d * p1[1]))
    return out


def bez_chain(segments, n=16):
    pts = []
    for p0, c, p1 in segments:
        seg = quad_bez(p0, c, p1, n)
        pts.extend(seg if not pts else seg[1:])
    return np.array(pts)


def round_open(pts, radii):
    """มนมุมของ polyline (ไม่ปิด) ตามรัศมีของแต่ละจุด"""
    out = [pts[0]]
    for i in range(1, len(pts) - 1):
        p, a, b, r = np.array(pts[i], float), np.array(pts[i - 1], float), np.array(pts[i + 1], float), radii[i]
        if r <= 0:
            out.append(tuple(p))
            continue
        da, db = np.linalg.norm(a - p), np.linalg.norm(b - p)
        r = min(r, da * 0.45, db * 0.45)
        pa, pb = p + (a - p) * r / da, p + (b - p) * r / db
        out.extend(quad_bez(tuple(pa), tuple(p), tuple(pb), 6))
    out.append(pts[-1])
    return out


def resample(pts, step):
    pts = np.array(pts, float)
    seg = np.linalg.norm(np.diff(pts, axis=0), axis=1)
    cum = np.concatenate([[0], np.cumsum(seg)])
    n = max(2, int(round(cum[-1] / step)) + 1)
    s = np.linspace(0, cum[-1], n)
    return np.stack([np.interp(s, cum, pts[:, 0]), np.interp(s, cum, pts[:, 1])], axis=1)


def point_in_poly(P, poly):
    x, y = P[:, 0], P[:, 1]
    inside = np.zeros(len(P), bool)
    n = len(poly)
    for i in range(n):
        x1, y1 = poly[i]
        x2, y2 = poly[(i + 1) % n]
        cond = ((y1 > y) != (y2 > y)) & (x < (x2 - x1) * (y - y1) / (y2 - y1 + 1e-12) + x1)
        inside ^= cond
    return inside


def seg_dist(P, line, closed=False):
    """ระยะจากจุดถึงเส้น + index ของช่วง + ตำแหน่งในช่วง"""
    line = np.asarray(line, float)
    A = line if closed else line[:-1]
    B = np.roll(line, -1, axis=0) if closed else line[1:]
    AB = B - A
    AP = P[:, None, :] - A[None]
    t = np.clip((AP * AB[None]).sum(2) / ((AB * AB).sum(1)[None] + 1e-12), 0, 1)
    proj = A[None] + t[..., None] * AB[None]
    d = np.linalg.norm(P[:, None, :] - proj, axis=2)
    k = d.argmin(1)
    return d[np.arange(len(P)), k], k, t[np.arange(len(P)), k]


def uv_safe(P, tex_loop, inset, wrap_cap=0.0):
    """ดึงพิกัด texture ให้อยู่ในรูปเสื้อที่วาดไว้ ห่างขอบ ≥ inset px (ข้ามเส้นขอบดำ + พื้นที่โปร่งใส)
    ใช้ตอนทรงมีปริมาตร เพราะด้านข้างของเสื้อจะเห็นพิกเซลขอบชัด"""
    loop = np.asarray(tex_loop, float)
    A, B = loop, np.roll(loop, -1, axis=0)
    d, k, t = seg_dist(P, loop, closed=True)
    proj = A[k] + t[:, None] * (B[k] - A[k])
    inside = point_in_poly(P, loop)
    v = np.where(inside[:, None], P - proj, proj - P)
    n = np.linalg.norm(v, axis=1, keepdims=True)
    # จุดที่อยู่บนขอบพอดี: ใช้ทิศตั้งฉากของเส้นขอบ (ชี้เข้าใน)
    seg = B[k] - A[k]
    nrm = np.stack([-seg[:, 1], seg[:, 0]], axis=1)
    nrm /= np.linalg.norm(nrm, axis=1, keepdims=True) + 1e-9
    flip = ~point_in_poly(proj + nrm * 1.5, loop)
    nrm[flip] *= -1
    dirn = np.where(n > 1e-6, v / np.maximum(n, 1e-9), nrm)
    if wrap_cap:
        # คลี่ด้านข้างตามความยาวผิวโค้ง (มุม) แทนการฉายตรง → ลายไม่ยืดเป็นเส้นที่ด้านข้าง
        dd = np.where(inside, d, 0.0)
        r = np.maximum(np.minimum(local_halfwidth(P, loop, wrap_cap), wrap_cap), inset + 1)
        u = np.clip(dd / r, 0, 1)
        arc = r * np.arccos(1 - u) / (math.pi / 2)
        uv_d = np.where(dd < r, inset + arc * (r - inset) / r, dd)
        return proj + dirn * uv_d[:, None]
    fix = (~inside) | (d < inset)
    out = P.copy()
    out[fix] = proj[fix] + dirn[fix] * inset
    return out


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def noise_field(P, scale_x, scale_y, seed):
    return np.array([noise.noise(Vector((x / scale_x, y / scale_y, seed))) for x, y in P])


# ---------------------------------------------------------------- outline

def outline(spec, cfg):
    """คืน (shared chain, neck_front ภายใน, neck_back ภายใน) หน่วย px
    มีคอเปิด: chain = NR→…→NL (เปิด) / รูปปิด: chain = วงรอบทั้งตัว"""
    step = cfg["spacing"] * 0.8
    radii = [r * cfg["round_scale"] for r in spec["radii"]]
    right = resample(round_open(spec["right"], radii), step)
    left = np.array([(512 - x, y) for x, y in right[::-1]])
    chain = np.vstack([right, left[1:]])
    neck = spec["neck"]
    if neck is None:
        return chain[:-1], np.zeros((0, 2)), np.zeros((0, 2))

    def neck_pts(dip):
        p0, p1 = neck["p0"], neck["p1"]
        pts = quad_bez(p0, (256, 2 * dip - p0[1]), p1, max(8, int(100 / step)))
        return np.array(pts[1:-1])

    return chain, neck_pts(cfg["neck_front"]), neck_pts(cfg["neck_back"])


# ---------------------------------------------------------------- sheet

def feature_points(features, loop, spacing):
    """จุดสองแถวเกาะขอบของส่วนที่ยกนูน (ห่างขอบ ±1.2px) → ขอบคม ไม่เบลอ"""
    out = []
    for poly in features:
        poly = np.asarray(poly, float)
        closed = np.vstack([poly, poly[:1]])
        line = resample(closed, spacing * 0.7)[:-1]
        tang = np.roll(line, -1, axis=0) - np.roll(line, 1, axis=0)
        nrm = np.stack([-tang[:, 1], tang[:, 0]], axis=1)
        nrm /= np.linalg.norm(nrm, axis=1, keepdims=True) + 1e-9
        out += [line + nrm * 1.2, line - nrm * 1.2]
    if not out:
        return np.zeros((0, 2))
    pts = np.vstack(out)
    d, _, _ = seg_dist(pts, loop, closed=True)
    return pts[point_in_poly(pts, loop) & (d > 1.5)]


def triangulate(loop, spacing, features=(), rows=(0.6,)):
    """rows = แถวจุดขนานขอบ (ระยะเข้ามาเป็นเท่าของ spacing) — ทรงมีปริมาตรต้องมีหลายแถว ขอบถึงจะกลม"""
    lo, hi = loop.min(0), loop.max(0)
    h = spacing * 0.866
    grid = []
    for j, y in enumerate(np.arange(lo[1], hi[1] + h, h)):
        off = spacing / 2 if j % 2 else 0
        for x in np.arange(lo[0] - off, hi[0] + spacing, spacing):
            grid.append((x, y))
    grid = np.array(grid)
    inside = point_in_poly(grid, loop)
    d, _, _ = seg_dist(grid, loop, closed=True)
    keep = inside & (d > spacing * (rows[-1] + 0.55))
    for poly in features:
        df, _, _ = seg_dist(grid, poly, closed=True)
        keep &= df > spacing * 0.55
    interior = grid[keep]
    # แถวจุดขนานขอบ (ห่างเข้ามาครึ่งช่อง) → ขอบเสื้อเรียบ ไม่เป็นหยัก
    tang = np.roll(loop, -1, axis=0) - np.roll(loop, 1, axis=0)
    nrm = np.stack([-tang[:, 1], tang[:, 0]], axis=1)
    nrm /= np.linalg.norm(nrm, axis=1, keepdims=True) + 1e-9
    probe = loop + nrm * 2.0
    nrm[~point_in_poly(probe, loop)] *= -1
    insets = []
    for frac in rows:
        row = resample(np.vstack([loop, loop[:1]]) + np.vstack([nrm, nrm[:1]]) * spacing * frac,
                       spacing * min(0.9, 0.45 + frac * 0.4))[:-1]
        di, _, _ = seg_dist(row, loop, closed=True)
        insets.append(row[point_in_poly(row, loop) & (di > spacing * frac * 0.7)])
    inset = np.vstack(insets)
    for poly in features:
        dfi, _, _ = seg_dist(inset, poly, closed=True)
        inset = inset[dfi > spacing * 0.4]
    pts = np.vstack([loop, inset, feature_points(features, loop, spacing), interior])
    L = len(loop)
    res = delaunay_2d_cdt([Vector(p) for p in pts], [], [list(range(L))], 1, 1e-5, True)
    coords, faces, orig = res[0], res[2], res[3]
    out_to_in = [o[0] if len(o) else -1 for o in orig]
    out_pts = np.array([[c.x, c.y] for c in coords])
    return out_pts, faces, out_to_in


def local_halfwidth(P, loop, cap, step=4.0):
    """ครึ่งความกว้างของ 'ท่อ' ตรงนั้น (แขน ≈ 33px, ลำตัว ≥ cap) = ค่าสูงสุดของระยะถึงขอบในรัศมี cap"""
    xs = np.arange(0, 520, step)
    gx, gy = np.meshgrid(xs, xs)
    G = np.stack([gx.ravel(), gy.ravel()], axis=1)
    inside = point_in_poly(G, loop)
    dist = np.zeros(len(G))
    dist[inside] = seg_dist(G[inside], loop, closed=True)[0]
    D = dist.reshape(gx.shape)
    k = int(cap / step)
    Mx = D.copy()
    for s in range(1, k + 1):
        Mx[:, s:] = np.maximum(Mx[:, s:], D[:, :-s])
        Mx[:, :-s] = np.maximum(Mx[:, :-s], D[:, s:])
    M = Mx.copy()
    for s in range(1, k + 1):
        M[s:, :] = np.maximum(M[s:, :], Mx[:-s, :])
        M[:-s, :] = np.maximum(M[:-s, :], Mx[s:, :])
    ix = np.clip(np.round(P[:, 0] / step).astype(int), 0, len(xs) - 1)
    iy = np.clip(np.round(P[:, 1] / step).astype(int), 0, len(xs) - 1)
    return M[iy, ix]


def open_end_lines(spec):
    """เส้นชายเสื้อ/ปลายแขน (จาก bands) ทั้งซ้ายและขวา"""
    out = []
    for line, _w, mirror, _rib in spec["bands"]:
        out.append(np.asarray(line, float))
        if mirror:
            out.append(np.array([(512 - x, y) for x, y in line], float))
    return out


def loop_segments(loop, ends, tol=4.0):
    """ช่วงของเส้นรอบรูป ยกเว้นช่วงที่ทับเส้นปลายเปิด"""
    A, B = loop, np.roll(loop, -1, axis=0)
    keep = np.ones(len(A), bool)
    for ln in ends:
        da, _, _ = seg_dist(A, ln)
        db, _, _ = seg_dist(B, ln)
        keep &= ~((da < tol) & (db < tol))
    return A[keep], B[keep]


def segs_dist(P, A, B):
    AB = B - A
    AP = P[:, None, :] - A[None]
    t = np.clip((AP * AB[None]).sum(2) / ((AB * AB).sum(1)[None] + 1e-12), 0, 1)
    proj = A[None] + t[..., None] * AB[None]
    return np.linalg.norm(P[:, None, :] - proj, axis=2).min(1)


def center_offset(P, spec):
    """เลื่อนทั้งท่อ (หน้า+หลัง) ไปทาง -Y = มาข้างหน้า — แขนห้อยมาด้านหน้าเหมือนเสื้อแขวนจริง"""
    sw = spec.get("swing")
    if not sw:
        return np.zeros(len(P))
    xs = 256 + np.abs(P[:, 0] - 256)
    m = smoothstep(sw["x0"], sw["x1"], xs) * smoothstep(sw["y0"], sw["y1"], P[:, 1])
    return -sw["amt"] * m


def displacement(P, loop, spec, cfg, side, neck_line=None, shared_mask=None):
    """ความหนา (stud, บวก = ออกจากตัวเสื้อ) ของแต่ละจุด"""
    front = side == "front"
    d, _, _ = seg_dist(P, loop, closed=True)
    t = np.clip(d / cfg["bulge_r"], 0, 1)
    yfrac = np.clip((P[:, 1] - 40) / 400, 0, 1)
    bulge = cfg["bulge_top"] + (cfg["bulge_bottom"] - cfg["bulge_top"]) * yfrac
    z = bulge * (1 - (1 - t) ** 2)
    if cfg.get("volume"):
        # ทรงมีปริมาตรจริง: หน้าตัดกลม (แขน = ท่อกลม, ลำตัว = ขอบมนรัศมี cap แล้วแบนตรงกลาง)
        cap = cfg["volume_cap"]
        r_px = np.minimum(local_halfwidth(P, loop, cap), cap)
        # ปลายเปิด (ชายเสื้อ/ปลายแขน): ไม่โค้งมนเป็นหมอน แต่ตัดเรียบเหมือนปลายท่อผ้า
        ends = open_end_lines(spec)
        A, B = loop_segments(loop, ends)
        d_side = segs_dist(P, A, B)
        u = np.clip(d_side / np.maximum(r_px, 1e-3), 0, 1)
        prof = np.sqrt(1 - (1 - u) ** 2)
        if ends and not cfg.get("open_ends"):
            dh = np.min([seg_dist(P, ln)[0] for ln in ends], axis=0)
            prof *= np.sqrt(1 - (1 - np.clip(dh / cfg.get("end_r", 6.0), 0, 1)) ** 2)
        z += cfg["volume"] * r_px * S * prof
    edge = np.clip(d / 4.0, 0, 1)  # 0 ที่ขอบ → ขอบหน้า/หลังติดกันสนิท
    xs = 256 + np.abs(P[:, 0] - 256)  # พิกัดซีกขวา (สะท้อน)
    Ps = np.stack([xs, P[:, 1]], axis=1)

    # ชายเสื้อ + ปลายแขน: ขอบพับ (ยกขึ้นเล็กน้อย) / ขอบยาง (รัดให้แบนลงแล้วนูนเป็นแถบ)
    for line, width, mirror, rib in spec["bands"]:
        db, _, _ = seg_dist(Ps if mirror else P, line)
        m = 1 - smoothstep(width - cfg["band_soft"], width, db)
        if rib:
            z *= 1 - 0.22 * m
        z += cfg["band"] * m * edge

    w = cfg["wrinkles"]
    if w > 0:
        amp = 1.0 if front else 0.6
        seed = 0.0 if front else 7.3
        wr = np.zeros(len(P))
        # รอยยับแนวตั้งช่วงล่าง (ผ้าห้อยลง)
        va, vn, vy0, vy1 = spec["vertical"]
        lower = smoothstep(vy0, vy1, P[:, 1])
        ph = noise_field(P, 90, 160, seed)
        wr += va * np.sin(P[:, 0] / 512 * math.tau * vn + 0.7 + 2.2 * ph) * lower
        # รอยดึงเฉียงจากไหล่ (น้ำหนักผ้าห้อยจากไม้แขวน)
        for a, b, amp_r, width in spec["folds"]:
            dl, _, tl = seg_dist(Ps, [a, b])
            wr += amp_r * np.exp(-(dl / width) ** 2) * np.sin(math.pi * np.clip(tl, 0, 1))
        # รอยย่นที่แขน
        sl = spec["sleeve"]
        if sl["kind"] == "diag":
            proj = (Ps - np.array(sl["origin"])) @ np.array(sl["dir"])
            mask = smoothstep(sl["x0"], sl["x1"], xs) * (1 - smoothstep(sl["y0"], sl["y1"], P[:, 1]))
            wr += sl["amp"] * np.sin(proj / sl["period"] + 1.3) * mask
        else:  # แขนยาวห้อยลง: ผ้าย่นเป็นชั้น ๆ เหนือปลายแขน
            mask = smoothstep(sl["x0"], sl["x1"], xs) * smoothstep(sl["y0"], sl["y1"], P[:, 1])
            ph2 = noise_field(P, 40, 40, seed + 1.7)
            wr += sl["amp"] * np.sin((P[:, 1] + 0.35 * (xs - 400)) / sl["period"] + 1.5 * ph2) * mask
        # ผิวผ้าเป็นคลื่นเบา ๆ
        wr += 0.007 * noise_field(P, 55, 55, seed + 3.1)
        z += w * amp * wr * t

    # ผ้าแขนพองย้อยทับปลายแขนยาง (ทำทั้งแบบมี/ไม่มีรอยยับ)
    blouse = spec["sleeve"].get("blouse")
    if blouse:
        by, bw, ba = blouse
        sleeve_mask = smoothstep(spec["sleeve"]["x0"], spec["sleeve"]["x1"], xs)
        z += ba * np.exp(-((P[:, 1] - by) / bw) ** 2) * sleeve_mask * t

    # หมวก (Hoodie)
    hood = spec.get("hood")
    if hood:
        if front:
            # ช่องหมวก: ด้านในหมวกจมลึกไปข้างหลัง + ขอบหมวกม้วนนูน
            opening = bez_chain(hood["opening"])
            inside = point_in_poly(P, opening)
            do, _, _ = seg_dist(P, opening, closed=True)
            k = smoothstep(0, 16, do) * inside
            z = z * (1 - k) - hood["depth"] * k
            z += hood["rim"] * np.exp(-(do / 7.0) ** 2) * edge
        else:
            # ด้านหลัง: หมวกพองเป็นใบ + แผ่นหมวกพาดทับหลัง (ขอบเป็นขั้น)
            z += hood["volume"] * (1 - smoothstep(40, 95, P[:, 1])) * (1 - smoothstep(60, 95, np.abs(P[:, 0] - 256))) * t
            # ขอบนอกของหมวก = ส่วนบนของเส้นรอบรูป (198,74)→ยอด→(314,74) แล้วปิดด้วยเส้นชายหมวกที่พาดหลัง
            hood_right = [p for p in spec["right"] if p[1] <= 74 and p[0] >= 256]
            hood_outline = [(512 - x, y) for x, y in hood_right[::-1]] + hood_right[1:]
            flap_poly = np.vstack([np.array(hood_outline, float), bez_chain(hood["flap"])[1:-1]])
            inside = point_in_poly(P, flap_poly)
            dfl, _, _ = seg_dist(P, flap_poly, closed=True)
            z += hood["flap_h"] * smoothstep(0, 3.0, dfl) * inside * edge

    # กระเป๋าจิงโจ้: แผ่นผ้านูนขึ้นมา ขอบคม
    pocket = spec.get("pocket")
    if pocket and front:
        poly = np.array(pocket, float)
        inside = point_in_poly(P, poly)
        dp, _, _ = seg_dist(P, poly, closed=True)
        z += 0.016 * smoothstep(0, 3.0, dp) * inside

    # ผ้าตัวเสื้อพองย้อยทับขอบยางชายเสื้อ (แจ็กเก็ตบอมเบอร์)
    hb = spec.get("hem_blouse")
    if hb:
        by, bw, ba = hb
        body = 1 - smoothstep(110, 124, np.abs(P[:, 0] - 256))
        z += ba * np.exp(-((P[:, 1] - by) / bw) ** 2) * body * t

    # ส่วนที่เย็บทับ/ยกนูน (ปก สาบ ซิป กระเป๋า) ขอบคม
    for r in spec.get("raised", []):
        if r["side"] != side:
            continue
        poly = np.asarray(r["poly"], float)
        inside = point_in_poly(P, poly)
        dr, _, _ = seg_dist(P, poly, closed=True)
        sd = np.where(inside, dr, -dr)
        z += r["h"] * smoothstep(-1.0, 1.0, sd) * edge

    # คอเสื้อเปิด: ด้านหน้ายื่นมาข้างหน้า ด้านหลังถอยไปข้างหลัง → เห็นช่องคอ
    if neck_line is not None and len(neck_line) > 2:
        dn, kn, tn = seg_dist(P, neck_line)
        s = (kn + tn) / max(1, len(neck_line) - 1)
        k = 1.0 if front else cfg.get("neck_back_k", 0.55)
        push = (cfg["collar_push"] * k * np.sin(math.pi * np.clip(s, 0, 1)) ** cfg.get("neck_round", 1.0)
                * np.exp(-(dn / cfg.get("neck_falloff", 16.0)) ** 2))
        # ทรงมีปริมาตร: ใช้ค่าที่มากกว่า (ไม่บวกซ้อน) → ไม่เกิดร่องใต้คอ
        z = np.maximum(z, push) if cfg.get("volume") else z + push

    if shared_mask is not None:
        z[shared_mask] = 0.0
    return z


# ---------------------------------------------------------------- build

def to3d(px, py, y_blender, cy):
    return Vector(((px - 256) * S, y_blender, (cy - py) * S))


def uv_of(px, py, side):
    if side == "front":
        return (px / TEX_W, 1 - py / TEX_H)
    return ((TEX_W - px) / TEX_W, 1 - py / TEX_H)


def add_tube(bm, uvl, centers, radii, uvs, seg=8, closed=False, outward=None):
    """ท่อกลมตามเส้น (เชือก) — ปลายปิด"""
    rings = []
    n = len(centers)
    for i, c in enumerate(centers):
        a = centers[i - 1] if (closed or i > 0) else centers[i]
        b = centers[(i + 1) % n] if (closed or i < n - 1) else centers[i]
        tan = (b - a).normalized()
        ref = Vector((0, 1, 0)) if abs(tan.y) < 0.9 else Vector((1, 0, 0))
        u = tan.cross(ref).normalized()
        v = tan.cross(u).normalized()
        rings.append([bm.verts.new(c + radii[i] * (math.cos(math.tau * k / seg) * u + math.sin(math.tau * k / seg) * v))
                      for k in range(seg)])
    faces = []
    for i in range(n if closed else n - 1):
        r0, r1 = rings[i], rings[(i + 1) % n]
        mid = (centers[i] + centers[(i + 1) % n]) / 2
        for k in range(seg):
            f = bm.faces.new([r0[k], r0[(k + 1) % seg], r1[(k + 1) % seg], r1[k]])
            f.normal_update()
            if f.normal.dot(f.calc_center_median() - mid) < 0:
                f.normal_flip()
            for l in f.loops:
                l[uvl].uv = uvs[i]
            faces.append(f)
    if not closed:
        for idx, ring in ((0, rings[0]), (n - 1, rings[-1])):
            cv = bm.verts.new(centers[idx])
            out = (centers[idx] - centers[1 if idx == 0 else n - 2]).normalized()
            for k in range(seg):
                f = bm.faces.new([ring[k], ring[(k + 1) % seg], cv])
                f.normal_update()
                if f.normal.dot(out) < 0:
                    f.normal_flip()
                for l in f.loops:
                    l[uvl].uv = uvs[idx]
    return faces


def build(shape="Tee", style="realistic", location=(0, 0, 0), texture=None):
    spec = SHAPES[shape]
    cfg = dict(STYLES[style])
    cfg.update(spec.get(style, {}))
    name = f"{shape}_{style.capitalize()}"
    old = bpy.data.objects.get(name)
    if old:
        bpy.data.objects.remove(old, do_unlink=True)

    chain, neck_f, neck_b = outline(spec, cfg)
    has_neck = len(neck_f) > 0
    all_y = np.concatenate([chain[:, 1], neck_b[:, 1]]) if has_neck else chain[:, 1]
    cy = (all_y.min() + all_y.max()) / 2

    bm = bmesh.new()
    uvl = bm.loops.layers.uv.new("UVMap")
    bm.faces.layers.int.new("flat")  # หน้าที่ไม่ต้อง smooth (หัวซิป)
    c_chain = center_offset(chain, spec)
    shared_verts = [bm.verts.new(to3d(x, y, c, cy)) for (x, y), c in zip(chain, c_chain)]
    n_shared = len(chain)
    vert2d = {v: p for v, p in zip(shared_verts, chain)}  # BMVert → พิกัดแพทเทิร์น (px)

    # ปลายเปิด (ชายเสื้อ/ปลายแขน): จุดบนเส้นนี้ไม่ใช้ร่วมกัน → ผ้าหน้า/หลังแยกออกเป็นช่องวงรี
    end_lines = open_end_lines(spec) if cfg.get("open_ends") else []
    chain_open = np.zeros(len(chain), bool)
    if end_lines:
        A_, B_ = loop_segments(chain, end_lines)
        dside = segs_dist(chain, A_, B_)
        dend = np.min([seg_dist(chain, ln)[0] for ln in end_lines], axis=0)
        chain_open = (dend < 0.75) & (dside > 0.75)

    # รูปเสื้อที่วาดใน texture ≈ เส้นรอบรูปด้านหน้า (texture ใช้คอหน้าทั้งสองด้าน)
    tex_loop = np.vstack([chain, neck_f]) if has_neck else chain
    uv_inset = cfg.get("uv_inset", 0.0)

    def tex_px(P):
        if uv_inset <= 0:
            return np.asarray(P, float)
        return uv_safe(np.asarray(P, float), tex_loop, uv_inset, cfg.get("volume_cap", 0.0) if cfg.get("volume") else 0.0)

    def make_sheet(side, neck_inner):
        loop = np.vstack([chain, neck_inner]) if has_neck else chain
        neck_line = np.vstack([chain[-1:], neck_inner, chain[:1]]) if has_neck else None
        features = [r["poly"] for r in spec.get("raised", []) if r["side"] == side]
        pts, faces, o2i = triangulate(loop, cfg["spacing"], features, cfg.get("rows", (0.6,)))
        shared = np.array([0 <= i < n_shared and not chain_open[i] for i in o2i])
        zg = displacement(pts, loop, spec, cfg, side, neck_line, shared)
        cg = center_offset(pts, spec)
        sign = -1.0 if side == "front" else 1.0  # ด้านหน้า = -Y
        verts = [shared_verts[o2i[i]] if shared[i] else bm.verts.new(to3d(p[0], p[1], c + sign * z, cy))
                 for i, (p, z, c) in enumerate(zip(pts, zg, cg))]
        for v, p in zip(verts, pts):
            vert2d.setdefault(v, p)
        tpts = tex_px(pts)
        made = []
        for f in faces:
            vs = [verts[i] for i in f]
            if len(set(vs)) < 3:
                continue
            try:
                face = bm.faces.new(vs)
            except ValueError:
                continue
            face.normal_update()
            if face.normal.y * sign < 0:
                face.normal_flip()
            for l in face.loops:
                p = tpts[f[vs.index(l.vert)]]
                l[uvl].uv = uv_of(p[0], p[1], side)
            made.append((face, [pts[i] for i in f]))
        return made, loop, neck_line

    front_faces, front_loop, neck_line_f = make_sheet("front", neck_f)
    back_faces, _, neck_line_b = make_sheet("back", neck_b)

    for ln in end_lines:
        add_opening(bm, uvl, ln, vert2d, cfg, front_faces + back_faces, spec)

    if has_neck:
        # ซับในช่วงคอ: ด้านในของผ้าด้านหลัง มองเห็นผ่านช่องคอ
        copies = {}  # ใช้จุดร่วมกัน → ซับในเป็นผืนเดียว ไม่แตกเป็นชิ้น ๆ

        def lining_vert(v):
            if v not in copies:
                copies[v] = bm.verts.new(v.co + Vector((0, -0.012, 0)))
            return copies[v]

        for face, pp in back_faces:
            pp = np.array(pp)
            if pp[:, 1].max() < cfg["neck_front"] + cfg.get("lining", 30) and np.abs(pp[:, 0] - 256).max() < 72:
                vs = [lining_vert(l.vert) for l in face.loops]
                nf = bm.faces.new(vs)
                nf.normal_update()
                if nf.normal.y > 0:
                    nf.normal_flip()
                for l, src in zip(nf.loops, face.loops):
                    l[uvl].uv = src[uvl].uv
        add_collar(bm, uvl, cfg, neck_line_f, neck_line_b, cy, tex_px)

    # เชือกฮู้ด: ห้อยจากขอบหมวกลงมาบนหน้าอก ปลายมีหัวพลาสติก
    for p0, c, p1 in spec.get("strings", []):
        path = np.array(quad_bez(p0, c, p1, 16) + [(p1[0], p1[1] + 7), (p1[0], p1[1] + 12)])
        zf = displacement(path, front_loop, spec, cfg, "front")
        radii, centers, uvs = [], [], []
        for (px, py), z in zip(path, zf):
            r = 0.024 if py > p1[1] - 2 else 0.015
            centers.append(to3d(px, py, -(z + r * 0.9), cy))
            radii.append(r)
            uvs.append(uv_of(px, py, "front"))
        add_tube(bm, uvl, centers, radii, uvs, seg=8)

    # กระดุมแป๊ก (โดมโลหะ) วางบนผิวผ้า
    studs = spec.get("studs", [])
    if studs:
        P = np.array([(x, y) for x, y, _, _ in studs], float)
        zf = displacement(P, front_loop, spec, cfg, "front")
        for (px, py, r_px, h), z in zip(studs, zf):
            add_dome(bm, uvl, to3d(px, py, -(z - 0.003), cy), r_px * S, h, uv_of(px, py, "front"))

    # หัวซิป: แผ่นจับ + ตัวเลื่อน ยื่นออกจากผิวผ้า
    for px, py, w_px, h_px, thick in spec.get("pulls", []):
        z = displacement(np.array([[px, py]], float), front_loop, spec, cfg, "front")[0]
        add_box(bm, uvl, to3d(px, py, -(z + thick / 2), cy), w_px * S, h_px * S, thick, uv_of(px, py, "front"))

    flat = bm.faces.layers.int["flat"]
    for f in bm.faces:
        f.smooth = not f[flat]
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.location = location
    if texture:
        obj.data.materials.append(garment_material(texture))
    return obj


def add_opening(bm, uvl, line, vert2d, cfg, sheet_faces, spec):
    """ช่องเปิดจริงที่ชายเสื้อ/ปลายแขน: ขอบผ้ามีความหนา + ผ้าด้านในลึกเข้าไป (มองเข้าไปเห็นด้านในเสื้อ)
    ผ้าด้านใน = สำเนาของผิวนอกช่วงใกล้ปากรู หดเข้าหาแกนกลางเท่าความหนาผ้า → ตามรูปทรงแขน/ตัวเสื้อเสมอ
    (ไม่ใช่ท่อตรง ๆ ที่อาจทะลุออกนอกแขนสั้น)"""
    line = np.asarray(line, float)
    length_px = float(np.sum(np.linalg.norm(np.diff(line, axis=0), axis=1)))
    is_hem = length_px > 150
    depth_px = (cfg.get("open_depth_hem", 0.32) if is_hem else cfg.get("open_depth_cuff", 0.22)) / S
    thick = cfg.get("open_thick", 0.018)

    # 1) ผ้าด้านใน: ก๊อปหน้าผ้าที่อยู่ใกล้ปากรู แล้วหดเข้าแกน (เฉพาะแนว Y = ความหนา)
    copies = {}

    def inner(v):
        if v not in copies:
            p = vert2d.get(v)
            c = float(center_offset(np.array([p], float), spec)[0]) if p is not None else 0.0
            dy = v.co.y - c
            k = max(1 - thick / abs(dy), 0.4) if abs(dy) > 1e-6 else 0.0
            copies[v] = bm.verts.new(Vector((v.co.x, c + dy * k, v.co.z)))
        return copies[v]

    for face, pp in sheet_faces:
        if not face.is_valid:
            continue
        d, _, _ = seg_dist(np.asarray(pp, float), line)
        if d.max() > depth_px:
            continue
        vs = [inner(l.vert) for l in face.loops]
        if len(set(vs)) < 3:
            continue
        try:
            nf = bm.faces.new(vs[::-1])  # กลับด้าน → หันเข้าด้านใน
        except ValueError:
            continue
        for l, src in zip(nf.loops, reversed(list(face.loops))):
            l[uvl].uv = src[uvl].uv

    # 2) ขอบปากรู: หาเส้นขอบรู (boundary ของผิวนอก) แล้วต่อกับผ้าด้านใน → ขอบผ้ามีความหนา
    near = {v for v, p in vert2d.items() if seg_dist(np.array([p], float), line)[0][0] < 12.0}
    ring = walk_boundary([e for e in bm.edges if e.is_boundary and e.verts[0] in near and e.verts[1] in near
                          and e.verts[0] in copies and e.verts[1] in copies])
    # อ่าน UV จากหน้าผ้าเดิมก่อนสร้างหน้าใหม่ (หน้าใหม่ยังไม่มี UV)
    ring_uv = {v: (v.link_loops[0][uvl].uv.copy() if v.link_loops else Vector((0.5, 0.5))) for v in ring}
    for i in range(len(ring)):
        a, b = ring[i], ring[(i + 1) % len(ring)]
        ia, ib = copies[a], copies[b]
        if ia is a or ib is b:
            continue
        # ด้านนอกของผิวคือ a→b; ขอบหนาต่อ b→a→ia→ib ให้หน้าหันออกจากรู
        e = bm.edges.get((a, b))
        f0 = e.link_faces[0] if e and e.link_faces else None
        quad = [b, a, ia, ib]
        if f0 is not None:
            # ให้ลำดับจุดสวนกับหน้าผิวนอกที่ติดกัน → normal ต่อเนื่อง
            loop = next((l for l in f0.loops if l.vert is a and l.link_loop_next.vert is b), None)
            if loop is None:
                quad = [a, b, ib, ia]
        try:
            nf = bm.faces.new(quad)
        except ValueError:
            continue
        uva, uvb = ring_uv[a], ring_uv[b]
        for l in nf.loops:
            l[uvl].uv = uva if l.vert in (a, ia) else uvb

    # 3) ปิดก้นผ้าด้านใน (ลึกเข้าไป มองไม่เห็นจากนอก ยกเว้นผ่านรู) — ปิดทุกวงที่เหลือ กันมองทะลุ
    inner_set = set(copies.values())
    for far in boundary_loops([e for e in bm.edges if e.is_boundary and e.verts[0] in inner_set and e.verts[1] in inner_set]):
        if len(far) < 3:
            continue
        uvc = far[0].link_loops[0][uvl].uv.copy() if far[0].link_loops else Vector((0.5, 0.5))
        c0 = sum((v.co for v in far), Vector()) / len(far)
        if is_hem:
            # ชายเสื้อ: ต่อท่อด้านในลึกขึ้นไปอีก ก้นจะได้อยู่ในเงา (ไม่เห็นเป็นแผ่นปิดสว่าง ๆ)
            inward = Vector((0, 0, 1))
            ext = [bm.verts.new(c0 + inward * cfg.get("open_tunnel", 0.4) + (v.co - c0) * 0.85) for v in far]
            mid = c0 + inward * cfg.get("open_tunnel", 0.4) / 2
            for i in range(len(far)):
                j = (i + 1) % len(far)
                try:
                    nf = bm.faces.new([far[i], far[j], ext[j], ext[i]])
                except ValueError:
                    continue
                nf.normal_update()
                if nf.normal.dot(mid - nf.calc_center_median()) < 0:
                    nf.normal_flip()
                for l in nf.loops:
                    l[uvl].uv = uvc
            cen = bm.verts.new(c0 + inward * cfg.get("open_tunnel", 0.4))
            for i in range(len(ext)):
                try:
                    nf = bm.faces.new([ext[i], ext[(i + 1) % len(ext)], cen])
                except ValueError:
                    continue
                nf.normal_update()
                if nf.normal.z > 0:
                    nf.normal_flip()  # หันลงหาปากรู
                for l in nf.loops:
                    l[uvl].uv = uvc
            continue
        cen = bm.verts.new(c0)
        for i in range(len(far)):
            a, b = far[i], far[(i + 1) % len(far)]
            e = bm.edges.get((a, b))
            f0 = e.link_faces[0] if e and e.link_faces else None
            tri = [b, a, cen]
            if f0 is not None and next((l for l in f0.loops if l.vert is a and l.link_loop_next.vert is b), None) is None:
                tri = [a, b, cen]
            try:
                nf = bm.faces.new(tri)
            except ValueError:
                continue
            for l in nf.loops:
                l[uvl].uv = uvc


def boundary_loops(edges):
    """แยกขอบ boundary เป็นวง ๆ (เรียงจุดตามลำดับ)"""
    adj = {}
    for e in edges:
        a, b = e.verts
        adj.setdefault(a, []).append(b)
        adj.setdefault(b, []).append(a)
    loops, seen = [], set()
    for start in adj:
        if start in seen:
            continue
        ring, prev, cur = [start], None, start
        seen.add(start)
        while True:
            nxt = [v for v in adj[cur] if v is not prev and v not in seen]
            if not nxt:
                break
            prev, cur = cur, nxt[0]
            seen.add(cur)
            ring.append(cur)
        loops.append(ring)
    return loops


def walk_boundary(edges):
    """เรียงขอบ boundary ให้เป็นวงเดียว (วงที่ยาวที่สุด)"""
    adj = {}
    for e in edges:
        a, b = e.verts
        adj.setdefault(a, []).append(b)
        adj.setdefault(b, []).append(a)
    best, seen = [], set()
    for start in adj:
        if start in seen:
            continue
        ring, prev, cur = [start], None, start
        seen.add(start)
        while True:
            nxt = [v for v in adj[cur] if v is not prev and v not in seen]
            if not nxt:
                break
            prev, cur = cur, nxt[0]
            seen.add(cur)
            ring.append(cur)
        if len(ring) > len(best):
            best = ring
    return best


def add_dome(bm, uvl, base, radius, height, uv, seg=14, rings=4):
    """โดมครึ่งวงรีหันไปทาง -Y (ด้านหน้า) — กระดุมแป๊ก"""
    rows = []
    for j in range(rings):
        a = (math.pi / 2) * j / rings
        r = radius * math.cos(a)
        y = -height * math.sin(a)
        rows.append([bm.verts.new(base + Vector((r * math.cos(math.tau * k / seg), y, r * math.sin(math.tau * k / seg))))
                     for k in range(seg)])
    tip = bm.verts.new(base + Vector((0, -height, 0)))
    faces = []
    for j in range(rings - 1):
        for k in range(seg):
            faces.append(bm.faces.new([rows[j][k], rows[j][(k + 1) % seg], rows[j + 1][(k + 1) % seg], rows[j + 1][k]]))
    for k in range(seg):
        faces.append(bm.faces.new([rows[-1][k], rows[-1][(k + 1) % seg], tip]))
    for f in faces:
        f.normal_update()
        if f.normal.dot(f.calc_center_median() - (base + Vector((0, height, 0)))) < 0:
            f.normal_flip()
        for l in f.loops:
            l[uvl].uv = uv


def add_box(bm, uvl, center, sx, sz, depth, uv):
    """กล่องเล็ก (หัวซิป) แกน X กว้าง, Z สูง, Y หนา"""
    hx, hz, hy = sx / 2, sz / 2, depth / 2
    vs = [bm.verts.new(center + Vector((x, y, z))) for x in (-hx, hx) for y in (-hy, hy) for z in (-hz, hz)]
    quads = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    for q in quads:
        f = bm.faces.new([vs[i] for i in q])
        f.normal_update()
        if f.normal.dot(f.calc_center_median() - center) < 0:
            f.normal_flip()
        for l in f.loops:
            l[uvl].uv = uv
        f[bm.faces.layers.int["flat"]] = 1  # ชั้นนี้สร้างไว้ตั้งแต่ต้นใน build()


def add_collar(bm, uvl, cfg, neck_line_f, neck_line_b, cy, tex_px=lambda P: np.asarray(P, float)):
    """ปกคอยาง: ท่อวงรีรอบคอ (หน้า NL→NR แล้วหลัง NR→NL)"""
    def neck_points(line, side):
        n = len(line) - 1
        sign = -1.0 if side == "front" else 1.0
        k = 1.0 if side == "front" else cfg.get("neck_back_k", 0.55)
        e = cfg.get("neck_round", 1.0)
        return [(px, py, sign * cfg["collar_push"] * k * math.sin(math.pi * i / n) ** e, side)
                for i, (px, py) in enumerate(line)]

    ring = neck_points(neck_line_f, "front")[:-1] + neck_points(neck_line_b[::-1], "back")[:-1]
    centers = [to3d(px, py, z, cy) for px, py, z, _ in ring]
    seg = 10
    yaxis = Vector((0, 1, 0))
    rings = []
    for i, c in enumerate(centers):
        tan = (centers[(i + 1) % len(centers)] - centers[i - 1]).normalized()
        perp = tan.cross(yaxis).normalized()
        if perp.z < 0:
            perp = -perp
        lift = perp * cfg["collar_w"] * cfg.get("collar_lift", 0.35)
        rings.append([bm.verts.new(c + lift + perp * (cfg["collar_w"] * math.cos(math.tau * k / seg))
                                   + yaxis * (cfg["collar_d"] * math.sin(math.tau * k / seg))) for k in range(seg)])
    ring_px = tex_px([(px, py + 3) for px, py, _, _ in ring])
    for i in range(len(rings)):
        r0, r1 = rings[i], rings[(i + 1) % len(rings)]
        side = ring[i][3]
        uv = uv_of(ring_px[i][0], ring_px[i][1], side)
        mid = (centers[i] + centers[(i + 1) % len(centers)]) / 2
        for k in range(seg):
            f = bm.faces.new([r0[k], r0[(k + 1) % seg], r1[(k + 1) % seg], r1[k]])
            f.normal_update()
            if f.normal.dot(f.calc_center_median() - mid) < 0:
                f.normal_flip()
            for l in f.loops:
                l[uvl].uv = uv


def garment_material(path):
    key = "GarmentMat_" + os.path.basename(path)
    mat = bpy.data.materials.get(key)
    if mat:
        return mat
    mat = bpy.data.materials.new(key)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(path, check_existing=True)
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.9
    return mat


def export(obj_name, path):
    """export OBJ แบบที่ Roblox ใช้: ขึ้น = +Y, ด้านหน้า = -Z, สามเหลี่ยม, มี UV + normal"""
    o = bpy.data.objects[obj_name]
    loc = o.location.copy()
    o.location = (0, 0, 0)
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    bpy.context.view_layer.objects.active = o
    bpy.ops.wm.obj_export(filepath=path, export_selected_objects=True, export_uv=True, export_normals=True,
                          export_materials=False, export_triangulated_mesh=True, apply_modifiers=True,
                          forward_axis="Z", up_axis="Y")
    o.location = loc
    tris = sum(len(p.vertices) - 2 for p in o.data.polygons)
    return tris, tuple(round(v, 2) for v in (o.dimensions.x, o.dimensions.z, o.dimensions.y))
