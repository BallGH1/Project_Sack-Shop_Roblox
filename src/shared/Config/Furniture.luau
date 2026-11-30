--!strict
-- Furniture: ของตกแต่งร้านที่ผู้เล่นซื้อแล้ววางเองได้อิสระ (ทุกชิ้นใช้แขวน/โชว์เสื้อขายได้)
--
-- Surface    : "Floor" วางได้เฉพาะพื้นในร้าน / "Wall" วางได้เฉพาะผนังด้านในร้าน
-- Size       : ขนาดกล่องครอบ (studs) ใช้ตรวจการวางทับ และตรวจว่าอยู่ในร้าน
-- Slots      : จำนวนช่องโชว์เสื้อขาย
-- PriceBonus : ลูกค้ามองเสื้อในชิ้นนี้ว่ามีค่ามากขึ้นกี่ % (ยอมจ่ายแพงขึ้น)
-- Category   : หมวดในแผงตกแต่ง (ดู Categories ด้านล่าง)
-- Role       : (ไม่บังคับ) "Counter" = เคาน์เตอร์คิดเงิน ลูกค้า NPC มาต่อคิวจ่ายเงินที่นี่ (มีได้ร้านละ 1 อัน)
--                         "Washer"  = เครื่องซักผ้า ซักเสื้อที่มีคราบได้ Capacity ตัว ใช้เวลา Duration วินาที
--                         "SackZone" = กรอบเทปเหลืองวางกระสอบรอเปิด (มีได้ร้านละ 1 อัน)
-- Unique     : (ไม่บังคับ) มีได้ร้านละ 1 อัน
-- Fixed      : (ไม่บังคับ) ย้ายได้แต่เก็บ/ขายคืนไม่ได้
-- Hidden     : (ไม่บังคับ) ไม่ขายในแผงตกแต่ง (ได้จากของเริ่มต้นเท่านั้น)
--
-- หน้าตา: ถ้ามีโมเดลใน ReplicatedStorage.FurnitureModels.<Id> จะใช้โมเดลนั้น (แต่งใน Studio ได้)
--         ไม่มีก็สร้างจากโค้ด (Shared/Building/FurnitureBuilder)
--
-- Starter (ท้ายไฟล์) = ของที่ผู้เล่นใหม่ได้ฟรีตอนเริ่มเกม วางไว้ให้แล้ว ย้าย/เก็บได้เหมือนของชิ้นอื่น

export type FurnitureDef = {
	Id: string,
	DisplayName: string,
	Description: string,
	Icon: string,
	Price: number,
	Surface: "Floor" | "Wall",
	Size: Vector3,
	Slots: number,
	PriceBonus: number,
	Category: string,
	Role: string?,
	Unique: boolean?,
	Fixed: boolean?,
	Hidden: boolean?,
	Capacity: number?,
	Duration: number?,
}

export type Category = {
	Id: string,
	DisplayName: string,
	IconKey: string, -- คีย์ใน Config/UIIcons
	Color: Color3,
}

-- หมวดในแผงตกแต่ง (เรียงตามลำดับที่แสดง)
local Categories: { Category } = {
	-- หมวดก่อสร้าง (ที่ดิน/ผนัง/ประตู/หน้าต่าง) ของอยู่ใน Config/BuildConfig ไม่ใช่ในไฟล์นี้
	{ Id = "Build", DisplayName = "ก่อสร้าง", IconKey = "CatBuild", Color = Color3.fromRGB(205, 120, 60) },
	{ Id = "Racks", DisplayName = "ราวแขวน", IconKey = "CatRacks", Color = Color3.fromRGB(58, 150, 220) },
	{ Id = "Cases", DisplayName = "ตู้โชว์", IconKey = "CatCases", Color = Color3.fromRGB(64, 176, 110) },
	{ Id = "Wall", DisplayName = "ติดผนัง", IconKey = "CatWall", Color = Color3.fromRGB(226, 150, 50) },
	{ Id = "Counter", DisplayName = "เคาน์เตอร์", IconKey = "CatCounter", Color = Color3.fromRGB(170, 90, 200) },
	{ Id = "Machines", DisplayName = "เครื่องจักร", IconKey = "CatMachines", Color = Color3.fromRGB(70, 160, 200) },
	{ Id = "Decor", DisplayName = "ของแต่งร้าน", IconKey = "CatDecor", Color = Color3.fromRGB(96, 160, 90) },
}

