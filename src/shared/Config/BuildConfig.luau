--!strict
-- BuildConfig: ตัวเลขและรายการของ "ระบบก่อสร้างร้าน" (ที่ดิน / ผนัง / ประตู / หน้าต่าง / หลังคา / ทาสี)
--
-- แปลงร้าน 1 แปลง = กริด 16 x 16 ช่อง ช่องละ 10 studs (ตรงกับเส้นกริดใน Map.LandGrid)
--   ช่อง (cx, cz): cx = 0..15 ซ้าย→ขวา, cz = 0..15 หน้า→หลัง (cz = 0 ติดถนน ด้าน -Z ของแปลง)
--   ได้ฟรีตอนเริ่ม = StartCells พร้อมห้องสำเร็จรูป (StarterWalls)
--   หน้าตา (Styles) + สี (Palette) ของผนัง/พื้น/หลังคา เปลี่ยนได้ด้วยเครื่องมือ "ทาสี"

export type BuildItem = {
	Id: string,
	Kind: "Land" | "Wall" | "Door" | "BigDoor" | "Window" | "Roof" | "Paint",
	DisplayName: string,
	Description: string,
	Icon: string,
	Price: number, -- Land: ราคาเริ่มต้น (ราคาจริงคำนวณจาก LandPrice)
}

