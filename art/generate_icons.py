"""
สร้างไอคอนปุ่ม UI (PNG 256x256 พื้นโปร่งใส) สไตล์การ์ตูนขอบดำหนา มีไฮไลต์

    python art/generate_icons.py

ผลลัพธ์: art/icons/png/<name>.png แล้วอัปโหลดผ่าน Asset Manager เอาเลข id ไปใส่ใน
src/shared/Config/UIIcons.luau
"""

import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(ROOT, "icons", "png")
SRC = os.path.join(ROOT, "icons", "svg")
CHROME_CANDIDATES = [
    r"C:\Program Files\Google\Chrome\Application\chrome.exe",
    r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    "google-chrome",
    "chromium",
]

OUTLINE = "#2a1d14"
SW = 7  # ความหนาขอบ


def doc(body, defs=""):
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 256 256">'
        f"<defs>{defs}"
        # เงาใต้ไอคอน
        '<filter id="drop" x="-20%" y="-20%" width="140%" height="140%">'
        '<feDropShadow dx="0" dy="6" stdDeviation="3" flood-color="#000" flood-opacity="0.35"/></filter>'
        "</defs>"
        f'<g filter="url(#drop)">{body}</g></svg>'
    )


def grad(gid, top, bottom):
    return (
        f'<linearGradient id="{gid}" x1="0" y1="0" x2="0" y2="1">'
        f'<stop offset="0" stop-color="{top}"/><stop offset="1" stop-color="{bottom}"/></linearGradient>'
    )


def shine(d):
    """แถบไฮไลต์ขาวโปร่ง"""
    return f'<path d="{d}" fill="#ffffff" opacity="0.35"/>'


TEE = "M78,62 L108,48 Q128,64 148,48 L178,62 L214,96 L194,124 L176,112 L176,206 Q128,214 80,206 L80,112 L62,124 L42,96 Z"


def tee(fill_id, transform="", collar="#000", print_color=None):
    s = f'<g transform="{transform}">'
    s += f'<path d="{TEE}" fill="url(#{fill_id})" stroke="{OUTLINE}" stroke-width="{SW}" stroke-linejoin="round"/>'
    s += f'<path d="M108,48 Q128,64 148,48" fill="none" stroke="{OUTLINE}" stroke-width="{SW - 2}" stroke-linecap="round"/>'
    s += shine("M88,70 L108,58 Q120,66 128,66 L128,80 Q110,80 96,90 Z")
    if print_color:
        s += f'<circle cx="128" cy="140" r="24" fill="{print_color}" stroke="{OUTLINE}" stroke-width="4"/>'
        s += '<path d="M118,132 L138,132 L128,152 Z" fill="#fff" opacity="0.9"/>'
    s += "</g>"
    return s


# ---------------------------------------------------------------------------
# ไอคอนปุ่มแถบซ้าย
# ---------------------------------------------------------------------------


def icon_inventory():
    """คลังเสื้อ: เสื้อยืดบนไม้แขวน"""
    defs = grad("t", "#fffaf0", "#f0d3a6")
    b = '<path d="M128,20 Q146,20 146,36 Q146,46 134,50 L128,58" fill="none" stroke="#6b6b6b" stroke-width="7" stroke-linecap="round"/>'
    b += f'<path d="M58,70 L128,46 L198,70" fill="none" stroke="{OUTLINE}" stroke-width="12" stroke-linecap="round" stroke-linejoin="round"/>'
    b += '<path d="M58,70 L128,46 L198,70" fill="none" stroke="#c98b4b" stroke-width="6" stroke-linecap="round" stroke-linejoin="round"/>'
    b += tee("t", "translate(0,14)", print_color="#3aa0ff")
    return doc(b, defs)


