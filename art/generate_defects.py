"""generate_defects.py — วาดชั้นทับ (overlay) ตำหนิเสื้อ: คราบ / รอยขาด / ผ้าซีด

แนวคิด: เสื้อ 1 ตัว = โมเดลเสื้อ + ลายเดิม แล้วซ้อน "สติกเกอร์ใส" ทับ
  * รูปพวกนี้ใช้ร่วมกันทุกลายทุกทรง เพราะทุกทรงใช้ UV แบบเดียวกัน (1024x512, ครึ่งซ้าย = ด้านหน้า)
  * ซักผ้า = ลอกชั้นคราบออก / เย็บผ้า = ลอกชั้นรอยขาดออก

สร้าง:
  art/shirts/defects/stain_<n>.png          คราบ 4 แบบ
  art/shirts/defects/tear_<level>_<pos>.png รอยขาด 3 ขนาด x 3 ตำแหน่ง
  art/shirts/defects/faded.png              ผ้าซีด (ฝ้าขาวบาง ๆ ทั้งตัว)
  art/shirts/defects/preview.png            ภาพตัวอย่างทุกแบบ
  src/shared/Config/DefectShapes.luau       เส้นรอยขาด (มินิเกมเย็บผ้าใช้เส้นเดียวกับในรูป)

รัน:  python art/generate_defects.py   (ไม่ต้องใช้ Chrome)
"""

import math
import os
import random

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(ROOT, "shirts", "defects")
LUAU = os.path.join(ROOT, "..", "src", "shared", "Config", "DefectShapes.luau")
W, H = 1024, 512
SS = 2  # วาดใหญ่ 2 เท่าแล้วย่อ → ขอบเนียน

# ตำแหน่งรอยขาด (พิกัดด้านหน้าของ texture, 0..512) — อยู่บนตัวเสื้อของทุกทรง
# หลบ: แนวกลางอก (ซิป/สาบกระดุม/เชือกฮู้ด x≈236–276), กระเป๋าแจ็กเก็ต (x 172–208, y 290–372)
TEAR_POS = {
    "a": ((310, 182), -28),  # อกขวา
    "b": ((198, 242), 22),  # ท้องซ้าย
    "c": ((312, 336), -8),  # ชายขวา
}
TEAR_LEN = {1: 62, 2: 92, 3: 120}  # ความยาว px ตามความเสียหาย เล็ก/กลาง/ใหญ่
TEAR_GAP = {1: 10, 2: 16, 3: 24}  # ความกว้างช่องขาดสูงสุด px

STAINS = [
    [(222, 156, 44), (272, 208, 24)],
    [(300, 268, 50), (246, 312, 18)],
    [(204, 322, 38), (250, 360, 22), (316, 186, 20)],
    [(278, 136, 32), (210, 246, 42)],
]


def canvas():
    return Image.new("RGBA", (W * SS, H * SS), (0, 0, 0, 0))


def finish(img, blur=0.0):
    if blur:
        img = img.filter(ImageFilter.GaussianBlur(blur * SS))
    return img.resize((W, H), Image.LANCZOS)


def blob(cx, cy, r, rng, n=48):
    """รูปทรงก้อนคราบ: วงกลมที่ขอบเป็นคลื่นแบบสุ่ม"""
    phases = [rng.uniform(0, math.tau) for _ in range(4)]
    amps = [0.14, 0.09, 0.06, 0.04]
    pts = []
    for i in range(n):
        a = math.tau * i / n
        k = 1 + sum(amp * math.sin(a * (j + 2) + ph) for j, (amp, ph) in enumerate(zip(amps, phases)))
        pts.append(((cx + math.cos(a) * r * k) * SS, (cy + math.sin(a) * r * k * 0.85) * SS))
    return pts


