-- TailorShopBuilder: สร้างข้างในร้านเย็บผ้า (Map.Places.Tailor) ให้เดินเข้าไปได้ + จักรเย็บผ้าที่ใช้ซ่อมเสื้อ
--
-- รันครั้งเดียวใน Studio (Command Bar ตอน Edit) แล้วกด Save:
--   require(game.ServerScriptService.Server.Modules.TailorShopBuilder).Build()
-- รันซ้ำได้ (ลบของเดิมที่สคริปต์นี้สร้างแล้วสร้างใหม่) ตึกทึบเดิมถูกย้ายไปเก็บที่ ServerStorage.Tailor_Backup
--
-- ของที่ได้ (อยู่ใน Map.Places.Tailor.Building.Interior):
--   ผนัง/พื้น/เพดาน/ไฟ, หน้าร้านกระจก, เคาน์เตอร์ + ช่างตัดเสื้อ, โต๊ะตัดผ้า, ชั้นม้วนผ้า, ผนังหลอดด้าย,
--   หุ่นโชว์เสื้อ, จักรเย็บผ้า 4 ตัว (Model ชื่อ SewStation1..4 มี Attribute SewStation = true → SewService ใช้)

local ServerStorage = game:GetService("ServerStorage")

local TailorShopBuilder = {}

local WALL = 0.8
local C = {
	Exterior = Color3.fromRGB(235, 205, 210),
	Wallpaper = Color3.fromRGB(242, 228, 205),
	Wainscot = Color3.fromRGB(120, 78, 50),
	Floor = Color3.fromRGB(150, 104, 68),
	Ceiling = Color3.fromRGB(245, 240, 230),
	Trim = Color3.fromRGB(95, 60, 40),
	Wood = Color3.fromRGB(138, 92, 58),
	DarkWood = Color3.fromRGB(80, 52, 34),
	Iron = Color3.fromRGB(38, 38, 42),
	Gold = Color3.fromRGB(212, 170, 80),
	Chrome = Color3.fromRGB(200, 202, 208),
	Glass = Color3.fromRGB(190, 225, 245),
	Skin = Color3.fromRGB(224, 180, 140),
	Brass = Color3.fromRGB(190, 150, 70),
}
local FABRICS = {
	Color3.fromRGB(196, 60, 70),
	Color3.fromRGB(60, 110, 190),
	Color3.fromRGB(240, 200, 80),
	Color3.fromRGB(80, 160, 110),
	Color3.fromRGB(150, 90, 170),
	Color3.fromRGB(235, 140, 70),
	Color3.fromRGB(70, 70, 80),
	Color3.fromRGB(235, 230, 220),
	Color3.fromRGB(110, 170, 200),
	Color3.fromRGB(170, 120, 80),
}

local AXIS_Y = CFrame.Angles(0, 0, math.pi / 2) -- Cylinder: แกน X → Y (ตั้งตรง)
local AXIS_Z = CFrame.Angles(0, math.pi / 2, 0)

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

local function cylinder(parent: Instance, name: string, length: number, diameter: number, cframe: CFrame, color: Color3, material: Enum.Material?, collide: boolean?): Part
	local p = part(parent, name, Vector3.new(length, diameter, diameter), cframe, color, material, collide)
	p.Shape = Enum.PartType.Cylinder
	return p
end

local function ball(parent: Instance, name: string, diameter: number, cframe: CFrame, color: Color3, material: Enum.Material?): Part
	local p = part(parent, name, Vector3.one * diameter, cframe, color, material, false)
	p.Shape = Enum.PartType.Ball
	return p
end

local function model(parent: Instance, name: string): Model
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	return m
end

local function sign(parent: Instance, size: Vector3, cframe: CFrame, text: string, board: Color3, textColor: Color3, face: Enum.NormalId?): Part
	local p = part(parent, "Sign", size, cframe, board, Enum.Material.Wood, false)
	local gui = Instance.new("SurfaceGui")
	gui.Face = face or Enum.NormalId.Front
	gui.CanvasSize = Vector2.new(size.X * 60, size.Y * 60)
	gui.LightInfluence = 0.3
	gui.Parent = p
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.TextScaled = true
	label.Font = Enum.Font.GothamBlack
	label.TextColor3 = textColor
	label.Text = text
	label.Parent = gui
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0.04, 0)
	pad.PaddingRight = UDim.new(0.04, 0)
	pad.PaddingTop = UDim.new(0.1, 0)
	pad.PaddingBottom = UDim.new(0.1, 0)
	pad.Parent = label
	return p
end

---------------------------------------------------------------------
-- ของชิ้นใหญ่ (ทุกฟังก์ชันรับ cframe = จุดกลางบนพื้น, -Z = ด้านหน้าของชิ้นนั้น)
---------------------------------------------------------------------

