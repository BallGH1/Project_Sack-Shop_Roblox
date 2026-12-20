-- StructureBuilder: สร้างโมเดลผนัง 1 ช่วง (ผนัง / ประตู / หน้าต่าง / รั้ว ทุกชนิดใน BuildConfig.Items), พื้น 1 ช่อง, หลังคา 1 ช่อง และเสามุม
-- ใช้ทั้ง server (ของจริง) และ client (เงาตอนลาก / รูปในแผง)
--
-- โมเดลผนังที่ได้: จุดกำเนิด = กลางขอบ ระดับพื้นดิน, แกน X = แนวผนัง ยาว CellSize, สองฝั่ง = ±Z
--   ชนิดที่ติดของได้ดู BuildConfig.CanHang · ซี่/บาน/ของประดับไม่ชน ใช้กล่องล่องหน (collider) แทน ให้ลูกค้าหาทางเดินได้เร็ว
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

type Look = { Color: Color3, Material: Enum.Material, Variant: string, Transparency: number, Reflectance: number, Second: Color3?, Tint: Color3? }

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
		Transparency = style.Transparency or 0,
		Reflectance = style.Reflectance or 0,
		Second = style.Second,
		Tint = BuildConfig.Palette[colorIndex or 0], -- สีที่ผู้เล่นเลือกเอง (nil = สีเดิม) ใช้กับรั้ว/กรอบเหล็ก
	}
end
StructureBuilder.Look = look

local function paint(p: BasePart, l: Look)
	p.Color = l.Color
	p.Material = l.Material
	p.MaterialVariant = l.Variant
	p.Transparency = l.Transparency
	p.Reflectance = l.Reflectance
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
	p.Reflectance = l.Reflectance
	p:SetAttribute("Paintable", true)
	return p
end

-- ชิ้นประดับ: ไม่ชน ไม่รับคลิก ไม่มีเงา
local function detail(model: Model, name: string, size: Vector3, cframe: CFrame, color: Color3, mat: Enum.Material): Part
	local p = part(model, name, size, cframe, color, mat)
	p.CanCollide = false
	p.CanQuery = false
	p.CastShadow = false
	return p
end

-- กล่องล่องหนกันเดินทะลุ + รับคลิก
local function collider(model: Model, x0: number, x1: number, height: number, thickness: number)
	local p = part(model, "Collider", Vector3.new(x1 - x0, height, thickness), CFrame.new((x0 + x1) / 2, height / 2, 0), TRIM_COLOR, M.Wood)
	p.Transparency = 1
	p.CastShadow = false
end

local function pane(model: Model, x0: number, x1: number, y0: number, y1: number, color: Color3?, transparency: number?): Part
	local glass = part(model, "Glass", Vector3.new(x1 - x0, y1 - y0, 0.15), CFrame.new((x0 + x1) / 2, (y0 + y1) / 2, 0), color or GLASS_COLOR, M.Glass)
	glass.Transparency = transparency or 0.55
	glass.CastShadow = false
	return glass
end

-- กรอบสี่เหลี่ยมรอบช่อง (4 ชิ้น)
local function frame(model: Model, x0: number, x1: number, y0: number, y1: number, w: number, depth: number, color: Color3, mat: Enum.Material)
	local cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
	detail(model, "Frame", Vector3.new(x1 - x0, w, depth), CFrame.new(cx, y1 - w / 2, 0), color, mat)
	detail(model, "Frame", Vector3.new(x1 - x0, w, depth), CFrame.new(cx, y0 + w / 2, 0), color, mat)
	detail(model, "Frame", Vector3.new(w, y1 - y0, depth), CFrame.new(x0 + w / 2, cy, 0), color, mat)
	detail(model, "Frame", Vector3.new(w, y1 - y0, depth), CFrame.new(x1 - w / 2, cy, 0), color, mat)
end

