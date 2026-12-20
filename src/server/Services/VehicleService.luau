-- VehicleService: รถขนกระสอบของผู้เล่น คนละ 1 คัน เกิดในลานหน้าร้านตอนเลือกแปลง
--   ซาเล้งได้ฟรี คันอื่นซื้อได้ในหน้าต่างจัดการร้าน (Config/VehicleConfig) สลับคันได้ตอนไม่มีกระสอบบนรถ
--
--   * การขับ: client ของเจ้าของเป็นคนคำนวณ (VehicleController) server แค่ยก network ownership ให้ตอนนั่ง
--     จอดแล้ว = Anchored ไม่มีใครชนให้ขยับได้
--   * ขึ้นรถด้วย ProximityPrompt เท่านั้น (เดินชนไม่นั่ง) เฉพาะเจ้าของ
--   * กระสอบบนรถเป็นของ SackService (Data.Cargo) ปุ่ม "ขนลง" โผล่เมื่อรถอยู่ในแปลงหรือริมถนนหน้าแปลงของเจ้าของ
--   * Remotes.VehicleAction ("Summon") = เรียกรถมาหา (อยู่แถวร้าน → จอดในลาน, ที่อื่น → ข้างตัว)
--                           ("Get") = รถที่มี · ("Buy", id) · ("Use", id)

local Players = game:GetService("Players")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local BuildConfig = require(ReplicatedStorage.Shared.Config.BuildConfig)
local ShopGrid = require(ReplicatedStorage.Shared.Building.ShopGrid)
local PlotService = require(script.Parent.PlotService)
local SackService = require(script.Parent.SackService)
local DataService = require(script.Parent.DataService)
local VehicleConfig = require(ReplicatedStorage.Shared.Config.VehicleConfig)
local SalengBuilder = require(script.Parent.Parent.Modules.SalengBuilder)
local TruckBuilder = require(script.Parent.Parent.Modules.TruckBuilder)
local VehicleKit = require(script.Parent.Parent.Modules.VehicleKit)
local GameEvents = require(script.Parent.Parent.Modules.GameEvents)
local formatMoney = require(script.Parent.Parent.Modules.Money)
local Notify = require(script.Parent.Parent.Modules.Notify)

local CONFIG = GameConfig.Saleng
local VEHICLE_GROUP = "Vehicles"
local PLAYER_GROUP = "PlayerCharacters"
local BUILDERS = { Saleng = SalengBuilder.Build, Truck = TruckBuilder.Build, GoldSaleng = function(capacity: number)
	return SalengBuilder.Build(capacity, true)
end } -- [VehicleConfig.Id]
local PLOT_HALF = 80

local VehicleService = {}

type Entry = { Model: Model, Root: BasePart, Seat: VehicleSeat, Drive: ProximityPrompt, Unload: ProximityPrompt }
local entries: { [Player]: Entry } = {}
local lastSummon: { [Player]: number } = {}
local delivering: { [Player]: boolean } = {} -- กำลังรอรถที่บรรทุกของมาจากที่ไกล
local vehiclesFolder: Folder

---------------------------------------------------------------------
-- หาที่วางรถ
---------------------------------------------------------------------

-- วางรถที่ตำแหน่งนี้ได้ไหม (พื้นแข็ง ไม่ใช่น้ำ ไม่มีของขวาง ไม่อยู่ใต้หลังคา) คืน CFrame ของ Root
local function resolveSpot(position: Vector3, look: Vector3, nearY: number, ignore: Model): CFrame?
	local exclude: { Instance } = { vehiclesFolder, ignore }
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(exclude, player.Character)
		end
	end
	for _, name in { "Sacks", "NPCs" } do
		local folder = workspace:FindFirstChild(name)
		if folder then
			table.insert(exclude, folder)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude
	params.RespectCanCollide = true
	-- ยิงจากสูงลงมา: ถ้าเจอหลังคา/ของสูงก่อนพื้น = ไม่ใช่ที่โล่ง
	local hit = workspace:Raycast(Vector3.new(position.X, nearY + 40, position.Z), Vector3.new(0, -60, 0), params)
	if not hit or hit.Material == Enum.Material.Water or math.abs(hit.Position.Y - nearY) > 5 or hit.Normal.Y < 0.9 then
		return nil
	end
	local flat = Vector3.new(look.X, 0, look.Z)
	flat = if flat.Magnitude > 0.01 then flat.Unit else Vector3.zAxis
	local ground = hit.Position
	local cframe = CFrame.lookAt(ground, ground + flat) * CFrame.new(0, (ignore.PrimaryPart :: BasePart).Size.Y / 2 + 1, 0)
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.FilterDescendantsInstances = exclude
	overlap.RespectCanCollide = true
	if #workspace:GetPartBoundsInBox(cframe * CFrame.new(0, 1.2, 0), VehicleConfig.Get(ignore:GetAttribute("VehicleId")).ClearSize, overlap) > 0 then
		return nil
	end
	-- ซาเล้งคันอื่นจอดทับอยู่ไหม
	for _, entry in entries do
		if entry.Model ~= ignore and (entry.Root.Position - cframe.Position).Magnitude < 9 then
			return nil
		end
	end
	return cframe
