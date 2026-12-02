"""
รูปกระสอบสำหรับหน้าจอเปิดกระสอบ (UI) — render ก้อนกระสอบ 3D มุมเฉียง แล้วผ่าเป็น 2 ชิ้นตามรอยกรีด

    python art/generate_sack_ui.py

ผลลัพธ์ (ทุกรูปขนาดเท่ากัน วางทับกันตรงเป๊ะ)
    art/sacks/ui/<SackId>_whole.png    กระสอบเต็มลูก (ก่อนกรีด)
    art/sacks/ui/<SackId>_top.png      ชิ้นบน (เหนือรอยกรีด) — ตอนกรีดจะพับเปิดแล้วปลิวออก
    art/sacks/ui/<SackId>_bottom.png   ชิ้นล่าง — มีขอบผ้าปริ เส้นด้ายลุ่ย เงาด้านในรอยกรีด
    art/sacks/ui/cut.json              ตำแหน่งรอยกรีด (สัดส่วน 0..1 ของรูป) ให้ SackArt.luau ใช้
    art/sacks/ui/preview.png           ภาพตัวอย่าง

ใช้ mesh + texture เดียวกับกระสอบในเกม (generate_sacks.py / art/sacks/texture)
"""

import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, ROOT)
import generate_sacks as gs  # noqa: E402

OUT = os.path.join(ROOT, "sacks", "ui")
SACKS = ["Basic", "RawCotton", "Import", "Japan", "VintageUSA"]

RENDER_W, RENDER_H = 1500, 1350  # render ใหญ่แล้วย่อ = ขอบเนียน
FINAL_W = 800  # ความกว้างรูปสุดท้าย (Roblox รับไม่เกิน 1024)
CUT_LEFT = 0.47  # ความสูงรอยกรีดฝั่งซ้าย (สัดส่วนของรูป)
CUT_RIGHT = 0.37  # ฝั่งขวา (เฉียงขึ้นเล็กน้อย)


def cut_polyline(w, h, rng):
    """เส้นรอยกรีดหยัก ๆ จากซ้ายสุดถึงขวาสุด"""
    pts = []
    x = -20.0
    i = 0
    while x <= w + 20:
        t = x / w
        y = h * (CUT_LEFT + (CUT_RIGHT - CUT_LEFT) * t)
        y += (5 if i % 2 == 0 else -4) + rng.uniform(-3, 3)  # ฟันเลื่อยของผ้าที่ขาด
        pts.append((x, y))
        x += rng.uniform(9, 16)
        i += 1
    return pts


def line_y(pts, xs):
    px = np.array([p[0] for p in pts])
    py = np.array([p[1] for p in pts])
    return np.interp(xs, px, py)


def make_pieces(img, rng):
    w, h = img.size
    pts = cut_polyline(w, h, rng)
    arr = np.asarray(img).astype(float)
    alpha = arr[..., 3] / 255.0
    rgb = arr[..., :3]

    ys = np.arange(h)[:, None] + 0.5
    yl = line_y(pts, np.arange(w) + 0.5)[None, :]
    d = ys - yl  # < 0 = เหนือรอย, > 0 = ใต้รอย

    # ---------------- ชิ้นล่าง: เงาลึกเข้าไปในรอย + ขอบฟิล์มสว่าง
    bottom = rgb.copy()
    inner = np.clip(d / 34.0, 0, 1)
    shade = 0.30 + 0.70 * inner**0.8
    bottom *= np.where(d >= 0, shade, 1)[..., None]
    rim = (d >= 0) & (d < 3.5)
    bottom[rim] = bottom[rim] * 0.3 + np.array([245, 238, 222]) * 0.7
    bottom_a = alpha * (d >= 0)

    # ---------------- ชิ้นบน: ขอบล่างมีความหนา (มืดลง) + ขอบสว่าง
    top = rgb.copy()
    thick = np.clip(-d / 16.0, 0, 1)
    top *= np.where(d < 0, 0.55 + 0.45 * thick, 1)[..., None]
    rim = (d < 0) & (d > -3.0)
    top[rim] = top[rim] * 0.35 + np.array([240, 232, 214]) * 0.65
    top_a = alpha * (d < 0)

    bottom_img = Image.fromarray(np.dstack([np.clip(bottom, 0, 255), bottom_a * 255]).astype(np.uint8), "RGBA")
    top_img = Image.fromarray(np.dstack([np.clip(top, 0, 255), top_a * 255]).astype(np.uint8), "RGBA")

    # ---------------- เส้นด้ายลุ่ยตามรอยขาด (เฉพาะช่วงที่อยู่บนตัวกระสอบ)
    thread_colors = [(246, 240, 226), (232, 224, 205), (210, 200, 180), (255, 255, 250)]
    for piece, direction in ((bottom_img, -1), (top_img, 1)):
        draw = ImageDraw.Draw(piece)
        for _ in range(int(w / 6)):
            x = rng.uniform(0, w)
            y0 = float(line_y(pts, np.array([x]))[0])
            yi = int(min(max(y0, 0), h - 1))
            xi = int(min(max(x, 0), w - 1))
            if alpha[yi, xi] < 0.9:
                continue
            length = rng.uniform(5, 20)
            ang = math.radians(90 + rng.uniform(-35, 35))
            x1 = x + math.cos(ang) * length * 0.6
            y1 = y0 + direction * math.sin(ang) * length
            color = thread_colors[rng.integers(len(thread_colors))]
            draw.line([(x, y0), (x1, y1)], fill=color + (235,), width=int(rng.choice([1, 2, 2, 3])))

    return top_img, bottom_img, pts


