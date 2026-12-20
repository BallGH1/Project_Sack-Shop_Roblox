--!strict
-- BuildConfig: ตัวเลขและรายการของ "ระบบก่อสร้างร้าน" (ที่ดิน / ผนัง / ประตู / หน้าต่าง / รั้ว / หลังคา / ทาสี)
--
-- แปลงร้าน 1 แปลง = กริด 16 x 16 ช่อง ช่องละ 10 studs (ตรงกับเส้นกริดใน Map.LandGrid)
--   ช่อง (cx, cz): cx = 0..15 ซ้าย→ขวา, cz = 0..15 หน้า→หลัง (cz = 0 ติดถนน ด้าน -Z ของแปลง)
--   ได้ฟรีตอนเริ่ม = StartCells พร้อมห้องสำเร็จรูป (StarterWalls)
--   หน้าตา (Styles) + สี (Palette) ของผนัง/พื้น/หลังคา เปลี่ยนได้ด้วยเครื่องมือ "ทาสี"
--
-- หลักตั้งราคา (กำไรเฉลี่ยต่อกระสอบ: Basic ~340 · ผ้าดิบ ~940 · นำเข้า ~970 บาท)
--   ผนัง 1 ช่วง ≈ 1/4 ของกำไรกระสอบ Basic ชิ้นที่มีงานละเอียด/กระจก/ไฟ แพงขึ้นตามของที่ได้
--   วัสดุ: ของบ้าน ๆ 10-30, หิน/กระเบื้อง 35-70, หรู 80-120, ทอง 250 · สี: พื้นฐาน 5, สด 10, เข้ม/พาสเทล 15-20, โลหะ 30-40

export type BuildItem = {
	Id: string,
	Kind: string, -- "Land" | "Roof" | "Paint" หรือชนิดผนัง (= Id)
	Group: string, -- หมวดย่อยในแผง (ดู Groups)
	DisplayName: string,
	Description: string,
	Price: number, -- Land: ราคาเริ่มต้น (ราคาจริงคำนวณจาก LandPrice)
	-- เฉพาะของที่สร้างบนเส้นกริด (ผนัง/ประตู/หน้าต่าง/รั้ว)
	IsWall: boolean?,
	Drag: boolean?, -- true = ลากเป็นแนวยาวได้ / ไม่มี = คลิกวางทีละช่อง
	Hang: boolean?, -- ติดกรอบรูป/ของติดผนังได้
	Height: number?, -- ความสูงเสามุม (ไม่มี = เต็มความสูงผนัง)
	Finish: string?, -- "Full" เปลี่ยนวัสดุ+สีได้ (ค่าเริ่มต้น) / "Color" เปลี่ยนได้แค่สี / "None" เปลี่ยนไม่ได้
	Open: { Width: number, Height: number }?, -- ช่องเดินผ่าน (ประตู) ห้ามวางของขวาง
}

local BuildConfig = {
	CellSize = 10,
	GridCount = 16,
	FloorThickness = 0.4, -- พื้นในช่องที่ซื้อแล้ว (ผิวบนสูงจากพื้นดิน = FloorTop)
	FloorTop = 0.4,
	WallHeight = 12,
	WallThickness = 1,
	PostSize = 1.3, -- เสามุมตรงจุดต่อผนัง
	LowHeight = 4, -- ความสูงกำแพงเตี้ยและรั้ว

	WindowBottom = 3.5, -- ขอบล่างหน้าต่าง (จากพื้น)
	WindowTop = 9,

	-- ที่ดินเริ่มต้น 5x5 ช่อง (50x50): ลานดินหน้าร้านลึก 2 ช่อง (ที่จอดซาเล้ง/รถลูกค้า) + เพิงเก่า 5x3 ช่องด้านหลัง
	StartCells = { MinX = 6, MaxX = 10, MinZ = 0, MaxZ = 4 },
	StartRoomZ = 2, -- แถวแรกของตัวร้าน (แถวก่อนหน้านี้ = ลานหน้าร้าน)
	StartDoorX = 8, -- ประตูใหญ่อยู่ช่องกลางด้านหน้า
	SpawnX = 5, -- จุดเกิด (local x ของแปลง) ในลาน หันหน้าเข้าประตูใหญ่
	ParkingX = -12, -- ที่จอดซาเล้งในลานหน้าร้าน (local x, z ของแปลง)
	ParkingZ = -70,

	LandBasePrice = 250, -- ช่องแรกที่ซื้อเพิ่ม
	LandPriceStep = 25, -- ทุกช่องที่ซื้อไปแล้วทำให้ช่องต่อไปแพงขึ้นเท่านี้
	MaxWallBatch = 16, -- ลากผนังได้ยาวสุดกี่ช่องต่อครั้ง
	MaxBatch = 64, -- ลากหลังคา / ทาสี ได้สูงสุดกี่ชิ้นต่อครั้ง

	-- หลังคา: แผ่นเรียบ 1 ชิ้นต่อช่อง วางบนยอดผนัง ขอบที่ไม่มีหลังคาข้าง ๆ มีไม้ปิดขอบ
	RoofThickness = 0.5,
	RoofGap = 0.3, -- ระยะเหนือยอดผนัง (พ้นคิ้วไม้และเสามุม)

	StripPrice = 5, -- ลอกสีกลับเป็นสีเดิมของวัสดุ
}

