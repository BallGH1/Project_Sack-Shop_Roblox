-- TownBuilder: สร้างแมพเมือง "ถนนใหญ่ + ซอยก้างปลา" ลง Workspace ครั้งเดียว แล้วไปแต่งต่อเองใน Studio
--
-- วิธีใช้ (ตอนไม่ได้กด Play):
--   1) เปิด rojo serve ให้โค้ดเข้า Studio
--   2) เมนู View > Command Bar แล้ววางบรรทัดนี้ กด Enter
--        require(game.ServerScriptService.Server.Modules.TownBuilder).Build()
--   3) ดูผล ถ้าไม่ชอบกด Ctrl+Z ย้อนได้ ถ้าโอเคกด Save (Team Create เซฟให้อัตโนมัติ)
--
-- สิ่งที่สร้าง:
--   Workspace.City           ถนน ทางเท้า เส้นจราจร ร้านบริการ (โครง) ลานกลาง สวน ต้นไม้ ตึกฉาก
--   Workspace.PlotLocations  PlotLocation1..6 = ล็อตร้านผู้เล่น (100x100) ด้านหน้า (-Z) หันออกถนน
--                            ตอนเล่น PlotService จะก็อบ ShopTemplate มาวางชิดขอบหน้าล็อต แล้วซ่อนกรอบนี้
-- ของเดิม:
--   Workspace.City เดิม → ย้ายไปเก็บที่ ServerStorage.City_Backup (ลบทิ้งเองได้ถ้าพอใจแมพใหม่)
--   Workspace.Factory      → ย้ายไปวางที่ที่ตั้งโรงงานในแปลนใหม่ (หมุนตามเดิม)
--   SpawnLocation ใน Workspace → ย้ายไปลานกลาง
--
-- พิกัดในแปลนเขียนเป็นพิกเซลของรูปร่าง (680x560) แล้วคูณ SCALE เป็น stud โดยกลางรูป (340,280) = จุด 0,0

local TownBuilder = {}

local SCALE = 2
local SAMPLE_STEP = 14 -- ความยาวชิ้นถนนแต่ละท่อน (stud) ยิ่งน้อยโค้งยิ่งเนียน

local function P(px: number, py: number): Vector2
	return Vector2.new((px - 340) * SCALE, (py - 280) * SCALE)
end

---------------------------------------------------------------------
-- วัสดุ / สี
---------------------------------------------------------------------

local function material(name: string): Enum.Material
	local ok, result = pcall(function()
		return (Enum.Material :: any)[name]
	end)
	return if ok and result then result else Enum.Material.SmoothPlastic
end

local M = {
	Asphalt = material("Asphalt"),
	Concrete = material("Concrete"),
	Pavement = material("Pavement"),
	Grass = material("Grass"),
	Brick = material("Brick"),
	Wood = material("Wood"),
	Glass = material("Glass"),
	Metal = material("Metal"),
	Plastic = Enum.Material.SmoothPlastic,
	Water = material("Glass"),
}

local C = {
	Grass = Color3.fromRGB(96, 142, 74),
	ParkGrass = Color3.fromRGB(84, 156, 76),
	Road = Color3.fromRGB(58, 60, 64),
	Walk = Color3.fromRGB(176, 170, 160),
	Line = Color3.fromRGB(236, 196, 60),
	Plaza = Color3.fromRGB(200, 186, 160),
	Trunk = Color3.fromRGB(104, 76, 52),
	Leaf = Color3.fromRGB(70, 128, 62),
	Water = Color3.fromRGB(90, 160, 220),
	Lot = Color3.fromRGB(255, 200, 60),
}

---------------------------------------------------------------------
-- แปลนเมือง (ตรงกับรูปแบบ 1)
---------------------------------------------------------------------

