-- FountainBuilder: น้ำพุกลางวงเวียน (Map.Roads.Roundabout) แทนอนุสาวรีย์เดิม
-- ทำตามแบบวงเวียนน้ำพุกลางเมืองหาดใหญ่ (ลานโมเสกวงกลม + สระโค้งไฟเหลือง + สระวงแหวน 2 ชั้น + อ่างดอกไม้ทองกลางวง)
--
-- รันใน Studio (Command Bar ตอน Edit) แล้วกด Save:
--   require(game.ServerScriptService.Server.Modules.FountainBuilder).Build()
-- รันซ้ำได้ (ลบน้ำพุเดิมแล้วสร้างใหม่) อนุสาวรีย์เดิมถูกย้ายไปเก็บที่ ServerStorage.Roundabout_Backup
--
-- องค์ประกอบ (จากขอบเข้าหากลาง):
--   ขอบลานเส้นขาว + ไฟเม็ดเล็กรอบวง → แถบเหรียญโมเสกวงกลมซ้อนกันรอบลาน
--   → สระโค้งสีเขียวไฟเหลือง (แยกเป็นช่วงตามทางเดินจากถนน) มีหัวฉีดตรงเรียงกลางสระ
--   → วงแหวนลายดาวบนลาน → สระวงแหวนชั้นนอก (กระเบื้องน้ำเงิน ขอบหินแกรนิตดำ หัวฉีดโค้ง)
--   → สระวงแหวนชั้นใน (ยกสูงขึ้น) → ลานก้อนกรวดแม่น้ำ
--   → อ่างน้ำพุรูปดอกไม้ 6 กลีบ ผนังกระเบื้องทอง หัวฉีดโค้งเข้ากลาง
--   → ชามน้ำพุกลางวง น้ำล้นขอบ + ลำน้ำพุ่งสูงตรงกลาง
-- ไฟสีทำบน client (FountainController) ผ่าน Tag "FountainShow"
--   Part ที่มี Attribute ShowLight = true → ไฟเหลืองอำพันเปลี่ยนโทนช้า ๆ (ShowOffset = เหลื่อมจังหวะ)
--   ParticleEmitter ที่มี Attribute ShowJet = "ring"/"inner"/"top"/"garden" → ปรับแรงฉีดเป็นจังหวะ

local ServerStorage = game:GetService("ServerStorage")
local CollectionService = game:GetService("CollectionService")

local FountainBuilder = {}

local TAU = math.pi * 2

local C = {
	White = Color3.fromRGB(246, 244, 238),
	Pave = Color3.fromRGB(190, 174, 170),
	PaveDark = Color3.fromRGB(104, 88, 90),
	Pink = Color3.fromRGB(214, 176, 168),
	Cream = Color3.fromRGB(236, 226, 204),
	Marble = Color3.fromRGB(236, 232, 222),
	MarbleDark = Color3.fromRGB(196, 188, 172),
	Navy = Color3.fromRGB(18, 34, 86),
	Navy2 = Color3.fromRGB(27, 52, 112),
	Black = Color3.fromRGB(28, 28, 32),
	GoldTile = Color3.fromRGB(214, 162, 62),
	GoldTile2 = Color3.fromRGB(238, 192, 92),
	Gold = Color3.fromRGB(230, 175, 60),
	Water = Color3.fromRGB(46, 132, 104),
	Pebble = Color3.fromRGB(74, 64, 58),
	Amber = Color3.fromRGB(255, 196, 80),
	Iron = Color3.fromRGB(40, 42, 48),
	Lamp = Color3.fromRGB(255, 230, 180),
}

local AXIS_Y = CFrame.Angles(0, 0, math.pi / 2) -- Cylinder แกน X → แกน Y (วางแบน/ตั้งตรง)