-- ความสูงผิวล่าง/บนของหลังคา (เทียบกับพื้นดิน)
BuildConfig.RoofBottom = BuildConfig.FloorTop + BuildConfig.WallHeight + BuildConfig.RoofGap
BuildConfig.RoofTop = BuildConfig.RoofBottom + BuildConfig.RoofThickness

local StartCells = BuildConfig.StartCells
BuildConfig.StartCellCount = (StartCells.MaxX - StartCells.MinX + 1) * (StartCells.MaxZ - StartCells.MinZ + 1)

-- ราคาช่องถัดไป (owned = จำนวนช่องที่มีอยู่ตอนนี้ รวมช่องฟรี)
function BuildConfig.LandPrice(owned: number): number
	local bought = math.max(0, owned - BuildConfig.StartCellCount)
	return BuildConfig.LandBasePrice + BuildConfig.LandPriceStep * bought
end

-- หมวดย่อยในแผง (เรียงตามที่แสดง)
BuildConfig.Groups = { "โครงสร้าง", "ประตู", "หน้าต่าง", "รั้ว" }

local S, D, W, F = "โครงสร้าง", "ประตู", "หน้าต่าง", "รั้ว"
local LOW = BuildConfig.LowHeight

-- ของในหมวด "ก่อสร้าง" ของแผงตกแต่ง
local Items: { BuildItem } = {
	{ Id = "Land", Kind = "Land", Group = S, DisplayName = "ซื้อที่ดิน", Description = "ขยายร้านทีละช่อง 10x10 ต้องติดกับที่ที่มีอยู่", Price = BuildConfig.LandBasePrice },
	{ Id = "Wall", Kind = "Wall", Group = S, DisplayName = "ผนัง", Description = "ผนังทึบธรรมดา ติดกรอบรูปได้", Price = 80, IsWall = true, Drag = true, Hang = true },
	{ Id = "HalfWall", Kind = "HalfWall", Group = S, DisplayName = "กำแพงเตี้ย", Description = "สูงแค่เอว กั้นโซนโดยไม่บังร้าน", Price = 45, IsWall = true, Drag = true, Height = LOW },
	{ Id = "StripeWall", Kind = "StripeWall", Group = S, DisplayName = "ผนังลายทาง", Description = "วอลเปเปอร์ลายทางสองด้าน ติดกรอบรูปได้", Price = 120, IsWall = true, Drag = true, Hang = true },
	{ Id = "WainscotWall", Kind = "WainscotWall", Group = S, DisplayName = "ผนังบุไม้ครึ่งล่าง", Description = "ครึ่งล่างบุไม้เข้ม ดูอบอุ่นแบบร้านเก่า ติดกรอบรูปได้", Price = 130, IsWall = true, Drag = true, Hang = true },
	{ Id = "PanelWall", Kind = "PanelWall", Group = S, DisplayName = "ผนังกรอบบัว", Description = "มีแผงนูนแบบบูติก ติดกรอบรูปได้", Price = 150, IsWall = true, Drag = true, Hang = true },
	{ Id = "SlatWall", Kind = "SlatWall", Group = S, DisplayName = "ผนังระแนงไม้", Description = "ซี่ไม้แนวตั้งสองด้าน ติดของไม่ได้", Price = 160, IsWall = true, Drag = true },
	{ Id = "GlassBlockWall", Kind = "GlassBlockWall", Group = S, DisplayName = "ผนังบล็อกแก้ว", Description = "แสงผ่านได้แต่มองไม่ทะลุ เลือกสีแก้วได้", Price = 200, IsWall = true, Drag = true, Finish = "Color" },
	{ Id = "Roof", Kind = "Roof", Group = S, DisplayName = "หลังคา", Description = "ลากคลุมช่องที่ต้องการ เริ่มลากบนหลังคาเดิม = รื้อออก", Price = 40 },

	{ Id = "Arch", Kind = "Arch", Group = D, DisplayName = "ช่องซุ้ม", Description = "ช่องเดินผ่านมุมตัด ไม่มีบานประตู", Price = 110, IsWall = true, Open = { Width = 6, Height = 8.5 } },
	{ Id = "Door", Kind = "Door", Group = D, DisplayName = "ประตู", Description = "ช่องเดินเข้าออก ลูกค้าเดินผ่านได้", Price = 150, IsWall = true, Open = { Width = 5, Height = 8 } },
	{ Id = "BigDoor", Kind = "BigDoor", Group = D, DisplayName = "ประตูใหญ่", Description = "ทางเข้ากว้างเต็มช่อง ลูกค้าเดินสวนกันได้", Price = 220, IsWall = true, Open = { Width = 8, Height = 9.5 } },
	{ Id = "SaloonDoor", Kind = "SaloonDoor", Group = D, DisplayName = "ประตูบานสวิง", Description = "บานไม้เตี้ยสองข้างแบบร้านคาวบอย", Price = 240, IsWall = true, Open = { Width = 5, Height = 8 } },
	{ Id = "NorenDoor", Kind = "NorenDoor", Group = D, DisplayName = "ประตูม่านผ้า", Description = "ม่านผ้าสั้นเหนือหัวแบบร้านญี่ปุ่น", Price = 260, IsWall = true, Open = { Width = 6, Height = 8.5 } },
	{ Id = "ShutterDoor", Kind = "ShutterDoor", Group = D, DisplayName = "ประตูม้วน", Description = "ช่องกว้างมีกล่องเหล็กม้วนด้านบน แบบตึกแถว", Price = 300, IsWall = true, Open = { Width = 8.4, Height = 9 } },
	{ Id = "GlassDoor", Kind = "GlassDoor", Group = D, DisplayName = "ประตูกระจก", Description = "ทางเข้ากรอบดำ มีกระจกข้างสองฝั่งและช่องแสงด้านบน", Price = 380, IsWall = true, Open = { Width = 5.4, Height = 8 } },
	{ Id = "NeonDoor", Kind = "NeonDoor", Group = D, DisplayName = "ประตูซุ้มนีออน", Description = "เส้นไฟนีออนรอบช่องประตู เห็นแต่ไกล", Price = 900, IsWall = true, Open = { Width = 7, Height = 9 } },

	{ Id = "SmallWindow", Kind = "SmallWindow", Group = W, DisplayName = "หน้าต่างเล็ก", Description = "ช่องแสงเล็กอยู่สูง เหลือผนังวางของชิด", Price = 95, IsWall = true },
	{ Id = "Window", Kind = "Window", Group = W, DisplayName = "หน้าต่าง", Description = "ผนังมีกระจก มองเห็นในร้าน", Price = 120, IsWall = true },
	{ Id = "LouverWindow", Kind = "LouverWindow", Group = W, DisplayName = "หน้าต่างบานเกล็ด", Description = "มีบานเกล็ดไม้เปิดสองข้าง", Price = 170, IsWall = true },
	{ Id = "WideWindow", Kind = "WideWindow", Group = W, DisplayName = "หน้าต่างกว้าง", Description = "กระจกยาวเกือบเต็มช่อง", Price = 190, IsWall = true },
	{ Id = "TwinWindow", Kind = "TwinWindow", Group = W, DisplayName = "หน้าต่างสูงคู่", Description = "กระจกสูงสองบานคู่กัน", Price = 210, IsWall = true },
	{ Id = "RoundWindow", Kind = "RoundWindow", Group = W, DisplayName = "หน้าต่างแปดเหลี่ยม", Description = "ช่องแปดเหลี่ยมกลางผนัง", Price = 230, IsWall = true },
	{ Id = "AwningWindow", Kind = "AwningWindow", Group = W, DisplayName = "หน้าต่างกันสาด", Description = "มีกันสาดผ้าลายทางยื่นออกมาด้านหน้า", Price = 280, IsWall = true },
	{ Id = "ShopWindow", Kind = "ShopWindow", Group = W, DisplayName = "กระจกหน้าร้าน", Description = "กระจกบานใหญ่โชว์ของในร้าน", Price = 320, IsWall = true },
	{ Id = "GlassWall", Kind = "GlassWall", Group = W, DisplayName = "ผนังกระจก", Description = "กระจกเต็มบานกรอบเหล็ก เลือกสีกรอบได้", Price = 350, IsWall = true, Drag = true, Finish = "Color" },

	{ Id = "RanchFence", Kind = "RanchFence", Group = F, DisplayName = "รั้วไม้ราว", Description = "ราวไม้สองเส้น กั้นลานหน้าร้าน", Price = 30, IsWall = true, Drag = true, Height = LOW, Finish = "Color" },
	{ Id = "PicketFence", Kind = "PicketFence", Group = F, DisplayName = "รั้วระแนงขาว", Description = "ซี่ไม้ขาวแบบบ้านสวน", Price = 45, IsWall = true, Drag = true, Height = LOW, Finish = "Color" },
	{ Id = "RopeFence", Kind = "RopeFence", Group = F, DisplayName = "รั้วเชือกกั้น", Description = "เสาทองคล้องเชือกแดง กั้นคิวแบบงานเปิดตัว", Price = 70, IsWall = true, Drag = true, Height = LOW, Finish = "Color" },
	{ Id = "HedgeFence", Kind = "HedgeFence", Group = F, DisplayName = "รั้วพุ่มไม้", Description = "พุ่มไม้ตัดเรียบ เพิ่มสีเขียวหน้าร้าน", Price = 80, IsWall = true, Drag = true, Height = LOW, Finish = "None" },
	{ Id = "IronFence", Kind = "IronFence", Group = F, DisplayName = "รั้วเหล็กดัด", Description = "ซี่เหล็กดำปลายแหลม", Price = 90, IsWall = true, Drag = true, Height = LOW, Finish = "Color" },
	{ Id = "FenceGate", Kind = "FenceGate", Group = F, DisplayName = "ประตูรั้ว", Description = "ช่องเข้าลานหน้าร้าน ต่อกับรั้วแบบไหนก็ได้", Price = 100, IsWall = true, Height = LOW, Finish = "Color", Open = { Width = 6, Height = 8 } },

	{ Id = "Paint", Kind = "Paint", Group = S, DisplayName = "ทาสี / เปลี่ยนวัสดุ", Description = "เลือกวัสดุกับสี แล้วคลิกหรือลากบนผนัง พื้น หลังคา", Price = 5 },
}