def icon_decor():
    """ตกแต่ง: ค้อนไขว้แปรงทาสี"""
    defs = grad("wood", "#d9945a", "#a8622e") + grad("metal", "#e8ecf2", "#9aa4b2") + grad("paint", "#5fd47a", "#2f9e4c")
    b = '<g transform="rotate(-40 128 128)">'
    b += f'<rect x="116" y="70" width="24" height="150" rx="10" fill="url(#wood)" stroke="{OUTLINE}" stroke-width="{SW}"/>'
    b += f'<path d="M70,44 H178 Q190,44 190,56 V80 Q190,92 178,92 H70 L54,80 V56 Z" fill="url(#metal)" stroke="{OUTLINE}" stroke-width="{SW}" stroke-linejoin="round"/>'
    b += shine("M76,52 H172 V62 H76 Z")
    b += "</g>"
    b += '<g transform="rotate(40 128 128)">'
    b += f'<rect x="118" y="112" width="20" height="110" rx="8" fill="url(#wood)" stroke="{OUTLINE}" stroke-width="{SW}"/>'
    b += f'<rect x="108" y="92" width="40" height="26" rx="4" fill="url(#metal)" stroke="{OUTLINE}" stroke-width="{SW}"/>'
    b += f'<path d="M104,92 Q104,40 128,30 Q152,40 152,92 Z" fill="url(#paint)" stroke="{OUTLINE}" stroke-width="{SW}" stroke-linejoin="round"/>'
    b += shine("M114,84 Q114,52 128,42 Q124,60 124,84 Z")
    b += "</g>"
    b += f'<circle cx="196" cy="186" r="14" fill="#5fd47a" stroke="{OUTLINE}" stroke-width="5"/>'
    return doc(b, defs)


def icon_album():
    """อัลบั้ม: สมุดเปิดมีการ์ดเสื้อ 4 ช่อง"""
    defs = grad("cover", "#4e8cff", "#2a5ad6") + grad("page", "#ffffff", "#e6ecf5")
    b = f'<path d="M24,60 Q76,44 128,62 Q180,44 232,60 V206 Q180,190 128,208 Q76,190 24,206 Z" fill="url(#cover)" stroke="{OUTLINE}" stroke-width="{SW}" stroke-linejoin="round"/>'
    b += f'<path d="M36,66 Q82,54 124,70 V196 Q82,182 36,192 Z" fill="url(#page)" stroke="{OUTLINE}" stroke-width="5"/>'
    b += f'<path d="M220,66 Q174,54 132,70 V196 Q174,182 220,192 Z" fill="url(#page)" stroke="{OUTLINE}" stroke-width="5"/>'
    cards = [(50, 82, "#ff6b6b"), (86, 88, "#ffc93c"), (148, 88, "#5fd47a"), (184, 82, "#b06bff")]
    for x, y, c in cards:
        b += f'<rect x="{x - 4}" y="{y}" width="30" height="40" rx="5" fill="{c}" stroke="{OUTLINE}" stroke-width="4"/>'
        b += f'<path d="M{x + 2},{y + 12} l6,-4 l3,3 l3,-3 l6,4 l-3,4 v14 h-12 v-14 z" fill="#fff" opacity="0.85"/>'
    for x, y in ((50, 136), (86, 142), (148, 142), (184, 136)):
        b += f'<rect x="{x - 4}" y="{y}" width="30" height="40" rx="5" fill="#cfd8e6" stroke="{OUTLINE}" stroke-width="4"/>'
        b += f'<text x="{x + 11}" y="{y + 28}" font-family="Arial Black" font-size="20" fill="#8a97ad" text-anchor="middle">?</text>'
    b += f'<path d="M128,62 V208" stroke="{OUTLINE}" stroke-width="5"/>'
    return doc(b, defs)


