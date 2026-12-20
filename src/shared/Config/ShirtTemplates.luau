--!strict
-- ShirtTemplates: "แบบเสื้อ" ทั้งหมดในเกม
-- เสื้อที่สุ่มได้แต่ละตัว = templateId + ค่าเฉพาะตัว (rarity, condition, trueValue ฯลฯ) ที่สร้างบน server
--
-- Weight      = โอกาสถูกเลือกเมื่อสุ่มได้ rarity นั้น (ค่ามาก = เจอบ่อย)
-- Category    = ใช้กับ Collection Book (Phase 4)
-- ShirtAssetId = Classic Shirt template สำหรับสวมใส่ (Phase 3) ใส่ 0 ไว้ก่อน
-- GraphicId    = รูปลายหน้าอก (Image asset id) แสดงบนการ์ดและเสื้อบนราว 0 = ยังไม่มีรูป (ใช้อิโมจิแทน)
--                ไฟล์ลายอยู่ที่ art/shirts/png/<Id>.png อัปโหลดผ่าน Asset Manager แล้วเอาเลข id มาใส่

local Rarities = require(script.Parent.Rarities)
local GarmentShapes = require(script.Parent.GarmentShapes)

export type ShirtTemplate = {
	Id: string,
	DisplayName: string,
	Rarity: string,
	Category: string,
	Weight: number,
	ShirtAssetId: number,
	GraphicId: number,
	ShirtImageId: number,
	Shape: string,
	TextureId: number,
	Tint: Color3?, -- ย้อมสีทับรูป (nil = สีเดิมของรูป)
}