end

-- ที่จอดในลานหน้าร้าน ไม่ว่างก็ไล่หาที่อื่นในแปลง แล้วค่อยริมถนนหน้าแปลง (ร้านแบบเก่าที่ชิดถนน)
local function shopSpot(plot: Model, ignore: Model): CFrame?
	local frame = ShopGrid.GetFrame(plot)
	if not frame then
		return nil
	end
	local candidates = { Vector3.new(BuildConfig.ParkingX, 0, BuildConfig.ParkingZ) }
	for _, z in { -70, -50, -30 } do
		for _, x in { -15, 15, 25, -25, -35, 35, -50, 50 } do
			table.insert(candidates, Vector3.new(x, 0, z))
		end
	end
	-- ไม่จอดทับที่จอดรถของลูกค้า
	local parking = {}
	local furniture = plot:FindFirstChild("Furniture")
	for _, model in if furniture then furniture:GetChildren() else {} do
		if model:FindFirstChild("ParkingSpot") then
			table.insert(parking, frame:PointToObjectSpace(model:GetPivot().Position))
		end
	end
	local function onParking(spot: Vector3): boolean
		for _, pad in parking do
			if math.abs(pad.X - spot.X) < 8.5 and math.abs(pad.Z - spot.Z) < 16 then
				return true
			end
		end
		return false
	end
	for _, spot in candidates do
		if onParking(spot) then
			continue
		end
		-- LookVector ของแปลง (-Z) ชี้ออกถนน = หันหัวรถพร้อมออก
		local cframe = resolveSpot(frame:PointToWorldSpace(spot), frame.LookVector, frame.Y, ignore)
		if cframe then
			return cframe
		end
	end
	for _, x in { -12, 12, -28, 28, -44, 44, -60, 60 } do
		local cframe = resolveSpot(frame:PointToWorldSpace(Vector3.new(x, 0, -99)), frame.RightVector, frame.Y, ignore)
		if cframe then
			return cframe
		end
	end
	return nil
end

local function spotNear(root: BasePart, ignore: Model): CFrame?
	local look = root.CFrame.LookVector
	for _, distance in { 9, 13, 18 } do
		for i = 0, 7 do
			local direction = CFrame.Angles(0, i * math.pi / 4, 0) * look
			local cframe = resolveSpot(root.Position + direction * distance, look, root.Position.Y - 3, ignore)
			if cframe then
				return cframe
			end
		end
	end
	return nil
end

-- อยู่ในแปลงหรือริมถนนหน้าแปลงของตัวเองไหม
local function nearShop(player: Player, position: Vector3): boolean
	local plot = PlotService:GetPlot(player)
	local frame = plot and ShopGrid.GetFrame(plot)
	if not frame then
		return false
	end
	local rel = frame:PointToObjectSpace(position)
	return math.abs(rel.X) < PLOT_HALF + 5 and rel.Z > -PLOT_HALF - 30 and rel.Z < PLOT_HALF + 5 and math.abs(rel.Y) < 20
end

---------------------------------------------------------------------
-- รถ 1 คัน
---------------------------------------------------------------------

local function park(entry: Entry, cframe: CFrame?)
	entry.Root.AssemblyLinearVelocity = Vector3.zero
	entry.Root.AssemblyAngularVelocity = Vector3.zero
	entry.Root.Anchored = true
	if cframe then
		entry.Model:PivotTo(cframe)
	end
