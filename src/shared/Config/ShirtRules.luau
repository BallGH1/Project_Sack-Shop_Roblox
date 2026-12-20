--!strict
-- ShirtRules: กติกาของเสื้อที่ไม่ใช่ความลับ (client ใช้แสดงผลได้)
--   * Condition → ตัวคูณราคา, ระดับสภาพ, ตำหนิ
--   * ช่วงราคาที่ผู้เล่นมองเห็น
-- ส่วน trueValue ของเสื้อแต่ละตัวสุ่มและเก็บบน server เท่านั้น (ShirtGenerator)

local Rarities = require(script.Parent.Rarities)
local GameConfig = require(script.Parent.GameConfig)

export type ConditionTier = {
	Min: number, -- condition ต่ำสุดของระดับนี้
	Label: string,
	Color: Color3,
}

local ShirtRules = {}

ShirtRules.FineCondition = 90 -- สภาพตั้งแต่นี้ขึ้นไปได้ช่อง "สภาพดี" ในอัลบั้ม

-- เสื้อป้ายทอง: เสื้อทุกตัวจากกระสอบทุกแบบมีโอกาสเท่ากัน มูลค่าคูณตามนี้ (พนักงานและออเดอร์ส่งของจะไม่แตะ)
ShirtRules.GoldOdds = 500 -- 1 ใน กี่ตัว
ShirtRules.GoldValue = 8
ShirtRules.GoldColor = Color3.fromRGB(255, 205, 72)

-- ชนิดตำหนิ (ข้อ 6 ของ GDD: ตำหนิแต่ละชนิดซ่อมด้วยเครื่องคนละแบบ)
-- Enabled = false → ไม่สุ่มให้เสื้อใหม่ (เก็บโค้ด/รูปไว้ เปิดกลับได้ทีหลัง)
ShirtRules.Defects = {
	stain = { Name = "คราบ", Enabled = true },
	hole = { Name = "รอยขาด", Enabled = true },
	faded = { Name = "สีซีด", Enabled = false }, -- ปิดไว้ก่อน: ยังไม่มีทางแก้ในเกม (เช่น เครื่องย้อมผ้า)
	stretched = { Name = "ผ้ายืด", Enabled = true },
}

-- ตำแหน่ง/ขนาดคราบบนตัวเสื้อ (สุ่มจาก id เสื้อ ให้ออกมาเหมือนเดิมทุกครั้ง ทั้งบนราวและในการ์ด)
-- คืนรายการ { X, Y = -0.5..0.5 ของความกว้าง/สูงตัวเสื้อ, Size = สัดส่วนความกว้างตัวเสื้อ, Color }
function ShirtRules.StainSpots(shirtId: string): { { X: number, Y: number, Size: number, Color: Color3 } }
	local seed = 0
	for i = 1, #shirtId do
		seed = (seed * 31 + string.byte(shirtId, i)) % 2147483647
	end
	local rng = Random.new(seed)
	local spots = {}
	for _ = 1, rng:NextInteger(2, 3) do
		table.insert(spots, {
			X = rng:NextNumber(-0.28, 0.28),
			Y = rng:NextNumber(-0.3, 0.2),
			Size = rng:NextNumber(0.14, 0.26),
			Color = Color3.fromRGB(120, 86, 52):Lerp(Color3.fromRGB(90, 96, 70), rng:NextNumber()),
		})
	end
	return spots
end

-- ตำหนิที่ซ่อมได้ที่ร้านเย็บผ้า
ShirtRules.SewDefects = { "hole", "stretched" }
ShirtRules.DamageLevelNames = { "เล็ก", "กลาง", "ใหญ่" }

-- ขนาดความเสียหาย 1 = เล็ก, 2 = กลาง, 3 = ใหญ่ (ดูจากสภาพเสื้อ ยิ่งเยินยิ่งขาดใหญ่)
function ShirtRules.DamageLevel(condition: number): number
	if condition <= 20 then
		return 3
	elseif condition <= 35 then
		return 2
	end
	return 1
end

export type RepairQuote = { Level: number, LevelName: string, Price: number, MaxGain: number, Stitches: number }

-- ราคา/สภาพที่เพิ่ม/จำนวนเข็ม ของการซ่อมตำหนิ 1 อย่าง (client ใช้แสดงผล server ใช้คิดเงินจริง)
function ShirtRules.RepairQuote(rarityName: string, condition: number): RepairQuote
	local config = GameConfig.Tailor
	local level = ShirtRules.DamageLevel(condition)
	local base = config.BasePrice[rarityName] or config.BasePrice.Common
	return {
		Level = level,
		LevelName = ShirtRules.DamageLevelNames[level],
		Price = math.max(1, math.round(base * config.LevelPriceMultiplier[level])),
		MaxGain = config.LevelGain[level],
		Stitches = config.LevelStitches[level],
	}
end