local BuildConfig = {
	CellSize = 10,
	GridCount = 16,
	FloorThickness = 0.4, -- พื้นในช่องที่ซื้อแล้ว (ผิวบนสูงจากพื้นดิน = FloorTop)
	FloorTop = 0.4,
	WallHeight = 12,
	WallThickness = 1,
	PostSize = 1.3, -- เสามุมตรงจุดต่อผนัง

	DoorWidth = 5, -- ช่องประตูธรรมดา (หน้าต่างกว้างเท่านี้ด้วย)
	DoorHeight = 8,
	-- ขนาดช่องเปิดของประตูแต่ละแบบ (กว้าง, สูง) ห้ามวางของขวาง
	Doors = {
		Door = { Width = 5, Height = 8 },
		BigDoor = { Width = 8, Height = 9.5 },
	},
	WindowBottom = 3.5, -- ขอบล่างหน้าต่าง (จากพื้น)
	WindowTop = 9,

	-- ร้านเริ่มต้น 5x4 ช่อง (50x40) ติดถนน ประตูใหญ่อยู่ช่องกลางด้านหน้า (cx = 8)
	StartCells = { MinX = 6, MaxX = 10, MinZ = 0, MaxZ = 3 },
	SpawnX = 5, -- จุดเกิด (local x ของแปลง) ตรงหน้าประตูใหญ่ด้านใน

	LandBasePrice = 300, -- ช่องแรกที่ซื้อเพิ่ม
	LandPriceStep = 25, -- ทุกช่องที่ซื้อไปแล้วทำให้ช่องต่อไปแพงขึ้นเท่านี้
	MaxWallBatch = 16, -- ลากผนังได้ยาวสุดกี่ช่องต่อครั้ง
	MaxBatch = 64, -- ลากหลังคา / ทาสี ได้สูงสุดกี่ชิ้นต่อครั้ง

	-- หลังคา: แผ่นเรียบ 1 ชิ้นต่อช่อง วางบนยอดผนัง ขอบที่ไม่มีหลังคาข้าง ๆ มีไม้ปิดขอบ
	RoofThickness = 0.5,
	RoofGap = 0.3, -- ระยะเหนือยอดผนัง (พ้นคิ้วไม้และเสามุม)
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

-- ของในหมวด "ก่อสร้าง" ของแผงตกแต่ง
local Items: { BuildItem } = {
	{
		Id = "Land",
		Kind = "Land",
		DisplayName = "ซื้อที่ดิน",
		Description = "ขยายร้านทีละช่อง 10x10 ต้องติดกับที่ที่มีอยู่",
		Icon = "🟩",
		Price = BuildConfig.LandBasePrice,
	},
	{
		Id = "Wall",
		Kind = "Wall",
		DisplayName = "ผนัง",
		Description = "ลากตามเส้นกริด ราคาต่อช่อง ติดกรอบรูปได้",
		Icon = "🧱",
		Price = 80,
	},
	{
		Id = "Door",
		Kind = "Door",
		DisplayName = "ประตู",
		Description = "ช่องเดินเข้าออก ลูกค้าเดินผ่านได้",
		Icon = "🚪",
		Price = 250,
	},
	{
		Id = "BigDoor",
		Kind = "BigDoor",
		DisplayName = "ประตูใหญ่",
		Description = "ทางเข้ากว้างเต็มช่อง ลูกค้าเดินสวนกันได้",
		Icon = "🚪",
		Price = 400,
	},
	{
		Id = "Window",
		Kind = "Window",
		DisplayName = "หน้าต่าง",
		Description = "ผนังมีกระจก มองเห็นในร้าน",
		Icon = "🔲",
		Price = 200,
	},
	{
		Id = "Roof",
		Kind = "Roof",
		DisplayName = "หลังคา",
		Description = "ลากคลุมช่องที่ต้องการ เริ่มลากบนหลังคาเดิม = รื้อออก",
		Icon = "🏠",
		Price = 60,
	},
	{
		Id = "Paint",
		Kind = "Paint",
		DisplayName = "ทาสี / เปลี่ยนวัสดุ",
		Description = "เลือกวัสดุกับสี แล้วคลิกหรือลากบนผนัง พื้น หลังคา",
		Icon = "🎨",
		Price = 10,
	},
}

---------------------------------------------------------------------
-- หน้าตาของผนัง / พื้น / หลังคา
--   Material = ชื่อ Enum.Material, Variant = MaterialVariant ใน MaterialService (ลายเดียวกับตึกในเมือง)
--   Variant มีสีในลายของตัวเอง (VariantAvg = สีเฉลี่ยของลาย) → StructureBuilder ชดเชยสีชิ้นให้ได้สีตาม Color
--   Price    = ค่าเปลี่ยนต่อชิ้น (ทาสีซ้ำแบบเดิมคนละสีก็คิดราคานี้)
---------------------------------------------------------------------

export type Style = {
	Id: string,
	Name: string,
	Material: string,
	Variant: string?,
	VariantAvg: { number }?,
	Color: Color3,
	Price: number,
}

local Styles: { [string]: { Style } } = {
	Wall = {
		{ Id = "Plaster", Name = "ปูนฉาบ", Material = "Plaster", Variant = "TS_Plaster", VariantAvg = { 194, 191, 184 }, Color = Color3.fromRGB(236, 226, 204), Price = 10 },
		{ Id = "Brick", Name = "อิฐ", Material = "Brick", Variant = "TS_Brick", VariantAvg = { 184, 122, 106 }, Color = Color3.fromRGB(176, 118, 98), Price = 30 },
		{ Id = "Wood", Name = "ไม้กระดาน", Material = "WoodPlanks", Color = Color3.fromRGB(166, 124, 86), Price = 25 },
		{ Id = "Tin", Name = "สังกะสี", Material = "CorrodedMetal", Color = Color3.fromRGB(140, 146, 150), Price = 15 },
		{ Id = "Concrete", Name = "ปูนเปลือย", Material = "Concrete", Color = Color3.fromRGB(176, 174, 168), Price = 20 },
		{ Id = "Stone", Name = "หินก่อ", Material = "Cobblestone", Color = Color3.fromRGB(158, 152, 142), Price = 35 },
	},
	Floor = {
		{ Id = "Concrete", Name = "ปูนขัด", Material = "Concrete", Color = Color3.fromRGB(176, 170, 160), Price = 10 },
		{ Id = "Wood", Name = "พื้นไม้", Material = "WoodPlanks", Color = Color3.fromRGB(160, 116, 78), Price = 30 },
		{ Id = "Tile", Name = "กระเบื้อง", Material = "CeramicTiles", Color = Color3.fromRGB(226, 222, 214), Price = 40 },
		{ Id = "Carpet", Name = "พรม", Material = "Carpet", Color = Color3.fromRGB(150, 60, 60), Price = 35 },
		{ Id = "Brick", Name = "อิฐปูพื้น", Material = "Pavement", Color = Color3.fromRGB(170, 120, 96), Price = 25 },
		{ Id = "Marble", Name = "หินอ่อน", Material = "Marble", Color = Color3.fromRGB(232, 230, 226), Price = 60 },
	},
	Roof = {
		{ Id = "Tin", Name = "สังกะสี", Material = "CorrodedMetal", Color = Color3.fromRGB(150, 156, 160), Price = 10 },
		{ Id = "Tile", Name = "กระเบื้องดินเผา", Material = "ClayRoofTiles", Variant = "TS_RoofTile", VariantAvg = { 150, 98, 87 }, Color = Color3.fromRGB(164, 96, 76), Price = 30 },
		{ Id = "Shingle", Name = "แผ่นมุง", Material = "RoofShingles", Color = Color3.fromRGB(92, 96, 104), Price = 25 },
		{ Id = "Concrete", Name = "ดาดฟ้าปูน", Material = "Concrete", Color = Color3.fromRGB(180, 178, 172), Price = 15 },
	},
}

-- สีทา (index 1..N) · 0 = สีเดิมของวัสดุ
local Palette: { Color3 } = {
	Color3.fromRGB(245, 243, 236), -- ขาว
	Color3.fromRGB(236, 214, 170), -- ครีม
	Color3.fromRGB(241, 196, 92), -- เหลือง
	Color3.fromRGB(232, 140, 80), -- ส้ม
	Color3.fromRGB(205, 82, 72), -- แดง
	Color3.fromRGB(236, 150, 170), -- ชมพู
	Color3.fromRGB(150, 110, 190), -- ม่วง
	Color3.fromRGB(86, 136, 206), -- ฟ้า
	Color3.fromRGB(110, 190, 200), -- เขียวมิ้นต์
	Color3.fromRGB(110, 168, 96), -- เขียว
	Color3.fromRGB(120, 86, 60), -- น้ำตาล
	Color3.fromRGB(128, 130, 136), -- เทา
	Color3.fromRGB(52, 54, 60), -- ดำ
}

local StyleById: { [string]: { [string]: Style } } = {}
for target, list in Styles do
	StyleById[target] = {}
	for _, style in list do
		StyleById[target][style.Id] = style
	end
end

BuildConfig.Styles = Styles
BuildConfig.Palette = Palette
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

function BuildConfig.ValidColorIndex(colorIndex: any): boolean
	return type(colorIndex) == "number" and colorIndex == math.floor(colorIndex) and colorIndex >= 0 and colorIndex <= #Palette
end

-- ห้องเริ่มต้น: ผนังรอบ StartCells ประตูใหญ่ช่องกลางด้านหน้า หน้าต่างสองข้าง
--   key ของขอบ: "h:i,j" = ขอบแนวนอน (ตามแกน X) ที่เส้น z = j จากมุม i ถึง i+1
--               "v:i,j" = ขอบแนวตั้ง (ตามแกน Z) ที่เส้น x = i จากมุม j ถึง j+1
local StarterWalls: { [string]: string } = {}
for i = StartCells.MinX, StartCells.MaxX do
	StarterWalls[("h:%d,%d"):format(i, StartCells.MinZ)] = "Wall"
	StarterWalls[("h:%d,%d"):format(i, StartCells.MaxZ + 1)] = "Wall"
end
for j = StartCells.MinZ, StartCells.MaxZ do
	StarterWalls[("v:%d,%d"):format(StartCells.MinX, j)] = "Wall"
	StarterWalls[("v:%d,%d"):format(StartCells.MaxX + 1, j)] = "Wall"
end
StarterWalls[("h:%d,%d"):format(8, StartCells.MinZ)] = "BigDoor"
StarterWalls[("h:%d,%d"):format(StartCells.MinX, StartCells.MinZ)] = "Window"
StarterWalls[("h:%d,%d"):format(StartCells.MaxX, StartCells.MinZ)] = "Window"

local ById: { [string]: BuildItem } = {}
for _, item in Items do
	ById[item.Id] = item
end

BuildConfig.Items = Items
BuildConfig.ById = ById
BuildConfig.StarterWalls = StarterWalls

function BuildConfig.Get(id: any): BuildItem?
	return if type(id) == "string" then ById[id] else nil
end

-- ราคาผนังแต่ละแบบ (ใช้ตอนทุบคืนเงิน)
function BuildConfig.PriceOf(kind: string): number
	local item = ById[kind]
	return if item then item.Price else 0
end

return BuildConfig
