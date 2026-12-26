-- FurnitureBuilder: สร้างโมเดลของตกแต่งร้าน (ใช้ทั้งบน server ของจริง และบน client เป็นเงาตอนเลือกที่วาง/รูปไอคอน)
--
-- ถ้ามีโมเดลที่แต่งใน Studio ที่ ReplicatedStorage.FurnitureModels.<Id> จะ clone อันนั้น (ต้องมี Part ชื่อ Hitbox)
-- ไม่มีก็สร้างจากโค้ดด้านล่าง หรือใน CatalogBuilder (ของชุดใหญ่ใน Config/FurnitureCatalog)
--
-- โมเดลที่ได้: จุดกึ่งกลางอยู่ที่ (0,0,0) และ PrimaryPart = "Hitbox" (กล่องล่องหนขนาดเท่า def.Size)
--   หน้าของเฟอร์นิเจอร์ = -Z (ลูกค้ายืนดูด้านนี้)
--   Slot1..SlotN  = จุดแขวนเสื้อ (ด้านลายของเสื้อหันไปทาง -Z ของช่อง)
--   BrowsePoint   = จุดที่ลูกค้า NPC ยืนดู

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FurnitureBuilder = {}

local function material(name: string): Enum.Material
	local ok, result = pcall(function()
		return (Enum.Material :: any)[name]
	end)
	return if ok and result then result else Enum.Material.SmoothPlastic
end

local M = {
	Metal = material("Metal"),
	Rust = material("CorrodedMetal"),
	Planks = material("WoodPlanks"),
	Wood = material("Wood"),
	Glass = material("Glass"),
	Neon = material("Neon"),
	Fabric = Enum.Material.SmoothPlastic, -- ผ้าผิวเรียบ (วัสดุ Fabric ของ Roblox ลายหยาบและมืดเมื่อมองไกล)
	Carpet = material("Carpet"),
	Plastic = Enum.Material.SmoothPlastic,
}

local C = {
	Chrome = Color3.fromRGB(190, 192, 198),
	DarkMetal = Color3.fromRGB(55, 57, 62),
	Wood = Color3.fromRGB(110, 74, 48),
	Gold = Color3.fromRGB(212, 168, 70),
	Glass = Color3.fromRGB(200, 230, 255),
	Felt = Color3.fromRGB(48, 34, 34),
	Light = Color3.fromRGB(255, 236, 200),
	Pipe = Color3.fromRGB(105, 100, 95),
	Pallet = Color3.fromRGB(150, 115, 80),
	Plywood = Color3.fromRGB(205, 180, 135),
	CashBox = Color3.fromRGB(60, 90, 70),
}

local rad = math.rad

-- Cylinder ของ Roblox แกนอยู่ที่ X: หมุนให้แกนชี้ทิศที่ต้องการ
local AXIS_Z = CFrame.Angles(0, math.pi / 2, 0)
local AXIS_Y = CFrame.Angles(0, 0, math.pi / 2)