local List: { ShirtTemplate } = {
	-- Common
	{ Id = "plain_white", DisplayName = "Plain White Tee", Rarity = "Common", Category = "Basic", Weight = 3, ShirtAssetId = 0, GraphicId = 79890285812729, ShirtImageId = 135415605786517, Shape = "Tee", TextureId = 117202123787286 },
	{ Id = "plain_black", DisplayName = "Plain Black Tee", Rarity = "Common", Category = "Basic", Weight = 3, ShirtAssetId = 0, GraphicId = 79890285812729, ShirtImageId = 116967427366995, Shape = "Tee", TextureId = 106222622934592 },
	{ Id = "striped_polo", DisplayName = "Striped Polo", Rarity = "Common", Category = "Basic", Weight = 2, ShirtAssetId = 0, GraphicId = 79890285812729, ShirtImageId = 136163816949915, Shape = "Tee", TextureId = 94089738883929 },
	{ Id = "souvenir_tee", DisplayName = "Sack City Souvenir Tee", Rarity = "Common", Category = "Travel", Weight = 2, ShirtAssetId = 0, GraphicId = 79890285812729, ShirtImageId = 117339156855811, Shape = "Tee", TextureId = 79438346534192 },

	-- Uncommon
	{ Id = "faded_band", DisplayName = "Rusty Sacks Band Tee", Rarity = "Uncommon", Category = "Band", Weight = 2, ShirtAssetId = 0, GraphicId = 132207732660269, ShirtImageId = 105706604368949, Shape = "Tee", TextureId = 121218979771216 },
	{ Id = "college_hoodie", DisplayName = "College Hoodie", Rarity = "Uncommon", Category = "College", Weight = 2, ShirtAssetId = 0, GraphicId = 132207732660269, ShirtImageId = 123038932006972, Shape = "Hoodie", TextureId = 127277955275139 },
	{ Id = "cable_knit", DisplayName = "Cable Knit Sweater", Rarity = "Uncommon", Category = "Knit", Weight = 1, ShirtAssetId = 0, GraphicId = 0, ShirtImageId = 0, Shape = "LongSleeve", TextureId = 126484800051984 },
	{ Id = "retro_jersey", DisplayName = "Thrift City Rollers Jersey", Rarity = "Uncommon", Category = "Sport", Weight = 1, ShirtAssetId = 0, GraphicId = 74240904014529, ShirtImageId = 127467107228451, Shape = "Tee", TextureId = 132707760537557 },

	-- Rare
	{ Id = "vintage_band_a", DisplayName = "Boneyard Skull Tee", Rarity = "Rare", Category = "Band", Weight = 2, ShirtAssetId = 0, GraphicId = 124466118480845, ShirtImageId = 91179578013487, Shape = "Tee", TextureId = 82963007677492 },
	{ Id = "racing_jacket_90s", DisplayName = "Sack Racing Team '96", Rarity = "Rare", Category = "Sport", Weight = 1, ShirtAssetId = 0, GraphicId = 129251391160490, ShirtImageId = 120105981665252, Shape = "Jacket", TextureId = 85687586368829 },
	{ Id = "nordic_sweater", DisplayName = "Nordic Wool Sweater", Rarity = "Rare", Category = "Knit", Weight = 1, ShirtAssetId = 0, GraphicId = 0, ShirtImageId = 0, Shape = "LongSleeve", TextureId = 108604473179796 },
	{ Id = "single_stitch", DisplayName = "Single-Stitch Tee", Rarity = "Rare", Category = "Basic", Weight = 2, ShirtAssetId = 0, GraphicId = 124466118480845, ShirtImageId = 112734042428301, Shape = "Tee", TextureId = 75601983181600 },

	-- Epic
	{ Id = "tour_tee_1985", DisplayName = "Neon Wolves Tour 1985", Rarity = "Epic", Category = "Band", Weight = 2, ShirtAssetId = 0, GraphicId = 133238254970009, ShirtImageId = 100155899277859, Shape = "Tee", TextureId = 71179933296373 },
	{ Id = "varsity_jacket", DisplayName = "Varsity Jacket", Rarity = "Epic", Category = "College", Weight = 1, ShirtAssetId = 0, GraphicId = 133238254970009, ShirtImageId = 94018314429521, Shape = "VarsityJacket", TextureId = 129900641445805 },
	{ Id = "anime_promo", DisplayName = "Starblade Promo Tee", Rarity = "Epic", Category = "Cartoon", Weight = 1, ShirtAssetId = 0, GraphicId = 111560115152042, ShirtImageId = 125493945508202, Shape = "Tee", TextureId = 101616195773316 },

	-- Legendary
	{ Id = "bootleg_rap", DisplayName = "Big Sack Bootleg Tee", Rarity = "Legendary", Category = "Band", Weight = 1, ShirtAssetId = 0, GraphicId = 118882815446788, ShirtImageId = 132102053475026, Shape = "Tee", TextureId = 137642954430397 },
	{ Id = "rock_legend_tour", DisplayName = "Angel of Rust Farewell Tee", Rarity = "Legendary", Category = "Band", Weight = 1, ShirtAssetId = 0, GraphicId = 117068605682428, ShirtImageId = 126234433759101, Shape = "Tee", TextureId = 75013116086836 },

	-- Mythic
	{ Id = "prototype_sample", DisplayName = "Prototype Sample Tee", Rarity = "Mythic", Category = "Grail", Weight = 1, ShirtAssetId = 0, GraphicId = 75039109254517, ShirtImageId = 130209766881244, Shape = "LongSleeve", TextureId = 100785257892666 },
	{ Id = "first_print_band", DisplayName = "Thunder Tongue First Press", Rarity = "Mythic", Category = "Grail", Weight = 1, ShirtAssetId = 0, GraphicId = 75039109254517, ShirtImageId = 89096333609345, Shape = "Tee", TextureId = 95822074475470 },
}