-- ประเภทถนน: Width = ผิวถนน, Walk = ทางเท้าแต่ละข้าง, Lift = ยกสูงนิดหน่อยกันผิวทับกันกระพริบตรงทางแยก
local ROAD_TYPES = {
	Main = { Width = 40, Walk = 8, Lift = 0.15, CenterLine = true },
	Back = { Width = 28, Walk = 6, Lift = 0.05 },
	Soi = { Width = 20, Walk = 5, Lift = 0.10 },
	Alley = { Width = 14, Walk = 4, Lift = 0.12 },
}

-- เส้นถนนเป็นโค้ง quadratic bezier ต่อกัน: { {จุดเริ่ม, จุดควบคุม, จุดจบ}, ... }
local ROADS = {
	{ Name = "MainRoad", Type = "Main", Curves = {
		{ P(30, 285), P(185, 270), P(340, 285) },
		{ P(340, 285), P(495, 300), P(650, 285) },
	} },
	{ Name = "BackRoadNorth", Type = "Back", Curves = { { P(30, 60), P(340, 45), P(650, 60) } } },
	{ Name = "BackRoadSouth", Type = "Back", Curves = { { P(30, 520), P(340, 535), P(650, 520) } } },
	{ Name = "Soi1", Type = "Soi", Curves = { { P(130, 280), P(145, 170), P(125, 60) } } },
	{ Name = "Soi3", Type = "Soi", Curves = { { P(280, 280), P(265, 170), P(285, 60) } } },
	{ Name = "Soi5", Type = "Soi", Curves = { { P(430, 280), P(445, 170), P(425, 60) } } },
	{ Name = "Soi2", Type = "Soi", Curves = { { P(190, 290), P(205, 400), P(185, 520) } } },
	{ Name = "Soi4", Type = "Soi", Curves = { { P(350, 290), P(335, 400), P(355, 520) } } },
	{ Name = "Soi6", Type = "Soi", Curves = { { P(510, 290), P(525, 400), P(505, 520) } } },
	{ Name = "SoiConnector", Type = "Alley", Curves = { { P(274, 185), P(355, 205), P(436, 182) } } },
	{ Name = "SoiDeadEnd", Type = "Alley", Curves = { { P(517, 440), P(570, 430), P(600, 460) } }, DeadEnd = true },
}

-- ล็อตร้านผู้เล่น: ติดถนนเส้นไหน ตำแหน่ง X (พิกเซลรูป) อยู่ฝั่งไหนของถนน (-1 = ฝั่งเหนือ/Z น้อย, 1 = ฝั่งใต้)
local LOTS = {
	{ Road = "BackRoadNorth", X = 202, Side = 1 }, -- ร้าน 1
	{ Road = "MainRoad", X = 202, Side = -1 }, -- ร้าน 2
	{ Road = "BackRoadNorth", X = 500, Side = 1 }, -- ร้าน 3
	{ Road = "BackRoadNorth", X = 600, Side = 1 }, -- ร้าน 4
	{ Road = "MainRoad", X = 430, Side = 1 }, -- ร้าน 5
	{ Road = "BackRoadSouth", X = 430, Side = -1 }, -- ร้าน 6
}
local LOT_SIZE = 100

-- ร้านบริการ (ยังเป็นโครงร้าน แต่งต่อเองใน Studio): W x D x H = กว้าง ลึก สูง
local SERVICES = {
	{ Name = "CarDealer", Label = "ร้านรถ", Road = "MainRoad", X = 74, Side = -1, W = 80, D = 50, H = 16, Color = Color3.fromRGB(70, 110, 170), Accent = Color3.fromRGB(230, 230, 235), Car = true },
	{ Name = "GradingCenter", Label = "ศูนย์ส่งเกรด", Road = "MainRoad", X = 355, Side = -1, W = 70, D = 45, H = 18, Color = Color3.fromRGB(150, 120, 190), Accent = Color3.fromRGB(240, 210, 90) },
	{ Name = "TradeMarket", Label = "ตลาดเทรด", Road = "MainRoad", X = 550, Side = -1, W = 110, D = 50, H = 18, Color = Color3.fromRGB(190, 110, 70), Accent = Color3.fromRGB(240, 220, 180) },
	{ Name = "Laundromat", Label = "ร้านซักผ้า", Road = "MainRoad", X = 271, Side = 1, W = 70, D = 45, H = 15, Color = Color3.fromRGB(80, 170, 200), Accent = Color3.fromRGB(255, 255, 255) },
	{ Name = "TailorShop", Label = "ร้านเย็บ/ซ่อม", Road = "BackRoadSouth", X = 271, Side = -1, W = 70, D = 45, H = 15, Color = Color3.fromRGB(200, 120, 140), Accent = Color3.fromRGB(250, 235, 200) },
}