local function part(model: Model, name: string, size: Vector3, cframe: CFrame, color: Color3, mat: Enum.Material, collide: boolean?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = mat
	p.CanCollide = collide ~= false
	p.CanTouch = false
	p.Parent = model
	return p
end

local function hidden(model: Model, name: string, size: Vector3, cframe: CFrame): Part
	local p = part(model, name, size, cframe, C.Light, M.Plastic, false)
	p.Transparency = 1
	p.CanQuery = false
	return p
end

-- hangOffset = ระยะจากกลางช่องขึ้นไปถึงราว/ก้านแขวน (ShopService วางบ่าเสื้อให้อยู่ใต้จุดนี้)
-- fitSize = กรอบที่เสื้อต้องอยู่ข้างใน (กว้าง, สูง) ถ้าเสื้อใหญ่กว่าจะย่อลง (ใช้กับกรอบติดผนัง)
local function slot(model: Model, index: number, cframe: CFrame, hangOffset: number?, fitSize: Vector2?)
	local p = hidden(model, "Slot" .. index, Vector3.new(0.5, 2.4, 2.2), cframe)
	p:SetAttribute("SlotIndex", index)
	if hangOffset then
		p:SetAttribute("HangOffset", hangOffset)
	end
	if fitSize then
		p:SetAttribute("FitSize", fitSize)
	end
end

-- จุดวางกระสอบ: CFrame = กลางก้นกระสอบ (SackService วางกระสอบตามจุดนี้)
local function sackSpot(model: Model, index: number, cframe: CFrame)
	local p = hidden(model, "SackSpot" .. index, Vector3.new(0.2, 0.2, 0.2), cframe)
	p:SetAttribute("SpotIndex", index)
end

---------------------------------------------------------------------
-- แต่ละแบบ
---------------------------------------------------------------------

local builders = {}

local CLOTHES = { Color3.fromRGB(220, 70, 70), Color3.fromRGB(70, 120, 210), Color3.fromRGB(240, 200, 60), Color3.fromRGB(90, 180, 110) }

local function disc(model: Instance, name: string, diameter: number, thickness: number, cframe: CFrame, color: Color3, mat: Enum.Material): Part
	local p = part(model :: Model, name, Vector3.new(thickness, diameter, diameter), cframe, color, mat, false)
	p.Shape = Enum.PartType.Cylinder
	return p
end

local function ball(model: Instance, name: string, diameter: number, cframe: CFrame, color: Color3, mat: Enum.Material): Part
	local p = part(model :: Model, name, Vector3.new(diameter, diameter, diameter), cframe, color, mat, false)
	p.Shape = Enum.PartType.Ball
	return p
end

-- กล่องขอบมน (มนเฉพาะขอบแนวตั้ง 4 มุม): กล่อง 2 ใบไขว้กัน + ทรงกระบอกที่มุม
local function roundedBox(model: Model, name: string, size: Vector3, cframe: CFrame, color: Color3, mat: Enum.Material, radius: number)
	part(model, name, Vector3.new(size.X - radius * 2, size.Y, size.Z), cframe, color, mat)
	part(model, name .. "Side", Vector3.new(size.X, size.Y, size.Z - radius * 2), cframe, color, mat)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			local corner = cframe * CFrame.new(sx * (size.X / 2 - radius), 0, sz * (size.Z / 2 - radius))
			disc(model, name .. "Edge", radius * 2, size.Y, corner * AXIS_Y, color, mat)
		end
	end
end

local function feet(model: Model, w: number, d: number, bottom: number)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			disc(model, "Foot", 0.36, 0.22, CFrame.new(sx * (w / 2 - 0.45), bottom + 0.11, sz * (d / 2 - 0.45)) * AXIS_Y, Color3.fromRGB(40, 40, 44), M.Plastic)
		end
	end
end

-- จอเวลา (client เขียนเวลาที่เหลือลง TextLabel ชื่อ DisplayText)
local function display(model: Model, size: Vector2, cframe: CFrame)
	local screen = part(model, "Display", Vector3.new(size.X, size.Y, 0.04), cframe, Color3.fromRGB(18, 22, 26), M.Glass, false)
	screen.Reflectance = 0.1
	local surface = Instance.new("SurfaceGui")
	surface.Name = "DisplayGui"
	surface.Face = Enum.NormalId.Front
	surface.LightInfluence = 0
	surface.Brightness = 2
	surface.CanvasSize = Vector2.new(200, math.floor(200 * size.Y / size.X))
	surface.Parent = screen
	local text = Instance.new("TextLabel")
	text.Name = "DisplayText"
	text.BackgroundTransparency = 1
	text.Size = UDim2.fromScale(1, 1)
	text.Font = Enum.Font.Code
	text.TextScaled = true
	text.TextColor3 = Color3.fromRGB(90, 220, 255)
	text.Text = "--:--"
	text.Parent = surface
end

-- ปุ่มหมุนเลือกโปรแกรม: วงแหวนโครเมียม + ลูกบิด + ขีดบอกตำแหน่ง + ไฟโปรแกรมรอบ ๆ
local function dial(model: Model, cframe: CFrame, diameter: number)
	disc(model, "DialRing", diameter, 0.04, cframe * CFrame.new(0, 0, -0.02) * AXIS_Z, C.Chrome, M.Metal)
	disc(model, "DialFace", diameter * 0.86, 0.05, cframe * CFrame.new(0, 0, -0.04) * AXIS_Z, Color3.fromRGB(35, 38, 44), M.Plastic)
	disc(model, "Knob", diameter * 0.62, 0.16, cframe * CFrame.new(0, 0, -0.12) * AXIS_Z, Color3.fromRGB(205, 208, 214), M.Metal)
	disc(model, "KnobCap", diameter * 0.4, 0.03, cframe * CFrame.new(0, 0, -0.21) * AXIS_Z, Color3.fromRGB(150, 155, 165), M.Metal)
	part(model, "KnobMark", Vector3.new(0.035, diameter * 0.2, 0.03), cframe * CFrame.new(0, diameter * 0.2, -0.21), Color3.fromRGB(255, 120, 40), M.Neon, false)
	for i = 0, 7 do
		local angle = math.rad(-120 + i * 34)
		local r = diameter * 0.43
		ball(model, "ProgramDot", diameter * 0.06, cframe * CFrame.new(math.sin(angle) * r, math.cos(angle) * r, -0.07), if i == 2 then Color3.fromRGB(90, 220, 255) else Color3.fromRGB(120, 125, 135), if i == 2 then M.Neon else M.Plastic)
	end
end

local function button(model: Model, cframe: CFrame, diameter: number, color: Color3)
	disc(model, "ButtonRim", diameter * 1.3, 0.03, cframe * CFrame.new(0, 0, -0.015) * AXIS_Z, Color3.fromRGB(150, 155, 165), M.Metal)
	disc(model, "Button", diameter, 0.07, cframe * CFrame.new(0, 0, -0.05) * AXIS_Z, color, M.Plastic)
end

-- ไฟสถานะ (client เปลี่ยนสีลูกชื่อ Light) + ขอบรอบไฟ
local function light(model: Model, cframe: CFrame)
	disc(model, "LightRim", 0.34, 0.04, cframe * CFrame.new(0, 0, 0.04) * AXIS_Z, C.Chrome, M.Metal)
	ball(model, "Light", 0.24, cframe, Color3.fromRGB(90, 90, 90), M.Neon)
end

-- ถังซัก = Model ชื่อ Drum (client หมุนทั้งก้อนรอบ WorldPivot ตามแกน -Z ของ pivot)
--   origin = กลางหน้าถัง, depth = ระยะที่ถังยื่นออกจาก origin (ให้พ้นขอบประตูที่วางทับอยู่)
--   axis "Z" = ฝาหน้า / "Y" = ฝาบน
local function drum(model: Model, origin: CFrame, diameter: number, axis: string, depth: number)
	local d = Instance.new("Model")
	d.Name = "Drum"
	d:SetAttribute("SpinAxis", axis)
	d.Parent = model
	local face = (if axis == "Y" then origin * CFrame.Angles(math.pi / 2, 0, 0) else origin) * CFrame.new(0, 0, -depth)
	-- ผนังถังสแตนเลส + รูพรุนเป็นวง (เห็นชัดเวลาหมุน)
	disc(d, "DrumInner", diameter, 0.04, face * CFrame.new(0, 0, -0.02) * AXIS_Z, Color3.fromRGB(118, 124, 132), M.Metal)
	disc(d, "DrumHub", diameter * 0.22, 0.04, face * CFrame.new(0, 0, -0.04) * AXIS_Z, Color3.fromRGB(80, 84, 92), M.Metal)
	for ring, count in { 14, 9 } do
		local r = diameter * (if ring == 1 then 0.42 else 0.3)
		for i = 0, count - 1 do
			local angle = (i + ring * 0.5) * math.pi * 2 / count
			disc(d, "DrumHole", diameter * 0.045, 0.01, face * CFrame.new(math.cos(angle) * r, math.sin(angle) * r, -0.045) * AXIS_Z, Color3.fromRGB(45, 48, 54), M.Plastic)
		end
	end
	-- ครีบยกผ้า 3 อัน
	for i = 0, 2 do
		local angle = i * math.pi * 2 / 3
		part(d, "Paddle", Vector3.new(diameter * 0.09, diameter * 0.3, 0.1), face * CFrame.Angles(0, 0, angle) * CFrame.new(0, diameter * 0.3, -0.09), Color3.fromRGB(200, 204, 210), M.Metal, false)
	end
	-- ผ้าในถัง: ก้อนผ้าหลายสีซ้อนกันเยื้อง ๆ
	for i, color in CLOTHES do
		local angle = math.rad(200 + i * 38)
		local r = diameter * 0.24
		disc(d, "Clothes", diameter * (0.36 - i * 0.02), 0.06, face * CFrame.new(math.cos(angle) * r, math.sin(angle) * r, -0.1 - i * 0.012) * AXIS_Z, color, M.Fabric)
	end
	local window = disc(d, "Window", diameter, 0.03, face * CFrame.new(0, 0, -0.2) * AXIS_Z, Color3.fromRGB(170, 215, 240), M.Glass)
	window.Transparency = 0.6
	d.WorldPivot = face
end

-- ประตูฝาหน้า: ขอบโครเมียม > หน้าประตู > ยางขอบ > ถัง+กระจก > แสงสะท้อน + บานพับ + มือจับ
local function frontDoor(model: Model, center: CFrame, outer: number, styleColor: Color3, bolts: boolean)
	local glass = outer * 0.66
	disc(model, "DoorRing", outer, 0.16, center * CFrame.new(0, 0, -0.08) * AXIS_Z, C.Chrome, M.Metal)
	disc(model, "DoorFace", outer - 0.22, 0.04, center * CFrame.new(0, 0, -0.18) * AXIS_Z, styleColor, M.Plastic)
	disc(model, "DoorInnerRing", glass + 0.26, 0.04, center * CFrame.new(0, 0, -0.21) * AXIS_Z, C.Chrome, M.Metal)
	disc(model, "Gasket", glass + 0.1, 0.03, center * CFrame.new(0, 0, -0.235) * AXIS_Z, Color3.fromRGB(30, 30, 34), M.Plastic)
	drum(model, center, glass, "Z", 0.25)
	-- แสงสะท้อนบนกระจก (ไม่หมุนตามถัง)
	local glare = part(model, "Glare", Vector3.new(glass * 0.08, glass * 0.42, 0.01), center * CFrame.new(-glass * 0.2, glass * 0.14, -0.47) * CFrame.Angles(0, 0, math.rad(35)), Color3.new(1, 1, 1), M.Glass, false)
	glare.Transparency = 0.7
	-- บานพับซ้าย + มือจับขวา
	for _, y in { 0.28, -0.28 } do
		part(model, "Hinge", Vector3.new(0.3, outer * 0.12, 0.22), center * CFrame.new(-outer / 2 - 0.05, outer * y, -0.12), C.Chrome, M.Metal, false)
	end
	part(model, "HandleBase", Vector3.new(0.22, outer * 0.36, 0.06), center * CFrame.new(outer / 2 - 0.26, 0, -0.22), Color3.fromRGB(40, 42, 48), M.Plastic, false)
	part(model, "Handle", Vector3.new(0.14, outer * 0.32, 0.12), center * CFrame.new(outer / 2 - 0.26, 0, -0.29), C.Chrome, M.Metal, false)
	if bolts then
		for i = 0, 9 do
			local angle = i * math.pi * 2 / 10
			local r = outer / 2 - 0.05
			ball(model, "Bolt", 0.12, center * CFrame.new(math.cos(angle) * r, math.sin(angle) * r, -0.16), Color3.fromRGB(95, 98, 104), M.Metal)
		end
	end
end

-- เครื่องฝาหน้า (รุ่นอุตสาหกรรมใช้ร่วม): แผงควบคุมด้านบน ประตูกลมตรงกลาง แผงเก็บท่อด้านล่าง
local function frontLoader(model: Model, size: Vector3, industrial: boolean, paintColor: Color3?)
	local w, h, d = size.X, size.Y, size.Z
	local s = w / 4.6 -- สเกลรายละเอียดตามความกว้าง
	local bottom = -h / 2
	local fz = -d / 2
	local bodyColor = paintColor or (if industrial then Color3.fromRGB(176, 182, 190) else Color3.fromRGB(245, 245, 242))
	local bodyMat = if industrial then M.Metal else M.Plastic
	local trim = if industrial then Color3.fromRGB(70, 74, 82) else Color3.fromRGB(214, 218, 224)

	feet(model, w, d, bottom)
	local bodyBottom = bottom + 0.2
	local bodyTop = h / 2 - 0.12
	local bodyH = bodyTop - bodyBottom
	roundedBox(model, "Body", Vector3.new(w, bodyH, d), CFrame.new(0, bodyBottom + bodyH / 2, 0), bodyColor, bodyMat, 0.22)
	part(model, "Top", Vector3.new(w - 0.06, 0.12, d - 0.06), CFrame.new(0, bodyTop + 0.06, 0), trim, if industrial then material("DiamondPlate") else M.Plastic)

	-- แผงควบคุม
	local panelH = 0.95 * s
	local panelY = bodyTop - panelH / 2 - 0.05
	local panel = CFrame.new(0, panelY, fz - 0.03)
	part(model, "Panel", Vector3.new(w - 0.24, panelH, 0.06), panel, trim, M.Plastic, false)
	part(model, "PanelSeam", Vector3.new(w - 0.1, 0.04, 0.04), CFrame.new(0, panelY - panelH / 2 - 0.04, fz - 0.01), Color3.fromRGB(60, 62, 68), M.Plastic, false)
	-- ลิ้นชักใส่ผงซักฟอก
	local drawerW = w * 0.28
	local drawerX = -w / 2 + 0.2 + drawerW / 2
	part(model, "Drawer", Vector3.new(drawerW, panelH * 0.66, 0.08), panel * CFrame.new(drawerX, 0, -0.06), bodyColor, M.Plastic, false)
	part(model, "DrawerGrip", Vector3.new(drawerW * 0.6, 0.06, 0.05), panel * CFrame.new(drawerX, -panelH * 0.22, -0.12), Color3.fromRGB(60, 62, 68), M.Plastic, false)
	-- จอ + ปุ่ม + ไฟ + ปุ่มหมุน
	display(model, Vector2.new(0.95 * s, 0.4 * s), panel * CFrame.new(-0.12 * s, 0.08 * s, -0.05))
	button(model, panel * CFrame.new(-0.4 * s, -0.27 * s, -0.03), 0.14 * s, Color3.fromRGB(235, 235, 235))
	button(model, panel * CFrame.new(-0.12 * s, -0.27 * s, -0.03), 0.14 * s, Color3.fromRGB(235, 235, 235))
	button(model, panel * CFrame.new(0.16 * s, -0.27 * s, -0.03), 0.14 * s, Color3.fromRGB(90, 200, 120))
	light(model, panel * CFrame.new(0.6 * s, 0.1 * s, -0.1))
	dial(model, panel * CFrame.new(w / 2 - 0.65 * s, 0, -0.03), 0.78 * s)
	if industrial then
		-- ปุ่มหยุดฉุกเฉิน
		disc(model, "EStopBase", 0.42, 0.05, panel * CFrame.new(0.6 * s, -0.25 * s, -0.05) * AXIS_Z, Color3.fromRGB(240, 200, 40), M.Plastic)
		disc(model, "EStop", 0.26, 0.14, panel * CFrame.new(0.6 * s, -0.25 * s, -0.13) * AXIS_Z, Color3.fromRGB(210, 40, 40), M.Plastic)
	end

	-- แผงล่าง (ช่องเก็บท่อ/ปั๊ม)
	local kickH = 0.6 * s
	local kickY = bodyBottom + kickH / 2 + 0.08
	part(model, "KickPanel", Vector3.new(w - 0.4, kickH, 0.04), CFrame.new(0, kickY, fz - 0.02), trim, M.Plastic, false)
	part(model, "PumpHatch", Vector3.new(0.6 * s, kickH * 0.7, 0.04), CFrame.new(w / 2 - 0.6 * s, kickY, fz - 0.05), bodyColor, M.Plastic, false)
	part(model, "PumpHatchSlot", Vector3.new(0.3 * s, 0.05, 0.03), CFrame.new(w / 2 - 0.6 * s, kickY - kickH * 0.2, fz - 0.08), Color3.fromRGB(40, 42, 48), M.Plastic, false)
	if industrial then
		-- แถบเตือนเหลืองดำ
		local stripes = 10
		local stripeW = (w - 1.6 * s) / stripes
		for i = 0, stripes - 1 do
			local x = -w / 2 + 0.25 + stripeW * (i + 0.5)
			part(model, "Stripe", Vector3.new(stripeW, kickH * 0.4, 0.03), CFrame.new(x, kickY, fz - 0.05) * CFrame.Angles(0, 0, 0), if i % 2 == 0 then Color3.fromRGB(240, 200, 40) else Color3.fromRGB(30, 30, 30), M.Plastic, false)
		end
		-- ช่องระบายความร้อนด้านข้าง
		for _, sx in { -1, 1 } do
			for i = 0, 4 do
				part(model, "Vent", Vector3.new(0.04, 0.08, d * 0.4), CFrame.new(sx * (w / 2 + 0.01), bodyTop - 0.6 - i * 0.22, 0.4), Color3.fromRGB(50, 52, 58), M.Plastic, false)
			end
		end
	end

	-- ประตู: อยู่กลางระหว่างแผงควบคุมกับแผงล่าง
	local doorTop = panelY - panelH / 2 - 0.12
	local doorBottom = kickY + kickH / 2 + 0.12
	local outer = math.min(w * 0.8, doorTop - doorBottom)
	frontDoor(model, CFrame.new(-0.05 * s, (doorTop + doorBottom) / 2, fz), outer, if industrial then Color3.fromRGB(150, 156, 164) else Color3.fromRGB(232, 234, 238), industrial)

	-- ท่อน้ำเข้า/ออกด้านหลัง
	disc(model, "InletHose", 0.18, 0.3, CFrame.new(-w * 0.25, bodyTop - 0.5, d / 2 + 0.05) * AXIS_Z, Color3.fromRGB(70, 130, 210), M.Plastic)
	disc(model, "DrainHose", 0.22, 0.3, CFrame.new(w * 0.25, bodyTop - 0.6, d / 2 + 0.05) * AXIS_Z, Color3.fromRGB(120, 122, 128), M.Plastic)
end

-- เครื่องฝาบน: ถังเปิดด้านบน ฝาแก้วมีกรอบ แผงควบคุมเอียงด้านหลัง
function builders.WasherTopLoad(model: Model, size: Vector3)
	local w, h, d = size.X, size.Y, size.Z
	local bottom = -h / 2
	local bodyColor = Color3.fromRGB(238, 238, 232)
	local trim = Color3.fromRGB(212, 216, 222)
	feet(model, w, d, bottom)
	local bodyBottom = bottom + 0.2
	local consoleH = 1.15
	local deckY = h / 2 - consoleH
	local bodyH = deckY - bodyBottom
	roundedBox(model, "Body", Vector3.new(w, bodyH, d), CFrame.new(0, bodyBottom + bodyH / 2, 0), bodyColor, M.Plastic, 0.22)
	part(model, "Deck", Vector3.new(w - 0.06, 0.1, d - 0.06), CFrame.new(0, deckY + 0.05, 0), trim, M.Plastic)
	part(model, "BodySeam", Vector3.new(w - 0.1, 0.04, 0.04), CFrame.new(0, deckY - 0.25, -d / 2 - 0.01), Color3.fromRGB(150, 152, 158), M.Plastic, false)
	part(model, "KickPanel", Vector3.new(w - 0.4, 0.5, 0.04), CFrame.new(0, bodyBottom + 0.33, -d / 2 - 0.02), trim, M.Plastic, false)

	-- แผงควบคุมเอียงด้านหลัง
	part(model, "ConsoleBack", Vector3.new(w, consoleH, 0.55), CFrame.new(0, deckY + consoleH / 2, d / 2 - 0.275), trim, M.Plastic)
	local console = CFrame.new(0, deckY + consoleH * 0.5, d / 2 - 0.6) * CFrame.Angles(math.rad(-22), 0, 0)
	part(model, "Console", Vector3.new(w - 0.1, consoleH * 0.95, 0.16), console, bodyColor, M.Plastic)
	local face = console * CFrame.new(0, 0, -0.08)
	display(model, Vector2.new(0.95, 0.4), face * CFrame.new(-0.25, 0.12, -0.02))
	button(model, face * CFrame.new(-0.55, -0.25, 0), 0.14, Color3.fromRGB(235, 235, 235))
	button(model, face * CFrame.new(-0.25, -0.25, 0), 0.14, Color3.fromRGB(235, 235, 235))
	button(model, face * CFrame.new(0.05, -0.25, 0), 0.14, Color3.fromRGB(90, 200, 120))
	light(model, face * CFrame.new(0.5, 0.1, -0.08))
	dial(model, face * CFrame.new(w / 2 - 0.65, 0, 0), 0.78)
	dial(model, face * CFrame.new(-w / 2 + 0.55, 0, 0), 0.6)

	-- ช่องถัง + ฝาแก้ว
	local diameter = math.min(w, d - 0.6) * 0.66
	local center = CFrame.new(0, deckY + 0.1, -0.35)
	disc(model, "TubRim", diameter + 0.4, 0.06, center * CFrame.new(0, 0.03, 0) * AXIS_Y, C.Chrome, M.Metal)
	disc(model, "TubGasket", diameter + 0.1, 0.03, center * CFrame.new(0, 0.07, 0) * AXIS_Y, Color3.fromRGB(30, 30, 34), M.Plastic)
	drum(model, center, diameter, "Y", 0.08)
	local lidSize = diameter + 0.7
	local lidY = deckY + 0.42
	for _, sx in { -1, 1 } do
		part(model, "LidFrame", Vector3.new(0.18, 0.1, lidSize), CFrame.new(sx * (lidSize / 2 - 0.09), lidY, -0.35), bodyColor, M.Plastic, false)
		part(model, "LidFrame", Vector3.new(lidSize, 0.1, 0.18), CFrame.new(0, lidY, -0.35 + sx * (lidSize / 2 - 0.09)), bodyColor, M.Plastic, false)
	end
	local lidGlass = part(model, "LidGlass", Vector3.new(lidSize - 0.3, 0.03, lidSize - 0.3), CFrame.new(0, lidY, -0.35), Color3.fromRGB(150, 190, 210), M.Glass, false)
	lidGlass.Transparency = 0.7
	part(model, "LidHandle", Vector3.new(lidSize * 0.4, 0.12, 0.14), CFrame.new(0, lidY + 0.02, -0.35 - lidSize / 2 - 0.04), C.Chrome, M.Metal, false)
	-- ช่องใส่น้ำยาปรับผ้านุ่ม
	disc(model, "SoftenerCap", 0.45, 0.06, CFrame.new(-w / 2 + 0.45, deckY + 0.13, -d / 2 + 0.45) * AXIS_Y, Color3.fromRGB(90, 160, 220), M.Plastic)

	disc(model, "InletHose", 0.18, 0.3, CFrame.new(-w * 0.25, deckY + 0.5, d / 2 + 0.05) * AXIS_Z, Color3.fromRGB(70, 130, 210), M.Plastic)
	disc(model, "DrainHose", 0.22, 0.3, CFrame.new(w * 0.25, deckY + 0.3, d / 2 + 0.05) * AXIS_Z, Color3.fromRGB(120, 122, 128), M.Plastic)
end

function builders.WasherFrontLoad(model: Model, size: Vector3)
	frontLoader(model, size, false)
end

function builders.WasherIndustrial(model: Model, size: Vector3)
	frontLoader(model, size, true)
end

function builders.WasherMini(model: Model, size: Vector3)
	frontLoader(model, size, false, Color3.fromRGB(250, 214, 120))
end

function builders.WasherRetro(model: Model, size: Vector3)
	frontLoader(model, size, false, Color3.fromRGB(150, 206, 190))
end

function builders.WasherPro(model: Model, size: Vector3)
	frontLoader(model, size, true, Color3.fromRGB(74, 104, 150))
end

-- ราวท่อเหล็กเก่าขึ้นสนิม (ของติดร้านตั้งแต่แรก): ท่อยาวตามแกน X เสื้อแขวนตั้งฉากกับราว
function builders.RustyRack(model: Model, size: Vector3)
	local bottom = -size.Y / 2
	local half = size.X / 2 - 0.3
	for _, x in { -half, half } do
		part(model, "Flange", Vector3.new(1, 0.15, 1), CFrame.new(x, bottom + 0.075, 0), C.Pipe, M.Rust)
		part(model, "RackPole", Vector3.new(0.3, 6, 0.3), CFrame.new(x, bottom + 3, 0), C.Pipe, M.Rust)
		part(model, "Elbow", Vector3.new(0.42, 0.42, 0.42), CFrame.new(x, bottom + 5.85, 0), C.Pipe, M.Rust)
	end
	local barY = bottom + 5.85
	part(model, "RackBar", Vector3.new(half * 2, 0.3, 0.3), CFrame.new(0, barY, 0), C.Pipe, M.Rust)
	for i, x in { -3.75, -1.25, 1.25, 3.75 } do
		slot(model, i, CFrame.new(x, barY - 1.66, 0) * CFrame.Angles(0, math.pi / 2, 0), 1.66)
	end
	hidden(model, "BrowsePoint", Vector3.one, CFrame.new(0, bottom + 0.5, -3.4))
end

-- เคาน์เตอร์พาเลทซ้อน + ไม้อัด + กล่องเก็บเงิน
--   ตัวเคาน์เตอร์อยู่ค่อนไปด้านหลัง (+Z) ด้านหน้า (-Z) เป็นพื้นที่ลูกค้าต่อคิว
--   Register = ปุ่มคิดเงิน, CheckoutSpot1 = หน้าเคาน์เตอร์, CheckoutSpot2 = ต่อคิว, CashierSpot = ที่ยืนแคชเชียร์
function builders.PalletCounter(model: Model, size: Vector3)
	local bottom = -size.Y / 2
	local z = 1.5
	part(model, "PalletLow", Vector3.new(6, 1, 4), CFrame.new(0, bottom + 0.5, z), C.Pallet, M.Planks)
	part(model, "PalletHigh", Vector3.new(6, 1, 4), CFrame.new(0, bottom + 1.5, z) * CFrame.Angles(0, rad(4), 0), C.Pallet, M.Planks)
	part(model, "CounterTop", Vector3.new(6.5, 0.2, 4.5), CFrame.new(0, bottom + 2.1, z) * CFrame.Angles(0, rad(2), 0), C.Plywood, M.Wood)
	part(model, "CashBox", Vector3.new(1.5, 0.8, 1), CFrame.new(1, bottom + 2.6, z) * CFrame.Angles(0, rad(-10), 0), C.CashBox, M.Rust)
	hidden(model, "Register", Vector3.new(1.6, 1, 1.2), CFrame.new(0, bottom + 2.7, z))
	hidden(model, "CheckoutSpot1", Vector3.one, CFrame.new(0, bottom + 0.5, z - 3.6))
	hidden(model, "CheckoutSpot2", Vector3.one, CFrame.new(0, bottom + 0.5, z - 6.8))
	hidden(model, "CashierSpot", Vector3.one, CFrame.new(0, bottom + 0.5, z + 4))
end

-- ราวเหล็กล้อเลื่อน: ราวยาวตามแกน X เสื้อแขวนตั้งฉากกับราว
function builders.ClothesRack(model: Model, size: Vector3)
	local bottom = -size.Y / 2
	for _, x in { -3, 3 } do
		part(model, "Foot", Vector3.new(0.35, 0.25, 2.4), CFrame.new(x, bottom + 0.35, 0), C.DarkMetal, M.Metal)
		for _, z in { -1.05, 1.05 } do
			part(model, "Wheel", Vector3.new(0.3, 0.3, 0.3), CFrame.new(x, bottom + 0.15, z), Color3.new(0.1, 0.1, 0.1), M.Plastic, false)
		end
		part(model, "Upright", Vector3.new(0.25, 6.5, 0.25), CFrame.new(x, bottom + 3.6, 0), C.Chrome, M.Metal)
	end
	part(model, "TopBar", Vector3.new(6.3, 0.22, 0.22), CFrame.new(0, 3, 0), C.Chrome, M.Metal)
	part(model, "LowBar", Vector3.new(6.1, 0.15, 0.15), CFrame.new(0, bottom + 1, 0), C.Chrome, M.Metal)
	for i, x in { -2.25, -0.75, 0.75, 2.25 } do
		-- หมุน 90° ให้ตัวเสื้อตั้งฉากกับราว (ด้านลายหันไปทาง -X ตามแนวราว)
		slot(model, i, CFrame.new(x, 3 - 0.11 - 1.55, 0) * CFrame.Angles(0, math.pi / 2, 0), 1.66)
	end
	hidden(model, "BrowsePoint", Vector3.one, CFrame.new(0, bottom + 0.5, -3.4))
end

-- ตู้กระจกมีไฟ โชว์ 1 ตัวหันหน้าออก
function builders.DisplayCase(model: Model, size: Vector3)
	local bottom = -size.Y / 2
	part(model, "Plinth", Vector3.new(3.6, 1.2, 2.6), CFrame.new(0, bottom + 0.6, 0), C.Wood, M.Wood)
	part(model, "Plaque", Vector3.new(1.4, 0.35, 0.05), CFrame.new(0, bottom + 0.65, -1.32), C.Gold, M.Metal, false)
	local glass = part(model, "Glass", Vector3.new(3.4, 5.4, 2.4), CFrame.new(0, bottom + 3.9, 0), C.Glass, M.Glass)
	glass.Transparency = 0.75
	for _, x in { -1.62, 1.62 } do
		for _, z in { -1.12, 1.12 } do
			part(model, "Post", Vector3.new(0.15, 5.4, 0.15), CFrame.new(x, bottom + 3.9, z), C.Gold, M.Metal, false)
		end
	end
	part(model, "Cap", Vector3.new(3.6, 0.6, 2.6), CFrame.new(0, size.Y / 2 - 0.3, 0), C.Wood, M.Wood)
	local strip = part(model, "LightStrip", Vector3.new(3, 0.08, 0.3), CFrame.new(0, size.Y / 2 - 0.65, -0.6), C.Light, M.Neon, false)
	local light = Instance.new("SpotLight")
	light.Face = Enum.NormalId.Bottom
	light.Color = C.Light
	light.Brightness = 3
	light.Range = 9
	light.Angle = 70
	light.Parent = strip
	part(model, "Rod", Vector3.new(0.1, 0.9, 0.1), CFrame.new(0, size.Y / 2 - 1.05, 0), C.Gold, M.Metal, false)
	slot(model, 1, CFrame.new(0, 0.35, 0), size.Y / 2 - 1.5 - 0.35)
	hidden(model, "BrowsePoint", Vector3.one, CFrame.new(0, bottom + 0.5, -3.2))
end

-- กรอบรูปติดผนัง: ด้านหลัง (+Z) แนบผนัง
function builders.WallFrame(model: Model, size: Vector3)
	local w, h, d = size.X, size.Y, size.Z
	part(model, "Backboard", Vector3.new(w - 0.2, h - 0.2, 0.1), CFrame.new(0, 0, d / 2 - 0.05), C.Felt, M.Fabric)
	part(model, "BorderTop", Vector3.new(w, 0.25, d), CFrame.new(0, h / 2 - 0.125, 0), C.Gold, M.Metal)
	part(model, "BorderBottom", Vector3.new(w, 0.25, d), CFrame.new(0, -h / 2 + 0.125, 0), C.Gold, M.Metal)
	part(model, "BorderLeft", Vector3.new(0.25, h - 0.5, d), CFrame.new(-w / 2 + 0.125, 0, 0), C.Gold, M.Metal)
	part(model, "BorderRight", Vector3.new(0.25, h - 0.5, d), CFrame.new(w / 2 - 0.125, 0, 0), C.Gold, M.Metal)
	local glass = part(model, "Glass", Vector3.new(w - 0.5, h - 0.5, 0.05), CFrame.new(0, 0, -d / 2 + 0.05), C.Glass, M.Glass, false)
	glass.Transparency = 0.85
	slot(model, 1, CFrame.new(0, -0.12, 0.05), nil, Vector2.new(w - 0.7, h - 0.7))
	hidden(model, "BrowsePoint", Vector3.one, CFrame.new(0, 0, -4.2))
end

---------------------------------------------------------------------
-- ของแต่งร้าน (ไม่มีช่องขาย)
---------------------------------------------------------------------

local function warmLight(parent: BasePart, range: number, brightness: number, spot: Enum.NormalId?)
	local light: Light
	if spot then
		local s = Instance.new("SpotLight")
		s.Face = spot
		s.Angle = 100
		light = s
	else
		light = Instance.new("PointLight")
	end
	light.Color = Color3.fromRGB(255, 214, 160)
	light.Range = range
	light.Brightness = brightness
	light.Shadows = true
	light.Parent = parent
end

-- พรม: บางมาก เดินทับได้ (ไม่ชน)
function builders.Rug(model: Model, size: Vector3)
	local bottom = -size.Y / 2
	local border = part(model, "RugBorder", Vector3.new(size.X, 0.08, size.Z), CFrame.new(0, bottom + 0.04, 0), Color3.fromRGB(196, 160, 96), M.Carpet, false)
	border.CastShadow = false
	local field = part(model, "RugField", Vector3.new(size.X - 0.8, 0.09, size.Z - 0.8), CFrame.new(0, bottom + 0.045, 0), Color3.fromRGB(150, 52, 52), M.Carpet, false)
	field.CastShadow = false
	local center = part(model, "RugMotif", Vector3.new(1.6, 0.1, 1.6), CFrame.new(0, bottom + 0.05, 0) * CFrame.Angles(0, rad(45), 0), Color3.fromRGB(226, 196, 120), M.Carpet, false)
	center.CastShadow = false
	for _, x in { -size.X / 2 + 1.4, size.X / 2 - 1.4 } do
		local dot = part(model, "RugDot", Vector3.new(0.7, 0.1, 0.7), CFrame.new(x, bottom + 0.05, 0) * CFrame.Angles(0, rad(45), 0), Color3.fromRGB(226, 196, 120), M.Carpet, false)
		dot.CastShadow = false
	end
end

-- ม้านั่งไม้ 2 ขา
function builders.Bench(model: Model, size: Vector3)
	local bottom = -size.Y / 2
	local seatY = bottom + 1.4
	for i = -1, 1 do
		part(model, "Slat", Vector3.new(size.X, 0.15, 0.5), CFrame.new(0, seatY, i * 0.6), C.Wood, M.Planks)
	end
	for _, x in { -size.X / 2 + 0.5, size.X / 2 - 0.5 } do
		part(model, "Leg", Vector3.new(0.25, 1.33, size.Z - 0.2), CFrame.new(x, bottom + 0.665, 0), C.DarkMetal, M.Metal)
	end
	part(model, "Brace", Vector3.new(size.X - 1, 0.15, 0.15), CFrame.new(0, bottom + 0.5, 0), C.DarkMetal, M.Metal)
end

-- โคมไฟตั้งพื้น: ฐานกลม เสาโลหะ โป๊ะผ้า
function builders.FloorLamp(model: Model, size: Vector3)
	local bottom = -size.Y / 2
	disc(model, "Base", 1.3, 0.2, CFrame.new(0, bottom + 0.1, 0) * AXIS_Y, C.DarkMetal, M.Metal).CanCollide = true
	part(model, "Stem", Vector3.new(0.15, 4.9, 0.15), CFrame.new(0, bottom + 2.65, 0), C.Gold, M.Metal)
	local shade = disc(model, "Shade", 1.5, 1.2, CFrame.new(0, size.Y / 2 - 0.6, 0) * AXIS_Y, Color3.fromRGB(240, 226, 196), M.Fabric)
	shade.CastShadow = false
	local bulb = ball(model, "Bulb", 0.5, CFrame.new(0, size.Y / 2 - 0.9, 0), C.Light, M.Neon)
	warmLight(bulb, 16, 1.2)
end

-- โคมไฟติดผนัง: แป้นทองเหลือง + กิ่ง + โป๊ะแก้ว (หลัง +Z แนบผนัง)
function builders.WallLamp(model: Model, size: Vector3)
	local d = size.Z
	part(model, "Plate", Vector3.new(0.5, 0.8, 0.12), CFrame.new(0, -0.2, d / 2 - 0.06), C.Gold, M.Metal, false)
	part(model, "Arm", Vector3.new(0.12, 0.12, d - 0.4), CFrame.new(0, -0.2, 0.1), C.Gold, M.Metal, false)
	local shade = part(model, "Shade", Vector3.new(0.9, 0.9, 0.9), CFrame.new(0, 0.25, -d / 2 + 0.45), Color3.fromRGB(255, 238, 205), M.Glass, false)
	shade.Shape = Enum.PartType.Ball
	shade.Transparency = 0.25
	shade.CastShadow = false
	local bulb = ball(model, "Bulb", 0.35, CFrame.new(0, 0.25, -d / 2 + 0.45), C.Light, M.Neon)
	warmLight(bulb, 14, 1.1)
end

-- ป้ายไฟนีออน OPEN (หลัง +Z แนบผนัง)
function builders.OpenSign(model: Model, size: Vector3)
	local d = size.Z
	part(model, "Board", Vector3.new(size.X, size.Y, 0.15), CFrame.new(0, 0, d / 2 - 0.075), Color3.fromRGB(30, 30, 36), M.Plastic, false)
	local tube = part(model, "Tube", Vector3.new(size.X - 0.3, size.Y - 0.3, 0.1), CFrame.new(0, 0, d / 2 - 0.2), Color3.fromRGB(255, 80, 120), M.Neon, false)
	tube.Transparency = 0.85
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 50
	gui.LightInfluence = 0
	gui.Brightness = 2
	gui.Parent = tube
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = "OPEN"
	label.TextScaled = true
	label.Font = Enum.Font.FredokaOne
	label.TextColor3 = Color3.fromRGB(255, 110, 150)
	label.Parent = gui
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 90, 140)
	light.Range = 8
	light.Brightness = 0.8
	light.Parent = tube