-- มุมสามเหลี่ยมในช่องเปิด (right = มุมขวา, top = มุมบน)
local function cornerFill(model: Model, x: number, y: number, size: number, right: boolean, top: boolean, l: Look)
	local w = Instance.new("WedgePart")
	w.Name = "Corner"
	w.Anchored = true
	w.CanTouch = false
	w.Size = Vector3.new(T, size, size)
	w.CFrame = CFrame.new(x, y, 0) * CFrame.Angles(0, if right then math.pi / 2 else -math.pi / 2, 0) * CFrame.Angles(0, 0, if top then math.pi else 0)
	w.Color, w.Material, w.MaterialVariant, w.Reflectance = l.Color, l.Material, l.Variant, l.Reflectance
	w:SetAttribute("Paintable", true)
	w.Parent = model
end

-- ผนังที่มีช่องเปิด x0..x1, y0..y1 (ชิ้นที่ความสูง/กว้าง 0 ข้ามไป)
local function holed(model: Model, l: Look, x0: number, x1: number, y0: number, y1: number)
	local half = CELL / 2
	if x0 > -half then
		slab(model, "Jamb", -half, x0, 0, TOP, l)
	end
	if x1 < half then
		slab(model, "Jamb", x1, half, 0, TOP, l)
	end
	if y0 > 0 then
		slab(model, "Sill", x0, x1, 0, y0, l)
	end
	if y1 < TOP then
		slab(model, "Header", x0, x1, y1, TOP, l)
	end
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

local HALF = CELL / 2
local FLOOR = BuildConfig.FloorTop
local LOW = FLOOR + BuildConfig.LowHeight
local METAL = material("Metal", Enum.Material.SmoothPlastic)
local NEON = Enum.Material.Neon
local FABRIC = Enum.Material.SmoothPlastic
local DARK_WOOD = Color3.fromRGB(92, 62, 44)
local IRON = Color3.fromRGB(48, 50, 56)
local GOLD = Color3.fromRGB(212, 168, 70)

local function solid(model: Model, l: Look)
	slab(model, "Wall", -HALF, HALF, 0, TOP, l)
	cap(model, -HALF, HALF)
end

local function skirting(model: Model)
	-- บัวล่างสองฝั่ง
	for _, side in { -1, 1 } do
		trim(model, Vector3.new(CELL, 0.5, 0.15), CFrame.new(0, FLOOR + 0.25, side * (T / 2 + 0.075)))
	end
end

---------------------------------------------------------------------
-- ผนัง
---------------------------------------------------------------------

function builders.Wall(model: Model, l: Look)
	solid(model, l)
	skirting(model)
end

function builders.HalfWall(model: Model, l: Look)
	slab(model, "Wall", -HALF, HALF, 0, LOW, l)
	trim(model, Vector3.new(CELL, 0.3, T + 0.4), CFrame.new(0, LOW + 0.1, 0))
end

function builders.StripeWall(model: Model, l: Look)
	solid(model, l)
	skirting(model)
	-- ลายทาง: สีเดียวกับผนังแต่เข้ม/อ่อนกว่า เข้ากันทุกสี
	local h, s, v = l.Color:ToHSV()
	local stripe = Color3.fromHSV(h, math.clamp(s * 1.25, 0, 1), if v > 0.45 then v * 0.78 else math.min(1, v * 1.5 + 0.08))
	for _, side in { -1, 1 } do
		for i = 0, 3 do
			detail(model, "Stripe", Vector3.new(1.1, BuildConfig.WallHeight - 0.5, 0.04), CFrame.new(-3.75 + i * 2.5, FLOOR + 0.5 + (BuildConfig.WallHeight - 0.5) / 2, side * (T / 2 + 0.02)), stripe, Enum.Material.SmoothPlastic)
		end
	end
end

function builders.WainscotWall(model: Model, l: Look)
	solid(model, l)
	for _, side in { -1, 1 } do
		local z = side * (T / 2 + 0.05)
		detail(model, "Wainscot", Vector3.new(CELL, 4.2, 0.1), CFrame.new(0, FLOOR + 2.1, z), DARK_WOOD, material("WoodPlanks", M.Wood))
		trim(model, Vector3.new(CELL, 0.3, 0.2), CFrame.new(0, FLOOR + 4.3, side * (T / 2 + 0.1)))
	end
