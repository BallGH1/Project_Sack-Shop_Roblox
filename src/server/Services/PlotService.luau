-- PlotService: แจกล็อตร้าน 6 ล็อตให้ผู้เล่นตอนเข้าเกม และคืนล็อตตอนออก
--
-- โครงสร้างที่ต้องมีใน Workspace (สร้างเองใน Studio หรือปล่อยให้ระบบสร้างล็อตชั่วคราวให้):
--   Workspace
--     Plots (Folder)
--       Plot1 (Model)  ... Plot6
--         Base        (Part)  พื้นร้าน = PrimaryPart
--         SpawnPoint  (Part)  จุดที่ผู้เล่นเกิด หน้าตรงของ part (-Z) คือทิศที่ผู้เล่นหันหน้า
--         Sign        (Part, ไม่บังคับ)
--           SignGui (SurfaceGui)
--             OwnerLabel (TextLabel)
--
-- ข้อมูลที่ระบบอื่นใช้ได้:
--   plot:GetAttribute("PlotId")        -> 1..6
--   plot:GetAttribute("OwnerUserId")   -> 0 = ว่าง
--   player:GetAttribute("PlotId")      -> ล็อตของผู้เล่น (client ก็อ่านได้)

local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local ShopBuilder = require(script.Parent.Parent.Modules.ShopBuilder)
local Ground = require(script.Parent.Parent.Modules.Ground)

local PlotService = {}

local plotsFolder: Folder
local plotByPlayer: { [Player]: Model } = {}
local characterConnections: { [Player]: RBXScriptConnection } = {}

local plotAssignedEvent = Instance.new("BindableEvent")
local plotReleasedEvent = Instance.new("BindableEvent")
-- PlotService.PlotAssigned:Connect(function(player, plot) ... end)
PlotService.PlotAssigned = plotAssignedEvent.Event
-- PlotService.PlotReleased:Connect(function(player, plot) ... end)  -> ใช้ล้างของในร้าน
PlotService.PlotReleased = plotReleasedEvent.Event

---------------------------------------------------------------------
-- ร้านเริ่มต้นสร้างด้วยโค้ด (ShopBuilder) ถ้ายังไม่มี Workspace.Plots ที่ทำเองใน Studio
---------------------------------------------------------------------

-- ของเก่าที่ตอนนี้กลายเป็นของตกแต่ง (เคาน์เตอร์พาเลท + ราวท่อเหล็กเก่า ย้าย/เก็บได้) → ลบของติดร้านเดิมทิ้ง
local LEGACY_NAMES = {
	-- Fixtures เดิม
	RackSlots = true,
	Register = true,
	CheckoutSpot1 = true,
	CheckoutSpot2 = true,
	CashierSpot = true,
	NpcBrowse = true,
	NoBuildCheckout = true,
	NoBuildCashier = true,
	NoBuildRackAisle = true,
	-- Props เดิม (ตัวเคาน์เตอร์ / ราว)
	OldRack = true,
	PalletLow = true,
	PalletHigh = true,
	CounterTop = true,
	CashBox = true,
}

local TAPE_COLOR = Color3.fromRGB(230, 190, 40)

-- กรอบเทปเหลืองรอบโซนเปิดกระสอบ: สร้างใหม่จากขนาด SackOpenZone ให้ต่อกันเป็นสี่เหลี่ยมเรียบร้อย
local function buildSackZoneFrame(plot: Instance)
	local zone = plot:FindFirstChild("SackOpenZone", true)
	if not (zone and zone:IsA("BasePart")) then
		return
	end
	local parent = zone.Parent :: Instance
	for _, child in parent:GetChildren() do
		if child.Name == "Tape" or child.Name == "SackZoneFrame" then
			child:Destroy() -- เทปแบบเก่า (ขาด ๆ ไม่ต่อกัน)
		end
	end
	local frame = Instance.new("Model")
	frame.Name = "SackZoneFrame"
	frame.Parent = parent

	local size = zone.Size
	local floor = zone.CFrame * CFrame.new(0, -size.Y / 2, 0) -- ผิวพื้นใต้โซน
	local width, height = 0.5, 0.06
	local function strip(name: string, stripSize: Vector3, offset: Vector3, transparency: number?)
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Material = Enum.Material.SmoothPlastic
		p.Color = TAPE_COLOR
		p.Transparency = transparency or 0
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Size = stripSize
		p.CFrame = floor * CFrame.new(offset + Vector3.new(0, stripSize.Y / 2, 0))
		p.Parent = frame
	end
	local hx, hz = size.X / 2 - width / 2, size.Z / 2 - width / 2
	strip("TapeFront", Vector3.new(size.X, height, width), Vector3.new(0, 0, -hz))
	strip("TapeBack", Vector3.new(size.X, height, width), Vector3.new(0, 0, hz))
	strip("TapeLeft", Vector3.new(width, height, size.Z - width * 2), Vector3.new(-hx, 0, 0))
	strip("TapeRight", Vector3.new(width, height, size.Z - width * 2), Vector3.new(hx, 0, 0))
	-- พื้นโปร่ง ๆ ในกรอบ ให้มองออกว่าเป็นโซน
	strip("ZoneFill", Vector3.new(size.X - width * 2, height / 2, size.Z - width * 2), Vector3.zero, 0.85)