---------------------------------------------------------------------
-- หน้าตาของผนัง / พื้น / หลังคา
--   Material = ชื่อ Enum.Material, Variant = MaterialVariant ใน MaterialService (ลายเดียวกับตึกในเมือง)
--   Variant มีสีในลายของตัวเอง (VariantAvg = สีเฉลี่ยของลาย) → StructureBuilder ชดเชยสีชิ้นให้ได้สีตาม Color
--   Price    = ค่าวัสดุต่อชิ้น (ค่าสีคิดแยก ดู PaletteInfo)
--   Second   = พื้นลายตารางหมากรุก (สีช่องที่สอง) · Transparency = วัสดุโปร่ง (หลังคากระจก)
---------------------------------------------------------------------

export type Style = {
	Id: string,
	Name: string,
	Material: string,
	Variant: string?,
	VariantAvg: { number }?,
	Color: Color3,
	Price: number,
	Second: Color3?,
	Transparency: number?,
	Reflectance: number?,
}

local rgb = Color3.fromRGB

local Styles: { [string]: { Style } } = {
	Wall = {
		{ Id = "Plaster", Name = "ปูนฉาบ", Material = "Plaster", Variant = "TS_Plaster", VariantAvg = { 194, 191, 184 }, Color = rgb(236, 226, 204), Price = 10 },
		{ Id = "Tin", Name = "สังกะสี", Material = "CorrodedMetal", Color = rgb(140, 146, 150), Price = 15 },
		{ Id = "Plywood", Name = "ไม้อัด", Material = "Wood", Color = rgb(204, 170, 124), Price = 15 },
		{ Id = "Concrete", Name = "ปูนเปลือย", Material = "Concrete", Color = rgb(176, 174, 168), Price = 20 },
		{ Id = "Wood", Name = "ไม้กระดาน", Material = "WoodPlanks", Color = rgb(166, 124, 86), Price = 25 },
		{ Id = "Brick", Name = "อิฐ", Material = "Brick", Variant = "TS_Brick", VariantAvg = { 184, 122, 106 }, Color = rgb(176, 118, 98), Price = 30 },
		{ Id = "DarkWood", Name = "ไม้เข้ม", Material = "WoodPlanks", Color = rgb(92, 62, 44), Price = 35 },
		{ Id = "Stone", Name = "หินก่อ", Material = "Cobblestone", Color = rgb(158, 152, 142), Price = 35 },
		{ Id = "Limestone", Name = "หินปูน", Material = "Limestone", Color = rgb(206, 196, 176), Price = 40 },
		{ Id = "Sandstone", Name = "หินทราย", Material = "Sandstone", Color = rgb(206, 166, 118), Price = 40 },
		{ Id = "Slate", Name = "หินชนวน", Material = "Slate", Color = rgb(92, 98, 106), Price = 50 },
		{ Id = "Tile", Name = "กระเบื้อง", Material = "CeramicTiles", Color = rgb(232, 236, 236), Price = 55 },
		{ Id = "Steel", Name = "แผ่นเหล็กลาย", Material = "DiamondPlate", Color = rgb(150, 154, 160), Price = 65 },
		{ Id = "Granite", Name = "แกรนิต", Material = "Granite", Color = rgb(120, 116, 118), Price = 75 },
		{ Id = "Fabric", Name = "บุกำมะหยี่", Material = "Carpet", Color = rgb(122, 38, 52), Price = 85 },
		{ Id = "Leather", Name = "บุหนัง", Material = "Leather", Color = rgb(110, 66, 44), Price = 100 },
		{ Id = "Marble", Name = "หินอ่อน", Material = "Marble", Color = rgb(236, 234, 230), Price = 120 },
		{ Id = "Gold", Name = "ทองคำเปลว", Material = "Foil", Color = rgb(226, 178, 74), Price = 250, Reflectance = 0.12 },
	},
	Floor = {
		{ Id = "Concrete", Name = "ปูนขัด", Material = "Concrete", Color = rgb(176, 170, 160), Price = 10 },
		{ Id = "Dirt", Name = "ดินลูกรัง", Material = "Sand", Color = rgb(172, 132, 92), Price = 10 },
		{ Id = "Rubber", Name = "แผ่นยาง", Material = "Rubber", Color = rgb(74, 78, 84), Price = 20 },
		{ Id = "Grass", Name = "หญ้า", Material = "Grass", Color = rgb(96, 146, 70), Price = 20 },
		{ Id = "Brick", Name = "อิฐปูพื้น", Material = "Pavement", Color = rgb(170, 120, 96), Price = 25 },
		{ Id = "Cobble", Name = "หินกรวด", Material = "Cobblestone", Color = rgb(150, 144, 134), Price = 30 },
		{ Id = "Wood", Name = "พื้นไม้", Material = "WoodPlanks", Color = rgb(160, 116, 78), Price = 30 },
		{ Id = "LightWood", Name = "ไม้สีอ่อน", Material = "WoodPlanks", Color = rgb(212, 178, 134), Price = 35 },
		{ Id = "Carpet", Name = "พรม", Material = "Carpet", Color = rgb(150, 60, 60), Price = 35 },
		{ Id = "DarkWood", Name = "ไม้เข้ม", Material = "WoodPlanks", Color = rgb(88, 58, 42), Price = 40 },
		{ Id = "Tile", Name = "กระเบื้อง", Material = "CeramicTiles", Color = rgb(226, 222, 214), Price = 40 },
		{ Id = "Slate", Name = "หินชนวน", Material = "Slate", Color = rgb(98, 102, 110), Price = 50 },
		{ Id = "CheckCream", Name = "ตารางครีมน้ำตาล", Material = "CeramicTiles", Color = rgb(238, 226, 204), Second = rgb(150, 108, 76), Price = 65 },
		{ Id = "CheckBW", Name = "ตารางขาวดำ", Material = "CeramicTiles", Color = rgb(238, 238, 236), Second = rgb(44, 46, 52), Price = 70 },
		{ Id = "Granite", Name = "แกรนิต", Material = "Granite", Color = rgb(126, 122, 124), Price = 75 },
		{ Id = "Marble", Name = "หินอ่อน", Material = "Marble", Color = rgb(232, 230, 226), Price = 120, Reflectance = 0.05 },
		{ Id = "Gold", Name = "พื้นทอง", Material = "Foil", Color = rgb(222, 174, 72), Price = 300, Reflectance = 0.15 },
	},
	Roof = {
		{ Id = "Tin", Name = "สังกะสี", Material = "CorrodedMetal", Color = rgb(150, 156, 160), Price = 10 },
		{ Id = "Concrete", Name = "ดาดฟ้าปูน", Material = "Concrete", Color = rgb(180, 178, 172), Price = 15 },
		{ Id = "Wood", Name = "แผ่นไม้", Material = "WoodPlanks", Color = rgb(142, 104, 72), Price = 20 },
		{ Id = "Shingle", Name = "แผ่นมุง", Material = "RoofShingles", Color = rgb(92, 96, 104), Price = 25 },
		{ Id = "Tile", Name = "กระเบื้องดินเผา", Material = "ClayRoofTiles", Variant = "TS_RoofTile", VariantAvg = { 150, 98, 87 }, Color = rgb(164, 96, 76), Price = 30 },
		{ Id = "Garden", Name = "สวนดาดฟ้า", Material = "Grass", Color = rgb(92, 144, 70), Price = 40 },
		{ Id = "Slate", Name = "หินชนวน", Material = "Slate", Color = rgb(80, 86, 96), Price = 45 },
		{ Id = "Copper", Name = "ทองแดงเก่า", Material = "Metal", Color = rgb(96, 156, 138), Price = 60 },
		{ Id = "Glass", Name = "กระจกใส", Material = "Glass", Color = rgb(190, 222, 236), Price = 90, Transparency = 0.55 },
		{ Id = "Gold", Name = "หลังคาทอง", Material = "Foil", Color = rgb(226, 178, 74), Price = 250, Reflectance = 0.15 },
	},
}