def icon_droprate():
    """อัตราสุ่ม: ลูกเต๋าสีแดง + ประกาย"""
    defs = grad("top", "#ff8a8a", "#ff5c5c") + grad("left", "#e23c3c", "#b82424") + grad("right", "#ff6060", "#d43030")
    top = "128,36 214,82 128,128 42,82"
    left = "42,82 128,128 128,224 42,178"
    right = "214,82 128,128 128,224 214,178"
    b = f'<polygon points="{left}" fill="url(#left)" stroke="{OUTLINE}" stroke-width="{SW}" stroke-linejoin="round"/>'
    b += f'<polygon points="{right}" fill="url(#right)" stroke="{OUTLINE}" stroke-width="{SW}" stroke-linejoin="round"/>'
    b += f'<polygon points="{top}" fill="url(#top)" stroke="{OUTLINE}" stroke-width="{SW}" stroke-linejoin="round"/>'
    # จุดเต๋า
    b += '<ellipse cx="128" cy="82" rx="13" ry="8" fill="#fff"/>'
    for cx, cy in ((70, 120), (100, 150), (72, 178)):
        b += f'<ellipse cx="{cx}" cy="{cy}" rx="8" ry="11" fill="#fff" transform="rotate(-28 {cx} {cy})"/>'
    for cx, cy in ((156, 118), (186, 140), (156, 170), (186, 190)):
        b += f'<ellipse cx="{cx}" cy="{cy}" rx="8" ry="11" fill="#fff" transform="rotate(28 {cx} {cy})"/>'
    b += shine("M64,84 L128,50 L150,62 L84,96 Z")
    b += '<path d="M214,28 l7,17 l17,7 l-17,7 l-7,17 l-7,-17 l-17,-7 l17,-7 z" fill="#ffe066" stroke="#2a1d14" stroke-width="4" stroke-linejoin="round"/>'
    return doc(b, defs)


# ---------------------------------------------------------------------------
# ไอคอนหมวดของตกแต่ง
# ---------------------------------------------------------------------------


def icon_cat_racks():
    """ราวแขวน: ราวเหล็กมีเสื้อ 3 ตัว"""
    defs = grad("chrome", "#f2f5f9", "#9aa4b2") + grad("a", "#ff8f6b", "#e0532f") + grad("b", "#6bb8ff", "#2f7fe0") + grad("c", "#7fe08f", "#35a84d")
    b = f'<rect x="34" y="40" width="12" height="176" rx="6" fill="url(#chrome)" stroke="{OUTLINE}" stroke-width="5"/>'
    b += f'<rect x="210" y="40" width="12" height="176" rx="6" fill="url(#chrome)" stroke="{OUTLINE}" stroke-width="5"/>'
    b += f'<rect x="30" y="40" width="196" height="14" rx="7" fill="url(#chrome)" stroke="{OUTLINE}" stroke-width="5"/>'
    b += f'<rect x="20" y="210" width="40" height="12" rx="6" fill="#55595f" stroke="{OUTLINE}" stroke-width="4"/>'
    b += f'<rect x="196" y="210" width="40" height="12" rx="6" fill="#55595f" stroke="{OUTLINE}" stroke-width="4"/>'
    for x, fid in ((-62, "a"), (0, "b"), (62, "c")):
        b += tee(fid, f"translate({x + 128 * 0.45:.0f},44) scale(0.55)")
    return doc(b, defs)


def icon_cat_cases():
    """ตู้โชว์: ตู้กระจกมีเสื้อข้างใน + ไฟ"""
    defs = grad("wood", "#b97a4a", "#7a4826") + grad("glass", "#dff3ff", "#9fd2f5") + grad("t", "#ffd25a", "#f0a01c")
    b = f'<rect x="56" y="196" width="144" height="34" rx="6" fill="url(#wood)" stroke="{OUTLINE}" stroke-width="{SW}"/>'
    b += f'<rect x="62" y="44" width="132" height="156" rx="4" fill="url(#glass)" stroke="{OUTLINE}" stroke-width="{SW}"/>'
    b += tee("t", "translate(57,58) scale(0.55)")
    b += f'<rect x="52" y="26" width="152" height="24" rx="6" fill="url(#wood)" stroke="{OUTLINE}" stroke-width="{SW}"/>'
    b += shine("M72,56 L100,56 L76,188 L72,188 Z")
    b += '<path d="M100,50 L80,96 M156,50 L176,96" stroke="#fff6c2" stroke-width="5" opacity="0.8" stroke-linecap="round"/>'
    b += f'<rect x="108" y="206" width="40" height="12" rx="3" fill="#e6b84a" stroke="{OUTLINE}" stroke-width="3"/>'
    return doc(b, defs)