local function part(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material?, collide: boolean?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.CanCollide = collide ~= false
	p.CanTouch = false
	p.Parent = parent
	return p
end

-- ทรงกระบอกตั้งตรง (แผ่นกลม) สูง height กว้าง diameter จุดกลางที่ cframe
local function disc(parent: Instance, name: string, diameter: number, height: number, cframe: CFrame, color: Color3, material: Enum.Material?, collide: boolean?): Part
	local p = part(parent, name, Vector3.new(height, diameter, diameter), cframe * AXIS_Y, color, material, collide)
	p.Shape = Enum.PartType.Cylinder
	return p
end

local function ball(parent: Instance, name: string, diameter: number, cframe: CFrame, color: Color3, material: Enum.Material?): Part
	local p = part(parent, name, Vector3.one * diameter, cframe, color, material, false)
	p.Shape = Enum.PartType.Ball
	return p
end

-- ทรงรี (Sphere mesh ยืดตามขนาด Part)
local function ellipsoid(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material?): Part
	local p = part(parent, name, size, cframe, color, material, false)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = p
	return p
end

-- วงแหวน/ส่วนโค้ง (ต่อจากบล็อก) มุมวัดแบบ atan2(Z, X) ของโลก ฐานบล็อกอยู่ที่ระดับ center
local function ring(parent: Instance, name: string, center: CFrame, radius: number, width: number, height: number, color: Color3, material: Enum.Material?, segments: number?, fromAngle: number?, toAngle: number?, collide: boolean?, spanRadius: number?): { Part }
	local n = segments or math.max(16, math.floor(radius * 1.6))
	local a0 = fromAngle or 0
	local a1 = toAngle or TAU
	local step = (a1 - a0) / n
	local length = 2 * (spanRadius or radius) * math.tan(step / 2) + 0.05 -- spanRadius = ขอบนอกของแถบกว้าง ๆ (กันเกิดรอยต่อเป็นซี่)
	local made = {}
	for i = 0, n - 1 do
		local angle = a0 + (i + 0.5) * step
		local cf = center * CFrame.Angles(0, -angle, 0) * CFrame.new(radius, height / 2, 0)
		table.insert(made, part(parent, name, Vector3.new(width, height, length), cf, color, material, collide))
	end
	return made
end

-- ผนังกระเบื้อง 2 ชั้น สลับสีแบบตารางหมากรุก (เห็นเป็นลายกระเบื้อง)
local function tileWall(parent: Instance, name: string, center: CFrame, radius: number, thickness: number, height: number, colorA: Color3, colorB: Color3, material: Enum.Material, fromAngle: number, toAngle: number, segLen: number)
	local n = math.max(2, math.ceil((toAngle - fromAngle) * radius / segLen))
	local step = (toAngle - fromAngle) / n
	local length = 2 * radius * math.tan(step / 2) + 0.04
	for row = 0, 1 do
		for i = 0, n - 1 do
			local angle = fromAngle + (i + 0.5) * step
			local cf = center * CFrame.Angles(0, -angle, 0) * CFrame.new(radius, (row + 0.5) * height / 2, 0)
			part(parent, name, Vector3.new(thickness, height / 2 + 0.01, length), cf, if (i + row) % 2 == 0 then colorA else colorB, material)
		end
	end
end

local function light(parent: Instance, kind: string, range: number, brightness: number, color: Color3): Light
	local l = Instance.new(kind) :: any
	l.Range = range
	l.Brightness = brightness
	l.Color = color
	l.Shadows = false
	l.Parent = parent
	return l
end

local function waterSprite(): string
	return "rbxasset://textures/particles/smoke_main.dds" -- ก้อนนุ่ม ๆ ต่อกันเป็นสายน้ำ (sparkles จะเป็นจุดประ ๆ)
end

-- หัวฉีดน้ำ: Attachment หัน +Y ไปทาง direction แล้วใส่ ParticleEmitter
local function jet(parent: BasePart, name: string, worldPos: Vector3, direction: Vector3, props: { [string]: any }): ParticleEmitter
	local attachment = Instance.new("Attachment")
	attachment.Name = name
	local up = direction.Unit
	local right = if math.abs(up.Y) > 0.99 then Vector3.xAxis else up:Cross(Vector3.yAxis).Unit
	local back = right:Cross(up)
	attachment.Parent = parent -- ต้องใส่ parent ก่อน แล้วค่อยตั้ง WorldCFrame (ไม่งั้นตำแหน่งเพี้ยนซ้อนสองรอบ)
	attachment.WorldCFrame = CFrame.fromMatrix(worldPos, right, up, back)
	local e = Instance.new("ParticleEmitter")
	e.Name = "Water"
	e.EmissionDirection = Enum.NormalId.Top
	e.Texture = props.Texture or waterSprite()
	e.Color = ColorSequence.new(Color3.fromRGB(245, 250, 255), Color3.fromRGB(255, 232, 190))
	e.LightEmission = props.LightEmission or 0.4
	e.LightInfluence = 0.5
	e.Rate = props.Rate or 60
	e.Lifetime = props.Lifetime or NumberRange.new(1, 1.3)
	e.Speed = props.Speed or NumberRange.new(20)
	e.SpreadAngle = props.Spread or Vector2.new(2, 2)
	e.Acceleration = Vector3.new(0, -(props.Gravity or 40), 0)
	e.Drag = props.Drag or 0
	e.Size = props.Size or NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(0.6, 0.8), NumberSequenceKeypoint.new(1, 1.2) })
	e.Transparency = props.Transparency or NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.15), NumberSequenceKeypoint.new(0.75, 0.35), NumberSequenceKeypoint.new(1, 1) })
	e.Rotation = NumberRange.new(0, 360)
	e.RotSpeed = NumberRange.new(-60, 60)
	e.Parent = attachment
	if props.Show then
		e:SetAttribute("ShowJet", props.Show)
		e:SetAttribute("BaseRate", e.Rate)
		e:SetAttribute("ShowOffset", props.Offset or 0)
	end
	return e