-- สีทา (index 1..N) · 0 = สีเดิมของวัสดุ · ห้ามสลับลำดับ (ข้อมูลผู้เล่นเก็บเป็น index) เพิ่มต่อท้ายได้
export type PaletteColor = { Name: string, Color: Color3, Price: number }
local PaletteInfo: { PaletteColor } = {
	{ Name = "ขาว", Color = rgb(245, 243, 236), Price = 5 },
	{ Name = "ครีม", Color = rgb(236, 214, 170), Price = 5 },
	{ Name = "เหลือง", Color = rgb(241, 196, 92), Price = 10 },
	{ Name = "ส้ม", Color = rgb(232, 140, 80), Price = 10 },
	{ Name = "แดง", Color = rgb(205, 82, 72), Price = 10 },
	{ Name = "ชมพู", Color = rgb(236, 150, 170), Price = 10 },
	{ Name = "ม่วง", Color = rgb(150, 110, 190), Price = 15 },
	{ Name = "น้ำเงิน", Color = rgb(86, 136, 206), Price = 10 },
	{ Name = "มิ้นต์", Color = rgb(110, 190, 200), Price = 15 },
	{ Name = "เขียว", Color = rgb(110, 168, 96), Price = 10 },
	{ Name = "น้ำตาล", Color = rgb(120, 86, 60), Price = 5 },
	{ Name = "เทา", Color = rgb(128, 130, 136), Price = 5 },
	{ Name = "ดำ", Color = rgb(52, 54, 60), Price = 15 },
	{ Name = "พีช", Color = rgb(246, 196, 164), Price = 15 },
	{ Name = "ฟ้าอ่อน", Color = rgb(176, 212, 236), Price = 15 },
	{ Name = "ลาเวนเดอร์", Color = rgb(204, 188, 232), Price = 15 },
	{ Name = "เขียวมะกอก", Color = rgb(142, 144, 86), Price = 10 },
	{ Name = "ดินเผา", Color = rgb(186, 104, 76), Price = 10 },
	{ Name = "ไวน์แดง", Color = rgb(116, 36, 50), Price = 20 },
	{ Name = "เขียวเข้ม", Color = rgb(38, 84, 66), Price = 20 },
	{ Name = "กรมท่า", Color = rgb(36, 54, 98), Price = 20 },
	{ Name = "เงิน", Color = rgb(196, 200, 208), Price = 30 },
	{ Name = "ทอง", Color = rgb(222, 174, 72), Price = 40 },
}
local Palette: { Color3 } = {}
for index, info in PaletteInfo do
	Palette[index] = info.Color
