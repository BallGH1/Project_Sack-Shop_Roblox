--!strict
-- SackArt: รูปกระสอบบนหน้าจอเปิดกระสอบ (สร้างโดย art/generate_sack_ui.py → art/sacks/ui/)
--   Whole  = กระสอบเต็มลูกก่อนกรีด
--   Top    = ชิ้นบนเหนือรอยกรีด (พับเปิดแล้วปลิวออก)
--   Bottom = ชิ้นล่าง มีขอบผ้าปริ + ด้ายลุ่ย
-- ทั้ง 3 รูปขนาด 800x667 วางทับกันตรงกัน
-- CutLeft / CutRight = ปลายรอยกรีดบนตัวกระสอบ (สัดส่วน 0..1 ของรูป) จาก art/sacks/ui/cut.json

export type Art = {
	Whole: number,
	Top: number,
	Bottom: number,
	CutLeft: Vector2,
	CutRight: Vector2,
	Strap: Color3, -- สีสายรัด (เศษสายรัดขาดกระเด็นตอนกรีด)
}

local SackArt = {}

SackArt.ImageSize = Vector2.new(800, 667)

SackArt.ById = {
	Basic = {
		Whole = 102390991331565,
		Top = 75572873739686,
		Bottom = 134250225883010,
		CutLeft = Vector2.new(0.044, 0.471),
		CutRight = Vector2.new(0.95, 0.378),
		Strap = Color3.fromRGB(28, 28, 30),
	},
	RawCotton = {
		Whole = 138579261269305,
		Top = 140493143263965,
		Bottom = 94109152104665,
		CutLeft = Vector2.new(0.043, 0.467),
		CutRight = Vector2.new(0.951, 0.382),
		Strap = Color3.fromRGB(47, 154, 76),
	},
	Import = {
		Whole = 77270665166714,
		Top = 89114020252855,
		Bottom = 82946971734122,
		CutLeft = Vector2.new(0.043, 0.467),
		CutRight = Vector2.new(0.949, 0.373),
		Strap = Color3.fromRGB(45, 99, 216),
	},
	Japan = {
		Whole = 119053580306857,
		Top = 93045295063980,
		Bottom = 107286224722950,
		CutLeft = Vector2.new(0.043, 0.465),
		CutRight = Vector2.new(0.949, 0.374),
		Strap = Color3.fromRGB(208, 48, 62),
	},
	VintageUSA = {
		Whole = 129966720173039,
		Top = 71292070984729,
		Bottom = 85519254897303,
		CutLeft = Vector2.new(0.044, 0.475),
		CutRight = Vector2.new(0.949, 0.37),
		Strap = Color3.fromRGB(227, 176, 42),
	},
} :: { [string]: Art }

function SackArt.Get(sackTypeId: string): Art
	return SackArt.ById[sackTypeId] or SackArt.ById.Basic
end

-- รูปทั้งหมด (ไว้ preload ตอนเริ่มเกม จะได้ไม่ขึ้นเป็นกล่องว่างตอนเปิดกระสอบ)
function SackArt.AllImages(): { string }
	local list = {}
	for _, art in SackArt.ById do
		for _, id in { art.Whole, art.Top, art.Bottom } do
			table.insert(list, "rbxassetid://" .. id)
		end
	end
	return list
end

return SackArt