end

-- กระจกส่องตัวกรอบไม้ (หลัง +Z แนบผนัง)
function builders.WallMirror(model: Model, size: Vector3)
	local w, h, d = size.X, size.Y, size.Z
	part(model, "FrameTop", Vector3.new(w, 0.25, d), CFrame.new(0, h / 2 - 0.125, 0), C.Wood, M.Wood, false)
	part(model, "FrameBottom", Vector3.new(w, 0.25, d), CFrame.new(0, -h / 2 + 0.125, 0), C.Wood, M.Wood, false)
	part(model, "FrameLeft", Vector3.new(0.25, h - 0.5, d), CFrame.new(-w / 2 + 0.125, 0, 0), C.Wood, M.Wood, false)
	part(model, "FrameRight", Vector3.new(0.25, h - 0.5, d), CFrame.new(w / 2 - 0.125, 0, 0), C.Wood, M.Wood, false)
	local glass = part(model, "Mirror", Vector3.new(w - 0.5, h - 0.5, 0.08), CFrame.new(0, 0, 0), Color3.fromRGB(214, 228, 236), M.Glass, false)
	glass.Reflectance = 0.6
	glass.CastShadow = false
end

-- กรอบเทปเหลืองวางกระสอบ: SackOpenZone = แผ่นล่องหนบนพื้น (SackService วางกระสอบเรียงในแผ่นนี้)
function builders.SackZone(model: Model, size: Vector3)
	local bottom = -size.Y / 2
	local tape = Color3.fromRGB(230, 190, 40)
	local zone = hidden(model, "SackOpenZone", Vector3.new(8, 0.2, 8), CFrame.new(0, bottom + 0.1, 0))
	zone.CanQuery = false
	local w, h = 0.5, 0.06
	local function strip(name: string, stripSize: Vector3, x: number, z: number, transparency: number?)
		local p = part(model, name, stripSize, CFrame.new(x, bottom + stripSize.Y / 2 + 0.01, z), tape, M.Plastic, false)
		p.CanQuery = false
		p.CastShadow = false
		p.Transparency = transparency or 0
	end
	local half = 4 - w / 2
	strip("TapeFront", Vector3.new(8, h, w), 0, -half)
	strip("TapeBack", Vector3.new(8, h, w), 0, half)
	strip("TapeLeft", Vector3.new(w, h, 8 - w * 2), -half, 0)
	strip("TapeRight", Vector3.new(w, h, 8 - w * 2), half, 0)
	strip("ZoneFill", Vector3.new(8 - w * 2, h / 2, 8 - w * 2), 0, 0, 0.85)
	local index = 0
	for _, sz in { -2, 2 } do
		for _, sx in { -2, 2 } do
			index += 1
			sackSpot(model, index, CFrame.new(sx, bottom, sz))
		end
	end