-- จักรเย็บผ้าแบบโบราณ (ตัวดำลายทอง) บนโต๊ะขาเหล็กหล่อ + เก้าอี้ + โคมไฟ
local function sewStation(parent: Instance, name: string, at: CFrame, fabricColor: Color3): Model
	local m = model(parent, name)
	m:SetAttribute("SewStation", true)
	local topY = 3.2
	-- โต๊ะ
	part(m, "TableTop", Vector3.new(6, 0.3, 3.2), at * CFrame.new(0, topY, 0), C.Wood, Enum.Material.Wood)
	part(m, "TableEdge", Vector3.new(6.1, 0.12, 3.3), at * CFrame.new(0, topY - 0.2, 0), C.DarkWood, Enum.Material.Wood)
	for _, x in { -2.6, 2.6 } do
		part(m, "IronFrame", Vector3.new(0.25, topY - 0.3, 2.6), at * CFrame.new(x, (topY - 0.3) / 2, 0), C.Iron, Enum.Material.Metal)
		part(m, "IronFoot", Vector3.new(0.6, 0.2, 3), at * CFrame.new(x, 0.1, 0), C.Iron, Enum.Material.Metal)
		cylinder(m, "IronScroll", 0.3, 1.4, at * CFrame.new(x, 1.5, 0), C.Iron, Enum.Material.Metal, false)
	end
	part(m, "Treadle", Vector3.new(4.6, 0.12, 1.4), at * CFrame.new(0, 0.55, -0.2) * CFrame.Angles(math.rad(-8), 0, 0), C.Iron, Enum.Material.DiamondPlate, false)
	part(m, "Drawer", Vector3.new(1.6, 0.6, 0.1), at * CFrame.new(-1.8, topY - 0.55, -1.55), C.Wood, Enum.Material.Wood, false)
	ball(m, "DrawerKnob", 0.16, at * CFrame.new(-1.8, topY - 0.55, -1.62), C.Brass, Enum.Material.Metal)

	-- ตัวจักร (แขนยาวตามแกน X หัวเข็มอยู่ซ้าย ล้อมืออยู่ขวา)
	local base = at * CFrame.new(0.2, topY + 0.15, 0.2)
	part(m, "MachineBed", Vector3.new(3, 0.3, 1.4), base * CFrame.new(0, 0.15, 0), C.Iron, Enum.Material.SmoothPlastic, false)
	part(m, "Pillar", Vector3.new(0.7, 1.5, 0.9), base * CFrame.new(1.05, 1.05, 0.15), C.Iron, Enum.Material.SmoothPlastic, false)
	part(m, "Arm", Vector3.new(2.6, 0.6, 0.8), base * CFrame.new(0.1, 1.95, 0.15), C.Iron, Enum.Material.SmoothPlastic, false)
	cylinder(m, "ArmRound", 2.6, 0.62, base * CFrame.new(0.1, 2.2, 0.15), C.Iron, Enum.Material.SmoothPlastic, false)
	part(m, "Head", Vector3.new(0.7, 1.2, 0.8), base * CFrame.new(-1.05, 1.7, 0.15), C.Iron, Enum.Material.SmoothPlastic, false)
	part(m, "FacePlate", Vector3.new(0.05, 0.9, 0.6), base * CFrame.new(-1.42, 1.7, 0.15), C.Chrome, Enum.Material.Metal, false)
	-- ลายทอง
	part(m, "GoldStripe", Vector3.new(2.2, 0.06, 0.02), base * CFrame.new(0.1, 2.05, -0.26), C.Gold, Enum.Material.Metal, false)
	part(m, "GoldStripe", Vector3.new(0.02, 1.1, 0.5), base * CFrame.new(1.41, 1.1, 0.15), C.Gold, Enum.Material.Metal, false)
	part(m, "GoldBadge", Vector3.new(0.6, 0.3, 0.02), base * CFrame.new(0.3, 1.85, -0.26), C.Gold, Enum.Material.Metal, false)
	-- เข็ม + ตีนผี (client ขยับ Needle ขึ้นลงตอนเย็บ)
	part(m, "NeedleBar", Vector3.new(0.1, 0.35, 0.1), base * CFrame.new(-1.05, 0.95, -0.05), C.Chrome, Enum.Material.Metal, false)
	part(m, "Needle", Vector3.new(0.05, 0.4, 0.05), base * CFrame.new(-1.05, 0.62, -0.05), C.Chrome, Enum.Material.Metal, false)
	part(m, "PresserFoot", Vector3.new(0.3, 0.05, 0.25), base * CFrame.new(-1.05, 0.34, -0.05), C.Chrome, Enum.Material.Metal, false)
	-- ล้อมือ (หมุนรอบแกน X ตอนเย็บ)
	cylinder(m, "HandWheel", 0.2, 1, base * CFrame.new(1.55, 1.6, 0.15), C.Chrome, Enum.Material.Metal, false)
	cylinder(m, "WheelHub", 0.25, 0.3, base * CFrame.new(1.62, 1.6, 0.15), C.Iron, Enum.Material.Metal, false)
	-- หลอดด้ายบนแขน
	cylinder(m, "SpoolPin", 0.5, 0.05, base * CFrame.new(0.4, 2.6, 0.15) * AXIS_Y, C.Chrome, Enum.Material.Metal, false)
	cylinder(m, "Spool", 0.35, 0.3, base * CFrame.new(0.4, 2.65, 0.15) * AXIS_Y, fabricColor:Lerp(Color3.new(1, 1, 1), 0.2), Enum.Material.Fabric, false)
	cylinder(m, "SpoolCap", 0.04, 0.38, base * CFrame.new(0.4, 2.84, 0.15) * AXIS_Y, C.Wood, Enum.Material.Wood, false)
	-- ผ้าที่กำลังเย็บ
	part(m, "Fabric", Vector3.new(2.2, 0.04, 1.6), at * CFrame.new(-0.9, topY + 0.47, -0.2) * CFrame.Angles(0, math.rad(8), 0), fabricColor, Enum.Material.Fabric, false)
	-- ของบนโต๊ะ: กล่องหมอนเข็ม, กรรไกร, สายวัด
	ball(m, "PinCushion", 0.45, at * CFrame.new(2.3, topY + 0.3, -0.9), Color3.fromRGB(200, 60, 70), Enum.Material.Fabric)
	for i = 0, 4 do
		local angle = i * 1.2
		part(m, "Pin", Vector3.new(0.03, 0.3, 0.03), at * CFrame.new(2.3 + math.cos(angle) * 0.12, topY + 0.5, -0.9 + math.sin(angle) * 0.12), C.Chrome, Enum.Material.Metal, false)
	end
	part(m, "ScissorBlade", Vector3.new(0.9, 0.04, 0.08), at * CFrame.new(-2.3, topY + 0.18, 0.9) * CFrame.Angles(0, math.rad(20), 0), C.Chrome, Enum.Material.Metal, false)
	part(m, "ScissorBlade", Vector3.new(0.9, 0.04, 0.08), at * CFrame.new(-2.3, topY + 0.18, 0.9) * CFrame.Angles(0, math.rad(-10), 0), C.Chrome, Enum.Material.Metal, false)
	cylinder(m, "TapeRoll", 0.15, 0.5, at * CFrame.new(2.4, topY + 0.24, 0.8) * AXIS_Y, Color3.fromRGB(240, 210, 60), Enum.Material.SmoothPlastic, false)
	-- โคมไฟคอห่าน
	cylinder(m, "LampBase", 0.12, 0.6, at * CFrame.new(-2.4, topY + 0.21, 0.4) * AXIS_Y, C.Iron, Enum.Material.Metal, false)
	part(m, "LampNeck", Vector3.new(0.08, 1.6, 0.08), at * CFrame.new(-2.4, topY + 1, 0.4), C.Iron, Enum.Material.Metal, false)
	part(m, "LampArm", Vector3.new(1, 0.08, 0.08), at * CFrame.new(-1.95, topY + 1.8, 0.4), C.Iron, Enum.Material.Metal, false)
	local shade = cylinder(m, "LampShade", 0.45, 0.55, at * CFrame.new(-1.5, topY + 1.65, 0.4) * AXIS_Y, Color3.fromRGB(60, 120, 90), Enum.Material.Metal, false)
	local light = Instance.new("SpotLight")
	light.Face = Enum.NormalId.Left
	light.Angle = 70
	light.Range = 8
	light.Brightness = 1.5
	light.Color = Color3.fromRGB(255, 230, 190)
	light.Parent = shade
	-- เก้าอี้ฝั่งคนเย็บ
	cylinder(m, "StoolSeat", 0.25, 1.4, at * CFrame.new(0, 2.1, -2.7) * AXIS_Y, Color3.fromRGB(150, 50, 50), Enum.Material.Fabric)
	cylinder(m, "StoolPole", 2, 0.2, at * CFrame.new(0, 1, -2.7) * AXIS_Y, C.Chrome, Enum.Material.Metal, false)
	cylinder(m, "StoolFoot", 0.12, 1.1, at * CFrame.new(0, 0.06, -2.7) * AXIS_Y, C.Iron, Enum.Material.Metal, false)
	-- จุดวางปุ่ม E (ฝั่งคนเย็บ)
	local anchor = part(m, "PromptAnchor", Vector3.new(1, 1, 1), at * CFrame.new(0, 3.5, -1.8), C.Iron, nil, false)
	anchor.Transparency = 1
	anchor.CanQuery = false
	m.PrimaryPart = anchor
	return m