def icon_cat_wall():
    """ติดผนัง: กรอบรูปทองมีเสื้อ"""
    defs = grad("gold", "#ffe08a", "#d19a2a") + grad("felt", "#5a3a3a", "#3a2424") + grad("t", "#b06bff", "#7a35d6")
    b = f'<rect x="34" y="34" width="188" height="188" rx="10" fill="url(#gold)" stroke="{OUTLINE}" stroke-width="{SW}"/>'
    b += f'<rect x="56" y="56" width="144" height="144" rx="4" fill="url(#felt)" stroke="{OUTLINE}" stroke-width="5"/>'
    b += tee("t", "translate(57,62) scale(0.55)")
    b += shine("M44,44 H212 V54 H54 V212 H44 Z")
    for cx, cy in ((34, 34), (222, 34), (34, 222), (222, 222)):
        b += f'<circle cx="{cx}" cy="{cy}" r="12" fill="url(#gold)" stroke="{OUTLINE}" stroke-width="5"/>'
    return doc(b, defs)


ICONS = {
    "hud_inventory": icon_inventory,
    "hud_decor": icon_decor,
    "hud_album": icon_album,
    "hud_droprate": icon_droprate,
    "cat_racks": icon_cat_racks,
    "cat_cases": icon_cat_cases,
    "cat_wall": icon_cat_wall,
}


def find_chrome():
    for c in CHROME_CANDIDATES:
        if os.path.isfile(c):
            return c
    sys.exit("ไม่พบ Chrome/Edge สำหรับ render PNG")


def screenshot(chrome, html_path, png_path, width, height):
    url = "file:///" + html_path.replace("\\", "/")
    subprocess.run(
        [chrome, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--default-background-color=00000000",
         f"--window-size={width},{height}", f"--screenshot={png_path}", url],
        capture_output=True,
        timeout=120,
    )
    if not os.path.isfile(png_path):
        sys.exit(f"render ไม่สำเร็จ: {png_path}")


def main():
    os.makedirs(OUT, exist_ok=True)
    os.makedirs(SRC, exist_ok=True)
    chrome = find_chrome()
    for name, fn in ICONS.items():
        with open(os.path.join(SRC, name + ".svg"), "w", encoding="utf-8") as f:
            f.write(fn())
        html = os.path.join(SRC, "_render.html")
        with open(html, "w", encoding="utf-8") as f:
            f.write(f"<html><body style='margin:0;background:transparent'><img src='{name}.svg' width='256' height='256'></body></html>")
        screenshot(chrome, html, os.path.join(OUT, name + ".png"), 256, 256)
        print("ok", name)
    os.remove(os.path.join(SRC, "_render.html"))

    # preview: ไอคอนบนกระเบื้องสีแบบในเกม
    colors = ["#f08a2c", "#35a84d", "#2f6fe0", "#d63a6a", "#6b5a4a", "#6b5a4a", "#6b5a4a"]
    labels = ["คลังเสื้อ", "ตกแต่ง", "อัลบั้ม", "อัตราสุ่ม", "ราวแขวน", "ตู้โชว์", "ติดผนัง"]
    tiles = "".join(
        f"<div class='tile' style='background:{c}'><img src='png/{n}.png'><div>{l}</div></div>"
        for n, c, l in zip(ICONS, colors, labels)
    )
    html = (
        "<html><head><meta charset='utf-8'><style>body{margin:0;background:#1d1815;padding:20px;display:flex;gap:16px;font-family:Segoe UI}"
        ".tile{width:120px;height:130px;border-radius:18px;border:4px solid #2a1d14;display:flex;flex-direction:column;align-items:center;"
        "box-shadow:inset 0 -8px 0 rgba(0,0,0,.2)}.tile img{width:92px;height:92px;margin-top:6px}"
        ".tile div{color:#fff;font-weight:800;font-size:17px;-webkit-text-stroke:1px #2a1d14}</style></head><body>" + tiles + "</body></html>"
    )
    preview_html = os.path.join(ROOT, "icons", "_preview.html")
    with open(preview_html, "w", encoding="utf-8") as f:
        f.write(html)
    screenshot(chrome, preview_html, os.path.join(ROOT, "icons", "preview.png"), 7 * 136 + 40, 170)
    os.remove(preview_html)
    print("ok preview")


if __name__ == "__main__":
    main()