end

function builders.PanelWall(model: Model, l: Look)
	solid(model, l)
	skirting(model)
	local light = l.Color:Lerp(Color3.new(1, 1, 1), 0.28)
	for _, side in { -1, 1 } do
		for _, x in { -2.2, 2.2 } do
			detail(model, "PanelEdge", Vector3.new(3.8, 9.6, 0.08), CFrame.new(x, FLOOR + 6, side * (T / 2 + 0.04)), light, Enum.Material.SmoothPlastic)
			local inner = detail(model, "Panel", Vector3.new(3.3, 9.1, 0.04), CFrame.new(x, FLOOR + 6, side * (T / 2 + 0.1)), l.Color, l.Material)
			inner.MaterialVariant = l.Variant
		end
	end
end

function builders.SlatWall(model: Model, l: Look)
	solid(model, l)
	for _, side in { -1, 1 } do
		for i = 0, 6 do
			detail(model, "Slat", Vector3.new(0.7, BuildConfig.WallHeight, 0.25), CFrame.new(-4.2 + i * 1.4, FLOOR + BuildConfig.WallHeight / 2, side * (T / 2 + 0.125)), Color3.fromRGB(176, 130, 86), M.Wood)
		end
	end
end

function builders.GlassBlockWall(model: Model, l: Look)
	local color = l.Tint or Color3.fromRGB(196, 226, 226)
	local glass = part(model, "GlassBlock", Vector3.new(CELL, TOP, T - 0.2), CFrame.new(0, TOP / 2, 0), color, M.Glass)
	glass.Transparency = 0.25
	glass.CastShadow = false
	local line = Color3.fromRGB(232, 236, 236)
	for _, x in { -HALF + 0.1, -2.5, 0, 2.5, HALF - 0.1 } do
		detail(model, "Grout", Vector3.new(0.2, TOP, T), CFrame.new(x, TOP / 2, 0), line, Enum.Material.SmoothPlastic)
	end
	for _, y in { 2.5, 5, 7.5, 10 } do
		detail(model, "Grout", Vector3.new(CELL, 0.2, T), CFrame.new(0, y, 0), line, Enum.Material.SmoothPlastic)
	end
	cap(model, -HALF, HALF)
end

---------------------------------------------------------------------
-- ประตู
---------------------------------------------------------------------

-- ผนังเจาะช่องประตู + กล่องล่องหนห้ามวางของขวาง  framed = มีวงกบไม้
local function door(model: Model, l: Look, kind: string, framed: boolean): (number, number)
	local size = BuildConfig.Doors[kind]
	local w, h = size.Width, FLOOR + size.Height
	holed(model, l, -w / 2, w / 2, 0, h)
	if framed then
		for _, x in { -w / 2 + 0.15, w / 2 - 0.15 } do
			trim(model, Vector3.new(0.3, h - FLOOR, T + 0.2), CFrame.new(x, (h + FLOOR) / 2, 0))
		end
		trim(model, Vector3.new(w, 0.3, T + 0.2), CFrame.new(0, h - 0.15, 0))
	end
	cap(model, -HALF, HALF)

	local clear = part(model, "DoorClear", Vector3.new(w - 0.4, size.Height, 6), CFrame.new(0, FLOOR + size.Height / 2, 0), l.Color, l.Material)
	clear.Transparency = 1
	clear.CanCollide = false
	clear.CastShadow = false
	return w, h
end

function builders.Door(model: Model, l: Look)
	door(model, l, "Door", true)
end

-- ประตูใหญ่: ช่องเปิดเกือบเต็มช่วงผนัง เหลือวงกบข้างละนิด
function builders.BigDoor(model: Model, l: Look)
	door(model, l, "BigDoor", true)
end