end

local function makePrompt(root: BasePart, name: string, action: string, key: Enum.KeyCode, gamepad: Enum.KeyCode, offset: Vector3): ProximityPrompt
	local holder = Instance.new("Attachment")
	holder.Name = name .. "Point"
	holder.Position = offset
	holder.Parent = root
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = name
	prompt.ActionText = action
	prompt.ObjectText = (root.Parent :: Instance):GetAttribute("DisplayName") or "รถ"
	prompt.KeyboardKeyCode = key
	prompt.GamepadKeyCode = gamepad
	prompt.HoldDuration = 0.25
	prompt.MaxActivationDistance = 11
	prompt.RequiresLineOfSight = false
	prompt.Parent = holder
	return prompt
end

local function onOccupantChanged(player: Player, entry: Entry)
	local humanoid = entry.Seat.Occupant
	if humanoid then
		if Players:GetPlayerFromCharacter(humanoid.Parent) ~= player then
			humanoid.Sit = false
			return
		end
		entry.Root.Anchored = false
		entry.Root:SetNetworkOwner(player)
		return
	end
	-- ลงรถแล้ว: รอให้ไหลจนหยุด (ไม่เกิน 1.5 วิ) แล้วจอดนิ่ง
	local deadline = os.clock() + 1.5
	while entry.Root.Parent and not entry.Seat.Occupant and os.clock() < deadline and entry.Root.AssemblyLinearVelocity.Magnitude > 1 do
		task.wait(0.1)
	end
	if entry.Root.Parent and not entry.Seat.Occupant then
		park(entry)
	end
end

local function drive(player: Player, entry: Entry, who: Player)
	if who ~= player then
		Notify(who, "รถคันนี้เป็นของ " .. player.DisplayName, "error")
		return
	end
	if SackService:IsCarrying(player) then
		Notify(player, "แบกกระสอบอยู่ เอาไปวางก่อนค่อยขับนะ", "error")
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health > 0 and not entry.Seat.Occupant then
		entry.Seat:Sit(humanoid)
	end
end

local function removeVehicle(player: Player)
	local entry = entries[player]
	if entry then
		SackService:ClearVehicle(player)
		entries[player] = nil
		entry.Model:Destroy()
	end
end

local function createVehicle(player: Player, plot: Model)
	removeVehicle(player)
	local data = DataService:GetData(player)
	local def = VehicleConfig.Get(data and data.Vehicle)
	local model = BUILDERS[def.Id](def.Capacity)
	model.Name = def.Id .. "_" .. player.UserId
	model:SetAttribute("VehicleId", def.Id)
	model:SetAttribute("DisplayName", def.Name)
	model:SetAttribute("Capacity", def.Capacity)
	model:SetAttribute("OwnerUserId", player.UserId)
	model:SetAttribute("Cargo", 0)
	local root = model.PrimaryPart :: BasePart
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") then
			p.CollisionGroup = VEHICLE_GROUP
		end
	end
	local entry: Entry = {
		Model = model,
		Root = root,
		Seat = model:FindFirstChild("Seat") :: VehicleSeat,
		Drive = makePrompt(root, "DrivePrompt", "ขับ", Enum.KeyCode.E, Enum.KeyCode.ButtonX, Vector3.new(0, 1.5, 3)),
		Unload = makePrompt(root, "UnloadPrompt", "ขนกระสอบลง", Enum.KeyCode.F, Enum.KeyCode.ButtonY, Vector3.new(0, 2.5, -2.5)),
	}
	entry.Unload.Enabled = false
	root.Anchored = true
	local frame = ShopGrid.GetFrame(plot) :: CFrame
	model:PivotTo(shopSpot(plot, model) or frame * CFrame.new(BuildConfig.ParkingX, VehicleKit.RootHeight + 1, -99))
	model.Parent = vehiclesFolder
	entries[player] = entry

	entry.Seat:GetPropertyChangedSignal("Occupant"):Connect(function()
		onOccupantChanged(player, entry)
	end)
	entry.Drive.Triggered:Connect(function(who)
		drive(player, entry, who)
	end)
	entry.Unload.Triggered:Connect(function(who)
		if who == player and nearShop(player, root.Position) then
			SackService:UnloadVehicle(player)
		end
	end)
	SackService:ReloadVehicle(player)