end

local StyleById: { [string]: { [string]: Style } } = {}
for target, list in Styles do
	StyleById[target] = {}
	for _, style in list do
		StyleById[target][style.Id] = style
	end
end

BuildConfig.Styles = Styles
BuildConfig.Palette = Palette
BuildConfig.PaletteInfo = PaletteInfo
BuildConfig.DefaultStyle = { Wall = "Plaster", Floor = "Concrete", Roof = "Tin" }

-- target = "Wall" | "Floor" | "Roof"
function BuildConfig.GetStyle(target: string, id: any): Style?
	local byId = StyleById[target]
	return if byId and type(id) == "string" then byId[id] else nil
end

-- แบบที่ใช้จริง (ข้อมูลเก่า/ผิด → แบบเริ่มต้น)
function BuildConfig.ResolveStyle(target: string, id: any): Style
	return BuildConfig.GetStyle(target, id) or (StyleById[target][BuildConfig.DefaultStyle[target]] :: Style)
end

-- สีของชิ้น: color index 1..N = สีจาก Palette, อื่น ๆ = สีเดิมของวัสดุ
function BuildConfig.ResolveColor(style: Style, colorIndex: any): Color3
	if type(colorIndex) == "number" and Palette[colorIndex] then
		return Palette[colorIndex]
	end
	return style.Color
