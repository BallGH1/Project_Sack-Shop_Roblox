--!strict
-- DefectOverlays: ชั้นทับ (สติกเกอร์ใส) ของตำหนิเสื้อ — ใช้ร่วมกันทุกลายทุกทรง
--
--   เสื้อบนราว = โมเดลเสื้อ + ลายเดิม แล้วแปะรูปตำหนิพื้นใสเป็น Texture บนด้านลาย (ฉายลงผิวโค้งของโมเดล)
--   ซักผ้า = เอาชั้นคราบออก / เย็บผ้า = เอาชั้นรอยขาดออก (ไม่ต้องมี texture แยกตามสภาพ)
--
-- รูปอยู่ที่ art/shirts/defects/ (สร้างด้วย art/generate_defects.py)
-- อัปโหลดแล้วใส่เลข asset / 0 = ยังไม่อัปโหลด → ใช้วิธีเดิม (แผ่นคราบ/รอยขาดแบน ๆ)
-- เส้นรอยขาดอยู่ใน DefectShapes (มินิเกมเย็บผ้าเย็บตามเส้นเดียวกับรูป)

local ShirtRules = require(script.Parent.ShirtRules)
local DefectShapes = require(script.Parent.DefectShapes)

local DefectOverlays = {
	-- stain_1.png .. stain_4.png
	Stains = { 97822690530953, 82848244587052, 89872167830425, 100205598520800 },
	-- tear_<ขนาด>_<ตำแหน่ง>.png  ขนาด 1 = เล็ก, 2 = กลาง, 3 = ใหญ่
	Tears = {
		[1] = { a = 113752311363893, b = 92873841296497, c = 139734326871163 },
		[2] = { a = 86401977063912, b = 137079338704686, c = 101548868127672 },
		[3] = { a = 74744915278651, b = 123680759576155, c = 77154947189180 },
	} :: { [number]: { [string]: number } },
	-- faded.png (ฝ้าขาวบาง ๆ ทั้งตัว) — ยังไม่อัปโหลด: สีซีดปิดอยู่ (ShirtRules.Defects.faded.Enabled = false)
	Faded = 0,
	-- ผ้ายืด: ยืดโมเดลให้กว้างขึ้น/สั้นลงเล็กน้อย (ไม่ต้องใช้รูป)
	StretchScale = Vector3.new(1.06, 0.95, 1),
	-- 1 px ของรูป = กี่ stud บนเสื้อ (เท่ากับตอนปั้นโมเดล art/blender/build_garment.py)
	StudsPerPixel = 0.0066,
}

local function hash(text: string, salt: number): number
	local h = salt
	for i = 1, #text do
		h = (h * 31 + string.byte(text, i)) % 2147483647
	end
	return h
end

function DefectOverlays.StainIndex(shirtId: string): number
	return hash(shirtId, 101) % DefectShapes.StainCount + 1
end

export type Tear = { Level: number, Pos: string, TextureId: number, Points: { Vector2 } }

-- รอยขาดของเสื้อตัวนี้: ตำแหน่งสุ่มจาก id (คงที่), ขนาดตามความเสียหาย
function DefectOverlays.Tear(shirt): Tear
	local level = ShirtRules.DamageLevel(shirt.Condition)
	local positions = DefectShapes.TearPositions
	local pos = positions[hash(shirt.Id, 7) % #positions + 1]
	return {
		Level = level,
		Pos = pos,
		TextureId = DefectOverlays.Tears[level][pos] or 0,
		Points = DefectShapes.Tears[level][pos],
	}
end

-- ชั้นทับที่เสื้อตัวนี้ต้องมี (เฉพาะที่อัปโหลดรูปแล้ว)
-- คืน { [defectId] = textureId }
function DefectOverlays.Layers(shirt): { [string]: number }
	local layers = {}
	local defects = shirt.Defects or {}
	if table.find(defects, "faded") and DefectOverlays.Faded > 0 then
		layers.faded = DefectOverlays.Faded
	end
	if table.find(defects, "stain") then
		local id = DefectOverlays.Stains[DefectOverlays.StainIndex(shirt.Id)] or 0
		if id > 0 then
			layers.stain = id
		end
	end
	if table.find(defects, "hole") then
		local tear = DefectOverlays.Tear(shirt)
		if tear.TextureId > 0 then
			layers.hole = tear.TextureId
		end
	end
	return layers
end

return DefectOverlays