end

-- หุ่นโชว์เสื้อ (ตัวผ้าใบ + ขาตั้งไม้) ใส่เสื้อสีที่กำหนด
local function dressForm(parent: Instance, at: CFrame, garment: Color3?)
	local m = model(parent, "DressForm")
	cylinder(m, "Base", 0.2, 1.6, at * CFrame.new(0, 0.1, 0) * AXIS_Y, C.DarkWood, Enum.Material.Wood)
	cylinder(m, "Pole", 3.2, 0.18, at * CFrame.new(0, 1.7, 0) * AXIS_Y, C.Brass, Enum.Material.Metal)
	local body = garment or Color3.fromRGB(215, 200, 180)
	local material = if garment then Enum.Material.Fabric else Enum.Material.Fabric
	part(m, "Hips", Vector3.new(1.5, 0.8, 1.0), at * CFrame.new(0, 3.6, 0), body, material, false)
	part(m, "Waist", Vector3.new(1.2, 0.7, 0.85), at * CFrame.new(0, 4.3, 0), body, material, false)
	part(m, "Chest", Vector3.new(1.6, 1.1, 1.0), at * CFrame.new(0, 5.15, 0), body, material, false)
	part(m, "Shoulders", Vector3.new(1.9, 0.35, 0.9), at * CFrame.new(0, 5.8, 0), body, material, false)
	cylinder(m, "Neck", 0.5, 0.45, at * CFrame.new(0, 6.15, 0) * AXIS_Y, Color3.fromRGB(215, 200, 180), Enum.Material.Fabric, false)
	ball(m, "NeckCap", 0.4, at * CFrame.new(0, 6.45, 0), C.DarkWood, Enum.Material.Wood)
	if garment then
		-- แขนเสื้อสั้น + กระดุม
		for _, x in { -1, 1 } do
			part(m, "Sleeve", Vector3.new(0.5, 0.7, 0.8), at * CFrame.new(x * 1.05, 5.45, 0) * CFrame.Angles(0, 0, math.rad(-x * 12)), garment, Enum.Material.Fabric, false)
		end
		for i = 0, 2 do
			ball(m, "Button", 0.12, at * CFrame.new(0, 5.4 - i * 0.4, -0.52), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic)
		end
	else
		-- สายวัดพาดคอ
		part(m, "Tape", Vector3.new(0.12, 1.4, 0.05), at * CFrame.new(-0.45, 5.2, -0.52), Color3.fromRGB(240, 210, 60), Enum.Material.SmoothPlastic, false)
		part(m, "Tape", Vector3.new(0.12, 1.4, 0.05), at * CFrame.new(0.45, 5.2, -0.52), Color3.fromRGB(240, 210, 60), Enum.Material.SmoothPlastic, false)
	end
	return m