function builders.Arch(model: Model, l: Look)
	local w, h = door(model, l, "Arch", false)
	for _, right in { false, true } do
		cornerFill(model, (if right then 1 else -1) * (w / 2 - 0.9), h - 0.9, 1.8, right, true, l)
	end
end

function builders.SaloonDoor(model: Model, l: Look)
	local w = door(model, l, "SaloonDoor", true)
	for _, side in { -1, 1 } do
		-- บานเปิดแง้มเข้าด้านใน
		local leaf = CFrame.new(side * (w / 2 - 0.3), FLOOR + 3.9, 0) * CFrame.Angles(0, side * math.rad(58), 0) * CFrame.new(-side * 1, 0, 0)
		detail(model, "Leaf", Vector3.new(2, 3.4, 0.2), leaf, Color3.fromRGB(150, 100, 62), M.Wood)
		for i = -1, 1 do
			detail(model, "Louver", Vector3.new(1.5, 0.2, 0.3), leaf * CFrame.new(0, i * 0.9, 0), DARK_WOOD, M.Wood)
		end
	end
end

function builders.NorenDoor(model: Model, l: Look)
	local w, h = door(model, l, "NorenDoor", true)
	detail(model, "Rod", Vector3.new(w, 0.16, 0.16), CFrame.new(0, h - 0.6, -T / 2 - 0.15), DARK_WOOD, M.Wood)
	local color = l.Tint or Color3.fromRGB(38, 62, 110)
	for i = 0, 3 do
		local x = -w / 2 + (i + 0.5) * w / 4
		detail(model, "Cloth", Vector3.new(w / 4 - 0.08, 2, 0.06), CFrame.new(x, h - 1.65, -T / 2 - 0.15), color, FABRIC)
	end
	local dot = detail(model, "Crest", Vector3.new(0.04, 1.1, 1.1), CFrame.new(0, h - 1.6, -T / 2 - 0.2) * CFrame.Angles(0, math.pi / 2, 0), Color3.fromRGB(245, 240, 228), FABRIC)
	dot.Shape = Enum.PartType.Cylinder
end

function builders.ShutterDoor(model: Model, l: Look)
	local w, h = door(model, l, "ShutterDoor", false)
	local steel = Color3.fromRGB(150, 156, 164)
	detail(model, "ShutterBox", Vector3.new(w + 0.6, 1.5, 1.6), CFrame.new(0, h + 0.75, 0), steel, METAL)
	for i = 0, 1 do
		detail(model, "ShutterSlat", Vector3.new(w - 0.2, 0.34, 0.2), CFrame.new(0, h - 0.2 - i * 0.4, 0), steel:Lerp(Color3.new(0, 0, 0), i * 0.15), METAL)
	end
	for _, x in { -w / 2 + 0.1, w / 2 - 0.1 } do
		detail(model, "Rail", Vector3.new(0.2, h - FLOOR, 0.5), CFrame.new(x, (h + FLOOR) / 2, 0), Color3.fromRGB(96, 100, 108), METAL)
	end
end

function builders.GlassDoor(model: Model, l: Look)
	local size = BuildConfig.Doors.GlassDoor
	local w, h = size.Width, FLOOR + size.Height
	local outer, top = 4.4, FLOOR + 10.4
	holed(model, l, -outer, outer, 0, top)
	for _, side in { -1, 1 } do
		local a, b = side * w / 2, side * outer
		pane(model, math.min(a, b), math.max(a, b), FLOOR, h)
		detail(model, "Mullion", Vector3.new(0.3, h - FLOOR, T + 0.1), CFrame.new(side * w / 2, (h + FLOOR) / 2, 0), IRON, METAL)
	end
	pane(model, -outer, outer, h, top)
	frame(model, -outer, outer, FLOOR, top, 0.3, T + 0.2, IRON, METAL)
	detail(model, "Transom", Vector3.new(outer * 2, 0.3, T + 0.1), CFrame.new(0, h, 0), IRON, METAL)
	cap(model, -HALF, HALF)
	local clear = part(model, "DoorClear", Vector3.new(w - 0.4, size.Height, 6), CFrame.new(0, FLOOR + size.Height / 2, 0), l.Color, l.Material)
	clear.Transparency = 1
	clear.CanCollide = false
	clear.CastShadow = false
