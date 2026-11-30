-- StructureBuilder: สร้างโมเดลผนัง 1 ช่วง (Wall / Door / BigDoor / Window), พื้น 1 ช่อง, หลังคา 1 ช่อง และเสามุม
-- ใช้ทั้ง server (ของจริง) และ client (เงาตอนลาก / รูปในแผง)
--
-- โมเดลผนังที่ได้: จุดกำเนิด = กลางขอบ ระดับพื้นดิน, แกน X = แนวผนัง ยาว CellSize, สองฝั่ง = ±Z
--   ชิ้น "Wall" (เฉพาะ Kind = Wall) คือผิวที่ติดกรอบรูปได้
--   "DoorClear" (ประตู) = กล่องล่องหนตรงช่องประตู ห้ามวางของขวาง
-- หน้าตา (แบบ + สี) มาจาก BuildConfig.Styles / Palette: styleId = Id ของแบบ, colorIndex = 0 (สีเดิม) หรือ 1..N

local BuildConfig = require(script.Parent.Parent.Config.BuildConfig)

local StructureBuilder = {}

local function material(name: string, fallback: Enum.Material): Enum.Material
	local ok, result = pcall(function()
		return (Enum.Material :: any)[name]
	end)
	return if ok and result then result else fallback
end

local M = {
	Wood = material("Wood", Enum.Material.SmoothPlastic),
	Glass = material("Glass", Enum.Material.SmoothPlastic),
}

local TRIM_COLOR = Color3.fromRGB(122, 92, 66)
local GLASS_COLOR = Color3.fromRGB(190, 220, 235)
local CEILING_COLOR = Color3.fromRGB(236, 232, 224)
local CEILING_MATERIAL = Enum.Material.SmoothPlastic

local CELL = BuildConfig.CellSize
local T = BuildConfig.WallThickness
local TOP = BuildConfig.FloorTop + BuildConfig.WallHeight -- ความสูงยอดผนังจากพื้นดิน

type Look = { Color: Color3, Material: Enum.Material, Variant: string }

-- MaterialVariant มีสีในลายเอง: สีชิ้น = สีเป้าหมาย / สีเฉลี่ยของลาย (แบบเดียวกับ MapTools.BuildingKit2)
local function compensate(color: Color3, avg: { number }?): Color3
	if not avg then
		return color
	end
	return Color3.new(
		math.min(1, color.R * 255 / avg[1]),
		math.min(1, color.G * 255 / avg[2]),
		math.min(1, color.B * 255 / avg[3])
	)
end

-- แบบ + สี → สี/วัสดุที่ใช้ทาชิ้นส่วน
local function look(target: string, styleId: string?, colorIndex: number?): Look
	local style = BuildConfig.ResolveStyle(target, styleId)
	return {
		Color = compensate(BuildConfig.ResolveColor(style, colorIndex), style.VariantAvg),
		Material = material(style.Material, Enum.Material.SmoothPlastic),
		Variant = style.Variant or "",
	}
end
StructureBuilder.Look = look

local function paint(p: BasePart, l: Look)
	p.Color = l.Color
	p.Material = l.Material
	p.MaterialVariant = l.Variant
end
StructureBuilder.Paint = paint