local FACTORY_SITE = P(105, 400)
local PLAZA = { Center = P(355, 122), Size = Vector2.new(200, 150) }
local PARK = { Center = P(590, 340), Size = Vector2.new(180, 100) }

-- ตึกฉาก (เข้าไม่ได้) เติมช่องว่างให้เมืองแน่น: ตำแหน่งพิกเซล + ขนาด stud
local FILLERS = {
	{ At = P(70, 150), Size = Vector3.new(36, 30, 36) },
	{ At = P(70, 205), Size = Vector3.new(34, 22, 40) },
	{ At = P(545, 480), Size = Vector3.new(34, 18, 30) },
	{ At = P(590, 485), Size = Vector3.new(30, 24, 30) },
	{ At = P(330, 230), Size = Vector3.new(28, 14, 24) },
}

---------------------------------------------------------------------
-- เรขาคณิต
---------------------------------------------------------------------

local function quad(a: Vector2, b: Vector2, c: Vector2, t: number): Vector2
	local u = 1 - t
	return a * (u * u) + b * (2 * u * t) + c * (t * t)
end

-- โค้งทั้งเส้น → จุดเรียงกันห่าง ~SAMPLE_STEP
local function samplePath(curves): { Vector2 }
	local points = {}
	for index, curve in curves do
		local a, b, c = curve[1], curve[2], curve[3]
		local length = 0
		local previous = a
		for i = 1, 20 do
			local p = quad(a, b, c, i / 20)
			length += (p - previous).Magnitude
			previous = p
		end
		local count = math.max(2, math.ceil(length / SAMPLE_STEP))
		for i = (if index == 1 then 0 else 1), count do
			table.insert(points, quad(a, b, c, i / count))
		end
	end
	return points
end

-- ความสูงผิว Z ของถนนแนวนอน ณ ตำแหน่ง X (เอาจากจุดที่ sample ไว้)
local function roadZAt(points: { Vector2 }, x: number): number
	for i = 1, #points - 1 do
		local a, b = points[i], points[i + 1]
		if (x >= a.X and x <= b.X) or (x >= b.X and x <= a.X) then
			local t = if b.X == a.X then 0 else (x - a.X) / (b.X - a.X)
			return a.Y + (b.Y - a.Y) * t
		end
	end
	return points[1].Y
end

local function distanceToPath(points: { Vector2 }, p: Vector2): number
	local best = math.huge
	for i = 1, #points - 1 do
		local a, b = points[i], points[i + 1]
		local ab = b - a
		local t = math.clamp((p - a):Dot(ab) / math.max(ab:Dot(ab), 1e-6), 0, 1)
		best = math.min(best, (a + ab * t - p).Magnitude)
	end
	return best
end

---------------------------------------------------------------------
-- สร้างชิ้นส่วน
---------------------------------------------------------------------