end

-- ล้างของที่ระบบสร้างตอนเล่น (เผื่อ copy ร้านมาจากตอนกด Play): ปุ่มกด, เสื้อบนราว, ของตกแต่งของผู้เล่น
-- ระบบจะสร้างของพวกนี้ใหม่เองจากข้อมูลผู้เล่น
local function sanitizePlot(plot: Instance)
	for _, descendant in plot:GetDescendants() do
		if LEGACY_NAMES[descendant.Name] and descendant.Parent and (descendant.Parent.Name == "Fixtures" or descendant.Parent.Name == "Props") then
			descendant:Destroy()
		end
	end
	buildSackZoneFrame(plot)
	for _, descendant in plot:GetDescendants() do
		if descendant:IsA("ProximityPrompt") or (descendant:IsA("Model") and descendant.Name == "DisplayShirt") then
			descendant:Destroy()
		end
	end
	local furniture = plot:FindFirstChild("Furniture")
	if furniture then
		furniture:ClearAllChildren()
	end
	plot:SetAttribute("OwnerUserId", 0)
end

-- ล็อตร้านที่กำหนดไว้ในแมพ (Workspace.PlotLocations/PlotLocation1..N สร้างโดย TownBuilder หรือวางเอง)
--   แต่ละอันเป็น Part ขนาดเท่าพื้นที่ล็อต ด้าน -Z = หน้าร้าน (ฝั่งถนน) → ร้านวางชิดขอบหน้า
-- คืนรายการ CFrame ของ "กลางขอบหน้า ระดับพื้น" เรียงตามเลข (ไม่มีโฟลเดอร์ = ว่าง)
local function getPlotLocations(): { CFrame }
	local container = workspace:FindFirstChild("PlotLocations", true)
	if not container then
		return {}
	end
	local found = {}
	for _, child in container:GetChildren() do
		local index = tonumber(child.Name:match("^PlotLocation(%d+)$"))
		if index and child:IsA("BasePart") then
			table.insert(found, { Index = index, Part = child })
		end
	end
	table.sort(found, function(a, b)
		return a.Index < b.Index
	end)
	local fronts = {}
	for _, entry in found do
		local marker = entry.Part :: BasePart
		table.insert(fronts, marker.CFrame * CFrame.new(0, -marker.Size.Y / 2, -marker.Size.Z / 2))
		-- กรอบล็อตใช้ตอนแต่งแมพเท่านั้น ตอนเล่นซ่อนไว้
		for _, piece in { marker, table.unpack(marker:GetDescendants()) } do
			if piece:IsA("BasePart") then
				piece.Transparency = 1
				piece.CanCollide = false
				piece.CanQuery = false
				piece.CanTouch = false
			elseif piece:IsA("SurfaceGui") then
				piece.Enabled = false
			end
		end
	end
	return fronts
end

-- กลางขอบหน้าของ Base ระดับผิวล่าง (หน้าร้าน = -Z ของ Base)
local function plotFront(plot: Model): CFrame?
	local base = plot:FindFirstChild("Base")
	if not (base and base:IsA("BasePart")) then
		return nil
	end
	return base.CFrame * CFrame.new(0, -base.Size.Y / 2, -base.Size.Z / 2)
end