def soften(img):
    return img.filter(ImageFilter.SMOOTH)


def main():
    os.makedirs(OUT, exist_ok=True)
    mesh = gs.build_mesh()
    cuts = {}
    previews = []
    for index, sack_id in enumerate(SACKS):
        tex = Image.open(os.path.join(ROOT, "sacks", "texture", sack_id + ".png")).convert("RGB")
        big = gs.render(mesh, tex, 28, 16, RENDER_W, RENDER_H)
        bbox = big.getbbox()
        pad = 40
        big = big.crop((bbox[0] - pad, bbox[1] - pad, bbox[2] + pad, bbox[3] + pad))
        scale = FINAL_W / big.width
        img = big.resize((FINAL_W, round(big.height * scale)), Image.LANCZOS)

        rng = np.random.default_rng(500 + index)
        top, bottom, pts = make_pieces(img, rng)
        img.save(os.path.join(OUT, sack_id + "_whole.png"))
        top.save(os.path.join(OUT, sack_id + "_top.png"))
        bottom.save(os.path.join(OUT, sack_id + "_bottom.png"))

        w, h = img.size
        # จุดปลายรอยกรีดบนตัวกระสอบ (หาขอบซ้าย/ขวาที่มีเนื้อกระสอบจริงตามแนวรอย)
        alpha = np.asarray(img)[..., 3]
        xs = np.arange(w)
        yl = line_y(pts, xs + 0.5).astype(int).clip(0, h - 1)
        solid = alpha[yl, xs] > 200
        left = int(xs[solid][0])
        right = int(xs[solid][-1])
        cuts[sack_id] = {
            "size": [w, h],
            "left": [left / w, float(line_y(pts, np.array([left]))[0]) / h],
            "right": [right / w, float(line_y(pts, np.array([right]))[0]) / h],
        }

        # preview: เต็มลูก + เปิดแล้ว
        tile = Image.new("RGBA", (w * 2 + 40, h + 160), (44, 40, 37, 255))
        tile.alpha_composite(bottom, (0, 80))
        tile.alpha_composite(top, (0, 80))
        tile.alpha_composite(bottom, (w + 40, 80))
        lifted = top.rotate(18, center=(left, cuts[sack_id]["left"][1] * h), resample=Image.BICUBIC)
        tile.alpha_composite(lifted, (w + 40, 0))
        previews.append(tile.resize((tile.width // 2, tile.height // 2), Image.LANCZOS))
        print("ok", sack_id, w, h, cuts[sack_id])

    with open(os.path.join(OUT, "cut.json"), "w", encoding="utf-8") as f:
        json.dump(cuts, f, indent=2)

    sheet = Image.new("RGBA", (max(p.width for p in previews), sum(p.height for p in previews)), (44, 40, 37, 255))
    y = 0
    for p in previews:
        sheet.alpha_composite(p, (0, y))
        y += p.height
    sheet.save(os.path.join(OUT, "preview.png"))


if __name__ == "__main__":
    main()