end

-- ไฟที่เปลี่ยนโทนตามโชว์
local function showLight(p: BasePart, offset: number)
	p:SetAttribute("ShowLight", true)
	p:SetAttribute("ShowOffset", offset)
end

local FINE_SIZE = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.28), NumberSequenceKeypoint.new(0.6, 0.45), NumberSequenceKeypoint.new(1, 0.7) })

-- หมุดไฟเรืองเล็ก ๆ (ไฟประดับขอบ / ไฟใต้หัวฉีด)
local function glowDot(parent: Instance, cframe: CFrame, diameter: number, offset: number, withLight: boolean): Part
	local dot = disc(parent, "Glow", diameter, 0.08, cframe, C.Amber, Enum.Material.Neon, false)
	showLight(dot, offset)
	if withLight then
		light(dot, "PointLight", 9, 0.9, C.Amber)
	end
	return dot
end

-- ชามน้ำพุ น้ำล้นขอบลงมาเป็นม่าน
local function bowl(parent: Instance, center: CFrame, diameter: number, dropTo: number)
	local m = Instance.new("Model")
	m.Name = "Bowl"
	m.Parent = parent
	disc(m, "BowlBase", diameter * 0.55, 0.6, center * CFrame.new(0, -0.9, 0), C.MarbleDark, Enum.Material.Marble)
	disc(m, "Bowl", diameter, 0.7, center * CFrame.new(0, -0.35, 0), C.Marble, Enum.Material.Marble)
	ring(m, "BowlLip", center, diameter / 2 - 0.2, 0.45, 0.45, C.Marble, Enum.Material.Marble, 36)
	local water = disc(m, "BowlWater", diameter - 0.8, 0.12, center * CFrame.new(0, 0.18, 0), C.Water, Enum.Material.SmoothPlastic, false)
	water.Reflectance = 0.25
	-- ม่านน้ำล้นขอบ (แผ่นใสบาง ๆ รอบชาม)
	local n = 36
	local r = diameter / 2 + 0.05
	local height = math.max(dropTo, 0.5)
	for i = 0, n - 1 do
		local angle = (i + 0.5) / n * TAU
		local sheet = part(m, "Curtain", Vector3.new(0.05, height, 2 * r * math.tan(math.pi / n) + 0.05), center * CFrame.Angles(0, -angle, 0) * CFrame.new(r + 0.12, -height / 2 + 0.3, 0), Color3.fromRGB(215, 240, 255), Enum.Material.Glass, false)
		sheet.Transparency = 0.72
		sheet.CastShadow = false
		sheet.CanQuery = false
	end
	-- ลูกปัดทองรอบขอบชาม + กลีบนูนใต้ชาม
	for i = 0, 17 do
		local angle = (i + 0.5) / 18 * TAU
		ball(m, "RimBead", 0.55, center * CFrame.Angles(0, -angle, 0) * CFrame.new(diameter / 2 - 0.2, 0.45, 0), C.Gold, Enum.Material.Foil)
		ellipsoid(m, "Gadroon", Vector3.new(diameter * 0.26, 0.5, 0.75), center * CFrame.Angles(0, -angle, 0) * CFrame.new(diameter * 0.36, -0.7, 0) * CFrame.Angles(0, 0, math.rad(-18)), C.Marble, Enum.Material.Marble)
	end
	return m
end

-- โคมไฟเสาเหล็กหล่อ 2 ดวง
local function lampPost(parent: Instance, at: CFrame)
	local m = Instance.new("Model")
	m.Name = "LampPost"
	m.Parent = parent
	disc(m, "Base", 1.4, 0.8, at * CFrame.new(0, 0.4, 0), C.Iron, Enum.Material.Metal)
	disc(m, "Pole", 0.45, 9, at * CFrame.new(0, 5, 0), C.Iron, Enum.Material.Metal)
	part(m, "Arm", Vector3.new(3.2, 0.25, 0.25), at * CFrame.new(0, 9.2, 0), C.Iron, Enum.Material.Metal, false)
	for _, x in { -1.5, 1.5 } do
		disc(m, "Cap", 1, 0.25, at * CFrame.new(x, 9.15, 0), C.Iron, Enum.Material.Metal)
		local globe = ball(m, "Globe", 1.1, at * CFrame.new(x, 8.45, 0), C.Lamp, Enum.Material.Neon)
		light(globe, "PointLight", 18, 1, C.Lamp)
	end
	disc(m, "Finial", 0.3, 0.8, at * CFrame.new(0, 9.7, 0), C.Gold, Enum.Material.Metal)
	return m