-- จุดอ้างอิงของล็อต = กลางพื้น Base ระดับผิวล่าง (เหมือน origin ที่ ShopBuilder ใช้)
local function plotOrigin(plot: Model): CFrame?
	local base = plot:FindFirstChild("Base")
	if not (base and base:IsA("BasePart")) then
		return nil
	end
	return base.CFrame * CFrame.new(0, -base.Size.Y / 2, 0)
end

local function buildPlaceholderPlots(): Folder
	local folder = Instance.new("Folder")
	folder.Name = "Plots"

	local count = GameConfig.Plots.Count
	local radius = GameConfig.Plots.PlaceholderRadius
	local size = GameConfig.Plots.PlaceholderSize

	-- ร้านต้นแบบที่แต่งเองใน Studio (Workspace.ShopTemplate หรือ ServerStorage.ShopTemplate) → copy ไปทุกล็อต
	local template = workspace:FindFirstChild("ShopTemplate", true) or ServerStorage:FindFirstChild("ShopTemplate")
	local templateOrigin = if template and template:IsA("Model") then plotOrigin(template) else nil
	if template and not templateOrigin then
		warn("[PlotService] ShopTemplate ต้องเป็น Model ที่มี Part ชื่อ Base -> ใช้ร้านจากโค้ดแทน")
	end
	if template then
		template.Parent = ServerStorage -- เก็บต้นฉบับไว้ ไม่ให้โผล่ในแมพ
	end
	local templateFront = if template and templateOrigin then plotFront(template :: Model) else nil

	-- ตำแหน่งล็อต: ตามแมพ (PlotLocations) ถ้ามี ไม่งั้นเรียงเป็นวงกลมรอบโรงงาน (แบบเดิม)
	local locations = getPlotLocations()
	if #locations > 0 and #locations < count then
		warn(("[PlotService] PlotLocations มีแค่ %d ล็อต แต่ตั้งไว้ %d ร้าน"):format(#locations, count))
		count = #locations
	end

	for i = 1, count do
		local front: CFrame? = locations[i]
		local origin
		if front then
			origin = front * CFrame.new(0, 0, size / 2) -- กลางพื้นร้าน ห่างจากขอบหน้าครึ่งหนึ่ง
		else
			local angle = (i - 1) / count * math.pi * 2
			local x, z = math.cos(angle) * radius, math.sin(angle) * radius
			local groundY = Ground.GetY(Vector3.new(x, 0, z))
			-- วางบนพื้นจริง และหันหน้าร้าน (-Z) เข้าหาโรงงานที่จุดกลางแมพ
			origin = CFrame.lookAt(Vector3.new(x, groundY, z), Vector3.new(0, groundY, 0))
		end
		if template and templateOrigin then
			local plot = (template :: Model):Clone()
			plot.Name = "Plot" .. i
			if front and templateFront then
				-- ชิดขอบหน้าล็อต (ร้านที่ใหญ่ขึ้นตอนอัพเกรดจะขยายไปด้านหลัง)
				plot:PivotTo(front * templateFront:ToObjectSpace(plot:GetPivot()))
			else
				plot:PivotTo(origin * templateOrigin:ToObjectSpace(plot:GetPivot()))
			end
			plot:SetAttribute("PlotId", i)
			sanitizePlot(plot)
			plot.Parent = folder
		else
			assert(not GameConfig.World.UseStudioMap, "[PlotService] UseStudioMap = true แต่ไม่พบโฟลเดอร์ Plots หรือ Model ShopTemplate (ที่มี Base) ใน Workspace")
			ShopBuilder.Build(i, origin, size).Parent = folder
		end
	end

	folder.Parent = workspace
	if template and templateOrigin then
		print("[PlotService] copy ShopTemplate ไปวาง " .. count .. " ล็อต")
	else
		print("[PlotService] ไม่พบ Workspace.Plots / ShopTemplate -> สร้างร้านเริ่มต้น " .. count .. " ล็อตด้วย ShopBuilder")
	end
	return folder
end

---------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------

local function getPlots(): { Model }
	local plots = {}
	for _, child in plotsFolder:GetChildren() do
		if child:IsA("Model") then
			table.insert(plots, child)
		end
	end
	table.sort(plots, function(a, b)
		return (a:GetAttribute("PlotId") or 0) < (b:GetAttribute("PlotId") or 0)
	end)
	return plots
end

local function validatePlots()
	local plots = getPlots()
	if #plots < GameConfig.Plots.Count then
		warn(("[PlotService] มีล็อตแค่ %d แต่ตั้งไว้ %d ผู้เล่น"):format(#plots, GameConfig.Plots.Count))
	end
	for index, plot in plots do
		assert(plot:FindFirstChild("Base"), "[PlotService] " .. plot:GetFullName() .. " ไม่มี Part ชื่อ Base")
		assert(plot:FindFirstChild("SpawnPoint"), "[PlotService] " .. plot:GetFullName() .. " ไม่มี Part ชื่อ SpawnPoint")
		if plot:GetAttribute("PlotId") == nil then
			-- ล็อตที่สร้างเองใน Studio อาจลืมใส่ attribute -> เติมจากเลขท้ายชื่อหรือลำดับ
			plot:SetAttribute("PlotId", tonumber(plot.Name:match("%d+$")) or index)
		end
		plot:SetAttribute("OwnerUserId", 0)
	end
end

local function updateSign(plot: Model, owner: Player?)
	local sign = plot:FindFirstChild("Sign")
	local label = sign and sign:FindFirstChild("OwnerLabel", true)
	if label and label:IsA("TextLabel") then
		label.Text = if owner then owner.DisplayName .. "'s Shop" else "Available"
	end
end

local function findFreePlot(): Model?
	for _, plot in getPlots() do
		if plot:GetAttribute("OwnerUserId") == 0 then
			return plot
		end
	end
	return nil
end

local function teleportToPlot(player: Player, character: Model)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if not root then
		return
	end
	if not character.Parent then
		character.AncestryChanged:Wait()
	end
	task.wait() -- รอให้ engine วางตัวละครที่ spawn ปกติเสร็จก่อน แล้วค่อยย้าย

	local plot = plotByPlayer[player]
	local spawnPoint = plot and plot:FindFirstChild("SpawnPoint")
	if spawnPoint and spawnPoint:IsA("BasePart") and character.Parent then
		character:PivotTo(spawnPoint.CFrame + Vector3.new(0, 3, 0))
	end
end

---------------------------------------------------------------------
-- Player lifecycle
---------------------------------------------------------------------

local function onPlayerAdded(player: Player)
	local plot = findFreePlot()
	if not plot then
		player:Kick("เซิร์ฟเวอร์เต็ม ไม่มีล็อตร้านว่าง (Server full)")
		return
	end

	plot:SetAttribute("OwnerUserId", player.UserId)
	plotByPlayer[player] = plot
	player:SetAttribute("PlotId", plot:GetAttribute("PlotId"))
	updateSign(plot, player)

	characterConnections[player] = player.CharacterAdded:Connect(function(character)
		teleportToPlot(player, character)
	end)
	if player.Character then
		task.spawn(teleportToPlot, player, player.Character)
	end

	plotAssignedEvent:Fire(player, plot)
end

local function onPlayerRemoving(player: Player)
	local connection = characterConnections[player]
	if connection then
		connection:Disconnect()
		characterConnections[player] = nil
	end

	local plot = plotByPlayer[player]
	if not plot then
		return
	end
	plotByPlayer[player] = nil
	plotReleasedEvent:Fire(player, plot)
	plot:SetAttribute("OwnerUserId", 0)
	updateSign(plot, nil)
end

---------------------------------------------------------------------
-- Public API
---------------------------------------------------------------------

function PlotService:GetPlot(player: Player): Model?
	return plotByPlayer[player]
end

function PlotService:GetOwner(plot: Model): Player?
	local userId = plot:GetAttribute("OwnerUserId")
	if not userId or userId == 0 then
		return nil
	end
	return Players:GetPlayerByUserId(userId)
end

function PlotService:GetAllPlots(): { Model }
	return getPlots()
end

---------------------------------------------------------------------
-- Init / Start
---------------------------------------------------------------------

function PlotService:Init()
	local existing = workspace:FindFirstChild("Plots", true)
	if existing and not existing:IsA("Folder") then
		warn("[PlotService] พบ " .. existing:GetFullName() .. " แต่ไม่ใช่ Folder -> ไม่ใช้")
		existing = nil
	end
	plotsFolder = if existing then existing :: Folder else buildPlaceholderPlots()
	for _, plot in plotsFolder:GetChildren() do
		sanitizePlot(plot)
	end
	validatePlots()
	for _, plot in getPlots() do
		updateSign(plot, nil)
	end
end

function PlotService:Start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
end

return PlotService