local function part(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, mat: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = mat
	p.Parent = parent
	return p
end

-- กล่องแนวผนังจาก y0 ถึง y1 ระหว่าง x0..x1 (ส่วนที่ทาสีได้ ติด attribute Paintable)
local function slab(model: Model, name: string, x0: number, x1: number, y0: number, y1: number, l: Look)
	local p = part(model, name, Vector3.new(x1 - x0, y1 - y0, T), CFrame.new((x0 + x1) / 2, (y0 + y1) / 2, 0), l.Color, l.Material)
	p.MaterialVariant = l.Variant
	p:SetAttribute("Paintable", true)
	return p
end

local function trim(model: Model, size: Vector3, cframe: CFrame)
	local p = part(model, "Trim", size, cframe, TRIM_COLOR, M.Wood)
	p.CanCollide = false
	p.CanQuery = false
	p.CastShadow = false
	return p
end

local function cap(model: Model, x0: number, x1: number)
	-- ครอบทับยอดผนัง (ยื่นขึ้นพ้นผิวบนผนัง ไม่ให้ผิวซ้อนกันจนสีขาวโผล่)
	trim(model, Vector3.new(x1 - x0, 0.3, T + 0.2), CFrame.new((x0 + x1) / 2, TOP + 0.1, 0))
end

local builders = {}

function builders.Wall(model: Model, l: Look)
	slab(model, "Wall", -CELL / 2, CELL / 2, 0, TOP, l)
	-- บัวล่างสองฝั่ง
	for _, side in { -1, 1 } do
		trim(model, Vector3.new(CELL, 0.5, 0.15), CFrame.new(0, BuildConfig.FloorTop + 0.25, side * (T / 2 + 0.075)))
	end
	cap(model, -CELL / 2, CELL / 2)
end

local function door(model: Model, l: Look, size)
	local w, h = size.Width, BuildConfig.FloorTop + size.Height
	slab(model, "Jamb", -CELL / 2, -w / 2, 0, TOP, l)
	slab(model, "Jamb", w / 2, CELL / 2, 0, TOP, l)
	slab(model, "Header", -w / 2, w / 2, h, TOP, l)
	-- กรอบประตูไม้
	for _, x in { -w / 2 + 0.15, w / 2 - 0.15 } do
		trim(model, Vector3.new(0.3, h - BuildConfig.FloorTop, T + 0.2), CFrame.new(x, (h + BuildConfig.FloorTop) / 2, 0))
	end
	trim(model, Vector3.new(w, 0.3, T + 0.2), CFrame.new(0, h - 0.15, 0))
	cap(model, -CELL / 2, CELL / 2)

	local clear = part(model, "DoorClear", Vector3.new(w - 0.4, size.Height, 6), CFrame.new(0, BuildConfig.FloorTop + size.Height / 2, 0), l.Color, l.Material)
	clear.Transparency = 1
	clear.CanCollide = false
	clear.CastShadow = false
end

function builders.Door(model: Model, l: Look)
	door(model, l, BuildConfig.Doors.Door)
end

-- ประตูใหญ่: ช่องเปิดเกือบเต็มช่วงผนัง เหลือวงกบข้างละนิด
function builders.BigDoor(model: Model, l: Look)
	door(model, l, BuildConfig.Doors.BigDoor)
end

function builders.Window(model: Model, l: Look)
	local w = BuildConfig.DoorWidth
	local y0, y1 = BuildConfig.FloorTop + BuildConfig.WindowBottom, BuildConfig.FloorTop + BuildConfig.WindowTop
	slab(model, "Jamb", -CELL / 2, -w / 2, 0, TOP, l)
	slab(model, "Jamb", w / 2, CELL / 2, 0, TOP, l)
	slab(model, "Sill", -w / 2, w / 2, 0, y0, l)
	slab(model, "Header", -w / 2, w / 2, y1, TOP, l)
	local glass = part(model, "Glass", Vector3.new(w, y1 - y0, 0.15), CFrame.new(0, (y0 + y1) / 2, 0), GLASS_COLOR, M.Glass)
	glass.Transparency = 0.55
	glass.CastShadow = false
	-- กรอบ + กากบาท
	trim(model, Vector3.new(w + 0.4, 0.3, T + 0.5), CFrame.new(0, y0 - 0.1, 0))
	trim(model, Vector3.new(w, 0.25, T + 0.2), CFrame.new(0, y1 - 0.125, 0))
	trim(model, Vector3.new(0.2, y1 - y0, 0.3), CFrame.new(0, (y0 + y1) / 2, 0))
	trim(model, Vector3.new(w, 0.2, 0.3), CFrame.new(0, (y0 + y1) / 2, 0))
	cap(model, -CELL / 2, CELL / 2)
end

-- ผนัง 1 ช่วง (จุดกำเนิดที่ (0,0,0) ต้อง PivotTo ไปวางเอง)
function StructureBuilder.BuildSegment(kind: string, styleId: string?, colorIndex: number?): Model
	local l = look("Wall", styleId, colorIndex)
	local model = Instance.new("Model")
	model.Name = kind
	local builder = builders[kind] or builders.Wall
	builder(model, l)
	model:SetAttribute("Kind", kind)
	model:SetAttribute("Style", BuildConfig.ResolveStyle("Wall", styleId).Id)
	model:SetAttribute("Color", colorIndex or 0)
	-- Pivot อยู่ที่กลางขอบระดับพื้นดิน
	model.WorldPivot = CFrame.new()
	return model
end

-- พื้น 1 ช่อง (ผิวบน = FloorTop) ต้องตั้ง CFrame เอง
function StructureBuilder.BuildFloor(name: string, styleId: string?, colorIndex: number?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = Vector3.new(CELL, BuildConfig.FloorThickness, CELL)
	StructureBuilder.ApplyFloor(p, styleId, colorIndex)
	return p
end

function StructureBuilder.ApplyFloor(p: BasePart, styleId: string?, colorIndex: number?)
	paint(p, look("Floor", styleId, colorIndex))
	p:SetAttribute("Style", BuildConfig.ResolveStyle("Floor", styleId).Id)
	p:SetAttribute("Color", colorIndex or 0)
end

-- หลังคา 1 ช่อง: จุดกำเนิด = กลางช่องระดับพื้นดิน
--   open = ด้านที่ไม่มีหลังคาข้าง ๆ { ["-X"]=true, ["+X"]=true, ["-Z"]=true, ["+Z"]=true } → มีไม้ปิดขอบด้านนั้น
function StructureBuilder.BuildRoof(styleId: string?, colorIndex: number?, open: { [string]: boolean }): Model
	local l = look("Roof", styleId, colorIndex)
	local model = Instance.new("Model")
	model.Name = "Roof"
	local thick = BuildConfig.RoofThickness
	local y = BuildConfig.RoofBottom + thick / 2
	local slabPart = part(model, "RoofSlab", Vector3.new(CELL, thick, CELL), CFrame.new(0, y, 0), l.Color, l.Material)
	slabPart.MaterialVariant = l.Variant
	slabPart.CastShadow = false -- ในร้านยังสว่างแม้มีหลังคา
	slabPart:SetAttribute("Paintable", true)
	-- ฝ้าเพดานสีเรียบใต้หลังคา (มองจากในร้านไม่เห็นลายกระเบื้อง/สังกะสี)
	local ceiling = part(model, "Ceiling", Vector3.new(CELL, 0.05, CELL), CFrame.new(0, BuildConfig.RoofBottom - 0.025, 0), CEILING_COLOR, CEILING_MATERIAL)
	ceiling.CanCollide = false
	ceiling.CanQuery = false
	ceiling.CastShadow = false

	local fasciaH, fasciaT = thick + 0.3, 0.25
	local half = CELL / 2 + fasciaT / 2
	local sides = {
		["-X"] = CFrame.new(-half, y, 0) * CFrame.Angles(0, math.pi / 2, 0),
		["+X"] = CFrame.new(half, y, 0) * CFrame.Angles(0, math.pi / 2, 0),
		["-Z"] = CFrame.new(0, y, -half),
		["+Z"] = CFrame.new(0, y, half),
	}
	for side, cf in sides do
		if open[side] then
			local f = trim(model, Vector3.new(CELL, fasciaH, fasciaT), cf)
			f.Name = "Fascia"
		end
	end
	-- มุมนอก: สองด้านที่ติดกันเปิดทั้งคู่ → เติมเสาเล็กปิดมุม
	for _, sx in { "-X", "+X" } do
		for _, sz in { "-Z", "+Z" } do
			if open[sx] and open[sz] then
				local x = if sx == "-X" then -half else half
				local z = if sz == "-Z" then -half else half
				trim(model, Vector3.new(fasciaT, fasciaH, fasciaT), CFrame.new(x, y, z)).Name = "FasciaCorner"
			end
		end
	end
	model:SetAttribute("Style", BuildConfig.ResolveStyle("Roof", styleId).Id)
	model:SetAttribute("Color", colorIndex or 0)
	model.WorldPivot = CFrame.new()
	return model
end

function StructureBuilder.BuildPost(): Part
	local size = BuildConfig.PostSize
	local p = Instance.new("Part")
	p.Name = "Post"
	p.Anchored = true
	p.CanTouch = false
	p.CanQuery = false
	p.Size = Vector3.new(size, TOP + 0.3, size)
	p.Color = TRIM_COLOR
	p.Material = M.Wood
	return p
end

-- โมเดลไว้โชว์ในแผง (ViewportFrame)
function StructureBuilder.BuildPreview(kind: string): Model
	if kind == "Land" then
		local model = Instance.new("Model")
		local floor = StructureBuilder.BuildFloor("Floor")
		floor.CFrame = CFrame.new(0, BuildConfig.FloorThickness / 2, 0)
		floor.Parent = model
		model.WorldPivot = CFrame.new()
		return model
	elseif kind == "Roof" then
		return StructureBuilder.BuildRoof("Tile", 0, { ["-X"] = true, ["+X"] = true, ["-Z"] = true, ["+Z"] = true })
	elseif kind == "Paint" then
		-- ผนัง 3 สีเรียงกัน
		local model = Instance.new("Model")
		for i, colorIndex in { 5, 3, 8 } do
			local segment = StructureBuilder.BuildSegment("Wall", "Plaster", colorIndex)
			segment:PivotTo(CFrame.new((i - 2) * CELL, 0, 0))
			segment.Parent = model
		end
		model.WorldPivot = CFrame.new()
		return model
	end
	return StructureBuilder.BuildSegment(kind)
end

return StructureBuilder