local function part(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, mat: Enum.Material, props: { [string]: any }?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = mat
	if props then
		for key, value in props do
			(p :: any)[key] = value
		end
	end
	p.Parent = parent
	return p
end

local function cylinder(parent: Instance, name: string, diameter: number, height: number, position: Vector3, color: Color3, mat: Enum.Material, props: { [string]: any }?): Part
	local p = part(parent, name, Vector3.new(height, diameter, diameter), CFrame.new(position) * CFrame.Angles(0, 0, math.pi / 2), color, mat, props)
	p.Shape = Enum.PartType.Cylinder
	return p
end

local function folder(parent: Instance, name: string): Folder
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

-- แถบยาวตามเส้นทาง (ผิวถนน / ทางเท้า) + วงกลมที่ข้อต่อให้โค้งต่อกันเนียน
local function strip(parent: Instance, name: string, points: { Vector2 }, width: number, top: number, color: Color3, mat: Enum.Material)
	local y = top - 0.5
	for i = 1, #points - 1 do
		local a, b = points[i], points[i + 1]
		local mid = (a + b) / 2
		local length = (b - a).Magnitude
		if length > 0.01 then
			local cf = CFrame.lookAt(Vector3.new(mid.X, y, mid.Y), Vector3.new(b.X, y, b.Y))
			part(parent, name, Vector3.new(width, 1, length + 0.05), cf, color, mat)
		end
	end
	for _, p in points do
		cylinder(parent, name .. "Joint", width, 1, Vector3.new(p.X, y, p.Y), color, mat)
	end
end

local function tree(parent: Instance, position: Vector3, rng: Random)
	local model = Instance.new("Model")
	model.Name = "Tree"
	model.Parent = parent
	local height = rng:NextNumber(7, 10)
	cylinder(model, "Trunk", 1.4, height, position + Vector3.new(0, height / 2, 0), C.Trunk, M.Wood)
	local size = rng:NextNumber(8, 11)
	local leaf = part(model, "Leaves", Vector3.new(size, size, size), CFrame.new(position + Vector3.new(0, height + size * 0.3, 0)), C.Leaf:Lerp(Color3.fromRGB(110, 150, 70), rng:NextNumber()), M.Grass)
	leaf.Shape = Enum.PartType.Ball
end

local function signBoard(parent: Instance, text: string, size: Vector3, cframe: CFrame, color: Color3)
	local board = part(parent, "Sign", size, cframe, color, M.Plastic)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.Parent = board
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextScaled = true
	label.Font = Enum.Font.GothamBold
	label.TextColor3 = Color3.fromRGB(40, 30, 25)
	label.Parent = gui
	return board
end

-- โครงร้าน: front = ด้านที่หันออกถนน (-Z ของ cf), พื้นอยู่ที่ระดับ cf
local function shopShell(parent: Instance, def, cf: CFrame)
	local model = Instance.new("Model")
	model.Name = def.Name
	model.Parent = parent
	local w, d, h = def.W, def.D, def.H
	local function at(x: number, y: number, z: number): CFrame
		return cf * CFrame.new(x, y, z)
	end
	local wallColor = def.Color
	local floor = part(model, "Floor", Vector3.new(w, 1, d), at(0, 0.2, d / 2), Color3.fromRGB(210, 205, 195), M.Concrete)
	model.PrimaryPart = floor
	part(model, "WallBack", Vector3.new(w, h, 1), at(0, h / 2 + 0.7, d - 0.5), wallColor, M.Brick)
	part(model, "WallLeft", Vector3.new(1, h, d), at(-w / 2 + 0.5, h / 2 + 0.7, d / 2), wallColor, M.Brick)
	part(model, "WallRight", Vector3.new(1, h, d), at(w / 2 - 0.5, h / 2 + 0.7, d / 2), wallColor, M.Brick)
	-- หน้าร้าน: กระจก 2 ข้าง เว้นประตูกลาง กว้าง 12
	local side = (w - 12) / 2
	for _, sign in { -1, 1 } do
		local x = sign * (6 + side / 2)
		part(model, "FrontBase", Vector3.new(side, 2.5, 1), at(x, 1.95, 0.5), wallColor, M.Brick)
		part(model, "Window", Vector3.new(side, h - 6, 0.4), at(x, 3.2 + (h - 6) / 2, 0.5), Color3.fromRGB(170, 210, 230), M.Glass, { Transparency = 0.5 })
	end
	part(model, "FrontBeam", Vector3.new(w, 3, 1), at(0, h - 0.8, 0.5), wallColor, M.Brick)
	part(model, "Roof", Vector3.new(w + 2, 1, d + 2), at(0, h + 1.2, d / 2), Color3.fromRGB(90, 90, 95), M.Concrete)
	part(model, "Awning", Vector3.new(w - 4, 0.4, 6), at(0, h - 3.5, -3) * CFrame.Angles(math.rad(-12), 0, 0), def.Accent, M.Plastic)
	signBoard(model, def.Label, Vector3.new(math.min(w * 0.7, 50), 6, 0.6), at(0, h + 4.7, 0.6), def.Accent)
	if def.Car then
		-- รถตัวอย่างโชว์ในร้าน (แทนด้วยกล่อง)
		local carAt = at(0, 0.7, d / 2)
		part(model, "CarBody", Vector3.new(7, 2.2, 14), carAt * CFrame.new(0, 1.8, 0), Color3.fromRGB(200, 50, 50), M.Metal)
		part(model, "CarCabin", Vector3.new(6.4, 2, 7), carAt * CFrame.new(0, 3.9, 1), Color3.fromRGB(160, 200, 230), M.Glass, { Transparency = 0.3 })
		for _, x in { -3.4, 3.4 } do
			for _, z in { -4.5, 4.5 } do
				local wheel = part(model, "Wheel", Vector3.new(1, 2.6, 2.6), carAt * CFrame.new(x, 1.3, z), Color3.fromRGB(25, 25, 25), M.Plastic)
				wheel.Shape = Enum.PartType.Cylinder
			end
		end
	end
	return model
end

---------------------------------------------------------------------
-- Build
---------------------------------------------------------------------

function TownBuilder.Build()
	assert(not game:GetService("RunService"):IsRunning(), "[TownBuilder] ต้องรันตอนไม่ได้กด Play (ใช้ Command Bar ในโหมดแก้ไข)")

	local ServerStorage = game:GetService("ServerStorage")
	local ChangeHistoryService = game:GetService("ChangeHistoryService")
	local recording
	pcall(function()
		recording = ChangeHistoryService:TryBeginRecording("Build town (fishbone)")
	end)

	-- เก็บเมืองเดิมไว้ก่อน (เผื่ออยากได้คืน)
	local oldCity = workspace:FindFirstChild("City")
	if oldCity then
		oldCity.Name = "City_Backup"
		oldCity.Parent = ServerStorage
	end
	local oldLots = workspace:FindFirstChild("PlotLocations")
	if oldLots then
		oldLots:Destroy()
	end

	-- ความสูงพื้น: ยิงลงมาที่กลางแมพ ไม่นับร้าน/โรงงาน
	local ignore = {}
	for _, name in { "Plots", "Factory", "Sacks", "NPCs", "ShopTemplate" } do
		local found = workspace:FindFirstChild(name, true)
		if found then
			table.insert(ignore, found)
		end
	end
	for _, player in game:GetService("Players"):GetPlayers() do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	local hit = workspace:Raycast(Vector3.new(0, 1000, 0), Vector3.new(0, -2000, 0), params)
	local G = if hit then hit.Position.Y else 0

	local city = Instance.new("Model")
	city.Name = "City"
	city:SetAttribute("Layout", "Fishbone")
	local rng = Random.new(7)

	-- พื้นหญ้าทั้งเมือง (ยกจากพื้นเดิมนิดหน่อย กันกระพริบกับ Baseplate)
	part(city, "CityGround", Vector3.new(1400, 2, 1160), CFrame.new(0, G + 0.2 - 1, 0), C.Grass, M.Grass)

	-- ถนน
	local roadsFolder = folder(city, "Roads")
	local paths: { [string]: { Vector2 } } = {}
	for _, road in ROADS do
		local kind = ROAD_TYPES[road.Type]
		local points = samplePath(road.Curves)
		paths[road.Name] = points
		local model = Instance.new("Model")
		model.Name = road.Name
		model.Parent = roadsFolder
		local roadTop = G + 0.5 + kind.Lift
		strip(model, "Sidewalk", points, kind.Width + kind.Walk * 2, roadTop - 0.2, C.Walk, M.Pavement)
		strip(model, "Road", points, kind.Width, roadTop, C.Road, M.Asphalt)
		if kind.CenterLine then
			for i = 1, #points - 1, 2 do
				local a, b = points[i], points[i + 1]
				local mid = (a + b) / 2
				local y = roadTop + 0.03
				part(model, "CenterLine", Vector3.new(0.7, 0.06, (b - a).Magnitude * 0.6), CFrame.lookAt(Vector3.new(mid.X, y, mid.Y), Vector3.new(b.X, y, b.Y)), C.Line, M.Plastic, { CanCollide = false })
			end
		end
		if road.DeadEnd then
			-- ซอยตัน: วงเลี้ยวกลับรถปลายซอย
			local tail = points[#points]
			cylinder(model, "TurnaroundWalk", 34 + kind.Walk * 2, 1, Vector3.new(tail.X, roadTop - 0.7, tail.Y), C.Walk, M.Pavement)
			cylinder(model, "Turnaround", 34, 1, Vector3.new(tail.X, roadTop - 0.5, tail.Y), C.Road, M.Asphalt)
		end
	end

	local function nearAnyRoad(p: Vector2, margin: number, except: string?): boolean
		for _, road in ROADS do
			if road.Name ~= except then
				local kind = ROAD_TYPES[road.Type]
				if distanceToPath(paths[road.Name], p) < kind.Width / 2 + kind.Walk + margin then
					return true
				end
			end
		end
		return false
	end

	-- ขอบหน้าล็อตชิดทางเท้า: คืน (ตำแหน่งกลางขอบหน้า, ทิศหน้า)
	local function frontage(roadName: string, px: number, side: number): (Vector3, Vector3)
		local kind
		for _, road in ROADS do
			if road.Name == roadName then
				kind = ROAD_TYPES[road.Type]
			end
		end
		local x = P(px, 0).X
		local z = roadZAt(paths[roadName], x) + side * (kind.Width / 2 + kind.Walk + 2)
		return Vector3.new(x, G + 0.2, z), Vector3.new(0, 0, -side)
	end

	-- ต้นไม้ริมถนนใหญ่ (เว้นตรงปากซอย)
	local treesFolder = folder(city, "Trees")
	local main = paths.MainRoad
	local mainKind = ROAD_TYPES.Main
	for i = 2, #main - 1, 3 do
		local a, b = main[i - 1], main[i + 1]
		local dir = (b - a).Unit
		local normal = Vector2.new(-dir.Y, dir.X)
		for _, sign in { -1, 1 } do
			local p = main[i] + normal * sign * (mainKind.Width / 2 + mainKind.Walk - 2)
			if not nearAnyRoad(p, 4, "MainRoad") then
				tree(treesFolder, Vector3.new(p.X, G + 0.45, p.Y), rng)
			end
		end
	end

	-- ล็อตร้านผู้เล่น
	local lots = Instance.new("Folder")
	lots.Name = "PlotLocations"
	for index, lot in LOTS do
		local front, look = frontage(lot.Road, lot.X, lot.Side)
		local center = front - look * (LOT_SIZE / 2)
		local marker = part(lots, "PlotLocation" .. index, Vector3.new(LOT_SIZE, 0.2, LOT_SIZE), CFrame.lookAt(center + Vector3.new(0, 0.2, 0), center + Vector3.new(0, 0.2, 0) + look), C.Lot, M.Plastic, {
			Transparency = 0.6,
			CanCollide = false,
			CanQuery = false,
			CanTouch = false,
			CastShadow = false,
		})
		marker:SetAttribute("PlotId", index)
		local gui = Instance.new("SurfaceGui")
		gui.Face = Enum.NormalId.Top
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 4
		gui.Parent = marker
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Text = "ล็อตร้าน " .. index
		label.TextScaled = true
		label.Font = Enum.Font.GothamBold
		label.TextColor3 = Color3.fromRGB(60, 40, 0)
		label.Parent = gui
		-- แถบแดง = ขอบหน้าร้าน (ฝั่งถนน) ร้านจะวางชิดขอบนี้ ขยายไปด้านหลังตอนอัพเกรด
		part(marker, "FrontEdge", Vector3.new(LOT_SIZE, 0.3, 3), marker.CFrame * CFrame.new(0, 0.1, -LOT_SIZE / 2 + 1.5), Color3.fromRGB(220, 50, 50), M.Plastic, {
			Transparency = 0.2,
			CanCollide = false,
			CanQuery = false,
			CanTouch = false,
			CastShadow = false,
		})
	end

	-- ร้านบริการ (โครง)
	local services = folder(city, "Services")
	for _, def in SERVICES do
		local front, look = frontage(def.Road, def.X, def.Side)
		shopShell(services, def, CFrame.lookAt(front, front + look))
	end

	-- ลานกลาง + น้ำพุ
	local plaza = Instance.new("Model")
	plaza.Name = "Plaza"
	plaza.Parent = city
	local pc = PLAZA.Center
	local plazaTop = G + 0.45
	part(plaza, "Paving", Vector3.new(PLAZA.Size.X, 1, PLAZA.Size.Y), CFrame.new(pc.X, plazaTop - 0.5, pc.Y), C.Plaza, M.Pavement)
	cylinder(plaza, "FountainBase", 26, 2.4, Vector3.new(pc.X, plazaTop + 1.2, pc.Y), Color3.fromRGB(180, 175, 165), M.Concrete)
	cylinder(plaza, "FountainWater", 22, 0.3, Vector3.new(pc.X, plazaTop + 2.3, pc.Y), C.Water, M.Water, { Transparency = 0.3, CanCollide = false })
	cylinder(plaza, "FountainColumn", 2.5, 7, Vector3.new(pc.X, plazaTop + 5, pc.Y), Color3.fromRGB(190, 185, 175), M.Concrete)
	cylinder(plaza, "FountainBowl", 8, 0.8, Vector3.new(pc.X, plazaTop + 8.5, pc.Y), Color3.fromRGB(190, 185, 175), M.Concrete)
	for _, offset in { Vector2.new(-30, 0), Vector2.new(30, 0), Vector2.new(0, -30), Vector2.new(0, 30) } do
		local p = pc + offset
		local facing = CFrame.lookAt(Vector3.new(p.X, plazaTop + 1, p.Y), Vector3.new(pc.X, plazaTop + 1, pc.Y))
		part(plaza, "BenchSeat", Vector3.new(8, 0.5, 2), facing, Color3.fromRGB(140, 100, 65), M.Wood)
		part(plaza, "BenchBack", Vector3.new(8, 2, 0.4), facing * CFrame.new(0, 1.2, 1), Color3.fromRGB(140, 100, 65), M.Wood)
	end
	for _, corner in { Vector2.new(-1, -1), Vector2.new(1, -1), Vector2.new(-1, 1), Vector2.new(1, 1) } do
		local p = pc + corner * (PLAZA.Size / 2 - Vector2.new(12, 12))
		tree(plaza, Vector3.new(p.X, plazaTop, p.Y), rng)
	end
	signBoard(plaza, "ลานกลางเมือง", Vector3.new(30, 6, 0.6), CFrame.lookAt(Vector3.new(pc.X, plazaTop + 3.5, pc.Y + PLAZA.Size.Y / 2 - 4), Vector3.new(pc.X, plazaTop + 3.5, pc.Y + PLAZA.Size.Y)), Color3.fromRGB(240, 220, 170))

	-- สวน
	local park = Instance.new("Model")
	park.Name = "Park"
	park.Parent = city
	local kc = PARK.Center
	part(park, "Lawn", Vector3.new(PARK.Size.X, 1, PARK.Size.Y), CFrame.new(kc.X, G + 0.35 - 0.5, kc.Y), C.ParkGrass, M.Grass)
	part(park, "PathX", Vector3.new(PARK.Size.X, 1, 6), CFrame.new(kc.X, G + 0.4 - 0.5, kc.Y), C.Walk, M.Pavement)
	part(park, "PathZ", Vector3.new(6, 1, PARK.Size.Y), CFrame.new(kc.X, G + 0.4 - 0.5, kc.Y), C.Walk, M.Pavement)
	for _ = 1, 10 do
		local p = kc + Vector2.new(rng:NextNumber(-0.45, 0.45) * PARK.Size.X, rng:NextNumber(-0.42, 0.42) * PARK.Size.Y)
		if math.abs(p.X - kc.X) > 6 and math.abs(p.Y - kc.Y) > 6 then
			tree(park, Vector3.new(p.X, G + 0.35, p.Y), rng)
		end
	end

	-- ตึกฉาก
	local fillers = folder(city, "BackgroundBuildings")
	local fillerColors = { Color3.fromRGB(200, 190, 170), Color3.fromRGB(170, 160, 150), Color3.fromRGB(210, 180, 150), Color3.fromRGB(150, 160, 170) }
	for index, filler in FILLERS do
		local size = filler.Size
		local color = fillerColors[(index - 1) % #fillerColors + 1]
		local base = CFrame.new(filler.At.X, G + 0.2, filler.At.Y) * CFrame.Angles(0, math.rad(rng:NextInteger(-8, 8)), 0)
		part(fillers, "Building", size, base * CFrame.new(0, size.Y / 2, 0), color, M.Concrete)
		part(fillers, "Roof", Vector3.new(size.X + 1.5, 1, size.Z + 1.5), base * CFrame.new(0, size.Y + 0.5, 0), Color3.fromRGB(110, 90, 80), M.Concrete)
	end

	city.Parent = workspace
	lots.Parent = workspace

	-- ย้ายโรงงานเดิมไปที่ตั้งใหม่ (คงทิศเดิม)
	local factory = workspace:FindFirstChild("Factory", true)
	if factory and factory:IsA("Model") then
		local cf, size = factory:GetBoundingBox()
		local target = Vector3.new(FACTORY_SITE.X, G + 0.2 + size.Y / 2, FACTORY_SITE.Y)
		factory:PivotTo(factory:GetPivot() + (target - cf.Position))
	else
		warn("[TownBuilder] ไม่พบ Model ชื่อ Factory ใน Workspace -> ยังไม่ได้ย้ายโรงงาน")
	end

	-- จุดเกิดเริ่มต้นของ Roblox → ลานกลาง (ผู้เล่นจะถูกวาร์ปไปร้านตัวเองอยู่แล้ว)
	for _, child in workspace:GetDescendants() do
		if child:IsA("SpawnLocation") then
			child.CFrame = CFrame.new(pc.X, plazaTop + child.Size.Y / 2, pc.Y + 45)
		end
	end

	if recording then
		ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
	else
		pcall(function()
			ChangeHistoryService:SetWaypoint("Build town (fishbone)")
		end)
	end
	print(("[TownBuilder] สร้างเมืองเสร็จ: %d ชิ้น พื้นที่ %dx%d stud (ของเดิมเก็บไว้ที่ ServerStorage.City_Backup)"):format(#city:GetDescendants(), 1400, 1160))
	return city
end

return TownBuilder
