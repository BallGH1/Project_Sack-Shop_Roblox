-- SackService: กระสอบตั้งแต่วางขายในโกดัง → ซื้อ → แบก/ขึ้นซาเล้ง → เก็บในร้านรอเปิด
--
-- สถานะของกระสอบ (State)
--   "ForSale" : วางอยู่บนพาเลทในโกดัง ใครก็ซื้อได้ (ProximityPrompt) ทุกแบบมีของตลอด ซื้อแล้วมีใบใหม่มาแทน
--   "Carried" : ติดอยู่บนหลังเจ้าของ
--   "Loaded"  : อยู่บนซาเล้งของเจ้าของ (VehicleService)
--   "Placed"  : เก็บในร้านแล้ว บนกรอบเทปเหลืองหรือชั้นกระสอบ บันทึกใน Data.PendingSacks รอเปิด
--
-- กติกา
--   * ใครกดซื้อก่อนและเงินพอได้ไป (ตัดสินบน server ไม่มี yield ระหว่างเช็คกับหักเงิน)
--   * ซาเล้งจอดใกล้โกดัง: ซื้อแล้วขึ้นรถให้เลย ไม่มีซาเล้ง: แบกเองทีละ 1 ใบ เดินช้าลง
--   * เดินเข้ากรอบเทป/ชั้นกระสอบในร้านตัวเอง = วางอัตโนมัติ · บนซาเล้งกด "ขนลง" ในแปลงตัวเอง
--   * กระสอบที่ซื้อแล้วยังไม่ถึงร้านอยู่ใน Data.Cargo ออกเกมก็ไม่หาย เข้าใหม่จะถูกเก็บเข้าร้านให้ (ร้านเต็มก็อยู่บนซาเล้ง)
--   * ตาย/รีเซ็ตระหว่างแบก: กระสอบกลับมาติดหลังตอนเกิดใหม่
--   * หมดตัวจริง ๆ (ไม่มีเงิน เสื้อ กระสอบ) ได้กระสอบถูกสุดฟรี 1 ใบ

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")
local StarterPlayer = game:GetService("StarterPlayer")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local SackTypes = require(ReplicatedStorage.Shared.Config.SackTypes)
local DataService = require(script.Parent.DataService)
local PlotService = require(script.Parent.PlotService)
local FactoryBuilder = require(script.Parent.Parent.Modules.FactoryBuilder)
local Notify = require(script.Parent.Parent.Modules.Notify)
local GameEvents = require(script.Parent.Parent.Modules.GameEvents)

local CONFIG = GameConfig.Sacks
local USE_BALE = (CONFIG.BaleMeshId or 0) > 0
-- ขนาด hitbox ของกระสอบ (ต้องตรงกับ FactoryBuilder ที่คำนวณความสูงจุดวาง)
local SACK_SIZE = if USE_BALE then CONFIG.BaleSize else Vector3.new(2.6, 3.2, 2.2)
type SackState = "ForSale" | "Carried" | "Loaded" | "Placed"

type Sack = {
	Id: string,
	TypeId: string,
	Model: Model,
	Body: Part,
	Prompt: ProximityPrompt,
	Billboard: BillboardGui,
	PriceLabel: TextLabel,
	State: SackState,
	Owner: Player?,
	SlotIndex: number?, -- จุดขายในโกดัง
	StorageId: string?, -- เก็บอยู่บนชิ้นไหนในร้าน (furnitureId) เฉพาะ Placed
	StorageSpot: number?, -- ช่องที่เท่าไหร่ของชิ้นนั้น
	BedIndex: number?, -- ช่องบนซาเล้ง เฉพาะ Loaded
	CarryWeld: WeldConstraint?, -- ติดกับหลัง หรือกระบะซาเล้ง
}

local SackService = {}

local rng = Random.new()
local sacksFolder: Folder
local slots: { BasePart } = {}
local slotOccupant: { [number]: string } = {} -- slotIndex -> sackId
local sacks: { [string]: Sack } = {}
local carriedBy: { [Player]: Sack } = {}
local playerConnections: { [Player]: { RBXScriptConnection } } = {}
local lastFullNotice: { [Player]: number } = {}
local openHandler: ((Player, Sack) -> ())? = nil -- ตั้งโดย SackOpenService
local vehicleProvider: ((Player) -> Model?)? = nil -- ตั้งโดย VehicleService: ซาเล้งของผู้เล่น (nil = ยังไม่มี)
local slotType: { [number]: string } = {} -- slotIndex -> ชนิดกระสอบที่ขายจุดนี้
local lastRescue: { [Player]: number } = {}
local ready: { [Player]: boolean } = {} -- วางกระสอบที่บันทึกไว้กลับเข้าร้านเสร็จแล้ว

---------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------

local function formatMoney(amount: number): string
	local text = tostring(math.floor(amount))
	local formatted = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (formatted:gsub("^,", ""))
end

local function getTorso(character: Model): BasePart?
	local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
	return if torso and torso:IsA("BasePart") then torso else nil
end

local function setCarrySpeed(character: Model?, carrying: boolean)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		-- ความเร็วพื้นฐานของผู้เล่นคนนี้ (DevService ตั้งไว้ใน attribute ถ้ามีบูสต์)
		local player = Players:GetPlayerFromCharacter(character)
		local base = (player and player:GetAttribute("BaseWalkSpeed")) or StarterPlayer.CharacterWalkSpeed
		local multiplier = if carrying then CONFIG.CarryWalkSpeedMultiplier else 1
		humanoid.WalkSpeed = base * multiplier
	end