end

function builders.NeonDoor(model: Model, l: Look)
	local w, h = door(model, l, "NeonDoor", false)
	local color = l.Tint or Color3.fromRGB(255, 90, 160)
	for _, side in { -1, 1 } do
		local z = side * (T / 2 + 0.1)
		for _, x in { -w / 2 - 0.25, w / 2 + 0.25 } do
			detail(model, "Neon", Vector3.new(0.18, h - FLOOR + 0.3, 0.18), CFrame.new(x, (h + FLOOR) / 2 + 0.15, z), color, NEON)
		end
		local topTube = detail(model, "Neon", Vector3.new(w + 0.68, 0.18, 0.18), CFrame.new(0, h + 0.3, z), color, NEON)
		local light = Instance.new("PointLight")
		light.Color = color
		light.Range = 14
		light.Brightness = 1
		light.Parent = topTube
	end
end

---------------------------------------------------------------------
-- หน้าต่าง
---------------------------------------------------------------------

local WY0, WY1 = FLOOR + BuildConfig.WindowBottom, FLOOR + BuildConfig.WindowTop

local function window(model: Model, l: Look, x0: number, x1: number, y0: number, y1: number, cross: boolean)
	holed(model, l, x0, x1, y0, y1)
	pane(model, x0, x1, y0, y1)
	local w, cx = x1 - x0, (x0 + x1) / 2
	trim(model, Vector3.new(w + 0.4, 0.3, T + 0.5), CFrame.new(cx, y0 - 0.1, 0))
	trim(model, Vector3.new(w, 0.25, T + 0.2), CFrame.new(cx, y1 - 0.125, 0))
	if cross then
		trim(model, Vector3.new(0.2, y1 - y0, 0.3), CFrame.new(cx, (y0 + y1) / 2, 0))
		trim(model, Vector3.new(w, 0.2, 0.3), CFrame.new(cx, (y0 + y1) / 2, 0))
	end
	cap(model, -HALF, HALF)
end

function builders.Window(model: Model, l: Look)
	window(model, l, -2.5, 2.5, WY0, WY1, true)
end

function builders.SmallWindow(model: Model, l: Look)
	window(model, l, -2, 2, FLOOR + 7, FLOOR + 9.6, false)
end

function builders.WideWindow(model: Model, l: Look)
	window(model, l, -4.1, 4.1, WY0, WY1, false)
	for _, x in { -1.4, 1.4 } do
		trim(model, Vector3.new(0.2, WY1 - WY0, 0.3), CFrame.new(x, (WY0 + WY1) / 2, 0))
	end
end

function builders.TwinWindow(model: Model, l: Look)
	local y0, y1 = FLOOR + 1.6, FLOOR + 10
	slab(model, "Jamb", -HALF, -3.6, 0, TOP, l)
	slab(model, "Jamb", -0.6, 0.6, 0, TOP, l)
	slab(model, "Jamb", 3.6, HALF, 0, TOP, l)
	for _, side in { -1, 1 } do
		local x0, x1 = math.min(side * 0.6, side * 3.6), math.max(side * 0.6, side * 3.6)
		slab(model, "Sill", x0, x1, 0, y0, l)
		slab(model, "Header", x0, x1, y1, TOP, l)
		pane(model, x0, x1, y0, y1)
		trim(model, Vector3.new(3.2, 0.3, T + 0.5), CFrame.new(side * 2.1, y0 - 0.1, 0))
		trim(model, Vector3.new(3, 0.2, 0.3), CFrame.new(side * 2.1, FLOOR + 7, 0))
	end
	cap(model, -HALF, HALF)
end

