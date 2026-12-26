-- PlotService: ล็อตร้าน 6 ล็อต ผู้เล่นเลือกเองจากหน้าเมนูตอนเข้าเกม (Remotes.PlotAction "Claim") และคืนล็อตตอนออก
--   ก่อนเลือก GetPlot(player) = nil → ระบบที่ต้องใช้ร้านให้รอด้วย PlotService:WaitForPlot(player)
--   ข้อมูลผู้เล่นจำแปลงล่าสุดไว้ (Data.LastPlotId / player attribute "LastPlotId") ให้เมนูเลือกไว้ก่อน
--
-- แปลงสร้างตอนเริ่มเซิร์ฟจาก Workspace.PlotLocations/PlotLocation1..N (กรอบในแมพ 160x160):
--   Workspace.Plots.Plot<N> (Model)
--     Base        (Part)  กรอบแปลงล่องหน = PrimaryPart (ShopGrid ใช้เป็นจุดอ้างอิง)
--     SpawnPoint  (Part)  จุดเกิดหลังประตูหน้า หน้าตรงของ part (-Z) คือทิศที่ผู้เล่นหันหน้า
--     Fixtures/NpcSpawn   จุดเกิดลูกค้า NPC บนทางเท้าหน้าแปลง
--     Cells / Walls / Posts / Furniture  (BuildService / DecorService ใส่ของตามข้อมูลเจ้าของ)
--
-- ข้อมูลที่ระบบอื่นใช้ได้:
--   plot:GetAttribute("PlotId")        -> 1..6
--   plot:GetAttribute("OwnerUserId")   -> 0 = ว่าง
--   player:GetAttribute("PlotId")      -> ล็อตของผู้เล่น (client ก็อ่านได้)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local DataService = require(script.Parent.DataService)
local BuildConfig = require(ReplicatedStorage.Shared.Config.BuildConfig)
local ShopGrid = require(ReplicatedStorage.Shared.Building.ShopGrid)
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
-- สร้างแปลง (โครงเปล่า) ตาม Workspace.PlotLocations
--   ตัวร้านไม่ได้มากับแปลงแล้ว: พื้น/ผนังสร้างจากข้อมูลผู้เล่น (BuildService) ของตกแต่ง (DecorService)
---------------------------------------------------------------------

local function newFolder(name: string, parent: Instance): Folder
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	return folder
end