end

local function removeEntry(list: { any }, sackId: string): boolean
	for index, entry in list do
		if entry.Id == sackId then
			table.remove(list, index)
			return true
		end
	end
	return false
end

---------------------------------------------------------------------
-- Sack model
---------------------------------------------------------------------

local function updateVisual(sack: Sack)
	local sackType = SackTypes.Get(sack.TypeId)
	local forSale = sack.State == "ForSale"

	sack.Billboard.Enabled = sack.State == "ForSale" or sack.State == "Placed"
	if forSale and sackType then
		sack.Prompt.Enabled = true
		sack.Prompt.ActionText = "ซื้อ ฿" .. formatMoney(sackType.Price)
		sack.Prompt.HoldDuration = CONFIG.BuyHoldDuration
	elseif sack.State == "Placed" then
		sack.Prompt.Enabled = true
		sack.Prompt.ActionText = "เปิดกระสอบ"
		sack.Prompt.HoldDuration = CONFIG.OpenHoldDuration
	else
		sack.Prompt.Enabled = false
	end
	if forSale and sackType then
		sack.PriceLabel.Text = "฿" .. formatMoney(sackType.Price)
	elseif sack.State == "Placed" then
		sack.PriceLabel.Text = "รอเปิด"
		-- กระสอบบนชั้นอยู่ชิดกัน: เห็นป้ายเฉพาะตอนเดินเข้าไปใกล้ และป้ายเตี้ยลง
		sack.Billboard.MaxDistance = 16
		sack.Billboard.Size = UDim2.fromOffset(120, 36)
		sack.Billboard.StudsOffset = Vector3.new(0, 1.2, 0)
	else
		sack.PriceLabel.Text = ""
	end

	sack.Model:SetAttribute("State", sack.State)
	sack.Model:SetAttribute("OwnerUserId", if sack.Owner then sack.Owner.UserId else 0)
end

local onPromptTriggered: (Sack, Player) -> () -- ประกาศไว้ก่อน (นิยามด้านล่าง)

local function createSack(typeId: string, id: string?): Sack?
	local sackType = SackTypes.Get(typeId)
	if not sackType then
		warn("[SackService] ไม่รู้จักกระสอบประเภท " .. tostring(typeId))
		return nil
	end
	local sackId = id or HttpService:GenerateGUID(false)

	local model = Instance.new("Model")
	model.Name = "Sack_" .. sackType.Id
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic

	local body = Instance.new("Part")
	body.Name = "Body"
	body.Size = SACK_SIZE
	body.Color = sackType.Color
	body.Material = Enum.Material.Fabric
	body.Anchored = true
	body.TopSurface = Enum.SurfaceType.Smooth
	body.BottomSurface = Enum.SurfaceType.Smooth
	body.Parent = model

	if USE_BALE then
		-- ก้อนเสื้ออัดแน่น + สายรัด (mesh เดียวกันทุกชนิด ต่างกันที่ texture)
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.FileMesh
		mesh.MeshId = "rbxassetid://" .. CONFIG.BaleMeshId
		if (sackType.TextureId or 0) > 0 then
			mesh.TextureId = "rbxassetid://" .. sackType.TextureId
		end
		mesh.Parent = body

		-- ฟิล์มพลาสติกใสห่อทับ: mesh เดิมขยายนิดนึง โปร่งใส + สะท้อนแสงมันวาว
		local film = Instance.new("Part")
		film.Name = "Film"
		film.Size = SACK_SIZE * 1.03
		film.Color = Color3.fromRGB(235, 242, 248)
		film.Material = Enum.Material.SmoothPlastic
		film.Transparency = 0.82
		film.Reflectance = 0.25
		film.CastShadow = false
		film.Anchored = true
		film.CanCollide = false
		film.CanQuery = false
		film.CanTouch = false
		film.CFrame = body.CFrame
		film.Parent = model
		local filmMesh = Instance.new("SpecialMesh")
		filmMesh.MeshType = Enum.MeshType.FileMesh
		filmMesh.MeshId = mesh.MeshId
		filmMesh.Scale = Vector3.one * 1.025
		filmMesh.Parent = film
		local filmWeld = Instance.new("WeldConstraint")
		filmWeld.Part0 = body
		filmWeld.Part1 = film
		filmWeld.Parent = body
	end

	-- ปากกระสอบที่มัดไว้ (เฉพาะแบบกล่องเดิม)
	local neck = Instance.new("Part")
	neck.Name = "Neck"
	neck.Size = Vector3.new(1, 0.7, 1)
	neck.Color = sackType.Color:Lerp(Color3.new(0, 0, 0), 0.3)
	neck.Material = Enum.Material.Fabric
	neck.Anchored = true
	neck.CanCollide = false
	neck.CFrame = body.CFrame * CFrame.new(0, SACK_SIZE.Y / 2 + 0.35, 0)
	neck.Parent = model
	local neckWeld = Instance.new("WeldConstraint")
	neckWeld.Part0 = body
	neckWeld.Part1 = neck
	neckWeld.Parent = body
	if USE_BALE then
		neck:Destroy()
	end

	-- ป้ายชื่อ + ราคาลอยเหนือกระสอบ
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "Info"
	billboard.Size = UDim2.fromOffset(170, 52)
	billboard.StudsOffset = Vector3.new(0, 3.2, 0)
	billboard.MaxDistance = 28 -- ใกล้พอ ป้ายแถวหน้ากับแถวหลังจะได้ไม่ทับกัน (ราคาทั้งหมดดูได้ที่กระดานหน้าโกดัง)
	billboard.LightInfluence = 0
	billboard.Parent = body

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "NameLabel"
	nameLabel.Size = UDim2.fromScale(1, 0.5)
	nameLabel.BackgroundTransparency = 1
	nameLabel.TextScaled = true
	nameLabel.Font = Enum.Font.GothamBold
	nameLabel.TextColor3 = sackType.Color
	nameLabel.TextStrokeTransparency = 0.2
	nameLabel.Text = sackType.DisplayName
	nameLabel.Parent = billboard

	local priceLabel = Instance.new("TextLabel")
	priceLabel.Name = "PriceLabel"
	priceLabel.Size = UDim2.fromScale(1, 0.5)
	priceLabel.Position = UDim2.fromScale(0, 0.5)
	priceLabel.BackgroundTransparency = 1
	priceLabel.TextScaled = true
	priceLabel.Font = Enum.Font.GothamBold
	priceLabel.TextColor3 = Color3.fromRGB(255, 235, 120)
	priceLabel.TextStrokeTransparency = 0.2
	priceLabel.Parent = billboard

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "ซื้อ ฿" .. formatMoney(sackType.Price)
	prompt.ObjectText = sackType.DisplayName
	prompt.HoldDuration = CONFIG.BuyHoldDuration
	prompt.MaxActivationDistance = CONFIG.BuyDistance
	prompt.RequiresLineOfSight = false
	prompt.Parent = body

	model.PrimaryPart = body
	model:SetAttribute("SackId", sackId)
	model:SetAttribute("SackType", sackType.Id)
	model.Parent = sacksFolder

	local sack: Sack = {
		Id = sackId,
		TypeId = sackType.Id,
		Model = model,
		Body = body,
		Prompt = prompt,
		Billboard = billboard,
		PriceLabel = priceLabel,
		State = "ForSale",
		Owner = nil,
		SlotIndex = nil,
		CarryWeld = nil,
	}
	sacks[sackId] = sack

	prompt.Triggered:Connect(function(player)
		onPromptTriggered(sack, player)
	end)

	return sack