end

-- ค่าวัสดุ + ค่าสี ที่ต้องจ่ายเมื่อเปลี่ยนจากของเดิม (ช่องใหม่ = แบบเริ่มต้นสีเดิม) เป็นของใหม่
--   เปลี่ยนวัสดุ = ราคาวัสดุ + ราคาสี · เปลี่ยนแค่สี = ราคาสี · กลับเป็นสีเดิมของวัสดุ = ค่าลอกสี
-- ใช้สูตรเดียวทั้ง "เลือกก่อนวาง" และ "วางแล้วค่อยทา" → จ่ายเท่ากันเสมอ
function BuildConfig.FinishCost(target: string, fromStyle: any, fromColor: any, toStyle: any, toColor: any): number
	local from = BuildConfig.ResolveStyle(target, fromStyle)
	local to = BuildConfig.ResolveStyle(target, toStyle)
	local oldColor, newColor = fromColor or 0, toColor or 0
	local info = PaletteInfo[newColor]
	if from.Id ~= to.Id then
		return to.Price + (if info then info.Price else 0)
	elseif oldColor ~= newColor then
		return if info then info.Price else BuildConfig.StripPrice
	end
	return 0
end

function BuildConfig.ValidColorIndex(colorIndex: any): boolean
	return type(colorIndex) == "number" and colorIndex == math.floor(colorIndex) and colorIndex >= 0 and colorIndex <= #Palette