def draw_stain(spots, seed):
    rng = random.Random(seed)
    img = canvas()
    for cx, cy, r in spots:
        layer = canvas()
        d = ImageDraw.Draw(layer)
        shape = blob(cx, cy, r, rng)
        # คราบแห้งรอบนอกสีอ่อน (เห็นชัดบนเสื้อสีเข้ม)
        halo = [(cx * SS + (x - cx * SS) * 1.07, cy * SS + (y - cy * SS) * 1.07) for x, y in shape]
        d.line(halo + [halo[0]], fill=(214, 196, 158, 120), width=4 * SS)
        # เนื้อคราบ (กาแฟ/ดิน) โปร่ง ๆ
        d.polygon(shape, fill=(112, 80, 44, 105))
        # ขอบคราบเข้มกว่า (คราบน้ำแห้ง)
        d.line(shape + [shape[0]], fill=(84, 58, 30, 165), width=3 * SS)
        # เนื้อคราบไม่เรียบ: จุดด่างข้างใน
        for _ in range(int(r * 0.6)):
            a = rng.uniform(0, math.tau)
            rr = rng.uniform(0, r * 0.75)
            x, y = cx + math.cos(a) * rr, cy + math.sin(a) * rr * 0.85
            s = rng.uniform(2, r * 0.25)
            d.ellipse([(x - s) * SS, (y - s) * SS, (x + s) * SS, (y + s) * SS], fill=(96, 66, 34, rng.randint(20, 60)))
        # หยดกระเด็นรอบ ๆ
        for _ in range(rng.randint(2, 5)):
            a = rng.uniform(0, math.tau)
            rr = r * rng.uniform(1.15, 1.6)
            x, y = cx + math.cos(a) * rr, cy + math.sin(a) * rr * 0.85
            s = rng.uniform(1.5, 3.5)
            d.ellipse([(x - s) * SS, (y - s) * SS, (x + s) * SS, (y + s) * SS], fill=(98, 68, 36, 140))
        img = Image.alpha_composite(img, layer.filter(ImageFilter.GaussianBlur(0.8 * SS)))
    return finish(img)


def tear_path(center, angle_deg, length, seed):
    """เส้นกลางรอยขาด (ซิกแซกเล็กน้อย) — มินิเกมเย็บตามเส้นนี้"""
    rng = random.Random(seed)
    a = math.radians(angle_deg)
    ux, uy = math.cos(a), math.sin(a)
    nx, ny = -uy, ux
    n = 9
    pts = []
    for i in range(n):
        t = i / (n - 1) - 0.5
        jit = 0 if i in (0, n - 1) else rng.uniform(-1, 1) * length * 0.05
        pts.append((center[0] + ux * t * length + nx * jit, center[1] + uy * t * length + ny * jit))
    return pts


def draw_tear(path, gap, seed):
    rng = random.Random(seed)
    img = canvas()
    d = ImageDraw.Draw(img)
    n = len(path)
    # ช่องขาด: กว้างตรงกลาง แคบที่ปลาย ขอบหยัก
    top, bot = [], []
    for i, (x, y) in enumerate(path):
        t = i / (n - 1)
        x0, y0 = path[max(i - 1, 0)]
        x1, y1 = path[min(i + 1, n - 1)]
        tx, ty = x1 - x0, y1 - y0
        L = math.hypot(tx, ty) or 1
        nx, ny = -ty / L, tx / L
        w = gap * (math.sin(math.pi * t) ** 0.8) * rng.uniform(0.7, 1.1) / 2
        top.append((x + nx * w, y + ny * w))
        bot.append((x - nx * w * rng.uniform(0.8, 1.2), y - ny * w * rng.uniform(0.8, 1.2)))
    hole = [(x * SS, y * SS) for x, y in top + bot[::-1]]

    # เงาใต้รอยขาด (ผ้าม้วนเข้า)
    shadow = canvas()
    ImageDraw.Draw(shadow).polygon([(x + 2 * SS, y + 3 * SS) for x, y in hole], fill=(0, 0, 0, 90))
    img = Image.alpha_composite(img, shadow.filter(ImageFilter.GaussianBlur(3 * SS)))
    d = ImageDraw.Draw(img)
    # ขอบผ้าที่ขาดสว่างขึ้นนิด (ใยผ้าโผล่)
    d.line(hole + [hole[0]], fill=(236, 228, 214, 150), width=3 * SS)
    # ด้านในรู (เห็นความมืดข้างในเสื้อ)
    d.polygon(hole, fill=(22, 18, 16, 245))
    # ขุยด้าย: เส้นสั้น ๆ ยื่นจากขอบเข้าไปในรู/ออกนอก
    for edge in (top, bot):
        for i in range(1, n - 1):
            for _ in range(rng.randint(1, 3)):
                x, y = edge[i]
                a = rng.uniform(0, math.tau)
                L = rng.uniform(2, 6)
                d.line([(x * SS, y * SS), ((x + math.cos(a) * L) * SS, (y + math.sin(a) * L) * SS)],
                       fill=(232, 224, 208, rng.randint(150, 230)), width=max(1, int(1.2 * SS)))
    return finish(img)