end

-- ชั้นเก็บกระสอบ 2 ชั้น: เสาเหล็กทาสี + พื้นไม้ + คานส้มแบบชั้นโกดัง
local function sackShelf(model: Model, size: Vector3, columns: number)
	local bottom = -size.Y / 2
	local blue, orange = Color3.fromRGB(62, 92, 140), Color3.fromRGB(222, 120, 50)
	local hx, hz = size.X / 2 - 0.15, size.Z / 2 - 0.15
	local bays = columns / 2
	for bay = 0, bays do
		local x = -hx + bay * (hx * 2 / bays)
		for _, z in { -hz, hz } do
			part(model, "Post", Vector3.new(0.3, size.Y, 0.3), CFrame.new(x, 0, z), blue, M.Metal)
		end
		part(model, "Brace", Vector3.new(0.16, 0.16, hz * 2), CFrame.new(x, bottom + 2.4, 0), blue, M.Metal, false)
	end
	local index = 0
	for level = 0, 1 do
		local y = bottom + 0.45 + level * 3.35
		part(model, "Deck", Vector3.new(hx * 2, 0.2, size.Z - 0.3), CFrame.new(0, y, 0), C.Pallet, M.Planks)
		for _, z in { -hz, hz } do
			part(model, "Beam", Vector3.new(hx * 2, 0.4, 0.18), CFrame.new(0, y - 0.1, z), orange, M.Metal)
		end
		for column = 1, columns do
			index += 1
			local x = (column - (columns + 1) / 2) * (hx * 2 / columns)
			sackSpot(model, index, CFrame.new(x, y + 0.1, 0))
		end
	end