local List: { FurnitureDef } = {
	{
		Id = "RustyRack",
		DisplayName = "ราวท่อเหล็กเก่า",
		Description = "ราวท่อเหล็กขึ้นสนิม ของติดร้านตั้งแต่แรก แขวนขายได้ 4 ตัว",
		Icon = "🔩",
		Price = 400,
		Surface = "Floor",
		Size = Vector3.new(10.6, 6.4, 2.6),
		Slots = 4,
		PriceBonus = 0,
		Category = "Racks",
	},
	{
		Id = "ClothesRack",
		DisplayName = "ราวตากผ้า",
		Description = "ราวเหล็กล้อเลื่อน แขวนขายได้ 4 ตัว",
		Icon = "🧺",
		Price = 1500,
		Surface = "Floor",
		Size = Vector3.new(6.4, 7.2, 2.4),
		Slots = 4,
		PriceBonus = 0,
		Category = "Racks",
	},
	{
		Id = "WallFrame",
		DisplayName = "กรอบรูปโชว์เสื้อ",
		Description = "แขวนผนัง โชว์ 1 ตัว ลูกค้ายอมจ่ายเพิ่ม 5%",
		Icon = "🖼️",
		Price = 1200,
		Surface = "Wall",
		Size = Vector3.new(3.4, 4, 0.5),
		Slots = 1,
		PriceBonus = 0.05,
		Category = "Wall",
	},
	{
		Id = "DisplayCase",
		DisplayName = "ตู้โชว์เสื้อ",
		Description = "ตู้กระจกมีไฟ โชว์ 1 ตัว ลูกค้ายอมจ่ายเพิ่ม 10%",
		Icon = "🗄️",
		Price = 5000,
		Surface = "Floor",
		Size = Vector3.new(3.6, 7.4, 2.6),
		Slots = 1,
		PriceBonus = 0.1,
		Category = "Cases",
	},
	{
		Id = "PalletCounter",
		DisplayName = "เคาน์เตอร์พาเลท",
		-- Size รวมพื้นที่ต่อคิวด้านหน้า (-Z) และที่ยืนแคชเชียร์ด้านหลัง ของอื่นจะได้ไม่วางขวางคิว
		Description = "พาเลทซ้อน + กล่องเก็บเงิน ลูกค้าต่อคิวจ่ายเงินที่นี่ (ร้านละ 1 อัน)",
		Icon = "🧾",
		Price = 800,
		Surface = "Floor",
		Size = Vector3.new(6.6, 5.2, 13),
		Slots = 0,
		PriceBonus = 0,
		Category = "Counter",
		Role = "Counter",
		Unique = true,
	},
	{
		Id = "SackZone",
		DisplayName = "กรอบวางกระสอบ",
		Description = "แบกกระสอบเข้ากรอบนี้ กระสอบจะวางรอเปิด ย้ายได้แต่เก็บไม่ได้",
		Icon = "📦",
		Price = 1,
		Surface = "Floor",
		Size = Vector3.new(9.5, 6, 9.5),
		Slots = 0,
		PriceBonus = 0,
		Category = "Counter",
		Role = "SackZone",
		Unique = true,
		Fixed = true,
		Hidden = true,
	},
	{
		Id = "WasherTopLoad",
		DisplayName = "เครื่องซักผ้าฝาบนมือสอง",
		Description = "ซักคราบออกทีละ 1 ตัว รอบละ 60 วินาที",
		Icon = "🧼",
		Price = 2000,
		Surface = "Floor",
		Size = Vector3.new(4.6, 5.4, 4.6),
		Slots = 0,
		PriceBonus = 0,
		Category = "Machines",
		Role = "Washer",
		Capacity = 1,
		Duration = 60,
	},
	{
		Id = "WasherFrontLoad",
		DisplayName = "เครื่องซักผ้าฝาหน้า",
		Description = "ซักได้ 3 ตัว รอบละ 45 วินาที",
		Icon = "🧼",
		Price = 8000,
		Surface = "Floor",
		Size = Vector3.new(4.6, 5.6, 4.8),
		Slots = 0,
		PriceBonus = 0,
		Category = "Machines",
		Role = "Washer",
		Capacity = 3,
		Duration = 45,
	},
	{
		Id = "WasherIndustrial",
		DisplayName = "เครื่องซักผ้าอุตสาหกรรม",
		Description = "เครื่องใหญ่ ซักได้ 6 ตัว รอบละ 30 วินาที",
		Icon = "🧼",
		Price = 30000,
		Surface = "Floor",
		Size = Vector3.new(6.6, 7.4, 6.6),
		Slots = 0,
		PriceBonus = 0,
		Category = "Machines",
		Role = "Washer",
		Capacity = 6,
		Duration = 30,
	},

	-- หุ่นโชว์ชุด (โมเดลจากร้านเย็บผ้าในแมพ: FurnitureModels.DressForm) ใส่เสื้อโชว์ได้ 1 ตัว
	{
		Id = "DressForm",
		DisplayName = "หุ่นโชว์ชุด",
		Description = "หุ่นจากร้านเย็บผ้า ใส่เสื้อโชว์ 1 ตัว ลูกค้ายอมจ่ายเพิ่ม 8%",
		Icon = "👗",
		Price = 2500,
		Surface = "Floor",
		Size = Vector3.new(1.9, 6.7, 1.6),
		Slots = 1,
		PriceBonus = 0.08,
		Category = "Cases",
	},

	---------------------------------------------------------------------
	-- ของแต่งร้าน (ไม่มีช่องขายเสื้อ) — ชิ้นที่มีโมเดลใน ReplicatedStorage.FurnitureModels มาจากของในแมพ
	--   (สร้างด้วย ServerStorage.MapTools.DecorImport) Size ต้องตรงกับ Hitbox ของโมเดล
	---------------------------------------------------------------------
	{
		Id = "PottedPlant",
		DisplayName = "กระถางต้นไม้เล็ก",
		Description = "พุ่มไม้ในกระถางดินเผา วางมุมร้านให้ดูสดชื่น",
		Icon = "🌿",
		Price = 300,
		Surface = "Floor",
		Size = Vector3.new(2.9, 3.8, 3.0),
		Slots = 0,
		PriceBonus = 0,
		Category = "Decor",
	},
	{
		Id = "PottedTree",
		DisplayName = "ต้นไม้ในกระถาง",
		Description = "ต้นไม้ต้นเล็กในกระถางใหญ่",
		Icon = "🌳",
		Price = 900,
		Surface = "Floor",
		Size = Vector3.new(4.0, 6.7, 4.3),
		Slots = 0,
		PriceBonus = 0,
		Category = "Decor",
	},
	{
		Id = "YardTree",
		DisplayName = "ต้นไม้ใหญ่",
		Description = "ต้นไม้ร่มรื่นแบบเดียวกับในเมือง ปลูกหน้าร้านหรือลานบ้าน",
		Icon = "🌲",
		Price = 1500,
		Surface = "Floor",
		Size = Vector3.new(9.5, 12.1, 10.3),
		Slots = 0,
		PriceBonus = 0,
		Category = "Decor",
	},
	{
		Id = "FabricShelf",
		DisplayName = "ชั้นวางผ้าพับ",
		Description = "ชั้นไม้ยาวเต็มไปด้วยม้วนผ้าหลากสี จากร้านเย็บผ้า",
		Icon = "🧶",
		Price = 1800,
		Surface = "Floor",
		Size = Vector3.new(14.0, 8.3, 1.6),
		Slots = 0,
		PriceBonus = 0,
		Category = "Decor",
	},
	{
		Id = "WoodCrate",
		DisplayName = "ลังไม้",
		Description = "ลังไม้ขนของจากโกดังท่าเรือ",
		Icon = "📦",
		Price = 150,
		Surface = "Floor",
		Size = Vector3.new(2.7, 2.7, 2.7),
		Slots = 0,
		PriceBonus = 0,
		Category = "Decor",
	},
	{
		Id = "OilDrum",
		DisplayName = "ถังน้ำมันเก่า",
		Description = "ถังเหล็กสีน้ำเงินจากท่าเรือ",
		Icon = "🛢️",
		Price = 200,
		Surface = "Floor",
		Size = Vector3.new(2.4, 3.4, 2.4),
		Slots = 0,
		PriceBonus = 0,
		Category = "Decor",
	},
	{
		Id = "WoodPallet",
		DisplayName = "พาเลทไม้",
		Description = "พาเลทไม้วางพื้น",
		Icon = "🟫",
		Price = 120,
		Surface = "Floor",
		Size = Vector3.new(4.5, 0.8, 4.4),
		Slots = 0,
		PriceBonus = 0,
		Category = "Decor",
	},
	{
		Id = "Rug",
		DisplayName = "พรมปูพื้น",
		Description = "พรมลายขอบ เดินทับได้",
		Icon = "🟥",
		Price = 400,
		Surface = "Floor",
		Size = Vector3.new(7, 0.2, 4.5),
		Slots = 0,
		PriceBonus = 0,
		Category = "Decor",
	},
	{
		Id = "Bench",
		DisplayName = "ม้านั่งไม้",
		Description = "ม้านั่งไว้ให้ลูกค้านั่งพัก",
		Icon = "🪑",
		Price = 450,
		Surface = "Floor",
		Size = Vector3.new(5, 2, 1.8),
		Slots = 0,
		PriceBonus = 0,
		Category = "Decor",
	},
	{
		Id = "FloorLamp",
		DisplayName = "โคมไฟตั้งพื้น",
		Description = "โคมไฟแสงอุ่น ส่องมุมร้าน",
		Icon = "💡",
		Price = 700,
		Surface = "Floor",
		Size = Vector3.new(1.6, 6.2, 1.6),
		Slots = 0,
		PriceBonus = 0,
		Category = "Decor",
	},
	{
		Id = "StreetLamp",
		DisplayName = "เสาไฟ",
		Description = "เสาไฟแบบเดียวกับริมถนน ไว้หน้าร้าน",
		Icon = "🏮",
		Price = 1200,
		Surface = "Floor",
		Size = Vector3.new(1.4, 11.5, 3.2),
		Slots = 0,
		PriceBonus = 0,
		Category = "Decor",
	},
	{
		Id = "Motorbike",
		DisplayName = "มอเตอร์ไซค์",
		Description = "จอดไว้หน้าร้าน แบบเดียวกับที่สถานีรถไฟ",
		Icon = "🛵",
		Price = 3500,
		Surface = "Floor",
		Size = Vector3.new(5.0, 2.9, 1.9),
		Slots = 0,
		PriceBonus = 0,
		Category = "Decor",
	},
	{
		Id = "WallLamp",
		DisplayName = "โคมไฟติดผนัง",
		Description = "โคมไฟกิ่งทองเหลือง ติดผนังด้านไหนก็ได้",
		Icon = "🕯️",
		Price = 500,
		Surface = "Wall",
		Size = Vector3.new(1.2, 1.6, 1.0),
		Slots = 0,
		PriceBonus = 0,
		Category = "Decor",
	},
	{
		Id = "OpenSign",
		DisplayName = "ป้ายไฟ OPEN",
		Description = "ป้ายนีออนติดผนัง บอกลูกค้าว่าร้านเปิดแล้ว",
		Icon = "🔆",
		Price = 800,
		Surface = "Wall",
		Size = Vector3.new(4.2, 1.6, 0.4),
		Slots = 0,
		PriceBonus = 0,
		Category = "Decor",
	},
	{
		Id = "WallMirror",
		DisplayName = "กระจกส่องตัว",
		Description = "กระจกบานยาวกรอบไม้ ให้ลูกค้าลองเสื้อ",
		Icon = "💠",
		Price = 600,
		Surface = "Wall",
		Size = Vector3.new(2.4, 5.5, 0.3),
		Slots = 0,
		PriceBonus = 0,
		Category = "Decor",
	},
}