-- แบบที่ย้อมสีจากรูปเดิม (Base = ใช้ทรงและรูปของแบบไหน) เพิ่มแบบใหม่ได้โดยไม่ต้องอัปโหลดรูป
--   สีย้อมเป็นการคูณ: รูปสีอ่อนออกมาตรงสี รูปสีเข้มจะเข้มลงอีก
--   มีรูปจริงเมื่อไหร่ ย้ายขึ้นไปตารางบนแล้วใส่ TextureId แทนได้เลย (Id ห้ามเปลี่ยน อยู่ในเซฟผู้เล่น)
type Variant = { Id: string, DisplayName: string, Rarity: string, Category: string, Weight: number, Base: string, Tint: Color3 }
local Variants: { Variant } = {
	-- Common
	{ Id = "plain_sky", DisplayName = "Sky Blue Tee", Rarity = "Common", Category = "Basic", Weight = 2, Base = "plain_white", Tint = Color3.fromRGB(130, 190, 240) },
	{ Id = "plain_mint", DisplayName = "Mint Tee", Rarity = "Common", Category = "Basic", Weight = 2, Base = "plain_white", Tint = Color3.fromRGB(150, 225, 180) },
	{ Id = "plain_sunny", DisplayName = "Sunny Yellow Tee", Rarity = "Common", Category = "Basic", Weight = 2, Base = "plain_white", Tint = Color3.fromRGB(250, 215, 95) },
	{ Id = "plain_coral", DisplayName = "Coral Tee", Rarity = "Common", Category = "Basic", Weight = 2, Base = "plain_white", Tint = Color3.fromRGB(250, 135, 120) },
	{ Id = "sunset_polo", DisplayName = "Sunset Striped Polo", Rarity = "Common", Category = "Basic", Weight = 2, Base = "striped_polo", Tint = Color3.fromRGB(255, 170, 120) },
	{ Id = "night_market_tee", DisplayName = "Night Market Souvenir Tee", Rarity = "Common", Category = "Travel", Weight = 2, Base = "souvenir_tee", Tint = Color3.fromRGB(255, 205, 150) },
	-- Uncommon
	{ Id = "maroon_hoodie", DisplayName = "Maroon College Hoodie", Rarity = "Uncommon", Category = "College", Weight = 2, Base = "college_hoodie", Tint = Color3.fromRGB(225, 90, 105) },
	{ Id = "forest_hoodie", DisplayName = "Forest College Hoodie", Rarity = "Uncommon", Category = "College", Weight = 1, Base = "college_hoodie", Tint = Color3.fromRGB(115, 200, 130) },
	{ Id = "olive_knit", DisplayName = "Olive Cable Knit", Rarity = "Uncommon", Category = "Knit", Weight = 1, Base = "cable_knit", Tint = Color3.fromRGB(140, 255, 170) },
	{ Id = "away_jersey", DisplayName = "Rollers Away Jersey", Rarity = "Uncommon", Category = "Sport", Weight = 2, Base = "retro_jersey", Tint = Color3.fromRGB(140, 195, 255) },
	{ Id = "ferry_souvenir", DisplayName = "Old Ferry Souvenir Tee", Rarity = "Uncommon", Category = "Travel", Weight = 2, Base = "souvenir_tee", Tint = Color3.fromRGB(150, 255, 225) },
	-- Rare
	{ Id = "royal_hoodie", DisplayName = "Royal Crest Hoodie", Rarity = "Rare", Category = "College", Weight = 1, Base = "college_hoodie", Tint = Color3.fromRGB(95, 130, 255) },
	{ Id = "blood_moon_skull", DisplayName = "Boneyard Blood Moon Tee", Rarity = "Rare", Category = "Band", Weight = 2, Base = "vintage_band_a", Tint = Color3.fromRGB(255, 110, 100) },
	{ Id = "winter_night_knit", DisplayName = "Winter Night Sweater", Rarity = "Rare", Category = "Knit", Weight = 1, Base = "nordic_sweater", Tint = Color3.fromRGB(150, 190, 255) },
	{ Id = "champion_jersey", DisplayName = "Rollers Champion Jersey", Rarity = "Rare", Category = "Sport", Weight = 1, Base = "retro_jersey", Tint = Color3.fromRGB(255, 215, 90) },
	{ Id = "starblade_rerun", DisplayName = "Starblade Rerun Tee", Rarity = "Rare", Category = "Cartoon", Weight = 2, Base = "anime_promo", Tint = Color3.fromRGB(120, 235, 255) },
	-- Epic
	{ Id = "starblade_movie", DisplayName = "Starblade Movie Premiere Tee", Rarity = "Epic", Category = "Cartoon", Weight = 1, Base = "anime_promo", Tint = Color3.fromRGB(255, 150, 190) },
	{ Id = "homecoming_varsity", DisplayName = "Homecoming Varsity Jacket", Rarity = "Epic", Category = "College", Weight = 1, Base = "varsity_jacket", Tint = Color3.fromRGB(255, 195, 90) },
	{ Id = "neon_wolves_dawn", DisplayName = "Neon Wolves Dawn Tour", Rarity = "Epic", Category = "Band", Weight = 1, Base = "tour_tee_1985", Tint = Color3.fromRGB(255, 180, 120) },
	-- Legendary
	{ Id = "gold_racing", DisplayName = "Sack Racing Champion Jacket", Rarity = "Legendary", Category = "Sport", Weight = 1, Base = "racing_jacket_90s", Tint = Color3.fromRGB(255, 200, 70) },
	-- Mythic
	{ Id = "prototype_pink", DisplayName = "Prototype Sample No. 2", Rarity = "Mythic", Category = "Grail", Weight = 1, Base = "prototype_sample", Tint = Color3.fromRGB(255, 165, 200) },
}
for _, variant in Variants do
	local base: ShirtTemplate? = nil
	for _, template in List do
		if template.Id == variant.Base then
			base = template
			break
		end
	end
	assert(base, "ShirtTemplates: unknown Base on " .. variant.Id)
	table.insert(List, {
		Id = variant.Id,
		DisplayName = variant.DisplayName,
		Rarity = variant.Rarity,
		Category = variant.Category,
		Weight = variant.Weight,
		ShirtAssetId = 0,
		GraphicId = base.GraphicId,
		ShirtImageId = base.ShirtImageId,
		Shape = base.Shape,
		TextureId = base.TextureId,
		Tint = variant.Tint,
	})