function builders.RoundWindow(model: Model, l: Look)
	local r, cy = 2.8, FLOOR + 6.2
	holed(model, l, -r, r, cy - r, cy + r)
	pane(model, -r, r, cy - r, cy + r)
	for _, right in { false, true } do
		for _, top in { false, true } do
			cornerFill(model, (if right then 1 else -1) * (r - 0.8), cy + (if top then 1 else -1) * (r - 0.8), 1.6, right, top, l)
		end
	end
	trim(model, Vector3.new(0.2, r * 2, 0.3), CFrame.new(0, cy, 0))
	trim(model, Vector3.new(r * 2, 0.2, 0.3), CFrame.new(0, cy, 0))
	cap(model, -HALF, HALF)
end

function builders.LouverWindow(model: Model, l: Look)
	window(model, l, -2, 2, WY0, WY1, true)
	local color = l.Tint and l.Tint:Lerp(Color3.new(0, 0, 0), 0.35) or Color3.fromRGB(72, 110, 98)
	for _, side in { -1, 1 } do
		for _, z in { -1, 1 } do
			local base = CFrame.new(side * 3, (WY0 + WY1) / 2, z * (T / 2 + 0.08))
			detail(model, "Shutter", Vector3.new(1.7, WY1 - WY0, 0.16), base, color, M.Wood)
			for i = -1, 1 do
				detail(model, "ShutterLine", Vector3.new(1.3, 0.12, 0.06), base * CFrame.new(0, i * 1.4, z * 0.1), color:Lerp(Color3.new(1, 1, 1), 0.25), M.Wood)
			end
		end
	end
end

function builders.AwningWindow(model: Model, l: Look)
	window(model, l, -3, 3, WY0, WY1, true)
	-- กันสาดผ้าลายทาง ยื่นออกสองฝั่ง (ผนังวางหันด้านไหนก็ได้)
	local color = l.Tint or Color3.fromRGB(206, 78, 68)
	for _, side in { -1, 1 } do
		local base = CFrame.new(0, WY1 + 0.55, side * (T / 2 + 0.8)) * CFrame.Angles(side * math.rad(32), 0, 0)
		for i = 0, 5 do
			detail(model, "Awning", Vector3.new(1.16, 0.1, 1.9), base * CFrame.new(-2.9 + i * 1.16, 0, 0), if i % 2 == 0 then color else Color3.fromRGB(248, 242, 230), FABRIC)
		end
	end
end

function builders.ShopWindow(model: Model, l: Look)
	local y0, y1 = FLOOR + 1.4, FLOOR + 10.4
	holed(model, l, -4.4, 4.4, y0, y1)
	pane(model, -4.4, 4.4, y0, y1, nil, 0.7)
	frame(model, -4.4, 4.4, y0, y1, 0.3, T + 0.2, IRON, METAL)
	trim(model, Vector3.new(9.2, 0.3, T + 0.9), CFrame.new(0, y0 - 0.05, 0))
	cap(model, -HALF, HALF)
end

function builders.GlassWall(model: Model, l: Look)
	local color = l.Tint or IRON
	pane(model, -HALF, HALF, 0, TOP, nil, 0.7)
	frame(model, -HALF, HALF, 0, TOP, 0.35, 0.6, color, METAL)
	detail(model, "Mullion", Vector3.new(0.25, TOP, 0.5), CFrame.new(0, TOP / 2, 0), color, METAL)
	detail(model, "Mullion", Vector3.new(CELL, 0.25, 0.5), CFrame.new(0, FLOOR + 8.4, 0), color, METAL)
end

---------------------------------------------------------------------
-- รั้ว
---------------------------------------------------------------------

function builders.RanchFence(model: Model, l: Look)
	collider(model, -HALF, HALF, LOW, 0.5)
	local color = l.Tint or Color3.fromRGB(150, 108, 72)
	for _, y in { FLOOR + 1.3, FLOOR + 3 } do
		detail(model, "Rail", Vector3.new(CELL, 0.6, 0.3), CFrame.new(0, y, 0), color, M.Wood)
	end
	detail(model, "Stake", Vector3.new(0.5, LOW, 0.5), CFrame.new(0, LOW / 2, 0), color, M.Wood)
