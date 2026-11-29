-- NeighborhoodBuilder: เติมบ้านคน / ตึกแถว / คอนโด / โกดัง / ร้านสะดวกซื้อ ลงที่ว่างในเมือง (รันใน Studio ตอนแก้แมพ)
--   require(game.ServerScriptService.Server.Modules.NeighborhoodBuilder).Build()
-- ผลลัพธ์อยู่ใน Workspace.City.Neighborhood (ลบทิ้งทั้งโฟลเดอร์แล้วรันใหม่ได้ ถ้าอยากสุ่มใหม่ เปลี่ยน seed)
--
-- กติกา: ไม่ทับถนน/ทางเท้า ร้านบริการ ลานกลาง สวน ต้นไม้ โรงงาน ShopTemplate และล็อตร้านผู้เล่น (PlotLocations)
--         หันหน้าเข้าถนนที่ใกล้ที่สุด และวางขนานกับถนน

local NeighborhoodBuilder = {}

local function material(name: string): Enum.Material
	local ok, result = pcall(function()
		return (Enum.Material :: any)[name]
	end)
	return if ok and result then result else Enum.Material.SmoothPlastic
end

local M = {
	Concrete = material("Concrete"),
	Plaster = material("Plaster"),
	Brick = material("Brick"),
	Glass = material("Glass"),
	Metal = material("Metal"),
	Corrugated = material("CorrodedMetal"),
	Roof = material("RoofShingles"),
	Wood = material("Wood"),
	Plastic = Enum.Material.SmoothPlastic,
}

local HOUSE_COLORS = {
	Color3.fromRGB(238, 226, 200), Color3.fromRGB(214, 232, 220), Color3.fromRGB(240, 214, 190),
	Color3.fromRGB(220, 224, 240), Color3.fromRGB(246, 238, 226), Color3.fromRGB(232, 210, 210),
}
local ROOF_COLORS = { Color3.fromRGB(150, 70, 55), Color3.fromRGB(90, 90, 100), Color3.fromRGB(120, 85, 60), Color3.fromRGB(70, 100, 130) }
local SHOP_COLORS = { Color3.fromRGB(205, 195, 180), Color3.fromRGB(190, 175, 160), Color3.fromRGB(215, 205, 190), Color3.fromRGB(180, 185, 190) }
local SIGN_COLORS = { Color3.fromRGB(200, 60, 50), Color3.fromRGB(40, 110, 180), Color3.fromRGB(230, 170, 40), Color3.fromRGB(60, 150, 90), Color3.fromRGB(150, 70, 160) }
local TOWER_COLORS = { Color3.fromRGB(200, 200, 205), Color3.fromRGB(170, 180, 190), Color3.fromRGB(225, 215, 200), Color3.fromRGB(150, 160, 175) }
local GLASS = Color3.fromRGB(120, 170, 210)
local DARK = Color3.fromRGB(60, 55, 52)

local rng: Random