def draw_faded(seed=5):
    """ผ้าซีด: ฝ้าขาวโปร่งทั้งผืน (ไม่ต้องตามรูปเสื้อ เพราะพิกเซลนอกตัวเสื้อไม่ถูกใช้)"""
    rng = np.random.default_rng(seed)
    small = rng.uniform(0, 1, (H // 32, W // 32))
    noise = np.array(Image.fromarray((small * 255).astype(np.uint8)).resize((W, H), Image.BICUBIC)
                     .filter(ImageFilter.GaussianBlur(10)), float) / 255
    alpha = (44 + noise * 46).astype(np.uint8)
    arr = np.zeros((H, W, 4), np.uint8)
    arr[..., 0:3] = (246, 244, 238)
    arr[..., 3] = alpha
    return Image.fromarray(arr, "RGBA")


def luau_points(path):
    return "{ " + ", ".join(f"Vector2.new({x:.1f}, {y:.1f})" for x, y in path) + " }"


def main():
    os.makedirs(OUT, exist_ok=True)
    outputs = []
    for i, spots in enumerate(STAINS, 1):
        p = os.path.join(OUT, f"stain_{i}.png")
        draw_stain(spots, seed=100 + i).save(p)
        outputs.append(p)

    tears = {}
    for level, length in TEAR_LEN.items():
        for key, (center, angle) in TEAR_POS.items():
            seed = level * 31 + ord(key)
            path = tear_path(center, angle, length, seed)
            p = os.path.join(OUT, f"tear_{level}_{key}.png")
            draw_tear(path, TEAR_GAP[level], seed).save(p)
            outputs.append(p)
            tears[(level, key)] = path

    p = os.path.join(OUT, "faded.png")
    draw_faded().save(p)
    outputs.append(p)

    # ภาพตัวอย่าง: ด้านหน้าของทุกแบบบนพื้นผ้าสีเทา
    tiles = [Image.open(o).crop((0, 0, 512, 512)) for o in outputs]
    cols = 5
    rows = math.ceil(len(tiles) / cols)
    sheet = Image.new("RGBA", (cols * 256, rows * 256), (120, 124, 130, 255))
    for i, t in enumerate(tiles):
        bg = Image.new("RGBA", (512, 512), (176, 172, 164, 255))
        sheet.alpha_composite(Image.alpha_composite(bg, t).resize((256, 256)), ((i % cols) * 256, (i // cols) * 256))
    sheet.save(os.path.join(OUT, "preview.png"))

    # ข้อมูลเส้นรอยขาดให้เกม (ไฟล์นี้สร้างอัตโนมัติ ห้ามแก้มือ)
    lines = [
        "--!strict",
        "-- DefectShapes: สร้างอัตโนมัติโดย art/generate_defects.py — ห้ามแก้มือ (แก้ที่สคริปต์แล้วรันใหม่)",
        "-- Tears[level][pos] = เส้นกลางรอยขาด (พิกัด px ด้านหน้าของ texture 1024x512) ตรงกับรูป tear_<level>_<pos>.png",
        "-- มินิเกมเย็บผ้าวางจุดเย็บตามเส้นนี้ → เย็บตรงรอยขาดที่เห็นบนเสื้อจริง",
        "",
        "local DefectShapes = {",
        "\tTearPositions = { " + ", ".join(f'"{k}"' for k in TEAR_POS) + " },",
        f"\tStainCount = {len(STAINS)},",
        "\tTears = {",
    ]
    for level in TEAR_LEN:
        lines.append(f"\t\t[{level}] = {{")
        for key in TEAR_POS:
            lines.append(f"\t\t\t{key} = {luau_points(tears[(level, key)])},")
        lines.append("\t\t},")
    lines += ["\t},", "}", "", "return DefectShapes", ""]
    with open(LUAU, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines))
    for o in outputs:
        print("ok", os.path.relpath(o, ROOT))
    print("ok", os.path.relpath(LUAU, ROOT))


if __name__ == "__main__":
    main()