end

---------------------------------------------------------------------
-- Build
---------------------------------------------------------------------

function FountainBuilder.Build()
	local roundabout = workspace:FindFirstChild("Roundabout", true)
	assert(roundabout, "FountainBuilder: ไม่พบ Roundabout ในแมพ")
	local lawn = roundabout:FindFirstChild("IslandLawn")
	assert(lawn and lawn:IsA("BasePart"), "FountainBuilder: ไม่พบ IslandLawn")

	-- อนุสาวรีย์เดิม → เก็บไว้
	local backup = ServerStorage:FindFirstChild("Roundabout_Backup")
	for _, name in { "Monument", "MonumentBase", "MonumentTop" } do
		local piece = roundabout:FindFirstChild(name)
		if piece then
			if not backup then
				backup = Instance.new("Folder")
				backup.Name = "Roundabout_Backup"
				backup.Parent = ServerStorage
			end
			piece.Parent = backup
		end
	end
	local old = roundabout:FindFirstChild("Fountain")
	if old then
		old:Destroy()
	end

	local radius = math.max(lawn.Size.Y, lawn.Size.Z) / 2
	local groundY = lawn.Position.Y + lawn.Size.X / 2 -- Cylinder นอน: ความหนาอยู่แกน X
	local C0 = CFrame.new(lawn.Position.X, groundY, lawn.Position.Z)
	local curbPart = roundabout:FindFirstChild("IslandCurb")
	local curbR = if curbPart and curbPart:IsA("BasePart") then math.max(curbPart.Size.Y, curbPart.Size.Z) / 2 else radius + 1.5

	-- ทิศถนนที่เข้าวงเวียน (จากทางม้าลาย)
	local roadAngles: { number } = {}
	local crosswalks = workspace:FindFirstChild("Crosswalks", true)
	if crosswalks then
		local buckets: { { sum: Vector2, n: number } } = {}
		for _, d in crosswalks:GetDescendants() do
			if d:IsA("BasePart") then
				local v = Vector2.new(d.Position.X - C0.X, d.Position.Z - C0.Z)
				if v.Magnitude < radius * 2.4 and v.Magnitude > radius then
					local found = false
					for _, b in buckets do
						if b.sum.Unit:Dot(v.Unit) > 0.94 then
							b.sum += v.Unit
							b.n += 1
							found = true
							break
						end
					end
					if not found then
						table.insert(buckets, { sum = v.Unit, n = 1 })
					end
				end
			end
		end
		for _, b in buckets do
			table.insert(roadAngles, math.atan2(b.sum.Y, b.sum.X))
		end
	end
	if #roadAngles == 0 then
		roadAngles = { 0, math.pi / 2, math.pi, -math.pi / 2 }
	end
	-- หมุนรอบ Y ด้วย -angle ให้ +X ชี้ไปทางมุมนั้น (angle = atan2(Z, X) ของโลก)
	local function dirCF(angle: number): CFrame
		return C0 * CFrame.Angles(0, -angle, 0)
	end

	local Y0 = 0.3 -- ผิวลานสูงกว่าสนามหญ้าเดิมเท่านี้
	local C1 = C0 * CFrame.new(0, Y0, 0)
	local function dir1(angle: number): CFrame
		return C1 * CFrame.Angles(0, -angle, 0)
	end

	local fountain = Instance.new("Model")
	fountain.Name = "Fountain"
	fountain.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	CollectionService:AddTag(fountain, "FountainShow")
	local function folder(name: string): Folder
		local f = Instance.new("Folder")
		f.Name = name
		f.Parent = fountain
		return f
	end

	-----------------------------------------------------------------
	-- 1) พื้นลานโมเสก: ขอบขาว + เส้นวงกลม + เหรียญลายวงกลมซ้อนรอบลาน + ลายดาว
	-----------------------------------------------------------------
	local plaza = folder("Plaza")
	disc(plaza, "Paving", curbR * 2, Y0, C0 * CFrame.new(0, Y0 / 2, 0), C.Pave, Enum.Material.Pavement)
	local function layer(name: string, r: number, y: number, color: Color3)
		disc(plaza, name, r * 2, 0.02, C0 * CFrame.new(0, y, 0), color, Enum.Material.Pavement, false)
	end
	layer("EdgeLine", curbR, 0.31, C.White)
	layer("Paving", curbR - 0.7, 0.33, C.Pave)
	layer("Outline", 45.85, 0.35, C.PaveDark)
	layer("Paving", 45.6, 0.37, C.Pave)
	layer("Outline", 27.05, 0.39, C.PaveDark)
	layer("Paving", 26.8, 0.41, C.Pave)

	-- เหรียญลายวงกลมซ้อน 34 เหรียญรอบขอบลาน
	local medallion = {
		{ 9.2, Color3.fromRGB(112, 92, 90) },
		{ 7.8, C.Pink },
		{ 6.4, Color3.fromRGB(112, 92, 90) },
		{ 5.0, C.Pink },
		{ 3.6, Color3.fromRGB(112, 92, 90) },
		{ 2.2, C.Pink },
	}
	for i = 0, 33 do
		local angle = (i + 0.5) / 34 * TAU
		for k, m in medallion do
			disc(plaza, "Medallion", m[1], 0.02, dirCF(angle) * CFrame.new(51.5, 0.35 + k * 0.02, 0), m[2], Enum.Material.Pavement, false)
		end
	end
	-- ลายดาว 8 แฉก 24 อันในวงแหวนระหว่างสระโค้งกับสระวงแหวน
	for i = 0, 23 do
		local angle = (i + 0.5) / 24 * TAU
		local at = dirCF(angle) * CFrame.new(30.5, 0, 0)
		disc(plaza, "StarRing", 6.6, 0.02, at * CFrame.new(0, 0.44, 0), C.Cream, Enum.Material.Pavement, false)
		disc(plaza, "StarDisc", 5.8, 0.02, at * CFrame.new(0, 0.46, 0), Color3.fromRGB(112, 92, 90), Enum.Material.Pavement, false)
		for k = 0, 1 do
			part(plaza, "StarRay", Vector3.new(4.2, 0.02, 4.2), at * CFrame.new(0, 0.48 + k * 0.02, 0) * CFrame.Angles(0, math.rad(45 * k), 0), C.Cream, Enum.Material.Pavement, false)
		end
		disc(plaza, "StarCore", 1.1, 0.02, at * CFrame.new(0, 0.53, 0), Color3.fromRGB(112, 92, 90), Enum.Material.Pavement, false)
	end
	-- ไฟเม็ดเล็กฝังขอบลาน 72 ดวง
	for i = 0, 71 do
		local angle = (i + 0.5) / 72 * TAU
		glowDot(plaza, dirCF(angle) * CFrame.new(curbR - 1.6, 0.36, 0), 0.7, i / 72, i % 4 == 0)
	end

	-----------------------------------------------------------------
	-- 2) สระโค้งรอบนอก (แยกเป็นช่วงตามทางเดินจากถนน) หัวฉีดเรียงกลางสระ
	-----------------------------------------------------------------
	local pools = folder("ArcPools")
	local POOL_IN, POOL_OUT = 35.0, 44.0
	local POOL_MID = (POOL_IN + POOL_OUT) / 2
	local GAP_HALF = 0.14
	local gaps: { number } = {}
	for _, a in roadAngles do
		table.insert(gaps, a % TAU)
	end
	table.sort(gaps)
	local gapList: { number } = {}
	for i, a in gaps do
		table.insert(gapList, a)
		local nextA = if i == #gaps then gaps[1] + TAU else gaps[i + 1]
		local span = nextA - a
		if span - 2 * GAP_HALF > 1.3 then
			table.insert(gapList, (a + span / 2) % TAU) -- ช่วงยาวเกินไป: แบ่งครึ่งด้วยทางเดินเพิ่ม
		end
	end
	table.sort(gapList)
	local arcs: { { From: number, To: number } } = {}
	for i, a in gapList do
		local nextA = if i == #gapList then gapList[1] + TAU else gapList[i + 1]
		table.insert(arcs, { From = a + GAP_HALF, To = nextA - GAP_HALF })
	end
	local lampAngles: { number } = {}
	for _, arc in arcs do
		local len = (arc.To - arc.From) * POOL_MID
		table.insert(lampAngles, (arc.From + arc.To) / 2)
		tileWall(pools, "ArcWall", C1, POOL_OUT + 0.4, 0.8, 1.6, C.Navy, C.Navy2, Enum.Material.Slate, arc.From, arc.To, 3.2)
		tileWall(pools, "ArcWall", C1, POOL_IN - 0.4, 0.8, 1.6, C.Navy, C.Navy2, Enum.Material.Slate, arc.From, arc.To, 3.2)
		ring(pools, "ArcCoping", C1 * CFrame.new(0, 1.6, 0), POOL_OUT + 0.4, 1.3, 0.25, C.Black, Enum.Material.Granite, math.max(4, math.ceil(len / 2.6)), arc.From, arc.To)
		ring(pools, "ArcCoping", C1 * CFrame.new(0, 1.6, 0), POOL_IN - 0.4, 1.3, 0.25, C.Black, Enum.Material.Granite, math.max(4, math.ceil(len / 2.6)), arc.From, arc.To)
		for _, edge in { arc.From, arc.To } do
			local ecf = dir1(edge)
			part(pools, "ArcEnd", Vector3.new(POOL_OUT - POOL_IN + 0.8, 1.6, 0.8), ecf * CFrame.new(POOL_MID, 0.8, 0), C.Navy, Enum.Material.Slate)
			part(pools, "ArcEndCoping", Vector3.new(POOL_OUT - POOL_IN + 1.6, 0.25, 1.3), ecf * CFrame.new(POOL_MID, 1.725, 0), C.Black, Enum.Material.Granite)
		end
		for _, w in ring(pools, "Water", C1 * CFrame.new(0, 0.9, 0), POOL_MID, POOL_OUT - POOL_IN, 0.15, C.Water, Enum.Material.SmoothPlastic, math.max(4, math.ceil(len / 2.2)), arc.From, arc.To, false, POOL_OUT) do
			w.Reflectance = 0.25
		end
		-- หัวฉีดตรงเรียงกลางสระ + ไฟเหลืองใต้หัวฉีด
		local count = math.max(2, math.floor(len / 7.5))
		for k = 0, count - 1 do
			local angle = arc.From + (k + 0.5) / count * (arc.To - arc.From)
			local at = dir1(angle) * CFrame.new(POOL_MID, 1.1, 0)
			local lamp = glowDot(pools, at, 0.9, angle / TAU, k % 2 == 0)
			jet(lamp, "ArcPoolJet", at.Position + Vector3.new(0, 0.1, 0), Vector3.yAxis, {
				Rate = 32,
				Speed = NumberRange.new(14.5, 15.5),
				Lifetime = NumberRange.new(0.85, 0.95),
				Gravity = 40,
				Spread = Vector2.new(3, 3),
				Size = FINE_SIZE,
				Show = "ring",
				Offset = angle / TAU,
			})
		end
	end

	-----------------------------------------------------------------
	-- 3) สระวงแหวน 2 ชั้น (ชั้นที่ 5 และ 4 นับจากยอด) กระเบื้องน้ำเงิน ขอบแกรนิตดำ
	-----------------------------------------------------------------
	local rings = folder("RingPools")
	local W1, W3, W4 = 26.0, 20.0, 14.0 -- รัศมีผนังนอก / ผนังกลาง (ใช้ร่วมกัน) / ผนังใน
	local H1, H3, H4 = 1.8, 2.6, 2.6
	for _, wall in { { W1, H1 }, { W3, H3 }, { W4, H4 } } do
		tileWall(rings, "RingWall", C1, wall[1], 0.8, wall[2], C.Navy, C.Navy2, Enum.Material.Slate, 0, TAU, 3.2)
		ring(rings, "RingCoping", C1 * CFrame.new(0, wall[2], 0), wall[1], 1.4, 0.25, C.Black, Enum.Material.Granite, math.floor(wall[1] * TAU / 2.6))
	end
	for _, w in ring(rings, "WaterA", C1 * CFrame.new(0, 1.1, 0), 23.0, 5.2, 0.1, C.Water, Enum.Material.SmoothPlastic, 72, nil, nil, false, 25.6) do
		w.Reflectance = 0.25
	end
	for _, w in ring(rings, "WaterB", C1 * CFrame.new(0, 1.9, 0), 17.0, 5.0, 0.1, C.Water, Enum.Material.SmoothPlastic, 54, nil, nil, false, 19.5) do
		w.Reflectance = 0.25
	end
	-- หมุดไฟบนขอบ
	for i = 0, 35 do
		local angle = (i + 0.5) / 36 * TAU
		glowDot(rings, dir1(angle) * CFrame.new(W3, H3 + 0.28, 0), 0.5, i / 36, false)
		glowDot(rings, dir1(angle) * CFrame.new(W4, H4 + 0.28, 0), 0.5, i / 36 + 0.5, false)
	end
	-- ชั้นที่ 5 (สระวงแหวนนอก): หัวฉีด 12 หัว พุ่งโค้งข้ามผนังกลางเข้าไปตกในชั้นที่ 4 / ชั้นที่ 4 ไม่มีหัวฉีด
	for i = 0, 11 do
		local angle = (i + 0.5) / 12 * TAU
		local cf = dir1(angle)
		local at = cf * CFrame.new(22.6, 1.25, 0)
		local lamp = glowDot(rings, at, 0.8, i / 12, i % 2 == 0)
		jet(lamp, "RingJet", at.Position + Vector3.new(0, 0.1, 0), (-cf.RightVector + Vector3.new(0, 1.73, 0)).Unit, {
			Rate = 70,
			Speed = NumberRange.new(15.7, 16.1), -- ระยะตก ~5.5 studs: ข้ามผนังกลาง (r=20) ไปตกกลางชั้นที่ 4 (r≈17)
			Lifetime = NumberRange.new(0.72, 0.8),
			Gravity = 40,
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(0.6, 0.6), NumberSequenceKeypoint.new(1, 0.9) }),
			Show = "ring",
			Offset = i / 12,
		})
	end

	-----------------------------------------------------------------
	-- 4) ชั้นที่ 3: สระน้ำรอบอ่างดอกไม้ (ก้อนกรวดใต้น้ำ ไม่มีหัวฉีด สปอตไลท์ 11 ดวงส่องเข้ากลาง)
	--    + ชั้นที่ 2: อ่างน้ำพุรูปดอกไม้ 6 กลีบ ผนังกระเบื้องทอง
	-----------------------------------------------------------------
	local lobes = folder("FlowerBasin")
	disc(lobes, "PebbleBed", W4 * 2 - 0.8, 1.3, C1 * CFrame.new(0, 0.65, 0), C.Pebble, Enum.Material.Pebble)
	local stoneRng = Random.new(5)
	for _ = 1, 44 do
		local angle = stoneRng:NextNumber(0, TAU)
		local r = stoneRng:NextNumber(11.9, 13.5)
		local tone = stoneRng:NextInteger(0, 40)
		ellipsoid(lobes, "Stone", Vector3.new(stoneRng:NextNumber(0.7, 1.4), stoneRng:NextNumber(0.4, 0.7), stoneRng:NextNumber(0.7, 1.4)), dir1(angle) * CFrame.new(r, 1.38, 0) * CFrame.Angles(0, stoneRng:NextNumber(0, 3), 0), Color3.fromRGB(70 + tone, 64 + tone, 58 + tone), Enum.Material.Pebble)
	end
	local moat = disc(lobes, "MoatWater", W4 * 2 - 0.8, 0.1, C1 * CFrame.new(0, 2.0, 0), Color3.fromRGB(38, 110, 86), Enum.Material.Glass, false)
	moat.Transparency = 0.3
	moat.Reflectance = 0.15
	moat.CanQuery = false
	-- สปอตไลท์ 11 ดวง: ตั้งชิดผนังด้านนอก เอียงขึ้นส่องผนังทองกลางวง
	for i = 0, 10 do
		local angle = (i + 0.5) / 11 * TAU
		local pos = (dir1(angle) * CFrame.new(W4 - 0.85, 2.15, 0)).Position
		local aim = CFrame.lookAt(pos, C1.Position + Vector3.new(0, 4.2, 0))
		local spot = Instance.new("Model")
		spot.Name = "Spotlight"
		spot.Parent = lobes
		disc(spot, "SpotBase", 0.9, 0.25, CFrame.new(pos - Vector3.new(0, 0.2, 0)), C.Black, Enum.Material.Metal)
		part(spot, "SpotHousing", Vector3.new(0.7, 0.7, 0.8), aim, C.Black, Enum.Material.Metal, false)
		local lens = part(spot, "SpotLens", Vector3.new(0.55, 0.55, 0.06), aim * CFrame.new(0, 0, -0.42), C.Amber, Enum.Material.Neon, false)
		showLight(lens, i / 11)
		local beam = light(lens, "SpotLight", 16, 3, C.Amber) :: SpotLight
		beam.Face = Enum.NormalId.Front
		beam.Angle = 45
	end

	local LOBES, RHO, ELL, LOBE_H = 6, 6.5, 5.2, 3.0
	local notchR = RHO * math.cos(math.pi / LOBES) + math.sqrt(ELL * ELL - (RHO * math.sin(math.pi / LOBES)) ^ 2)
	local theta0 = roadAngles[1]
	for i = 0, LOBES - 1 do
		local theta = theta0 + i / LOBES * TAU
		local center = C1 * CFrame.new(RHO * math.cos(theta), 0, RHO * math.sin(theta))
		-- ครึ่งมุมของส่วนโค้งนอกของกลีบ (วัดจากจุดแยกระหว่างกลีบ)
		local u = Vector2.new(math.cos(theta), math.sin(theta))
		local notch = Vector2.new(math.cos(theta + math.pi / LOBES), math.sin(theta + math.pi / LOBES)) * notchR
		local v = notch - u * RHO
		local alpha = math.atan2(math.abs(u.X * v.Y - u.Y * v.X), u:Dot(v))
		tileWall(lobes, "LobeWall", center, ELL, 0.8, LOBE_H, C.GoldTile, C.GoldTile2, Enum.Material.Foil, theta - alpha, theta + alpha, 0.9)
		local coping = ring(lobes, "LobeCoping", center * CFrame.new(0, LOBE_H, 0), ELL, 1.3, 0.25, C.Cream, Enum.Material.Marble, 18, theta - alpha, theta + alpha, nil, ELL + 0.65)
		light(coping[9], "PointLight", 26, 1.4, Color3.fromRGB(255, 205, 120))
		local lobeWater = disc(lobes, "LobeWater", (ELL - 0.4) * 2, 0.1, center * CFrame.new(0, 2.35, 0), C.Water, Enum.Material.SmoothPlastic, false)
		lobeWater.Reflectance = 0.25
		-- แถบไฟเรืองที่ผนังทอง
		local steps = 5
		for k = 0, steps - 1 do
			local a = theta - alpha * 0.8 + (k + 0.5) / steps * (alpha * 1.6)
			showLight(part(lobes, "WallGlow", Vector3.new(0.12, 0.3, 1.5), center * CFrame.Angles(0, -a, 0) * CFrame.new(ELL + 0.42, 2.2, 0), C.Amber, Enum.Material.Neon, false), i / LOBES + k * 0.05)
		end
		-- หัวฉีดโค้ง 1 หัวต่อกลีบ (รวม 6 หัว ตาม ref) พุ่งเข้าหาชามกลาง
		do
			local at = center * CFrame.new(math.cos(theta) * (ELL - 0.9), 2.5, math.sin(theta) * (ELL - 0.9))
			local toCenter = (C1.Position - at.Position) * Vector3.new(1, 0, 1)
			local offset = i / LOBES
			local lamp = glowDot(lobes, at, 0.8, offset, true)
			jet(lamp, "LobeJet", at.Position + Vector3.new(0, 0.1, 0), (toCenter.Unit + Vector3.new(0, 1.43, 0)).Unit, {
				Rate = 70,
				Speed = NumberRange.new(10.4, 10.8), -- ตกลงน้ำในอ่างดอกไม้ ก่อนถึงม่านน้ำของชามกลาง
				Lifetime = NumberRange.new(0.48, 0.55),
				Gravity = 40,
				Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(0.6, 0.6), NumberSequenceKeypoint.new(1, 0.9) }),
				Show = "garden",
				Offset = offset,
			})
		end
	end
	local centerWater = disc(lobes, "LobeWater", 9, 0.1, C1 * CFrame.new(0, 2.35, 0), C.Water, Enum.Material.SmoothPlastic, false)
	centerWater.Reflectance = 0.25

	-----------------------------------------------------------------
	-- 5) ชามน้ำพุกลางวง + ลำน้ำพุ่งสูงตรงกลาง
	-----------------------------------------------------------------
	local tower = folder("Centerpiece")
	disc(tower, "Foot", 7, 0.8, C1 * CFrame.new(0, 2.4, 0), C.MarbleDark, Enum.Material.Marble)
	disc(tower, "Pedestal", 4.4, 2.0, C1 * CFrame.new(0, 3.0, 0), C.Marble, Enum.Material.Marble)
	for _, y in { 2.2, 3.1, 3.9 } do
		disc(tower, "PedestalBand", 4.9, 0.22, C1 * CFrame.new(0, y, 0), C.Gold, Enum.Material.Foil, false)
	end
	bowl(tower, C1 * CFrame.new(0, 5.2, 0), 15, 2.8)
	-- ชั้นบนสุด: มีแค่ลำน้ำกลางลำเดียว (ตาม ref)
	local crown = disc(tower, "CrownLight", 1.0, 0.2, C1 * CFrame.new(0, 5.55, 0), Color3.fromRGB(255, 226, 150), Enum.Material.Neon, false)
	showLight(crown, 0)
	light(crown, "PointLight", 28, 1.6, Color3.fromRGB(255, 210, 130))
	jet(crown, "TopJet", crown.Position + Vector3.new(0, 0.2, 0), Vector3.yAxis, {
		Rate = 240,
		Speed = NumberRange.new(33, 36),
		Lifetime = NumberRange.new(1.6, 1.8),
		Gravity = 38,
		Spread = Vector2.new(3, 3),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.7), NumberSequenceKeypoint.new(0.6, 1.4), NumberSequenceKeypoint.new(1, 2.2) }),
		Show = "top",
	})

	-----------------------------------------------------------------
	-- 6) โคมไฟเสาเหล็กหล่อรอบลาน (กลางช่วงสระโค้งแต่ละช่วง)
	-----------------------------------------------------------------
	for _, angle in lampAngles do
		lampPost(plaza, dirCF(angle) * CFrame.new(47.4, 0.3, 0) * CFrame.Angles(0, math.pi / 2, 0))
	end

	fountain.Parent = roundabout
	return fountain
end

return FountainBuilder