end

-- ร้านเริ่มต้น: เพิงปะผุ (สังกะสี + ไม้อัด + หลังคาโหว่) ตั้งใจให้ดูโทรมจนอยากรีบอัปเกรด ทุกชิ้นได้ฟรี ทุบแล้วไม่ได้เงินคืน
--   key ของขอบ: "h:i,j" = ขอบแนวนอน (ตามแกน X) ที่เส้น z = j จากมุม i ถึง i+1
--               "v:i,j" = ขอบแนวตั้ง (ตามแกน Z) ที่เส้น x = i จากมุม j ถึง j+1
--   K = ชนิด, S = วัสดุ, C = สีใน Palette (ไม่มี = สีเดิมของวัสดุ)
export type StarterPiece = { K: string?, S: string, C: number? }
local RoomZ = BuildConfig.StartRoomZ
local StarterWalls: { [string]: StarterPiece } = {}
local PATCHES = { "Tin", "Plywood", "Tin", "Tin", "Concrete" } -- สลับวัสดุไปเรื่อย ๆ ให้เหมือนปะจากของเหลือ
local patch = 0
local function starterWall(key: string)
	patch += 1
	StarterWalls[key] = { K = "Wall", S = PATCHES[(patch - 1) % #PATCHES + 1] }
end
for i = StartCells.MinX, StartCells.MaxX do
	starterWall(("h:%d,%d"):format(i, RoomZ))
	starterWall(("h:%d,%d"):format(i, StartCells.MaxZ + 1))
end
for j = RoomZ, StartCells.MaxZ do
	starterWall(("v:%d,%d"):format(StartCells.MinX, j))
	starterWall(("v:%d,%d"):format(StartCells.MaxX + 1, j))
end
StarterWalls[("h:%d,%d"):format(BuildConfig.StartDoorX, RoomZ)] = { K = "BigDoor", S = "Plywood" }
StarterWalls[("h:%d,%d"):format(StartCells.MinX, RoomZ)] = { K = "Window", S = "Tin" }
StarterWalls[("h:%d,%d"):format(StartCells.MaxX, RoomZ)] = { K = "SmallWindow", S = "Plywood" }

local StarterFloors: { [string]: StarterPiece } = {}
local StarterRoofs: { [string]: StarterPiece } = {}
local ROOF_HOLES = { ["7,4"] = true, ["9,2"] = true, ["10,4"] = true } -- ช่องที่หลังคาหลุดหายไปแล้ว
for cx = StartCells.MinX, StartCells.MaxX do
	for cz = StartCells.MinZ, StartCells.MaxZ do
		local key = ("%d,%d"):format(cx, cz)
		if cz < RoomZ then
			StarterFloors[key] = { S = "Dirt" }
		else
			-- พื้นปูนเก่า ตรงที่หลังคาโหว่โดนฝนจนปูนร่อนเหลือแต่ดิน
			StarterFloors[key] = { S = if ROOF_HOLES[key] then "Dirt" else "Concrete" }
			if not ROOF_HOLES[key] then
				StarterRoofs[key] = { S = if (cx + cz) % 4 == 0 then "Wood" else "Tin" }
			end
		end
	end
end

local ById: { [string]: BuildItem } = {}
-- ขนาดช่องเปิดของประตูแต่ละแบบ (กว้าง, สูง) ห้ามวางของขวาง
local Doors: { [string]: { Width: number, Height: number } } = {}
for _, item in Items do
	assert(ById[item.Id] == nil, "BuildConfig: duplicate Id " .. item.Id)
	ById[item.Id] = item
	if item.Open then
		Doors[item.Kind] = item.Open
	end
end

BuildConfig.Items = Items
BuildConfig.ById = ById
BuildConfig.Doors = Doors
BuildConfig.StarterWalls = StarterWalls
BuildConfig.StarterFloors = StarterFloors
BuildConfig.StarterRoofs = StarterRoofs

function BuildConfig.Get(id: any): BuildItem?
	return if type(id) == "string" then ById[id] else nil
end

-- ของที่สร้างบนเส้นกริด (ผนัง/ประตู/หน้าต่าง/รั้ว)
function BuildConfig.IsWall(kind: any): boolean
	local item = BuildConfig.Get(kind)
	return item ~= nil and item.IsWall == true
end

function BuildConfig.CanHang(kind: any): boolean
	local item = BuildConfig.Get(kind)
	return item ~= nil and item.Hang == true
end

-- วัสดุ/สีที่ชนิดนี้ใช้ได้จริง (รั้วเปลี่ยนได้แค่สี พุ่มไม้เปลี่ยนไม่ได้) → ไม่คิดเงินกับสิ่งที่มองไม่เห็น
function BuildConfig.ClampLook(kind: any, styleId: any, colorIndex: any): (any, any)
	local item = BuildConfig.Get(kind)
	local finish = item and item.Finish
	if finish == "None" then
		return BuildConfig.DefaultStyle.Wall, 0
	elseif finish == "Color" then
		return BuildConfig.DefaultStyle.Wall, colorIndex
	end
	return styleId, colorIndex
end

-- ราคาผนังแต่ละแบบ (ใช้ตอนทุบคืนเงิน)
function BuildConfig.PriceOf(kind: string): number
	local item = ById[kind]
	return if item then item.Price else 0
end

return BuildConfig