local function pick<T>(list: { T }): T
	return list[rng:NextInteger(1, #list)]
end

local function part(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, mat: Enum.Material, props: { [string]: any }?): BasePart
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

local function wedge(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, mat: Enum.Material): BasePart
	local p = Instance.new("WedgePart")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = mat
	p.Parent = parent
	return p
end

---------------------------------------------------------------------
-- แบบอาคาร: ทุกตัวรับ (model, cf ที่พื้น หน้า = -Z, ขนาด) และวางเอง
---------------------------------------------------------------------

local TYPES = {}

-- บ้านเดี่ยว หลังคาจั่ว + ประตู หน้าต่าง รั้วหน้าบ้าน
TYPES.House = {
	Size = function()
		return Vector3.new(rng:NextInteger(16, 22), rng:NextInteger(10, 13), rng:NextInteger(16, 22))
	end,
	Build = function(model: Model, cf: CFrame, s: Vector3)
		local w, h, d = s.X, s.Y, s.Z
		local wall = pick(HOUSE_COLORS)
		local roof = pick(ROOF_COLORS)
		part(model, "Body", Vector3.new(w, h, d), cf * CFrame.new(0, h / 2, 0), wall, M.Plaster)
		local rise = rng:NextNumber(4, 6)
		-- หลังคาจั่ว: wedge 2 ชิ้น ลาดลงหน้าและหลัง
		wedge(model, "RoofFront", Vector3.new(w + 1.5, rise, d / 2 + 1), cf * CFrame.new(0, h + rise / 2, -d / 4 - 0.5), roof, M.Roof)
		wedge(model, "RoofBack", Vector3.new(w + 1.5, rise, d / 2 + 1), cf * CFrame.new(0, h + rise / 2, d / 4 + 0.5) * CFrame.Angles(0, math.pi, 0), roof, M.Roof)
		part(model, "Door", Vector3.new(3.5, 7, 0.3), cf * CFrame.new(0, 3.5, -d / 2 - 0.1), Color3.fromRGB(110, 75, 50), M.Wood)
		for _, x in { -w / 4 - 1, w / 4 + 1 } do
			part(model, "Window", Vector3.new(3.6, 3.6, 0.3), cf * CFrame.new(x, h * 0.55, -d / 2 - 0.1), GLASS, M.Glass, { Transparency = 0.2 })
		end
		-- รั้วเตี้ยหน้าบ้าน เว้นทางเข้า
		local fence = Color3.fromRGB(235, 235, 230)
		local half = (w - 6) / 2
		for _, sign in { -1, 1 } do
			part(model, "Fence", Vector3.new(half, 3, 0.6), cf * CFrame.new(sign * (3 + half / 2), 1.5, -d / 2 - 5), fence, M.Concrete)
		end
	end,
}

-- ตึกแถว 2-4 ชั้น หลายคูหา ชั้นล่างประตูเหล็กม้วน + ป้ายร้าน
TYPES.Shophouse = {
	Size = function()
		local units = rng:NextInteger(3, 5)
		local floors = rng:NextInteger(2, 4)
		return Vector3.new(units * 12, floors * 8 + 1, rng:NextInteger(20, 24))
	end,
	Build = function(model: Model, cf: CFrame, s: Vector3)
		local w, h, d = s.X, s.Y, s.Z
		local units = math.floor(w / 12 + 0.5)
		local floors = math.floor((h - 1) / 8 + 0.5)
		part(model, "Body", Vector3.new(w, h, d), cf * CFrame.new(0, h / 2, 0), pick(SHOP_COLORS), M.Concrete)
		part(model, "Parapet", Vector3.new(w + 0.6, 1.2, d + 0.6), cf * CFrame.new(0, h + 0.6, 0), Color3.fromRGB(150, 145, 140), M.Concrete)
		part(model, "Canopy", Vector3.new(w, 0.4, 4), cf * CFrame.new(0, 7.6, -d / 2 - 2), Color3.fromRGB(110, 110, 115), M.Metal)
		for u = 1, units do
			local x = -w / 2 + (u - 0.5) * 12
			part(model, "Shutter", Vector3.new(10, 6.6, 0.3), cf * CFrame.new(x, 3.3, -d / 2 - 0.1), if rng:NextNumber() < 0.5 then Color3.fromRGB(150, 150, 150) else GLASS, M.Metal)
			part(model, "Sign", Vector3.new(10.5, 1.6, 0.4), cf * CFrame.new(x, 8.8, -d / 2 - 0.2), pick(SIGN_COLORS), M.Plastic)
			for f = 2, floors do
				part(model, "Window", Vector3.new(8, 3.6, 0.3), cf * CFrame.new(x, (f - 1) * 8 + 4.8, -d / 2 - 0.1), GLASS, M.Glass, { Transparency = 0.15 })
			end
		end
	end,
}

-- คอนโด / ออฟฟิศสูง: แถบกระจกรอบตึกทุกชั้น
TYPES.Tower = {
	Size = function()
		local floors = rng:NextInteger(6, 14)
		return Vector3.new(rng:NextInteger(28, 42), floors * 7 + 2, rng:NextInteger(24, 34))
	end,
	Build = function(model: Model, cf: CFrame, s: Vector3)
		local w, h, d = s.X, s.Y, s.Z
		part(model, "Body", Vector3.new(w, h, d), cf * CFrame.new(0, h / 2, 0), pick(TOWER_COLORS), M.Concrete)
		local floors = math.floor((h - 2) / 7)
		for f = 1, floors do
			part(model, "GlassBand", Vector3.new(w + 0.3, 2.6, d + 0.3), cf * CFrame.new(0, f * 7 - 1.5, 0), GLASS, M.Glass, { Transparency = 0.1 })
		end
		part(model, "Lobby", Vector3.new(math.min(w - 6, 16), 5, 0.4), cf * CFrame.new(0, 2.5, -d / 2 - 0.1), GLASS, M.Glass)
		part(model, "RoofBox", Vector3.new(w * 0.35, 4, d * 0.35), cf * CFrame.new(rng:NextNumber(-w / 5, w / 5), h + 2, 0), Color3.fromRGB(130, 130, 135), M.Metal)
	end,
}

-- โกดัง (แถวโรงงาน): สังกะสี ประตูม้วนใหญ่
TYPES.Warehouse = {
	Size = function()
		return Vector3.new(rng:NextInteger(36, 56), rng:NextInteger(14, 18), rng:NextInteger(28, 38))
	end,
	Build = function(model: Model, cf: CFrame, s: Vector3)
		local w, h, d = s.X, s.Y, s.Z
		part(model, "Body", Vector3.new(w, h, d), cf * CFrame.new(0, h / 2, 0), pick({ Color3.fromRGB(150, 160, 165), Color3.fromRGB(170, 150, 120), Color3.fromRGB(120, 140, 150) }), M.Corrugated)
		part(model, "Roof", Vector3.new(w + 1, 1, d + 1), cf * CFrame.new(0, h + 0.5, 0), Color3.fromRGB(110, 110, 115), M.Metal)
		part(model, "Door", Vector3.new(math.min(w * 0.4, 18), h * 0.65, 0.3), cf * CFrame.new(0, h * 0.325, -d / 2 - 0.1), Color3.fromRGB(95, 95, 100), M.Metal)
		part(model, "Stripe", Vector3.new(w, 1, 0.3), cf * CFrame.new(0, h * 0.8, -d / 2 - 0.1), Color3.fromRGB(230, 180, 40), M.Plastic)
	end,
}

-- ร้านสะดวกซื้อ / ร้านโชห่วยเล็ก ๆ: หน้ากระจก กันสาดสี ป้าย
TYPES.MiniMart = {
	Size = function()
		return Vector3.new(rng:NextInteger(16, 20), 9, rng:NextInteger(14, 18))
	end,
	Build = function(model: Model, cf: CFrame, s: Vector3)
		local w, h, d = s.X, s.Y, s.Z
		local accent = pick(SIGN_COLORS)
		part(model, "Body", Vector3.new(w, h, d), cf * CFrame.new(0, h / 2, 0), Color3.fromRGB(240, 240, 238), M.Concrete)
		part(model, "Front", Vector3.new(w - 2, 6, 0.3), cf * CFrame.new(0, 3.2, -d / 2 - 0.1), GLASS, M.Glass, { Transparency = 0.2 })
		part(model, "SignBand", Vector3.new(w, 1.8, 0.5), cf * CFrame.new(0, h - 1.2, -d / 2 - 0.2), accent, M.Plastic)
		part(model, "Awning", Vector3.new(w, 0.4, 3), cf * CFrame.new(0, 6.8, -d / 2 - 1.5) * CFrame.Angles(math.rad(-10), 0, 0), accent, M.Plastic)
	end,
}

---------------------------------------------------------------------
-- วางลงที่ว่าง
---------------------------------------------------------------------

function NeighborhoodBuilder.Build(seed: number?)
	rng = Random.new(seed or 20261125)
	local city = workspace:FindFirstChild("City")
	assert(city and city:FindFirstChild("Roads"), "[NeighborhoodBuilder] ต้องสร้างเมืองด้วย TownBuilder ก่อน")

	local ChangeHistoryService = game:GetService("ChangeHistoryService")
	local recording
	pcall(function()
		recording = ChangeHistoryService:TryBeginRecording("Build neighborhood")
	end)

	local old = city:FindFirstChild("Neighborhood")
	if old then
		old:Destroy()
	end
	local hood = Instance.new("Folder")
	hood.Name = "Neighborhood"
	hood.Parent = city

	local ground = city:FindFirstChild("CityGround") :: BasePart
	local G = ground.Position.Y + ground.Size.Y / 2
	local halfX, halfZ = ground.Size.X / 2 - 6, ground.Size.Z / 2 - 6

	-- ชิ้นถนน (ไว้หาทิศหันหน้า)
	local roadParts = {}
	for _, p in city.Roads:GetDescendants() do
		if p:IsA("BasePart") and p.Name == "Road" then
			table.insert(roadParts, p)
		end
	end

	local blockers = { city.Roads, hood }
	for _, name in { "Services", "Plaza", "Park", "Trees", "BackgroundBuildings" } do
		local f = city:FindFirstChild(name)
		if f then
			table.insert(blockers, f)
		end
	end
	for _, name in { "Factory", "ShopTemplate", "Plots" } do
		local f = workspace:FindFirstChild(name)
		if f then
			table.insert(blockers, f)
		end
	end
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = blockers

	local lots = {}
	local lotFolder = workspace:FindFirstChild("PlotLocations")
	if lotFolder then
		for _, lot in lotFolder:GetChildren() do
			if lot:IsA("BasePart") then
				table.insert(lots, lot)
			end
		end
	end
	local factory = workspace:FindFirstChild("Factory")
	local factoryPos = if factory then (factory :: Model):GetPivot().Position else Vector3.new(1e6, 0, 1e6)

	local function nearestRoad(pos: Vector3): (BasePart?, number)
		local best, bestDist = nil, math.huge
		for _, p in roadParts do
			local dx, dz = p.Position.X - pos.X, p.Position.Z - pos.Z
			local dist = dx * dx + dz * dz
			if dist < bestDist then
				best, bestDist = p, dist
			end
		end
		return best, math.sqrt(bestDist)
	end

	local function insideLot(pos: Vector3, radius: number): boolean
		for _, lot in lots do
			local l = lot.CFrame:PointToObjectSpace(pos)
			if math.abs(l.X) < lot.Size.X / 2 + radius and math.abs(l.Z) < lot.Size.Z / 2 + radius then
				return true
			end
		end
		return false
	end

	local placed = 0
	local function tryPlace(typeName: string, x: number, z: number, groundY: number, bounds: Vector2): boolean
		local def = TYPES[typeName]
		local size = def.Size()
		local pos = Vector3.new(x, groundY, z)
		local road, dist = nearestRoad(pos)
		local look
		if road and dist < 220 then
			-- ขนานกับถนน หันหน้าเข้าหาถนน
			local right = road.CFrame.RightVector
			right = Vector3.new(right.X, 0, right.Z).Unit
			local toRoad = road.Position - pos
			look = if toRoad:Dot(right) > 0 then right else -right
		else
			look = pick({ Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis })
		end
		local cf = CFrame.lookAt(pos, pos + look)
		local radius = math.sqrt(size.X * size.X + size.Z * size.Z) / 2
		if math.abs(x) + radius > bounds.X or math.abs(z) + radius > bounds.Y then
			return false
		end
		if insideLot(pos, radius + 4) then
			return false
		end
		-- เผื่อรั้ว/กันสาดด้านหน้า + ระยะห่างจากของอื่น
		-- ก้นกล่องต่ำกว่าพื้นนิดหน่อย ให้ชนผิวถนน/ทางเท้า (สูงกว่าพื้นหญ้าไม่ถึง 1 stud)
		local check = cf * CFrame.new(0, size.Y / 2 - 0.3, -1.5)
		if #workspace:GetPartBoundsInBox(check, Vector3.new(size.X + 6, size.Y, size.Z + 9), params) > 0 then
			return false
		end
		local model = Instance.new("Model")
		model.Name = typeName
		def.Build(model, cf, size)
		model.Parent = hood
		placed += 1
		return true
	end

	local function pass(step: number, choose: (Vector3) -> string?)
		local count = 0
		for x = -halfX, halfX, step do
			for z = -halfZ, halfZ, step do
				local jx, jz = x + rng:NextNumber(-step * 0.3, step * 0.3), z + rng:NextNumber(-step * 0.3, step * 0.3)
				local typeName = choose(Vector3.new(jx, 0, jz))
				if typeName then
					tryPlace(typeName, jx, jz, G, Vector2.new(halfX, halfZ))
				end
				count += 1
				if count % 60 == 0 then
					task.wait()
				end
			end
		end
	end

	local function nearFactory(p: Vector3): boolean
		return (Vector3.new(p.X, 0, p.Z) - Vector3.new(factoryPos.X, 0, factoryPos.Z)).Magnitude < 170
	end

	-- 1) ตึกใหญ่: โกดังแถวโรงงาน, คอนโดริมเมือง, ตึกแถวริมถนนใหญ่
	pass(64, function(p)
		if nearFactory(p) then
			return "Warehouse"
		elseif math.abs(p.X) > 540 or math.abs(p.Z) > 470 then
			return if rng:NextNumber() < 0.7 then "Tower" else "Shophouse"
		elseif math.abs(p.Z) < 140 then
			return "Shophouse"
		end
		return if rng:NextNumber() < 0.45 then "Shophouse" else nil
	end)
	-- 2) บ้านคน
	pass(32, function(p)
		if nearFactory(p) then
			return nil
		end
		return "House"
	end)
	-- 3) ร้านเล็ก ๆ เติมช่อง
	pass(24, function(p)
		if nearFactory(p) then
			return nil
		end
		return if rng:NextNumber() < 0.35 then "MiniMart" else "House"
	end)

	-- 4) ตึกสูงฉากหลังนอกเมือง (บน Baseplate ด้านเหนือ/ใต้)
	local base = workspace:FindFirstChild("Baseplate")
	if base and base:IsA("BasePart") then
		local top = base.Position.Y + base.Size.Y / 2
		local edgeZ = base.Size.Z / 2 - 8
		for _, sign in { -1, 1 } do
			for x = -halfX + 30, halfX - 30, 70 do
				local z = sign * (ground.Size.Z / 2 + (edgeZ - ground.Size.Z / 2) / 2)
				local def = TYPES.Tower
				local size = Vector3.new(rng:NextInteger(34, 50), rng:NextInteger(14, 24) * 7 + 2, rng:NextInteger(30, 44))
				local pos = Vector3.new(x + rng:NextNumber(-12, 12), top, z + rng:NextNumber(-10, 10))
				local cf = CFrame.lookAt(pos, pos + Vector3.new(0, 0, -sign))
				if #workspace:GetPartBoundsInBox(cf * CFrame.new(0, size.Y / 2 - 0.3, 0), size + Vector3.new(6, 0, 6), params) == 0 then
					local model = Instance.new("Model")
					model.Name = "SkylineTower"
					def.Build(model, cf, size)
					model.Parent = hood
					placed += 1
				end
			end
			task.wait()
		end
	end

	if recording then
		ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
	end
	local summary = {}
	for _, child in hood:GetChildren() do
		summary[child.Name] = (summary[child.Name] or 0) + 1
	end
	local parts = {}
	for name, n in summary do
		table.insert(parts, name .. " " .. n)
	end
	return ("วางอาคาร %d หลัง (%s) รวม %d ชิ้น"):format(placed, table.concat(parts, ", "), #hood:GetDescendants())
end

return NeighborhoodBuilder