end

-- ช่างตัดเสื้อ (หุ่นบล็อก ยืนหลังเคาน์เตอร์ หันไปทาง -Z)
local function tailorNpc(parent: Instance, at: CFrame)
	local m = model(parent, "TailorNPC")
	local shirt = Color3.fromRGB(235, 232, 225)
	local vest = Color3.fromRGB(70, 60, 90)
	for _, x in { -0.5, 0.5 } do
		part(m, "Leg", Vector3.new(0.9, 3, 0.9), at * CFrame.new(x, 1.5, 0), Color3.fromRGB(60, 60, 70), Enum.Material.SmoothPlastic, false)
	end
	part(m, "Torso", Vector3.new(2, 2.2, 1), at * CFrame.new(0, 4.1, 0), shirt, Enum.Material.Fabric, false)
	part(m, "Vest", Vector3.new(2.04, 1.9, 1.04), at * CFrame.new(0, 3.95, 0), vest, Enum.Material.Fabric, false)
	part(m, "VestOpen", Vector3.new(0.5, 1.9, 0.05), at * CFrame.new(0, 3.95, -0.53), shirt, Enum.Material.Fabric, false)
	for _, x in { -1.45, 1.45 } do
		part(m, "Arm", Vector3.new(0.9, 2.2, 0.9), at * CFrame.new(x, 4.05, -0.2) * CFrame.Angles(math.rad(25), 0, 0), shirt, Enum.Material.Fabric, false)
		ball(m, "Hand", 0.75, at * CFrame.new(x, 3.0, -0.75), C.Skin, Enum.Material.SmoothPlastic)
	end
	part(m, "Head", Vector3.new(1.3, 1.3, 1.3), at * CFrame.new(0, 5.9, 0), C.Skin, Enum.Material.SmoothPlastic, false)
	part(m, "Hair", Vector3.new(1.36, 0.4, 1.36), at * CFrame.new(0, 6.6, 0.05), Color3.fromRGB(190, 190, 195), Enum.Material.SmoothPlastic, false)
	part(m, "HairBack", Vector3.new(1.36, 0.8, 0.3), at * CFrame.new(0, 6.15, 0.55), Color3.fromRGB(190, 190, 195), Enum.Material.SmoothPlastic, false)
	-- แว่น + ตา + หนวด
	for _, x in { -0.3, 0.3 } do
		cylinder(m, "Glass", 0.05, 0.38, at * CFrame.new(x, 6.0, -0.67) * AXIS_Z, Color3.fromRGB(200, 230, 255), Enum.Material.Glass, false).Transparency = 0.4
		ball(m, "Eye", 0.12, at * CFrame.new(x, 6.0, -0.64), Color3.fromRGB(30, 30, 30), Enum.Material.SmoothPlastic)
	end
	part(m, "GlassBridge", Vector3.new(0.22, 0.04, 0.04), at * CFrame.new(0, 6.02, -0.68), C.Gold, Enum.Material.Metal, false)
	part(m, "Mustache", Vector3.new(0.7, 0.14, 0.1), at * CFrame.new(0, 5.62, -0.66), Color3.fromRGB(190, 190, 195), Enum.Material.SmoothPlastic, false)
	-- สายวัดคล้องคอ
	for _, x in { -0.35, 0.35 } do
		part(m, "Tape", Vector3.new(0.14, 1.5, 0.05), at * CFrame.new(x, 4.4, -0.56), Color3.fromRGB(240, 210, 60), Enum.Material.SmoothPlastic, false)
	end
	local head = m:FindFirstChild("Head") :: BasePart
	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromOffset(170, 40)
	billboard.StudsOffset = Vector3.new(0, 1.6, 0)
	billboard.MaxDistance = 40
	billboard.LightInfluence = 0
	billboard.Parent = head
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.TextScaled = true
	label.Font = Enum.Font.GothamBold
	label.TextColor3 = Color3.fromRGB(255, 225, 150)
	label.TextStrokeTransparency = 0.3
	label.Text = "ลุงช่าง · ซ่อมที่จักรได้เลย"
	label.Parent = billboard
	return m
end