-- ตำแหน่งรอยขาดบนตัวเสื้อ (สุ่มจาก id เสื้อ ให้ตรงกันทั้งบนราวและในการ์ด)
-- X, Y = -0.5..0.5 ของความกว้าง/สูงตัวเสื้อ, Angle = องศาของรอยขาด
function ShirtRules.HoleSpot(shirtId: string): { X: number, Y: number, Angle: number }
	local seed = 7
	for i = 1, #shirtId do
		seed = (seed * 37 + string.byte(shirtId, i)) % 2147483647
	end
	local rng = Random.new(seed)
	return { X = rng:NextNumber(-0.22, 0.22), Y = rng:NextNumber(-0.25, 0.1), Angle = rng:NextNumber(-40, 40) }
end

-- ระดับสภาพตามข้อ 3.2 (เรียงจากดีสุด)
ShirtRules.ConditionTiers = {
	{ Min = 90, Label = "สภาพดีมาก", Color = Color3.fromRGB(110, 230, 120) },
	{ Min = 70, Label = "สีซีดเล็กน้อย", Color = Color3.fromRGB(190, 230, 100) },
	{ Min = 50, Label = "มีคราบ", Color = Color3.fromRGB(240, 210, 80) },
	{ Min = 30, Label = "ขาด + คราบ", Color = Color3.fromRGB(245, 150, 70) },
	{ Min = 1, Label = "ยับเยิน", Color = Color3.fromRGB(240, 90, 90) },
} :: { ConditionTier }

function ShirtRules.GetTier(condition: number): ConditionTier
	for _, tier in ShirtRules.ConditionTiers do
		if condition >= tier.Min then
			return tier
		end
	end
	return ShirtRules.ConditionTiers[#ShirtRules.ConditionTiers]
end

-- ตัวคูณราคาจากสภาพ: 100% = x1.0, 50% ≈ x0.55, 10% ≈ x0.32
function ShirtRules.ConditionMultiplier(condition: number): number
	local c = math.clamp(condition, 1, 100) / 100
	return 0.3 + 0.7 * c ^ 1.5
end

-- ช่วงราคาที่ผู้เล่นเห็น (ยังไม่ส่งเกรด) = ช่วงของ rarity × ตัวคูณสภาพ
-- trueValue จริงจะอยู่ในช่วงนี้เสมอ
function ShirtRules.GetPriceRange(rarityName: string, condition: number, gold: boolean?): (number, number)
	local rarity = Rarities.Get(rarityName)
	local multiplier = ShirtRules.ConditionMultiplier(condition) * (if gold then ShirtRules.GoldValue else 1)
	return math.floor(rarity.MinPrice * multiplier), math.ceil(rarity.MaxPrice * multiplier)
end

-- ช่วงมูลค่าที่เจ้าของรู้ตอนนี้ (แคบลงเรื่อย ๆ จากคำบ่นของลูกค้า)
function ShirtRules.KnownRange(shirt: any): (number, number)
	local low = math.clamp(shirt.KnownMin or shirt.PriceMin, shirt.PriceMin, shirt.PriceMax)
	local high = math.clamp(shirt.KnownMax or shirt.PriceMax, low, shirt.PriceMax)
	return low, high
end

-- มูลค่าที่เดาได้ตอนนี้ (กลางช่วงที่รู้)
function ShirtRules.Estimate(shirt: any): number
	if shirt.IsGraded and shirt.TrueValue then
		return shirt.TrueValue
	end
	local low, high = ShirtRules.KnownRange(shirt)
	return (low + high) / 2
end

-- ราคาสำเร็จรูป = มูลค่าที่เดา x ratio ปัดเป็นเลขสวย ๆ (ปุ่มถูก กลาง แพง และคนจัดของใช้อันเดียวกัน)
function ShirtRules.QuickPrice(shirt: any, ratio: number): number
	local price = ShirtRules.Estimate(shirt) * ratio
	local step = if price < 100 then 1 elseif price < 1000 then 5 elseif price < 10000 then 50 else 100
	return math.max(1, math.round(price / step) * step)
end

-- ระดับคำบ่น { ratio ต่ำสุด, ratio สูงสุด } ตรงกับ reactionText ใน NPCService
local REACTION_BANDS = { { 0, 0.8 }, { 0.8, 1.0 }, { 1.0, 1.2 }, { 1.2, 1.5 }, { 1.5, math.huge } }
local LOWEST_TRUST = 0.8 -- ลูกค้าประเมินเสื้อที่ยังไม่ส่งเกรดต่ำกว่าจริงได้ถึงเท่านี้

-- ลูกค้าบ่นที่ราคา price → มูลค่าจริงต้องอยู่ช่วงไหน (ใช้แค่ระดับคำบ่นที่ผู้เล่นก็ได้ยิน ไม่ได้บอกค่าจริง)
function ShirtRules.NarrowByReaction(shirt: any, price: number, ratio: number): (number, number)
	local low, high = ShirtRules.KnownRange(shirt)
	for _, band in REACTION_BANDS do
		if ratio <= band[2] then
			-- มูลค่าที่ลูกค้าคิด = price / ratio และมูลค่าจริง = ค่านั้น / (0.8..1)
			if band[2] < math.huge then
				low = math.max(low, math.floor(price / band[2]))
			end
			if band[1] > 0 then
				high = math.min(high, math.ceil(price / band[1] / LOWEST_TRUST))
			end
			break
		end
	end
	if low > high then
		low = high
	end
	return low, high
end

return ShirtRules