end

function builders.PicketFence(model: Model, l: Look)
	collider(model, -HALF, HALF, LOW, 0.5)
	local color = l.Tint or Color3.fromRGB(244, 240, 230)
	for _, y in { FLOOR + 1, FLOOR + 2.8 } do
		detail(model, "Rail", Vector3.new(CELL, 0.35, 0.2), CFrame.new(0, y, 0.15), color, M.Wood)
	end
	for i = 0, 7 do
		detail(model, "Picket", Vector3.new(0.75, 3.7 + (if i % 2 == 0 then 0.3 else 0), 0.2), CFrame.new(-4.2 + i * 1.2, FLOOR + (3.7 + (if i % 2 == 0 then 0.3 else 0)) / 2, -0.05), color, M.Wood)
	end
end

function builders.RopeFence(model: Model, l: Look)
	collider(model, -HALF, HALF, LOW - 0.4, 0.5)
	local rope = l.Tint or Color3.fromRGB(160, 34, 46)
	local stand = detail(model, "Stand", Vector3.new(0.3, 3.4, 0.3), CFrame.new(0, FLOOR + 1.7, 0), GOLD, METAL)
	stand.Reflectance = 0.1
	detail(model, "StandBase", Vector3.new(1.4, 0.2, 1.4), CFrame.new(0, FLOOR + 0.1, 0), GOLD, METAL)
	-- เชือกหย่อนสองช่วง (เส้นตรง 2 ท่อนต่อช่วง)
	for _, side in { -1, 1 } do
		for _, piece in { { 0, 3.2, 2.5, 2.3 }, { 2.5, 2.3, 5, 3.2 } } do
			local a, b = Vector3.new(side * piece[1], FLOOR + piece[2], 0), Vector3.new(side * piece[3], FLOOR + piece[4], 0)
			detail(model, "Rope", Vector3.new(0.3, 0.3, (a - b).Magnitude + 0.1), CFrame.lookAt((a + b) / 2, b), rope, FABRIC)
		end
	end
end

function builders.HedgeFence(model: Model, _l: Look)
	local hedge = part(model, "Hedge", Vector3.new(CELL, LOW - 0.4, 1.8), CFrame.new(0, (LOW - 0.4) / 2, 0), Color3.fromRGB(72, 128, 62), Enum.Material.SmoothPlastic)
	hedge.CastShadow = false
	for i = 0, 3 do
		detail(model, "Leaf", Vector3.new(2.2, 0.7, 2.1), CFrame.new(-3.7 + i * 2.5, LOW - 0.55, 0) * CFrame.Angles(0, i * 0.2 - 0.3, 0), if i % 2 == 0 then Color3.fromRGB(92, 150, 74) else Color3.fromRGB(82, 138, 68), Enum.Material.SmoothPlastic)
	end
end

function builders.IronFence(model: Model, l: Look)
	collider(model, -HALF, HALF, LOW, 0.4)
	local color = l.Tint or IRON
	for _, y in { FLOOR + 0.6, FLOOR + 3.2 } do
		detail(model, "Rail", Vector3.new(CELL, 0.2, 0.2), CFrame.new(0, y, 0), color, METAL)
	end
	for i = 0, 7 do
		local x = -4.375 + i * 1.25
		detail(model, "Bar", Vector3.new(0.16, 3.9, 0.16), CFrame.new(x, FLOOR + 1.95, 0), color, METAL)
		detail(model, "Tip", Vector3.new(0.32, 0.32, 0.32), CFrame.new(x, FLOOR + 4, 0) * CFrame.Angles(0, 0, math.pi / 4), if i % 2 == 0 then GOLD else color, METAL)
	end
end