local function hiddenPart(name: string, size: Vector3, cframe: CFrame, parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cframe
	p.Transparency = 1
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Parent = parent
	return p
end

-- ล็อตร้านที่กำหนดไว้ในแมพ (Workspace.PlotLocations/PlotLocation1..N): Part ขนาดเท่าแปลง ด้าน -Z = หน้าแปลง (ถนน)
local function getPlotLocations(): { BasePart }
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
	local list = {}
	for _, entry in found do
		local marker = entry.Part :: BasePart
		table.insert(list, marker)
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
	return list
end

local function buildPlot(id: number, marker: BasePart): Model
	local model = Instance.new("Model")
	model.Name = "Plot" .. id
	-- streaming: ร้านทุกแปลงโหลดไว้ตลอด (เมนูเลือกแปลง ไปดูร้านคนอื่น ลูกค้าเดินเข้าร้าน)
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	-- Base = กรอบแปลงล่องหน ผิวล่าง = พื้นดิน (ShopGrid.GetFrame อ่านจากชิ้นนี้)
	local size = ShopGrid.Cell * ShopGrid.Count
	local bottom = marker.CFrame * CFrame.new(0, -marker.Size.Y / 2, 0)
	local base = hiddenPart("Base", Vector3.new(size, 0.2, size), bottom * CFrame.new(0, 0.1, 0), model)
	model.PrimaryPart = base

	-- จุดเกิดในร้าน หลังประตูหน้า หันหน้าเข้าร้าน (+Z)
	hiddenPart("SpawnPoint", Vector3.new(4, 1, 4), bottom * CFrame.new(BuildConfig.SpawnX, BuildConfig.FloorTop + 0.5, -72) * CFrame.Angles(0, math.pi, 0), model)

	-- ลูกค้า NPC เกิดบนทางเท้าหน้าแปลง แล้วหาทางเข้าประตูเอง
	local fixtures = newFolder("Fixtures", model)
	local outside = bottom * CFrame.new(0, 0, -ShopGrid.Half - 8)
	local groundY = Ground.GetY(outside.Position, { workspace:FindFirstChild("Plots") or model })
	hiddenPart("NpcSpawn", Vector3.one, CFrame.new(outside.X, groundY + 0.5, outside.Z), fixtures)

	for _, name in { "Cells", "Walls", "Posts", "Roofs", "Furniture" } do
		newFolder(name, model)
	end
	model:SetAttribute("PlotId", id)
	model:SetAttribute("OwnerUserId", 0)
	return model
end

local function buildPlots(): Folder
	local old = workspace:FindFirstChild("Plots")
	if old then
		old:Destroy() -- อาจเป็นของที่ copy มาจากตอนกด Play ระบบสร้างใหม่ทุกครั้ง
	end
	local folder = Instance.new("Folder")
	folder.Name = "Plots"
	folder.Parent = workspace

	local locations = getPlotLocations()
	assert(#locations > 0, "[PlotService] ไม่พบ Workspace.PlotLocations/PlotLocation1..N ในแมพ")
	if #locations < GameConfig.Plots.Count then
		warn(("[PlotService] PlotLocations มีแค่ %d ล็อต แต่ตั้งไว้ %d ร้าน"):format(#locations, GameConfig.Plots.Count))
	end
	for i = 1, math.min(#locations, GameConfig.Plots.Count) do
		buildPlot(i, locations[i]).Parent = folder
	end
	return folder
end

-- ล้างร้านตอนเจ้าของออก (พื้น ผนัง หลังคา ของตกแต่ง)
local function clearPlot(plot: Model)
	for _, name in { "Cells", "Walls", "Posts", "Roofs", "Furniture" } do
		local folder = plot:FindFirstChild(name)
		if folder then
			folder:ClearAllChildren()
		end
	end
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

-- เตรียมกรอบแปลงในแมพ (Map.LandGrid.Land<N>) สำหรับตอนเล่น
--   StartArea (พื้นปูนไว้โชว์ตอนแต่งแมพ) → ซ่อน ที่ดินจริงคือพื้นของ Cells
--   SignPost ปักอยู่ในช่องที่ซื้อได้ → ย้ายออกไปนอกขอบหน้าแปลง ไม่ให้โผล่กลางร้าน
local SIGN_POST_Z = -(ShopGrid.Half + 2.5)

-- ป้ายแปลงแบบใหม่: ป้ายครีมขอบไม้ ชื่อแปลง / เจ้าของ (คนละบรรทัด) + ย่าน + ป้ายขนาด
-- อ่านข้อความเดิมจากป้ายในแมพ ("แปลง N · ว่าง" / "ย่าน · 16x16") แล้วสร้างใหม่ (ทำตอนเริ่ม server ทุกครั้ง)
local SIGN_COLORS = {
	Cream = Color3.fromRGB(251, 245, 235),
	Kraft = Color3.fromRGB(226, 209, 186),
	Wood = Color3.fromRGB(122, 84, 52),
	Text = Color3.fromRGB(59, 40, 30),
	Text2 = Color3.fromRGB(125, 101, 84),
	Green = Color3.fromRGB(78, 154, 101),
}

local function signLabel(parent: Instance, order: number, text: string, font: Enum.Font, size: number, color: Color3): TextLabel
	local l = Instance.new("TextLabel")
	l.LayoutOrder = order
	l.BackgroundTransparency = 1
	l.AutomaticSize = Enum.AutomaticSize.X
	l.Size = UDim2.fromOffset(0, math.ceil(size * 1.55))
	l.Font = font
	l.TextSize = size
	l.TextColor3 = color
	l.Text = text
	l.Parent = parent
	return l
end

local function restyleLandSign(post: BasePart)
	local gui = post:FindFirstChildWhichIsA("BillboardGui", true)
	if not gui or gui:FindFirstChild("SignTag") then
		return
	end
	local labels = {}
	for _, child in gui:GetChildren() do
		if child:IsA("TextLabel") then
			table.insert(labels, child)
		end
	end
	table.sort(labels, function(a, b)
		return a.Position.Y.Scale < b.Position.Y.Scale
	end)
	local first = if labels[1] then labels[1].Text else ""
	local second = if labels[2] then labels[2].Text else ""
	local number = first:match("(%d+)")
	local area, size = second:match("^(.-)%s*·%s*(.+)$")
	area = area or second
	for _, l in labels do
		l:Destroy()
	end

	gui.Size = UDim2.fromOffset(360, 140)
	gui.SizeOffset = Vector2.new(0, 0.5) -- ยกป้ายขึ้นเหนือหัวเสา ไม่ให้เสาทะลุตัวหนังสือ
	local signTag = Instance.new("Frame")
	signTag.Name = "SignTag"
	signTag.AnchorPoint = Vector2.new(0.5, 1)
	signTag.Position = UDim2.fromScale(0.5, 1)
	signTag.Size = UDim2.fromOffset(0, 0)
	signTag.AutomaticSize = Enum.AutomaticSize.XY
	signTag.BackgroundColor3 = SIGN_COLORS.Cream
	signTag.Parent = gui
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 12)
	c.Parent = signTag
	local s = Instance.new("UIStroke")
	s.Color = SIGN_COLORS.Wood
	s.Thickness = 3
	s.Parent = signTag
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 6)
	pad.PaddingBottom = UDim.new(0, 8)
	pad.PaddingLeft = UDim.new(0, 16)
	pad.PaddingRight = UDim.new(0, 16)
	pad.Parent = signTag
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.Parent = signTag

	signLabel(signTag, 1, if number then "แปลง " .. number else first, Enum.Font.GothamBlack, 22, SIGN_COLORS.Text)
	local owner = signLabel(signTag, 2, "ว่าง เปิดร้านได้", Enum.Font.GothamBold, 17, SIGN_COLORS.Green)
	owner.Name = "OwnerLine"
	if area ~= "" or size then
		local row = Instance.new("Frame")
		row.LayoutOrder = 3
		row.BackgroundTransparency = 1
		row.AutomaticSize = Enum.AutomaticSize.X
		row.Size = UDim2.fromOffset(0, 26)
		row.Parent = signTag
		local rowLayout = Instance.new("UIListLayout")
		rowLayout.FillDirection = Enum.FillDirection.Horizontal
		rowLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		rowLayout.Padding = UDim.new(0, 8)
		rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
		rowLayout.Parent = row
		if area ~= "" then
			signLabel(row, 1, area, Enum.Font.GothamMedium, 14, SIGN_COLORS.Text2)
		end
		if size then
			local sizeTag = signLabel(row, 2, size, Enum.Font.GothamBold, 13, SIGN_COLORS.Text)
			sizeTag.BackgroundTransparency = 0
			sizeTag.BackgroundColor3 = SIGN_COLORS.Kraft
			sizeTag.Size = UDim2.fromOffset(0, 22)
			local tc = Instance.new("UICorner")
			tc.CornerRadius = UDim.new(0, 6)
			tc.Parent = sizeTag
			local tp = Instance.new("UIPadding")
			tp.PaddingLeft = UDim.new(0, 7)
			tp.PaddingRight = UDim.new(0, 7)
			tp.Parent = sizeTag
		end
	end
end

local function prepareLandGrid()
	local map = workspace:FindFirstChild("Map")
	local grid = map and map:FindFirstChild("LandGrid")
	local locations = workspace:FindFirstChild("PlotLocations", true)
	if not grid then
		return
	end
	for _, land in grid:GetChildren() do
		local area = land:FindFirstChild("StartArea")
		if area and area:IsA("BasePart") then
			area.Transparency = 1
			area.CanCollide = false
			area.CanQuery = false
		end
		local index = land.Name:match("^Land(%d+)$")
		local marker = index and locations and locations:FindFirstChild("PlotLocation" .. index)
		local post = land:FindFirstChild("SignPost")
		if marker and marker:IsA("BasePart") and post and post:IsA("BasePart") then
			local rel = marker.CFrame:ToObjectSpace(post.CFrame)
			if rel.Position.Z > SIGN_POST_Z then
				post.CFrame = marker.CFrame * CFrame.new(rel.Position.X, rel.Position.Y, SIGN_POST_Z) * rel.Rotation
			end
		end
		if post and post:IsA("BasePart") then
			restyleLandSign(post)
		end
	end
end

-- ป้ายเสาในแมพ (Map.LandGrid.Land<N>.SignPost): บรรทัดเจ้าของเปลี่ยนตามคนที่เปิดร้าน
local function updateLandSign(plot: Model, owner: Player?)
	local id = plot:GetAttribute("PlotId")
	local map = workspace:FindFirstChild("Map")
	local grid = map and map:FindFirstChild("LandGrid")
	local land = grid and grid:FindFirstChild("Land" .. tostring(id))
	local post = land and land:FindFirstChild("SignPost")
	local gui = post and post:FindFirstChildWhichIsA("BillboardGui", true)
	local ownerLine = gui and gui:FindFirstChild("OwnerLine", true)
	if ownerLine and ownerLine:IsA("TextLabel") then
		ownerLine.Text = if owner then "ร้านของ " .. owner.DisplayName else "ว่าง เปิดร้านได้"
		ownerLine.TextColor3 = if owner then SIGN_COLORS.Text2 else SIGN_COLORS.Green
		return
	end
	local label = gui and gui:FindFirstChildWhichIsA("TextLabel")
	if label then
		label.Text = ("แปลง %d   %s"):format(id, if owner then "ร้านของ " .. owner.DisplayName else "ว่าง")
	end
end

local function updateSign(plot: Model, owner: Player?)
	plot:SetAttribute("OwnerName", if owner then owner.DisplayName else "")
	local sign = plot:FindFirstChild("Sign")
	local label = sign and sign:FindFirstChild("OwnerLabel", true)
	if label and label:IsA("TextLabel") then
		label.Text = if owner then owner.DisplayName .. "'s Shop" else "Available"
	end
	updateLandSign(plot, owner)
end

local function findFreePlot(): Model?
	for _, plot in getPlots() do
		if plot:GetAttribute("OwnerUserId") == 0 then
			return plot
		end
	end
	return nil
end

local function getPlotById(plotId: number): Model?
	for _, plot in getPlots() do
		if plot:GetAttribute("PlotId") == plotId then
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
		pcall(player.RequestStreamAroundAsync, player, spawnPoint.Position, 3)
		character:PivotTo(spawnPoint.CFrame + Vector3.new(0, 3, 0))
	end
end

---------------------------------------------------------------------
-- Player lifecycle
---------------------------------------------------------------------

-- ผู้เล่นเลือกแปลงเองจากหน้าเมนู (MenuController → Remotes.PlotAction "Claim")
-- ระหว่างยังไม่เลือก ผู้เล่นยืนอยู่ที่จุดเกิดกลางเมือง ยังไม่มีร้าน
local function assignPlot(player: Player, plot: Model)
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

local lastClaim: { [Player]: number } = {}

-- คืน (สำเร็จไหม, ข้อความ) — ระหว่างเช็คจนถึงจองแปลงไม่มี yield จึงสองคนกดพร้อมกันไม่ได้แปลงเดียวกัน
local function claim(player: Player, plotId: any): (boolean, string)
	if plotByPlayer[player] then
		return true, "มีร้านแล้ว"
	end
	local now = os.clock()
	if now - (lastClaim[player] or 0) < 0.3 then
		return false, "กดเร็วเกินไป"
	end
	lastClaim[player] = now
	if not DataService:IsLoaded(player) then
		return false, "กำลังโหลดข้อมูลร้าน รอสักครู่นะ"
	end
	if type(plotId) ~= "number" or plotId ~= plotId then
		return false, "แปลงไม่ถูกต้อง"
	end
	local plot = getPlotById(plotId)
	if not plot then
		return false, "ไม่พบแปลงนี้"
	end
	if plot:GetAttribute("OwnerUserId") ~= 0 then
		return false, "แปลงนี้มีคนเปิดร้านแล้ว ลองเลือกแปลงอื่นนะ"
	end

	local data = DataService:GetData(player)
	if data then
		data.LastPlotId = plotId
	end
	player:SetAttribute("LastPlotId", plotId)
	assignPlot(player, plot)
	return true, ("เปิดร้านที่แปลง %d แล้ว!"):format(plotId)
end

local function handleAction(player: Player, action: any, a: any): (boolean, string)
	if action == "Claim" then
		return claim(player, a)
	end
	return false, "คำสั่งไม่ถูกต้อง"
end

local function onPlayerAdded(player: Player)
	-- กันไว้: ถ้าไม่มีแปลงว่างเหลือเลยตั้งแต่เข้ามา (ปกติ Server Size = จำนวนแปลง จึงไม่เกิด)
	if not findFreePlot() then
		player:Kick("เซิร์ฟเวอร์เต็ม ไม่มีล็อตร้านว่าง (Server full)")
	end
end

local function onPlayerRemoving(player: Player)
	local connection = characterConnections[player]
	if connection then
		connection:Disconnect()
		characterConnections[player] = nil
	end
	lastClaim[player] = nil

	local plot = plotByPlayer[player]
	if not plot then
		return
	end
	plotByPlayer[player] = nil
	plotReleasedEvent:Fire(player, plot)
	clearPlot(plot)
	plot:SetAttribute("OwnerUserId", 0)
	updateSign(plot, nil)
end

---------------------------------------------------------------------
-- Public API
---------------------------------------------------------------------

function PlotService:GetPlot(player: Player): Model?
	return plotByPlayer[player]
end

-- รอจนผู้เล่นเลือกแปลงจากหน้าเมนูเสร็จ (คืน nil ถ้าออกเกมไปก่อน)
function PlotService:WaitForPlot(player: Player): Model?
	while player.Parent ~= nil and not plotByPlayer[player] do
		task.wait(0.2)
	end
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
	-- ร้านต้นแบบแบบเก่า (เพิงสังกะสี) เลิกใช้แล้ว
	local legacy = workspace:FindFirstChild("ShopTemplate", true)
	if legacy then
		legacy:Destroy()
	end
	plotsFolder = buildPlots()
	prepareLandGrid()
	validatePlots()
	for _, plot in getPlots() do
		updateSign(plot, nil)
	end
end

function PlotService:Start()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local remote = remotes:FindFirstChild("PlotAction")
	if not remote then
		-- ปกติ Rojo สร้างให้ (default.project.json) อันนี้กันไว้ตอนยังไม่ได้ sync
		remote = Instance.new("RemoteFunction")
		remote.Name = "PlotAction"
		remote.Parent = remotes
	end
	(remote :: RemoteFunction).OnServerInvoke = handleAction

	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
end

return PlotService