-- ของเริ่มต้นของผู้เล่นใหม่ (ได้ฟรี ขายคืนไม่ได้เงิน) วางในห้องเริ่มต้น
--   X/Z = ตำแหน่ง local ของแปลง (ดู Shared/Building/ShopGrid), Rot หมุนทีละ 90°
--   Key = id ของชิ้นนั้นในข้อมูลผู้เล่น (ห้ามเปลี่ยน ไม่งั้นผู้เล่นเก่าจะได้ซ้ำ)
local Starter = {
	{ Key = "starter-counter", Type = "PalletCounter", X = -12, Z = -50, Rot = 0 },
	{ Key = "starter-rack", Type = "RustyRack", X = 27.5, Z = -62, Rot = 1 },
	{ Key = "starter-sackzone", Type = "SackZone", X = 12, Z = -49, Rot = 0 },
}

local ById: { [string]: FurnitureDef } = {}
for _, def in List do
	assert(ById[def.Id] == nil, "Furniture: duplicate Id " .. def.Id)
	assert(def.Slots >= 0 and def.Price > 0, "Furniture: bad Slots/Price on " .. def.Id)
	ById[def.Id] = def
end

local CategoryById: { [string]: Category } = {}
for _, category in Categories do
	CategoryById[category.Id] = category
end
for _, def in List do
	assert(CategoryById[def.Category], "Furniture: unknown Category on " .. def.Id)
end

local Furniture = {
	List = List,
	ById = ById,
	Categories = Categories,
	CategoryById = CategoryById,
	Starter = Starter,
}

function Furniture.Get(id: string): FurnitureDef?
	return ById[id]
end

return Furniture