end

local function garage(player: Player)
	local data = DataService:GetData(player)
	local owned = { [VehicleConfig.Default] = true }
	for id in if data then data.Vehicles else {} do
		owned[id] = true
	end
	return { Owned = owned, Using = if data then VehicleConfig.Get(data.Vehicle).Id else VehicleConfig.Default }
end

-- เปลี่ยนคันที่ใช้ (สร้างรถใหม่จอดที่ร้าน)
local function use(player: Player, id: any): (boolean, string)
	local data = DataService:GetData(player)
	local plot = PlotService:GetPlot(player)
	local entry = entries[player]
	if not data or not plot or not VehicleConfig.Exists(id) or not garage(player).Owned[id] then
		return false, "ยังไม่มีรถคันนี้"
	end
	if data.Vehicle == id then
		return false, "ใช้คันนี้อยู่แล้ว"
	end
	if entry and entry.Seat.Occupant then
		return false, "ลงจากรถก่อนค่อยเปลี่ยนคัน"
	end
	if #data.Cargo > 0 then
		return false, "ขนกระสอบลงจากรถก่อนค่อยเปลี่ยนคัน"
	end
	data.Vehicle = id
	createVehicle(player, plot)
	return true, VehicleConfig.Get(id).Name .. "จอดรออยู่หน้าร้านแล้ว"
end

local function buy(player: Player, id: any): (boolean, string)
	local data = DataService:GetData(player)
	if not data or not VehicleConfig.Exists(id) then
		return false, "ไม่รู้จักรถคันนี้"
	end
	local def = VehicleConfig.Get(id)
	if garage(player).Owned[def.Id] then
		return false, "มีคันนี้อยู่แล้ว"
	end
	if not DataService:TrySpend(player, def.Price, "BuyVehicle") then
		return false, "เงินไม่พอ! ต้องใช้ " .. formatMoney(def.Price)
	end
	data.Vehicles[def.Id] = true
	GameEvents.Fire(player, "VehicleBought", { Id = def.Id, Price = def.Price })
	local ok, message = use(player, def.Id)
	return true, if ok then "ซื้อ" .. def.Name .. "แล้ว! " .. message else "ซื้อ" .. def.Name .. "แล้ว! " .. message
end

