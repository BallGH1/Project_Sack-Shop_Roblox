-- ShirtCare: แก้ตำหนิเสื้อ (ซัก / ซ่อม) แล้วคำนวณสภาพ + ราคาใหม่ (server เท่านั้น เพราะแตะ TrueValue)
--
-- สภาพหลังแก้ตำหนิไม่เกินเพดานของตำหนิที่ยังเหลือ (ให้ตรงกับระดับใน ShirtRules.ConditionTiers)
--   ยังมีรอยขาด/ผ้ายืด → ไม่เกิน 49 · ยังมีคราบ → ไม่เกิน 69 · ยังสีซีด → ไม่เกิน 89

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local ShirtRules = require(ReplicatedStorage.Shared.Config.ShirtRules)

local ShirtCare = {}

local CAPS = {
	hole = 49,
	stretched = 49,
	stain = 69,
	faded = 89,
}

function ShirtCare.HasDefect(shirt, defectId: string): boolean
	return table.find(shirt.Defects, defectId) ~= nil
end

local function conditionCap(defects: { string }): number
	local cap = 100
	for _, defectId in defects do
		cap = math.min(cap, CAPS[defectId] or 100)
	end
	return cap
end

-- เปลี่ยนสภาพเสื้อ: ราคาจริงขยับตามตัวคูณสภาพ และช่วงราคาที่ผู้เล่นเห็นคำนวณใหม่
local function setCondition(shirt, newCondition: number)
	local oldMultiplier = ShirtRules.ConditionMultiplier(shirt.Condition)
	local newMultiplier = ShirtRules.ConditionMultiplier(newCondition)
	local priceMin, priceMax = ShirtRules.GetPriceRange(shirt.Rarity, newCondition)
	shirt.Condition = newCondition
	shirt.TrueValue = math.clamp(math.round(shirt.TrueValue / oldMultiplier * newMultiplier), priceMin, priceMax)
	shirt.PriceMin = priceMin
	shirt.PriceMax = priceMax
	-- สิ่งที่ลูกค้าเคยบอกไว้ยังใช้ได้ แค่ขยับตามสภาพใหม่
	if shirt.KnownMin and shirt.KnownMax then
		local scale = newMultiplier / oldMultiplier
		shirt.KnownMin = math.floor(shirt.KnownMin * scale)
		shirt.KnownMax = math.ceil(shirt.KnownMax * scale)
	end
	shirt.Heard = nil
	shirt.HeardPrice = nil
end

-- เอาตำหนิออก 1 ชนิด + สภาพดีขึ้น gain% คืน (สภาพเดิม, สภาพใหม่)
function ShirtCare.RemoveDefect(shirt, defectId: string, gain: number): (number, number)
	local before = shirt.Condition
	local index = table.find(shirt.Defects, defectId)
	if not index then
		return before, before
	end
	table.remove(shirt.Defects, index)
	-- ไม่ลดสภาพลง แม้เพดานของตำหนิที่เหลือจะต่ำกว่าสภาพเดิม
	local target = math.max(before, math.min(before + gain, conditionCap(shirt.Defects)))
	setCondition(shirt, target)
	return before, shirt.Condition
end

-- ซักผ้า: เอาคราบออก
function ShirtCare.Wash(shirt): (number, number)
	-- ซ่อมที่ร้านเย็บผ้า: เอารอยขาด/ผ้ายืดออก สภาพดีขึ้นตามคุณภาพการเย็บ (quality 0..1)
function ShirtCare.Sew(shirt, defectId: string, maxGain: number, quality: number): (number, number)
	local config = GameConfig.Tailor
	local factor = config.MinQuality + (1 - config.MinQuality) * math.clamp(quality, 0, 1)
	return ShirtCare.RemoveDefect(shirt, defectId, math.round(maxGain * factor))
end

return ShirtCare.RemoveDefect(shirt, "stain", GameConfig.Laundry.ConditionGain)
end

-- ซ่อมที่ร้านเย็บผ้า: เอารอยขาด/ผ้ายืดออก สภาพดีขึ้นตามคุณภาพการเย็บ (quality 0..1)
function ShirtCare.Sew(shirt, defectId: string, maxGain: number, quality: number): (number, number)
	local config = GameConfig.Tailor
	local factor = config.MinQuality + (1 - config.MinQuality) * math.clamp(quality, 0, 1)
	return ShirtCare.RemoveDefect(shirt, defectId, math.round(maxGain * factor))
end

return ShirtCare