function builders.FenceGate(model: Model, l: Look)
	local size = BuildConfig.Doors.FenceGate
	local w = size.Width
	local color = l.Tint or Color3.fromRGB(150, 108, 72)
	collider(model, -HALF, -w / 2, LOW, 0.5)
	collider(model, w / 2, HALF, LOW, 0.5)
	for _, side in { -1, 1 } do
		for _, y in { FLOOR + 1, FLOOR + 2.8 } do
			detail(model, "Rail", Vector3.new(HALF - w / 2, 0.4, 0.25), CFrame.new(side * (HALF + w / 2) / 2, y, 0), color, M.Wood)
		end
		detail(model, "GatePost", Vector3.new(0.6, LOW + 0.6, 0.6), CFrame.new(side * w / 2, (LOW + 0.6) / 2, 0), color, M.Wood)
		-- บานเปิดอ้าเข้าด้านใน
		local leaf = CFrame.new(side * w / 2, FLOOR + 1.9, 0) * CFrame.Angles(0, side * math.rad(75), 0) * CFrame.new(-side * 1.4, 0, 0)
		for _, y in { -1, 0, 1 } do
			detail(model, "Leaf", Vector3.new(2.6, 0.45, 0.2), leaf * CFrame.new(0, y, 0), color, M.Wood)
		end
	end
	local clear = part(model, "DoorClear", Vector3.new(w - 0.6, size.Height, 6), CFrame.new(0, FLOOR + size.Height / 2, 0), color, M.Wood)
	clear.Transparency = 1
	clear.CanCollide = false
	clear.CastShadow = false
end

-- ผนัง 1 ช่วง (จุดกำเนิดที่ (0,0,0) ต้อง PivotTo ไปวางเอง)
function StructureBuilder.BuildSegment(kind: string, styleId: string?, colorIndex: number?): Model
	styleId, colorIndex = BuildConfig.ClampLook(kind, styleId, colorIndex)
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
	local l = look("Floor", styleId, colorIndex)
	paint(p, l)
	p:ClearAllChildren()
	if l.Second then
		-- ตารางหมากรุก: ปูแผ่นสีที่สองทับครึ่งหนึ่งของช่องย่อย 4x4
		local size = CELL / 4
		for ix = 0, 3 do
			for iz = 0, 3 do
				if (ix + iz) % 2 == 0 then
					local t = part(p, "Check", Vector3.new(size, 0.04, size), p.CFrame * CFrame.new(-CELL / 2 + (ix + 0.5) * size, BuildConfig.FloorThickness / 2, -CELL / 2 + (iz + 0.5) * size), l.Second, l.Material)
					t.CanCollide = false
					t.CanQuery = false
					t.CastShadow = false
				end
			end
		end
	end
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
	slabPart.Transparency = l.Transparency
	slabPart.Reflectance = l.Reflectance
	slabPart.CastShadow = false -- ในร้านยังสว่างแม้มีหลังคา
	slabPart:SetAttribute("Paintable", true)
	-- ฝ้าเพดานสีเรียบใต้หลังคา (มองจากในร้านไม่เห็นลายกระเบื้อง/สังกะสี)
	if l.Transparency == 0 then -- หลังคากระจกไม่มีฝ้า มองเห็นฟ้า
		local ceiling = part(model, "Ceiling", Vector3.new(CELL, 0.05, CELL), CFrame.new(0, BuildConfig.RoofBottom - 0.025, 0), CEILING_COLOR, CEILING_MATERIAL)
		ceiling.CanCollide = false
		ceiling.CanQuery = false
		ceiling.CastShadow = false
	end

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

-- height = ความสูงจากพื้น (nil = เต็มผนัง) เสาของรั้ว/กำแพงเตี้ยจะเตี้ยและเล็กกว่า
function StructureBuilder.BuildPost(height: number?): Part
	local size = BuildConfig.PostSize
	local p = Instance.new("Part")
	p.Name = "Post"
	p.Anchored = true
	p.CanTouch = false
	p.CanQuery = false
	p.Size = if height then Vector3.new(size * 0.7, FLOOR + height + 0.5, size * 0.7) else Vector3.new(size, TOP + 0.3, size)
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