local function summon(player: Player): (boolean, string)
	local entry = entries[player]
	local plot = PlotService:GetPlot(player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not plot or not root or not plot:GetAttribute("Restored") then
		return false, "ยังเรียกรถไม่ได้"
	end
	if not entry then
		createVehicle(player, plot)
		return true, (entries[player].Model:GetAttribute("DisplayName") or "รถ") .. "มาแล้ว"
	end
	if entry.Seat.Occupant then
		return false, "นั่งอยู่บนรถแล้ว"
	end
	local now = os.clock()
	if now - (lastSummon[player] or -math.huge) < CONFIG.SummonCooldown then
		return false, "รอแป๊บนึงค่อยเรียกใหม่นะ"
	end
	if delivering[player] then
		return false, "รถกำลังมา รอแป๊บนึงนะ"
	end
	local function bring(): boolean
		local cframe = if nearShop(player, root.Position) then shopSpot(plot, entry.Model) else spotNear(root, entry.Model)
		if cframe then
			park(entry, cframe)
		end
		return cframe ~= nil
	end
	lastSummon[player] = now
	local loaded = (entry.Model:GetAttribute("Cargo") or 0) > 0
	if loaded and (entry.Root.Position - root.Position).Magnitude > CONFIG.FarDistance then
		delivering[player] = true
		task.delay(CONFIG.FarDelay, function()
			delivering[player] = nil
			if entries[player] ~= entry or entry.Seat.Occupant or not root.Parent then
				return
			end
			local ok = bring()
			Notify(player, if ok then "รถพร้อมกระสอบมาถึงแล้ว" else "ตรงนี้ไม่มีที่จอด ออกไปที่โล่งแล้วเรียกใหม่นะ", if ok then "success" else "error")
		end)
		return true, ("รถบรรทุกของอยู่ไกล อีก %d วิถึง"):format(CONFIG.FarDelay)
	end
	if not bring() then
		return false, "ตรงนี้ไม่มีที่จอด ออกไปที่โล่งก่อนนะ"
	end
	return true, (entries[player].Model:GetAttribute("DisplayName") or "รถ") .. "มาแล้ว"
end

---------------------------------------------------------------------
-- Init / Start
---------------------------------------------------------------------

function VehicleService:Init()
	local stale = workspace:FindFirstChild("Vehicles")
	if stale then
		stale:Destroy()
	end
	vehiclesFolder = Instance.new("Folder")
	vehiclesFolder.Name = "Vehicles"
	vehiclesFolder.Parent = workspace
	PhysicsService:RegisterCollisionGroup(VEHICLE_GROUP)
	PhysicsService:RegisterCollisionGroup(PLAYER_GROUP)
	SackService:SetVehicleProvider(function(player)
		local entry = entries[player]
		return entry and entry.Model
	end)
end

-- ตัวละครผู้เล่นกับรถไม่ชนกัน (กันขับชนคนกระเด็น)
local function onCharacterAdded(character: Model)
	local function apply(d: Instance)
		if d:IsA("BasePart") and d.CollisionGroup == "Default" then
			d.CollisionGroup = PLAYER_GROUP
		end
	end
	for _, d in character:GetDescendants() do
		apply(d)
	end
	character.DescendantAdded:Connect(apply)
end

local function onPlayerAdded(player: Player)
	player.CharacterAdded:Connect(onCharacterAdded)
	if player.Character then
		onCharacterAdded(player.Character)
	end
end

function VehicleService:Start()
	-- NPCService ลงทะเบียนกลุ่มลูกค้าใน Init แล้ว
	for _, group in { VEHICLE_GROUP, PLAYER_GROUP, "Customers" } do
		if PhysicsService:IsCollisionGroupRegistered(group) then
			PhysicsService:CollisionGroupSetCollidable(VEHICLE_GROUP, group, false)
		else
			warn("[VehicleService] ไม่พบ collision group " .. group)
		end
	end

	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local remote = remotes:FindFirstChild("VehicleAction")
	if not remote then
		-- ปกติ Rojo สร้างให้ (default.project.json) อันนี้กันไว้ตอนยังไม่ได้ sync
		remote = Instance.new("RemoteFunction")
		remote.Name = "VehicleAction"
		remote.Parent = remotes
	end
	(remote :: RemoteFunction).OnServerInvoke = function(player: Player, action: any, id: any)
		if action == "Summon" then
			return summon(player)
		elseif action == "Get" then
			return true, nil, garage(player)
		elseif action == "Buy" or action == "Use" then
			local ok, message = (if action == "Buy" then buy else use)(player, id)
			return ok, message, garage(player)
		end
		return false, "คำสั่งไม่ถูกต้อง"
	end

	PlotService.PlotAssigned:Connect(function(player, plot)
		-- รอร้านวางครบก่อน จะได้รู้ว่าลานหน้าร้านว่างตรงไหน
		local deadline = os.clock() + 15
		while not plot:GetAttribute("Restored") and os.clock() < deadline do
			task.wait(0.1)
		end
		if PlotService:GetPlot(player) == plot and not entries[player] then
			createVehicle(player, plot)
		end
	end)
	PlotService.PlotReleased:Connect(removeVehicle)
	Players.PlayerRemoving:Connect(function(player)
		lastSummon[player] = nil
		delivering[player] = nil
		removeVehicle(player)
	end)
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end

	task.spawn(function()
		while true do
			task.wait(0.3)
			for player, entry in table.clone(entries) do
				local plot = PlotService:GetPlot(player)
				if plot and (not entry.Root.Parent or entry.Root.Position.Y < -60) then
					createVehicle(player, plot) -- ตกแมพ: เกิดใหม่ที่ร้าน ของบนรถกลับมาด้วย
				else
					entry.Unload.Enabled = (entry.Model:GetAttribute("Cargo") or 0) > 0 and nearShop(player, entry.Root.Position)
					entry.Drive.Enabled = entry.Seat.Occupant == nil
				end
			end
		end
	end)
end

return VehicleService