end

local ById: { [string]: ShirtTemplate } = {}
local ByRarity: { [string]: { ShirtTemplate } } = {}

local ByCategory: { [string]: { ShirtTemplate } } = {}

for _, rarity in Rarities.List do
	ByRarity[rarity.Name] = {}
end

for _, template in List do
	assert(ById[template.Id] == nil, "ShirtTemplates: duplicate Id " .. template.Id)
	assert(Rarities.ByName[template.Rarity], "ShirtTemplates: unknown rarity on " .. template.Id)
	assert(template.Weight > 0, "ShirtTemplates: Weight must be > 0 on " .. template.Id)
	assert(GarmentShapes[template.Shape], "ShirtTemplates: unknown Shape on " .. template.Id)
	ById[template.Id] = template
	table.insert(ByRarity[template.Rarity], template)
	ByCategory[template.Category] = ByCategory[template.Category] or {}
	table.insert(ByCategory[template.Category], template)
end

-- ทุก rarity ต้องมีเสื้ออย่างน้อย 1 แบบ ไม่งั้นสุ่มได้ rarity นั้นแล้วจะไม่มีเสื้อให้
for rarityName, templates in ByRarity do
	assert(#templates > 0, "ShirtTemplates: rarity " .. rarityName .. " has no templates")
end

local ShirtTemplates = {
	List = List,
	ById = ById,
	ByRarity = ByRarity,
	ByCategory = ByCategory,
}

function ShirtTemplates.Get(id: string): ShirtTemplate?
	return ById[id]
end

return ShirtTemplates