end

local function destroySack(sack: Sack)
	if sack.SlotIndex and slotOccupant[sack.SlotIndex] == sack.Id then
		slotOccupant[sack.SlotIndex] = nil
	end
	if sack.Owner and carriedBy[sack.Owner] == sack then
		carriedBy[sack.Owner] = nil
	end
	sacks[sack.Id] = nil
	sack.Model:Destroy()
end

---------------------------------------------------------------------
-- Factory slots
---------------------------------------------------------------------

local function stockSlot(index: number)
	if slotOccupant[index] then
		return
	end
	local sack = createSack(slotType[index])
	if not sack then
		return
	end
	slotOccupant[index] = sack.Id
	sack.SlotIndex = index
	sack.Model:PivotTo(slots[index].CFrame * CFrame.Angles(0, rng:NextNumber(-0.5, 0.5), 0))
	updateVisual(sack)
end

-- แบ่งจุดวางให้กระสอบทุกแบบ: จุดเรียงตามเลข วนตามราคาถูก → แพง (10 จุด 5 แบบ = แบบละ 2 จุด)
local function assignSlots()
	local enabled = SackTypes.GetEnabled()
	local order = {}
	for index in slots do
		table.insert(order, index)
	end
	table.sort(order)
	for position, index in order do
		slotType[index] = enabled[(position - 1) % #enabled + 1].Id
	end
	if #order < #enabled then
		warn(("[SackService] จุดวางในโกดังมี %d จุด ไม่พอกับกระสอบ %d แบบ"):format(#order, #enabled))
	end
end

---------------------------------------------------------------------
-- Carry
---------------------------------------------------------------------

local function setPhysicsForCarry(sack: Sack, carrying: boolean)
	for _, descendant in sack.Model:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = not carrying
			descendant.Massless = carrying
			descendant.CanCollide = (not carrying) and descendant == sack.Body
		end
	end
end

local function weldTo(sack: Sack, anchor: BasePart, cframe: CFrame)
	if sack.CarryWeld then
		sack.CarryWeld:Destroy()
	end
	sack.Model:PivotTo(cframe)
	setPhysicsForCarry(sack, true)
	local weld = Instance.new("WeldConstraint")
	weld.Name = "CarryWeld"
	weld.Part0 = anchor
	weld.Part1 = sack.Body
	weld.Parent = sack.Body
	sack.CarryWeld = weld
end

local function attach(sack: Sack, character: Model): boolean
	local torso = getTorso(character)
	if not torso then
		return false
	end
	-- วางไว้ด้านหลังลำตัว (+Z ของ torso คือด้านหลัง)
	weldTo(sack, torso, torso.CFrame * CFrame.new(0, 0.2, 1.7))
	setCarrySpeed(character, true)
	return true
end

local function detach(sack: Sack)
	if sack.CarryWeld then
		sack.CarryWeld:Destroy()
		sack.CarryWeld = nil
	end
	setPhysicsForCarry(sack, false)
	if sack.Owner and carriedBy[sack.Owner] == sack then
		carriedBy[sack.Owner] = nil
		setCarrySpeed(sack.Owner.Character, false)
	end
end

---------------------------------------------------------------------
-- ซาเล้ง (กระบะมี BedSpot1..N = กลางก้นกระสอบ)
---------------------------------------------------------------------

local function getVehicle(player: Player): Model?
	return vehicleProvider and vehicleProvider(player)
end

local function loadedSacks(player: Player): { Sack }
	local list = {}
	for _, sack in sacks do
		if sack.State == "Loaded" and sack.Owner == player then
			table.insert(list, sack)
		end
	end
	table.sort(list, function(a, b)
		return (a.BedIndex or 0) < (b.BedIndex or 0)
	end)
	return list
end

local function updateCargoCount(player: Player)
	local vehicle = getVehicle(player)
	if vehicle then
		vehicle:SetAttribute("Cargo", #loadedSacks(player))
	end
end

local function vehicleName(vehicle: Model): string
	return vehicle:GetAttribute("DisplayName") or "รถ"
end

-- ช่องว่างบนกระบะ (nil = เต็ม)
local function freeBedSpot(player: Player, vehicle: Model): BasePart?
	local used = {}
	for _, sack in loadedSacks(player) do
		used[sack.BedIndex or 0] = true
	end
	for index = 1, vehicle:GetAttribute("Capacity") or 0 do
		local spot = vehicle:FindFirstChild("BedSpot" .. index)
		if not used[index] and spot and spot:IsA("BasePart") then
			return spot
		end
	end
	return nil
end

local function loadOnVehicle(sack: Sack, player: Player, vehicle: Model, spot: BasePart)
	detach(sack)
	sack.State = "Loaded"
	sack.Owner = player
	sack.BedIndex = spot:GetAttribute("SpotIndex")
	updateVisual(sack)
	weldTo(sack, vehicle.PrimaryPart :: BasePart, spot.CFrame * CFrame.new(0, SACK_SIZE.Y / 2, 0))
	updateCargoCount(player)
end

---------------------------------------------------------------------
-- Placing in shop
---------------------------------------------------------------------

-- ชิ้นที่เก็บกระสอบได้ทั้งหมดในร้าน (กรอบเทป + ชั้น) ชั้นมาก่อน พื้นร้านจะได้ไม่รก
local function getStorages(plot: Model): { Model }
	local folder = plot:FindFirstChild("Furniture")
	local list = {}
	for _, model in if folder then folder:GetChildren() else {} do
		if model:IsA("Model") and model:FindFirstChild("SackSpot1") then
			table.insert(list, model)
		end
	end
	table.sort(list, function(a, b)
		local zoneA, zoneB = a:FindFirstChild("SackOpenZone") ~= nil, b:FindFirstChild("SackOpenZone") ~= nil
		if zoneA ~= zoneB then
			return zoneB
		end
		return a.Name < b.Name
	end)
	return list
end

local function positionAt(sack: Sack, spot: BasePart)
	sack.Model:PivotTo(spot.CFrame * CFrame.new(0, SACK_SIZE.Y / 2, 0) * CFrame.Angles(0, rng:NextNumber(-0.12, 0.12), 0))
end

-- ช่องว่างในร้าน: ลองชิ้นที่ต้องการก่อน (prefer) แล้วค่อยชิ้นอื่น · exclude = ชิ้นที่กำลังจะถูกเก็บ
local function findStorage(player: Player, plot: Model, prefer: string?, preferSpot: number?, exclude: string?): (Model?, BasePart?)
	local used = {}
	for _, sack in sacks do
		if sack.State == "Placed" and sack.Owner == player then
			used[(sack.StorageId or "") .. "/" .. (sack.StorageSpot or 0)] = true
		end
	end
	local storages = getStorages(plot)
	local function freeIn(model: Model): BasePart?
		local wanted = preferSpot and model.Name == prefer and model:FindFirstChild("SackSpot" .. preferSpot)
		if wanted and not used[model.Name .. "/" .. preferSpot] then
			return wanted :: BasePart
		end
		local index = 1
		while true do
			local spot = model:FindFirstChild("SackSpot" .. index)
			if not spot then
				return nil
			elseif not used[model.Name .. "/" .. index] then
				return spot :: BasePart
			end
			index += 1
		end
	end
	for _, model in storages do
		local spot = model.Name == prefer and freeIn(model)
		if spot then
			return model, spot
		end
	end
	for _, model in storages do
		local spot = model.Name ~= exclude and freeIn(model)
		if spot then
			return model, spot
		end
	end
	return nil, nil
end

local function capacityOf(plot: Model): number
	local total = 0
	for _, model in getStorages(plot) do
		local index = 1
		while model:FindFirstChild("SackSpot" .. index) do
			total += 1
			index += 1
		end
	end
	return math.min(total, CONFIG.MaxStored)
end

local function notifyFull(player: Player, plot: Model)
	local now = os.clock()
	if now - (lastFullNotice[player] or 0) > 4 then
		lastFullNotice[player] = now
		GameEvents.Fire(player, "StorageFull")
		Notify(player, ("ที่เก็บกระสอบเต็มแล้ว (%d ใบ) เปิดกระสอบ หรือซื้อชั้นกระสอบเพิ่มในแผงตกแต่ง"):format(capacityOf(plot)), "error")
	end
end

-- ย้ายกระสอบจากหลัง/ซาเล้ง/เพิ่งได้มา เข้าที่เก็บในร้าน คืน false ถ้าเต็ม
local function storeSack(sack: Sack, player: Player, data, plot: Model, prefer: string?): boolean
	if #data.PendingSacks >= CONFIG.MaxStored then
		return false
	end
	local model, spot = findStorage(player, plot, prefer)
	if not (model and spot) then
		return false
	end
	detach(sack)
	removeEntry(data.Cargo, sack.Id)
	sack.State = "Placed"
	sack.Owner = player
	sack.SlotIndex = nil
	sack.BedIndex = nil
	sack.StorageId = model.Name
	sack.StorageSpot = spot:GetAttribute("SpotIndex")
	table.insert(data.PendingSacks, { Id = sack.Id, TypeId = sack.TypeId, F = sack.StorageId, I = sack.StorageSpot })
	positionAt(sack, spot)
	updateVisual(sack)
	GameEvents.Fire(player, "SackStored", { TypeId = sack.TypeId })
	return true
end

-- ตรวจทุก 0.2 วินาทีว่าคนที่แบกอยู่เดินถึงที่เก็บในร้านตัวเอง หรือถึงซาเล้งของตัวเองหรือยัง
local function checkCarriers()
	for player, sack in table.clone(carriedBy) do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local data = DataService:GetData(player)
		if not (root and data and sack.CarryWeld) then
			continue
		end
		local plot = PlotService:GetPlot(player)
		local reached: Model? = nil
		for _, model in if plot then getStorages(plot) else {} do
			local hitbox = model.PrimaryPart
			if hitbox then
				local rel = hitbox.CFrame:PointToObjectSpace(root.Position)
				if math.abs(rel.X) <= hitbox.Size.X / 2 + 1.5 and math.abs(rel.Z) <= hitbox.Size.Z / 2 + 1.5 and math.abs(rel.Y) < 8 then
					reached = model
					break
				end
			end
		end
		if plot and reached then
			if storeSack(sack, player, data, plot, reached.Name) then
				Notify(player, "เก็บกระสอบในร้านแล้ว!", "success")
			else
				notifyFull(player, plot)
			end
			continue
		end
		local vehicle = getVehicle(player)
		local bed = vehicle and vehicle.PrimaryPart
		if vehicle and bed and (bed.Position - root.Position).Magnitude < 9 then
			local spot = freeBedSpot(player, vehicle)
			if spot then
				loadOnVehicle(sack, player, vehicle, spot)
				Notify(player, ("ขึ้น%sแล้ว (%d/%d)"):format(vehicleName(vehicle), #loadedSacks(player), vehicle:GetAttribute("Capacity")), "success")
			end
		end
	end
end

---------------------------------------------------------------------
-- Buying
---------------------------------------------------------------------

function onPromptTriggered(sack: Sack, player: Player)
	if sacks[sack.Id] ~= sack then
		return
	end
	if sack.State == "Placed" then
		if openHandler then
			openHandler(player, sack)
		end
		return
	end
	if sack.State ~= "ForSale" then
		return -- มีคนซื้อตัดหน้าไปแล้ว
	end
	if not PlotService:GetPlot(player) then
		return
	end

	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root then
		return
	end
	if ((root :: BasePart).Position - sack.Body.Position).Magnitude > CONFIG.BuyDistance + 4 then
		return
	end

	local sackType = SackTypes.Get(sack.TypeId)
	local data = DataService:GetData(player)
	if not sackType or not data then
		return
	end
	-- ซาเล้งจอดใกล้ ๆ = ขึ้นรถเลย ไม่งั้นแบกเอง
	local vehicle = getVehicle(player)
	local bed = vehicle and vehicle.PrimaryPart
	local spot: BasePart? = nil
	if vehicle and bed and (bed.Position - sack.Body.Position).Magnitude <= GameConfig.Saleng.LoadDistance then
		spot = freeBedSpot(player, vehicle)
		if not spot then
			Notify(player, ("%sเต็มแล้ว (%d ใบ) เอากลับไปลงที่ร้านก่อนนะ"):format(vehicleName(vehicle), vehicle:GetAttribute("Capacity")), "error")
			return
		end
	elseif carriedBy[player] then
		Notify(player, "แบกอยู่แล้ว 1 ใบ ขับรถมาจอดใกล้โกดังจะขนได้ทีละหลายใบ", "error")
		return
	end
	if not DataService:TrySpend(player, sackType.Price, "BuySack") then
		Notify(player, "เงินไม่พอ! ต้องใช้ ฿" .. formatMoney(sackType.Price), "error")
		return
	end

	-- ปล่อยจุดขาย แล้วเอาใบใหม่แบบเดียวกันมาแทน
	local index = sack.SlotIndex
	if index and slotOccupant[index] == sack.Id then
		slotOccupant[index] = nil
		sack.SlotIndex = nil
		task.delay(CONFIG.RestockDelay, stockSlot, index)
	end
	table.insert(data.Cargo, { Id = sack.Id, TypeId = sack.TypeId })
	sack.Owner = player
	GameEvents.Fire(player, "SackBought", { TypeId = sack.TypeId, Price = sackType.Price })
	if vehicle and spot then
		loadOnVehicle(sack, player, vehicle, spot)
		local count = #loadedSacks(player)
		local tail = if count >= vehicle:GetAttribute("Capacity") then " เต็มแล้ว ขับกลับร้านได้เลย" else ""
		Notify(player, ("%s ขึ้น%sแล้ว (%d/%d)%s"):format(sackType.DisplayName, vehicleName(vehicle), count, vehicle:GetAttribute("Capacity"), tail), "success")
		return
	end
	sack.State = "Carried"
	carriedBy[player] = sack
	updateVisual(sack)
	attach(sack, character :: Model)
	Notify(player, "ซื้อ " .. sackType.DisplayName .. " แล้ว! แบกไปเก็บที่กรอบเทปเหลืองในร้าน", "success")
end

---------------------------------------------------------------------
-- Player lifecycle
---------------------------------------------------------------------

-- เข้าเกม: วางกระสอบที่เก็บไว้กลับที่เดิม แล้วเอาของที่ค้างระหว่างทาง (Data.Cargo) เข้าร้านให้
local function restorePendingSacks(player: Player)
	local data = DataService:WaitForData(player)
	if not data then
		return
	end
	local plot = PlotService:WaitForPlot(player) -- ผู้เล่นเลือกแปลงจากหน้าเมนูก่อน
	-- ที่เก็บกระสอบเป็นของตกแต่ง (DecorService วางให้หลังเลือกแปลง) รอสักครู่
	local deadline = os.clock() + 15
	while plot and not plot:GetAttribute("Restored") and player.Parent and os.clock() < deadline do
		task.wait(0.2)
	end
	if not plot or player.Parent == nil then
		return
	end

	for _, entry in data.PendingSacks do
		local model, spot = findStorage(player, plot, entry.F, entry.I)
		local sack = model and createSack(entry.TypeId, entry.Id)
		if sack and model and spot then
			sack.State = "Placed"
			sack.Owner = player
			sack.StorageId = model.Name
			sack.StorageSpot = spot:GetAttribute("SpotIndex")
			entry.F, entry.I = sack.StorageId, sack.StorageSpot
			positionAt(sack, spot)
			updateVisual(sack)
		end
	end

	local stored = 0
	for _, entry in table.clone(data.Cargo) do
		local model = findStorage(player, plot)
		if not model or #data.PendingSacks >= CONFIG.MaxStored then
			break
		end
		local sack = createSack(entry.TypeId, entry.Id)
		if sack and storeSack(sack, player, data, plot) then
			stored += 1
		end
	end
	if stored > 0 then
		Notify(player, ("กระสอบ %d ใบที่ค้างไว้เมื่อรอบก่อน เอาเข้าร้านให้แล้ว"):format(stored), "success")
	end
	ready[player] = true
	SackService:ReloadVehicle(player) -- ที่เหลือ (ร้านเต็ม) อยู่บนซาเล้ง
end

local function onCharacterAdded(player: Player, character: Model)
	local sack = carriedBy[player]
	if not sack then
		return
	end
	character:WaitForChild("HumanoidRootPart", 10)
	task.wait() -- รอให้ลำตัวโหลดครบ
	if carriedBy[player] == sack and getTorso(character) then
		attach(sack, character)
	end
end

local function onCharacterRemoving(player: Player)
	-- ตัวละครกำลังจะหาย: แขวนกระสอบไว้กลางอากาศก่อน ไม่ให้ร่วงหาย แล้วติดใหม่ตอนเกิด
	local sack = carriedBy[player]
	if sack and sack.CarryWeld then
		sack.CarryWeld:Destroy()
		sack.CarryWeld = nil
		setPhysicsForCarry(sack, false)
	end
end

local function onPlayerAdded(player: Player)
	playerConnections[player] = {
		player.CharacterAdded:Connect(function(character)
			onCharacterAdded(player, character)
		end),
		player.CharacterRemoving:Connect(function()
			onCharacterRemoving(player)
		end),
	}
	task.spawn(restorePendingSacks, player)
end

local function onPlayerRemoving(player: Player)
	for _, connection in playerConnections[player] or {} do
		connection:Disconnect()
	end
	playerConnections[player] = nil
	lastFullNotice[player] = nil

	lastRescue[player] = nil
	ready[player] = nil

	-- เอาโมเดลของผู้เล่นคนนี้ออก (ข้อมูลยังอยู่ใน Data.PendingSacks / Data.Cargo)
	for _, sack in sacks do
		if sack.Owner == player then
			destroySack(sack)
		end
	end
end

---------------------------------------------------------------------
-- Public API (ใช้ใน SackOpenService)
---------------------------------------------------------------------

function SackService:SetOpenHandler(handler: (Player, Sack) -> ())
	openHandler = handler
end

-- ใช้กระสอบที่วางในร้าน (ตอนเปิด): ลบออกจาก Data.PendingSacks และลบโมเดล
-- คืน true ถ้าสำเร็จ (ไม่มี yield จึงเรียกซ้อนกันแล้วใช้กระสอบเดียวซ้ำไม่ได้)
function SackService:ConsumePlacedSack(player: Player, sack: Sack): boolean
	if sacks[sack.Id] ~= sack or sack.State ~= "Placed" or sack.Owner ~= player then
		return false
	end
	local data = DataService:GetData(player)
	if not data then
		return false
	end
	if not removeEntry(data.PendingSacks, sack.Id) then
		return false
	end
	destroySack(sack)
	return true
end

-- กรอบ/ชั้นถูกย้าย → กระสอบที่เก็บอยู่ย้ายตามไป
function SackService:RepositionPlaced(player: Player)
	local plot = PlotService:GetPlot(player)
	local folder = plot and plot:FindFirstChild("Furniture")
	for _, sack in sacks do
		if sack.State == "Placed" and sack.Owner == player and folder then
			local model = folder:FindFirstChild(sack.StorageId or "")
			local spot = model and model:FindFirstChild("SackSpot" .. (sack.StorageSpot or 0))
			if spot and spot:IsA("BasePart") then
				positionAt(sack, spot)
			end
		end
	end
end

-- จะเก็บชั้นนี้: ย้ายกระสอบบนชั้นไปที่ว่างอื่นในร้าน คืน false ถ้าที่ไม่พอ (ไม่ย้ายอะไรเลย)
function SackService:VacateStorage(player: Player, storageId: string): boolean
	local plot = PlotService:GetPlot(player)
	local data = DataService:GetData(player)
	if not plot or not data then
		return false
	end
	local moves = {}
	for _, sack in sacks do
		if sack.State == "Placed" and sack.Owner == player and sack.StorageId == storageId then
			table.insert(moves, { Sack = sack, Id = sack.StorageId, Spot = sack.StorageSpot })
		end
	end
	for index, move in moves do
		local sack = move.Sack
		local model, spot = findStorage(player, plot, nil, nil, storageId)
		if not (model and spot) then
			for undo = 1, index - 1 do
				moves[undo].Sack.StorageId, moves[undo].Sack.StorageSpot = moves[undo].Id, moves[undo].Spot
			end
			return false
		end
		sack.StorageId, sack.StorageSpot = model.Name, spot:GetAttribute("SpotIndex")
	end
	for _, move in moves do
		for _, entry in data.PendingSacks do
			if entry.Id == move.Sack.Id then
				entry.F, entry.I = move.Sack.StorageId, move.Sack.StorageSpot
			end
		end
	end
	self:RepositionPlaced(player)
	return true
end

-- VehicleService บอกว่าซาเล้งของผู้เล่นอยู่ไหน
function SackService:SetVehicleProvider(provider: (Player) -> Model?)
	vehicleProvider = provider
end

function SackService:IsCarrying(player: Player): boolean
	return carriedBy[player] ~= nil
end

-- ให้กระสอบฟรี 1 ใบ (รางวัล): เข้าที่เก็บในร้านเลย ที่เก็บเต็มจะรออยู่บนรถ / รอบหน้าที่เข้าเกม
function SackService:GiveSack(player: Player, typeId: string): string?
	local data = DataService:GetData(player)
	local sackType = SackTypes.Get(typeId)
	if not data or not sackType then
		return nil
	end
	local id = HttpService:GenerateGUID(false)
	table.insert(data.Cargo, { Id = id, TypeId = typeId })
	local plot = PlotService:GetPlot(player)
	if ready[player] and plot and findStorage(player, plot) and #data.PendingSacks < CONFIG.MaxStored then
		local sack = createSack(typeId, id)
		if sack and storeSack(sack, player, data, plot) then
			return "วางไว้ในร้านแล้ว"
		end
	end
	self:ReloadVehicle(player)
	return "ที่เก็บในร้านเต็ม เอาขึ้นรถไว้ให้"
end

-- ซาเล้งคันใหม่เพิ่งเกิด: เอากระสอบใน Data.Cargo ที่ยังไม่มีโมเดลขึ้นกระบะ
function SackService:ReloadVehicle(player: Player)
	local data = DataService:GetData(player)
	local vehicle = getVehicle(player)
	if not (ready[player] and data and vehicle) then
		return
	end
	for _, entry in data.Cargo do
		if not sacks[entry.Id] then
			local spot = freeBedSpot(player, vehicle)
			if not spot then
				break
			end
			local sack = createSack(entry.TypeId, entry.Id)
			if sack then
				loadOnVehicle(sack, player, vehicle, spot)
			end
		end
	end
	updateCargoCount(player)
end

-- ซาเล้งกำลังจะถูกลบ/สร้างใหม่: เอาโมเดลกระสอบบนรถออกก่อน (ข้อมูลยังอยู่ใน Data.Cargo)
function SackService:ClearVehicle(player: Player)
	for _, sack in loadedSacks(player) do
		destroySack(sack)
	end
end

-- ขนของบนซาเล้งลงเก็บในร้าน (VehicleService เรียกเมื่อซาเล้งอยู่ในแปลงของเจ้าของ)
function SackService:UnloadVehicle(player: Player)
	local plot = PlotService:GetPlot(player)
	local data = DataService:GetData(player)
	if not plot or not data then
		return
	end
	local list = loadedSacks(player)
	local stored = 0
	for _, sack in list do
		if not storeSack(sack, player, data, plot) then
			break
		end
		stored += 1
	end
	self:ReloadVehicle(player) -- ของที่ยังไม่ได้ขึ้นรถ (ถ้ามี) ขึ้นมาแทน
	updateCargoCount(player)
	if stored > 0 then
		Notify(player, ("เก็บกระสอบเข้าร้าน %d ใบแล้ว! กด E ค้างที่กระสอบเพื่อเปิด"):format(stored), "success")
	end
	if stored < #list then
		notifyFull(player, plot)
	end
end

-- หมดตัว: เงินไม่พอซื้อใบถูกสุด ไม่มีเสื้อ ไม่มีกระสอบ → ให้ใบถูกสุดฟรี 1 ใบ
local function rescueBroke()
	local cheapest = SackTypes.GetEnabled()[1]
	for player in ready do
		local data = DataService:GetData(player)
		local plot = PlotService:GetPlot(player)
		if
			data
			and plot
			and data.Money < cheapest.Price
			and #data.PendingSacks == 0
			and #data.Cargo == 0
			and next(data.Shirts) == nil
			and next(data.Washing) == nil
			and os.clock() - (lastRescue[player] or -math.huge) > CONFIG.RescueCooldown
		then
			local sack = createSack(cheapest.Id)
			if sack and storeSack(sack, player, data, plot) then
				lastRescue[player] = os.clock()
				Notify(player, "ลุงโกดังเห็นร้านโล่ง เลยเอา" .. cheapest.DisplayName .. "มาให้ฟรี 1 ใบ!", "success")
			elseif sack then
				destroySack(sack)
			end
		end
	end
end

-- รถของผู้เล่นที่จอดอยู่ในโลกตอนนี้
function SackService:GetVehicle(player: Player): Model?
	return getVehicle(player)
end

-- จุดขายกระสอบในโกดัง (ใบถูกสุดที่วางขายอยู่)
function SackService:GetSaleSpot(): Vector3?
	local best, bestPrice = nil, math.huge
	for _, sack in sacks do
		local sackType = SackTypes.Get(sack.TypeId)
		if sack.State == "ForSale" and sackType and sackType.Price < bestPrice then
			best, bestPrice = sack.Body.Position, sackType.Price
		end
	end
	return best
end

function SackService:GetPlacedSacks(player: Player): { Sack }
	local result = {}
	for _, sack in sacks do
		if sack.State == "Placed" and sack.Owner == player then
			table.insert(result, sack)
		end
	end
	return result
end

---------------------------------------------------------------------
-- Init / Start
---------------------------------------------------------------------

-- กระดานราคาในโกดัง (ของแมพ) เขียนใหม่ให้ตรงกับกระสอบที่ขายจริง
local function fillPriceBoard(factory: Instance)
	local interior = factory:FindFirstChild("Interior")
	local board = interior and interior:FindFirstChild("PriceBoard")
	local enabled = SackTypes.GetEnabled()
	for _, gui in if board then board:GetChildren() else {} do
		if not gui:IsA("SurfaceGui") then
			continue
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
		local template = labels[2]
		if not template then
			continue
		end
		local height = 0.7 / #enabled
		for index, sackType in enabled do
			local row = labels[index + 1] or template:Clone()
			row.Position = UDim2.fromScale(0.03, 0.27 + (index - 1) * height)
			row.Size = UDim2.fromScale(0.94, height * 0.86)
			row.Text = ("%s   ฿%s"):format(sackType.DisplayName, formatMoney(sackType.Price))
			row.Parent = gui
		end
	end
end

function SackService:Init()
	-- เผื่อ copy โฟลเดอร์นี้มาจากตอนกด Play → ทิ้งของเก่า ระบบสร้างใหม่เอง
	local stale = workspace:FindFirstChild("Sacks")
	if stale then
		stale:Destroy()
	end
	sacksFolder = Instance.new("Folder")
	sacksFolder.Name = "Sacks"
	sacksFolder.Parent = workspace

	local factory = workspace:FindFirstChild("Factory", true)
	if not factory then
		assert(not GameConfig.World.UseStudioMap, "[SackService] UseStudioMap = true แต่ไม่พบ Model ชื่อ Factory ใน Workspace")
		factory = FactoryBuilder.Build(CONFIG.SlotCount)
	end
	local slotsFolder = factory:FindFirstChild("SackSlots")
	assert(slotsFolder, "[SackService] Workspace.Factory ต้องมีโฟลเดอร์ SackSlots")

	for _, child in slotsFolder:GetChildren() do
		local index = tonumber(child.Name:match("^Slot(%d+)$"))
		if index and child:IsA("BasePart") then
			slots[index] = child
		end
	end
	assert(next(slots) ~= nil, "[SackService] ไม่พบ Part ชื่อ Slot1, Slot2, ... ใน Factory.SackSlots")
	assignSlots()
	fillPriceBoard(factory)
end

function SackService:Start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end

	for index in slots do
		stockSlot(index)
	end

	task.spawn(function()
		while true do
			task.wait(5)
			rescueBroke()
		end
	end)

	-- ตรวจการวางกระสอบในร้าน
	task.spawn(function()
		while true do
			task.wait(0.2)
			checkCarriers()
		end
	end)
end

return SackService