end

function builders.SackShelfSmall(model: Model, size: Vector3)
	sackShelf(model, size, 2)
end

function builders.SackShelfLarge(model: Model, size: Vector3)
	sackShelf(model, size, 4)
end

-- สีผ้าในคลัง (โทนหม่นแบบเสื้อมือสอง)
local STOCK = {
	Color3.fromRGB(196, 92, 78),
	Color3.fromRGB(236, 226, 204),
	Color3.fromRGB(84, 116, 158),
	Color3.fromRGB(214, 172, 88),
	Color3.fromRGB(92, 96, 104),
	Color3.fromRGB(116, 148, 112),
	Color3.fromRGB(176, 128, 150),
}

-- ผ้าในคลัง 1 ชิ้น: StockService ซ่อน/โชว์ตามจำนวนเสื้อจริง เรียงตาม StockIndex
local function stockPiece(model: Model, index: number, size: Vector3, cframe: CFrame)
	local p = part(model, "Stock", size, cframe, STOCK[(index * 3) % #STOCK + 1], M.Fabric, false)
	p:SetAttribute("StockIndex", index)
	p.CanQuery = false
	p.CastShadow = false
	model:SetAttribute("StockParts", index)
end

-- ชั้นเปิดโล่งวางผ้าพับเป็นกอง: levels ชั้น ชั้นละ columns กอง กองละ perStack ผืน (เต็มทีละกองจากชั้นกลาง)
local function stockShelf(model: Model, size: Vector3, columns: number, levels: number, perStack: number, post: Color3, deck: Color3)
	local bottom = -size.Y / 2
	local hx, hz = size.X / 2 - 0.13, size.Z / 2 - 0.13
	local bays = math.max(1, math.round(size.X / 6.5))
	for bay = 0, bays do
		local x = -hx + bay * (hx * 2 / bays)
		for _, z in { -hz, hz } do
			part(model, "Post", Vector3.new(0.24, size.Y, 0.24), CFrame.new(x, 0, z), post, M.Metal)
		end
	end
	local gap = (size.Y - 0.9) / levels
	local width = hx * 2 / columns
	for level = 0, levels do
		part(model, "Deck", Vector3.new(hx * 2 + 0.2, 0.16, size.Z - 0.1), CFrame.new(0, bottom + 0.4 + level * gap, 0), deck, M.Wood)
	end
	local order = {} -- ระดับสายตาก่อน แล้วค่อยชั้นล่างกับชั้นบน
	for level = 0, levels - 1 do
		order[level + 1] = level
	end
	table.sort(order, function(a, b)
		local da, db = math.abs(a - (levels - 1) / 2), math.abs(b - (levels - 1) / 2)
		return if da == db then a < b else da < db
	end)
	local thick = math.min((gap - 0.5) / perStack, 0.24)
	local index = 0
	for _, level in order do
		for column = 1, columns do
			for i = 1, perStack do
				index += 1
				local x = (column - (columns + 1) / 2) * width
				local y = bottom + 0.48 + level * gap + (i - 0.5) * thick
				local turn = rad((index * 37) % 9 - 4)
				stockPiece(model, index, Vector3.new(math.min(width - 0.25, 1.6) - (index * 7 % 5) * 0.05, thick * 0.9, size.Z - 0.8 - (index * 3 % 4) * 0.08), CFrame.new(x, y, 0) * CFrame.Angles(0, turn, 0))
			end
		end
	end
end

-- ชั้นที่ได้ฟรี: ไม้เก่ากับท่อเหล็ก มีป้ายบอกจำนวนเสื้อ
function builders.StockShelf(model: Model, size: Vector3)
	stockShelf(model, size, 4, 3, 5, C.Pipe, C.Pallet)
	local sign = part(model, "StockSign", Vector3.new(4.2, 0.8, 0.12), CFrame.new(0, size.Y / 2 - 0.55, -size.Z / 2 + 0.06), C.Plywood, M.Wood, false)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 60
	gui.Parent = sign
	local label = Instance.new("TextLabel")
	label.Name = "StockText"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextSize = 30
	label.TextColor3 = Color3.fromRGB(74, 48, 30)
	label.Text = "คลังเสื้อ"
	label.Parent = gui
end

function builders.ShirtCabinet(model: Model, size: Vector3)
	stockShelf(model, size, 2, 4, 3, Color3.fromRGB(84, 102, 98), C.Plywood)
end

function builders.StockShelfLarge(model: Model, size: Vector3)
	stockShelf(model, size, 6, 3, 4, Color3.fromRGB(62, 92, 140), C.Pallet)
end

-- ราวสต๊อก: เสื้อแขวนชิดกันหันข้าง
function builders.StockRail(model: Model, size: Vector3)
	local bottom = -size.Y / 2
	local hx = size.X / 2 - 0.2
	local railY = size.Y / 2 - 0.4
	for _, x in { -hx, hx } do
		part(model, "Post", Vector3.new(0.22, size.Y - 0.6, 0.22), CFrame.new(x, 0, 0), C.DarkMetal, M.Metal)
		part(model, "Foot", Vector3.new(0.24, 0.24, size.Z - 0.2), CFrame.new(x, bottom + 0.2, 0), C.DarkMetal, M.Metal)
	end
	part(model, "Rail", Vector3.new(hx * 2, 0.18, 0.18), CFrame.new(0, railY, 0), C.Chrome, M.Metal, false)
	part(model, "Deck", Vector3.new(hx * 2, 0.14, size.Z - 0.6), CFrame.new(0, bottom + 0.4, 0), C.Pallet, M.Wood)
	local count = 15
	for i = 1, count do
		local x = (i - (count + 1) / 2) * ((hx * 2 - 0.7) / count)
		local tall = 2.7 + (i * 5 % 4) * 0.16
		stockPiece(model, i, Vector3.new(0.24, tall, 1.7), CFrame.new(x, railY - 0.35 - tall / 2, 0) * CFrame.Angles(0, rad((i * 29) % 13 - 6), 0))
	end
end

---------------------------------------------------------------------

local CatalogBuilder = require(script.Parent.CatalogBuilder)({
	part = part,
	hidden = hidden,
	slot = slot,
	material = material,
	C = C,
	M = M,
})

-- โมเดลที่แต่งใน Studio (ReplicatedStorage.FurnitureModels.<Id>) ถ้ามี
local function fromStudioModel(def): Model?
	local folder = ReplicatedStorage:FindFirstChild("FurnitureModels")
	local source = folder and folder:FindFirstChild(def.Id)
	if not (source and source:IsA("Model")) then
		return nil
	end
	local sourceHitbox = source:FindFirstChild("Hitbox")
	if not (sourceHitbox and sourceHitbox:IsA("BasePart")) then
		warn("[FurnitureBuilder] FurnitureModels." .. def.Id .. " ต้องมี Part ชื่อ Hitbox -> ใช้แบบจากโค้ดแทน")
		return nil
	end
	local model = source:Clone()
	model.Name = def.Id
	local hitbox = model:FindFirstChild("Hitbox") :: BasePart
	hitbox.Transparency = 1
	hitbox.CanCollide = false
	hitbox.CanTouch = false
	hitbox.CanQuery = true
	model.PrimaryPart = hitbox
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = true
			p.CanTouch = false
		end
	end
	model:PivotTo(CFrame.new()) -- กลาง Hitbox อยู่ที่ (0,0,0) เหมือนแบบจากโค้ด
	return model
end

function FurnitureBuilder.Build(def): Model
	local studioModel = fromStudioModel(def)
	if studioModel then
		studioModel:SetAttribute("FurnitureType", def.Id)
		studioModel:SetAttribute("PriceBonus", def.PriceBonus)
		return studioModel
	end

	local model = Instance.new("Model")
	model.Name = def.Id

	local hitbox = Instance.new("Part")
	hitbox.Name = "Hitbox"
	hitbox.Size = def.Size
	hitbox.CFrame = CFrame.new()
	hitbox.Transparency = 1
	hitbox.Anchored = true
	hitbox.CanCollide = false
	hitbox.CanTouch = false
	hitbox.CanQuery = true -- ใช้ตรวจการวางทับ + คลิกเลือก
	hitbox.Parent = model
	model.PrimaryPart = hitbox

	local builder = builders[def.Id]
	if builder then
		builder(model, def.Size)
	else
		assert(CatalogBuilder.Build(model, def), "FurnitureBuilder: no builder for " .. tostring(def.Id))
	end

	model:SetAttribute("FurnitureType", def.Id)
	model:SetAttribute("PriceBonus", def.PriceBonus)
	-- เคาน์เตอร์: จำนวนลูกค้าพร้อมกัน / เวลาที่ยอมรอ (NPCService อ่าน)
	model:SetAttribute("MaxCustomers", def.MaxCustomers)
	model:SetAttribute("Patience", def.Patience)
	return model
end

return FurnitureBuilder