-- ชั้นม้วนผ้า (ติดผนัง) กว้าง width
local function fabricShelf(parent: Instance, at: CFrame, width: number, seed: number)
	local m = model(parent, "FabricShelf")
	local rng = Random.new(seed)
	for _, x in { -width / 2 + 0.2, width / 2 - 0.2 } do
		part(m, "Upright", Vector3.new(0.3, 8, 1.6), at * CFrame.new(x, 4, 0), C.DarkWood, Enum.Material.Wood)
	end
	for level = 0, 3 do
		local y = 0.9 + level * 2.1
		part(m, "Board", Vector3.new(width, 0.2, 1.6), at * CFrame.new(0, y, 0), C.Wood, Enum.Material.Wood)
		local x = -width / 2 + 0.75
		while x < width / 2 - 0.7 do
			local d = rng:NextNumber(0.75, 0.95)
			cylinder(m, "FabricBolt", 1.5, d, at * CFrame.new(x, y + 0.1 + d / 2, 0) * AXIS_Z, FABRICS[rng:NextInteger(1, #FABRICS)], Enum.Material.Fabric, false)
			x += d + 0.05
		end
	end
	return m
end

-- ผนังหลอดด้าย (บอร์ด + หมุดเรียงหลอดด้ายหลายสี) หันหน้าไป -Z
local function threadWall(parent: Instance, at: CFrame, width: number, height: number)
	local m = model(parent, "ThreadWall")
	part(m, "Board", Vector3.new(width, height, 0.3), at, Color3.fromRGB(196, 160, 110), Enum.Material.Wood, false)
	part(m, "Frame", Vector3.new(width + 0.4, height + 0.4, 0.2), at * CFrame.new(0, 0, 0.1), C.DarkWood, Enum.Material.Wood, false)
	local cols = math.floor(width / 0.6)
	local rows = math.floor(height / 0.8)
	for r = 0, rows - 1 do
		for c = 0, cols - 1 do
			local x = -width / 2 + 0.3 + c * (width - 0.6) / math.max(cols - 1, 1)
			local y = -height / 2 + 0.45 + r * (height - 0.9) / math.max(rows - 1, 1)
			local hue = ((c + r * 3) % cols) / cols
			cylinder(m, "Thread", 0.5, 0.34, at * CFrame.new(x, y, -0.32) * AXIS_Y, Color3.fromHSV(hue, 0.65, 0.9), Enum.Material.Fabric, false)
			cylinder(m, "ThreadCap", 0.05, 0.4, at * CFrame.new(x, y + 0.27, -0.32) * AXIS_Y, Color3.fromRGB(235, 225, 205), Enum.Material.Wood, false)
		end
	end
	return m
end

local function ceilingLamp(parent: Instance, at: CFrame, drop: number)
	local m = model(parent, "CeilingLamp")
	part(m, "Cord", Vector3.new(0.08, drop, 0.08), at * CFrame.new(0, -drop / 2, 0), C.Iron, Enum.Material.SmoothPlastic, false)
	local shade = cylinder(m, "Shade", 0.9, 2.2, at * CFrame.new(0, -drop - 0.35, 0) * AXIS_Y, Color3.fromRGB(40, 90, 70), Enum.Material.Metal, false)
	ball(m, "Bulb", 0.7, at * CFrame.new(0, -drop - 0.8, 0), Color3.fromRGB(255, 235, 190), Enum.Material.Neon)
	local light = Instance.new("PointLight")
	light.Range = 24
	light.Brightness = 1.1
	light.Color = Color3.fromRGB(255, 225, 180)
	light.Shadows = false
	light.Parent = shade
	return m
end

-- ผนังที่มีช่องเปิด (ประตู/หน้าต่าง) ตามแกน X ของ frame
--   openings = { {x0, x1, y0, y1, glass?} } (y = ความสูงจากพื้น)
local function wallWithOpenings(parent: Instance, frame: CFrame, width: number, height: number, openings)
	local xs = { -width / 2, width / 2 }
	for _, o in openings do
		table.insert(xs, o[1])
		table.insert(xs, o[2])
	end
	table.sort(xs)
	for i = 1, #xs - 1 do
		local x0, x1 = xs[i], xs[i + 1]
		if x1 - x0 > 0.01 then
			local mid = (x0 + x1) / 2
			local opening
			for _, o in openings do
				if mid > o[1] and mid < o[2] then
					opening = o
				end
			end
			local function piece(y0: number, y1: number)
				if y1 - y0 > 0.01 then
					part(parent, "Wall", Vector3.new(x1 - x0, y1 - y0, WALL), frame * CFrame.new(mid, (y0 + y1) / 2, 0), C.Exterior, Enum.Material.Concrete)
				end
			end
			if opening then
				piece(0, opening[3])
				piece(opening[4], height)
				if opening[5] then
					local glass = part(parent, "WindowGlass", Vector3.new(x1 - x0, opening[4] - opening[3], 0.2), frame * CFrame.new(mid, (opening[3] + opening[4]) / 2, 0), C.Glass, Enum.Material.Glass)
					glass.Transparency = 0.7
				end
			else
				piece(0, height)
			end
		end
	end
	-- กรอบไม้รอบช่องเปิด
	for _, o in openings do
		local w, h = o[2] - o[1], o[4] - o[3]
		local cx, cy = (o[1] + o[2]) / 2, (o[3] + o[4]) / 2
		for _, side in { -1, 1 } do
			part(parent, "Frame", Vector3.new(0.35, h + 0.35, WALL + 0.25), frame * CFrame.new(cx + side * (w / 2 + 0.05), cy, 0), C.Trim, Enum.Material.Wood)
		end
		part(parent, "Frame", Vector3.new(w + 0.8, 0.35, WALL + 0.25), frame * CFrame.new(cx, o[4] + 0.12, 0), C.Trim, Enum.Material.Wood)
		if o[3] > 0.1 then
			part(parent, "Sill", Vector3.new(w + 0.8, 0.3, WALL + 0.8), frame * CFrame.new(cx, o[3] - 0.1, 0), C.Trim, Enum.Material.Wood)
		end
		if o[5] then
			-- เส้นแบ่งกระจก
			part(parent, "Mullion", Vector3.new(0.2, h, 0.3), frame * CFrame.new(cx, cy, 0), C.Trim, Enum.Material.Wood)
		end
	end
end

---------------------------------------------------------------------
-- Build
---------------------------------------------------------------------

function TailorShopBuilder.Build()
	local place = workspace:FindFirstChild("Tailor", true)
	assert(place, "TailorShopBuilder: ไม่พบ Tailor ในแมพ (Map.Places.Tailor)")
	local building = place:FindFirstChild("Building")
	local lot = place:FindFirstChild("Lot")
	assert(building and lot, "TailorShopBuilder: Tailor ต้องมี Building + Lot")

	-- ตึกทึบเดิม → เก็บไว้ที่ ServerStorage (ครั้งแรก) แล้วจำขนาด/ตำแหน่งไว้ใน Attribute ใช้ตอนรันซ้ำ
	local walls = building:FindFirstChild("Walls")
	local backup = ServerStorage:FindFirstChild("Tailor_Backup")
	if walls and walls:IsA("BasePart") then
		local door = building:FindFirstChild("Door")
		local front = if door and door:IsA("BasePart") then walls.CFrame:PointToObjectSpace(door.Position).Z else -1
		local shell = walls.CFrame * (if front > 0 then CFrame.Angles(0, math.pi, 0) else CFrame.new())
		place:SetAttribute("ShellCFrame", shell)
		place:SetAttribute("ShellSize", walls.Size)
		if not backup then
			backup = Instance.new("Folder")
			backup.Name = "Tailor_Backup"
			backup.Parent = ServerStorage
		end
		for _, child in walls:GetChildren() do
			if child:IsA("BillboardGui") then
				child.Parent = building:FindFirstChild("Roof") or building
			end
		end
		walls.Parent = backup
		if door then
			door.Parent = backup
		end
	end
	local shell = place:GetAttribute("ShellCFrame")
	local size = place:GetAttribute("ShellSize")
	assert(typeof(shell) == "CFrame" and typeof(size) == "Vector3", "TailorShopBuilder: ไม่พบขนาดตึกเดิม")

	local old = building:FindFirstChild("Interior")
	if old then
		old:Destroy()
	end
	local interior = Instance.new("Folder")
	interior.Name = "Interior"

	local W, D, H = size.X, size.Z, size.Y
	local lotTop = lot.Position.Y + lot.Size.Y / 2
	local floorY = (lotTop + 0.15) - (shell.Position.Y - H / 2) -- ความสูงพื้นจากก้นตึก
	local wallHeight = H
	-- frame ใหม่: กลางพื้นด้านใน ระดับผิวพื้น / -Z = หน้าร้าน (ทางเข้า)
	local F = shell * CFrame.new(0, -H / 2 + floorY, 0)
	local function at(x: number, y: number, z: number, yaw: number?): CFrame
		return F * CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(yaw or 0), 0)
	end
	local base = shell * CFrame.new(0, -H / 2, 0) -- ก้นตึก (ผนังเริ่มจากตรงนี้)
	local innerW, innerD = W - WALL * 2, D - WALL * 2
	local roomH = wallHeight - floorY

	-- โครงตึก
	local shellFolder = Instance.new("Folder")
	shellFolder.Name = "Shell"
	shellFolder.Parent = interior
	part(shellFolder, "Floor", Vector3.new(innerW, 0.5, innerD), at(0, -0.25, 0), C.Floor, Enum.Material.WoodPlanks)
	part(shellFolder, "Ceiling", Vector3.new(innerW, 0.3, innerD), base * CFrame.new(0, H - 0.15, 0), C.Ceiling, Enum.Material.SmoothPlastic)
	part(shellFolder, "WallBack", Vector3.new(W, H, WALL), base * CFrame.new(0, H / 2, D / 2 - WALL / 2), C.Exterior, Enum.Material.Concrete)
	for _, side in { -1, 1 } do
		part(shellFolder, "WallSide", Vector3.new(WALL, H, D), base * CFrame.new(side * (W / 2 - WALL / 2), H / 2, 0), C.Exterior, Enum.Material.Concrete)
	end
	-- ด้านหน้า: ประตูกลาง + หน้าต่างโชว์ 2 ข้าง (y นับจากก้นตึก)
	local doorW = 10
	local winY0, winY1 = floorY + 2, floorY + 9.5
	wallWithOpenings(shellFolder, base * CFrame.new(0, 0, -D / 2 + WALL / 2), W, H, {
		{ -doorW / 2, doorW / 2, floorY - 0.2, floorY + 9.5, false },
		{ -W / 2 + 4, -doorW / 2 - 4, winY0, winY1, true },
		{ doorW / 2 + 4, W / 2 - 4, winY0, winY1, true },
	})
	-- ผนังด้านใน: วอลเปเปอร์ + ไม้บุผนังส่วนล่าง + บัวพื้น
	local function cladding(cf: CFrame, length: number)
		part(shellFolder, "Wallpaper", Vector3.new(length, roomH - 3, 0.1), cf * CFrame.new(0, 3 + (roomH - 3) / 2, 0), C.Wallpaper, Enum.Material.Fabric, false)
		part(shellFolder, "Wainscot", Vector3.new(length, 3, 0.15), cf * CFrame.new(0, 1.5, 0), C.Wainscot, Enum.Material.WoodPlanks, false)
		part(shellFolder, "Rail", Vector3.new(length, 0.25, 0.3), cf * CFrame.new(0, 3, 0), C.Trim, Enum.Material.Wood, false)
	end
	cladding(at(0, 0, innerD / 2 - 0.05, 180), innerW)
	cladding(at(-innerW / 2 + 0.05, 0, 0, 90), innerD)
	cladding(at(innerW / 2 - 0.05, 0, 0, -90), innerD)
	-- พรมทางเข้า
	part(shellFolder, "DoorMat", Vector3.new(7, 0.05, 3.5), at(0, 0.03, -innerD / 2 + 2.5), Color3.fromRGB(140, 50, 50), Enum.Material.Fabric, false)
	-- ป้ายหน้าร้าน (เหนือประตู ด้านนอก)
	sign(shellFolder, Vector3.new(16, 2.6, 0.4), base * CFrame.new(0, floorY + 11.2, -D / 2 - 0.25), "ร้านเย็บผ้า · รับซ่อมเสื้อ", Color3.fromRGB(70, 45, 30), Color3.fromRGB(255, 225, 150))

	-- ไฟเพดาน
	local lamps = Instance.new("Folder")
	lamps.Name = "Lamps"
	lamps.Parent = interior
	for _, x in { -innerW / 3, 0, innerW / 3 } do
		for _, z in { -innerD / 4, innerD / 4 } do
			ceilingLamp(lamps, base * CFrame.new(x, H - 0.3, z), roomH - 9.5)
		end
	end

	local props = Instance.new("Folder")
	props.Name = "Props"
	props.Parent = interior

	-- ตู้โชว์หน้าร้าน: แท่น + หุ่นใส่เสื้อ (มองเห็นจากถนน)
	for _, side in { -1, 1 } do
		local cx = side * (W / 4 + doorW / 4)
		part(props, "WindowPlatform", Vector3.new(14, 1, 4), at(cx, 0.5, -innerD / 2 + 2.4), C.DarkWood, Enum.Material.Wood)
		part(props, "PlatformCloth", Vector3.new(14.2, 0.06, 4.2), at(cx, 1.03, -innerD / 2 + 2.4), Color3.fromRGB(150, 40, 50), Enum.Material.Fabric, false)
		dressForm(props, at(cx - 3.5, 1, -innerD / 2 + 2.4, side * 15), FABRICS[if side < 0 then 1 else 2])
		dressForm(props, at(cx + 3.5, 1, -innerD / 2 + 2.4, -side * 15), if side < 0 then nil else FABRICS[5])
		-- ม้วนผ้าพิงกัน
		for i = 0, 2 do
			cylinder(props, "LeaningBolt", 4.5, 0.8, at(cx + (i - 1) * 0.9, 3.2, -innerD / 2 + 3.6) * CFrame.Angles(math.rad(10 * (i - 1)), 0, math.rad(80)), FABRICS[(i + (if side < 0 then 3 else 6)) % #FABRICS + 1], Enum.Material.Fabric, false)
		end
	end

	-- เคาน์เตอร์ + ช่าง (หลังร้านฝั่งซ้าย)
	local counterX, counterZ = -innerW / 2 + 11, innerD / 2 - 8
	part(props, "Counter", Vector3.new(12, 3.6, 2.6), at(counterX, 1.8, counterZ), C.Wood, Enum.Material.Wood)
	part(props, "CounterTop", Vector3.new(12.4, 0.25, 3), at(counterX, 3.72, counterZ), C.DarkWood, Enum.Material.Wood)
	part(props, "CounterPanel", Vector3.new(11, 2.6, 0.1), at(counterX, 1.8, counterZ - 1.32), Color3.fromRGB(160, 110, 70), Enum.Material.WoodPlanks, false)
	part(props, "Register", Vector3.new(1.6, 1, 1.3), at(counterX + 4, 4.35, counterZ + 0.3), Color3.fromRGB(60, 90, 70), Enum.Material.Metal, false)
	part(props, "RegisterTop", Vector3.new(1.2, 0.5, 0.2), at(counterX + 4, 5.1, counterZ + 0.7) * CFrame.Angles(math.rad(-20), 0, 0), C.Iron, Enum.Material.SmoothPlastic, false)
	cylinder(props, "Bell", 0.3, 0.6, at(counterX - 3, 3.99, counterZ - 0.7) * AXIS_Y, C.Gold, Enum.Material.Metal, false)
	-- กองผ้าพับบนเคาน์เตอร์
	for i = 0, 3 do
		part(props, "FoldedCloth", Vector3.new(1.6, 0.25, 1.2), at(counterX - 1, 3.97 + i * 0.26, counterZ + 0.4) * CFrame.Angles(0, math.rad(i * 7), 0), FABRICS[i + 3], Enum.Material.Fabric, false)
	end
	tailorNpc(props, at(counterX, 0, counterZ + 3))
	sign(props, Vector3.new(10, 1.8, 0.2), at(counterX, 9.5, innerD / 2 - 0.25, 180), "ปะ · เย็บ · เก็บตะเข็บ", Color3.fromRGB(70, 45, 30), Color3.fromRGB(255, 225, 150), Enum.NormalId.Back)
	-- ชั้นม้วนผ้าหลังเคาน์เตอร์ + ฝั่งขวา
	fabricShelf(props, at(counterX, 0, innerD / 2 - 1, 180), 12, 11)
	fabricShelf(props, at(innerW / 2 - 10, 0, innerD / 2 - 1, 180), 14, 29)

	-- ผนังหลอดด้าย (ผนังซ้าย)
	threadWall(props, at(-innerW / 2 + 0.25, 5.5, -2, -90), 12, 5)

	-- โต๊ะตัดผ้า (กลางร้านฝั่งซ้าย)
	local cutX, cutZ = -innerW / 2 + 12, -3
	part(props, "CuttingTable", Vector3.new(10, 0.4, 5), at(cutX, 3.4, cutZ), C.Wood, Enum.Material.Wood)
	for _, x in { -4.5, 4.5 } do
		for _, z in { -2.1, 2.1 } do
			part(props, "TableLeg", Vector3.new(0.4, 3.2, 0.4), at(cutX + x, 1.6, cutZ + z), C.DarkWood, Enum.Material.Wood)
		end
	end
	part(props, "CuttingMat", Vector3.new(8, 0.05, 4), at(cutX, 3.63, cutZ), Color3.fromRGB(60, 120, 90), Enum.Material.SmoothPlastic, false)
	part(props, "LaidFabric", Vector3.new(5, 0.06, 3.2), at(cutX - 0.8, 3.68, cutZ) * CFrame.Angles(0, math.rad(6), 0), FABRICS[2], Enum.Material.Fabric, false)
	part(props, "PatternPaper", Vector3.new(2.4, 0.07, 1.8), at(cutX - 0.6, 3.72, cutZ + 0.2) * CFrame.Angles(0, math.rad(-4), 0), Color3.fromRGB(235, 225, 190), Enum.Material.SmoothPlastic, false)
	part(props, "Ruler", Vector3.new(4, 0.06, 0.3), at(cutX + 2.6, 3.7, cutZ - 1.4), Color3.fromRGB(230, 200, 90), Enum.Material.Wood, false)
	part(props, "BigScissors", Vector3.new(1.6, 0.06, 0.14), at(cutX + 2.8, 3.72, cutZ + 1) * CFrame.Angles(0, math.rad(25), 0), C.Chrome, Enum.Material.Metal, false)
	part(props, "BigScissors", Vector3.new(1.6, 0.06, 0.14), at(cutX + 2.8, 3.72, cutZ + 1) * CFrame.Angles(0, math.rad(-5), 0), C.Chrome, Enum.Material.Metal, false)
	cylinder(props, "ChalkBox", 0.3, 0.5, at(cutX + 3.8, 3.78, cutZ - 0.2) * AXIS_Y, Color3.fromRGB(240, 240, 240), Enum.Material.SmoothPlastic, false)

	-- หุ่นเปล่า 3 ตัว (มุมหลังขวา) + กระจกเงา
	for i = 0, 2 do
		dressForm(props, at(innerW / 2 - 3, 0, innerD / 2 - 10, 90) * CFrame.new((i - 1) * 3, 0, 0), if i == 1 then FABRICS[4] else nil)
	end
	part(props, "MirrorFrame", Vector3.new(0.3, 7.5, 4), at(innerW / 2 - 0.3, 4.6, -innerD / 2 + 8), C.Gold, Enum.Material.Metal, false)
	part(props, "Mirror", Vector3.new(0.1, 7, 3.5), at(innerW / 2 - 0.5, 4.6, -innerD / 2 + 8), Color3.fromRGB(220, 230, 235), Enum.Material.Glass, false).Reflectance = 0.6

	-- พรมใต้โซนจักร
	part(props, "Rug", Vector3.new(26, 0.05, 20), at(innerW / 2 - 16, 0.03, 1), Color3.fromRGB(120, 60, 50), Enum.Material.Fabric, false)
	part(props, "RugBorder", Vector3.new(27, 0.04, 21), at(innerW / 2 - 16, 0.02, 1), Color3.fromRGB(220, 180, 110), Enum.Material.Fabric, false)

	-- จักรเย็บผ้า 4 ตัว (2 แถว) ด้านคนเย็บหันไปทางหน้าร้าน (-Z)
	local stationsFolder = Instance.new("Folder")
	stationsFolder.Name = "SewStations"
	stationsFolder.Parent = interior
	local index = 0
	for _, z in { -4, 7 } do
		for _, x in { innerW / 2 - 22, innerW / 2 - 10 } do
			index += 1
			sewStation(stationsFolder, "SewStation" .. index, at(x, 0, z), FABRICS[index * 2])
		end
	end
	sign(props, Vector3.new(8, 1.4, 0.2), at(innerW / 2 - 16, 8.5, -9.5), "จักรเย็บผ้า · กด E เพื่อซ่อมเสื้อ", Color3.fromRGB(70, 45, 30), Color3.fromRGB(255, 225, 150))

	interior.Parent = building
	return interior
end

return TailorShopBuilder
