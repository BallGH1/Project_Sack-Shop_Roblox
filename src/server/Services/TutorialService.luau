-- TutorialService: สอนเล่นครั้งแรก (ข้ามได้) เป้าหมายต่อไปทีละข้อ และคำแนะนำตามจังหวะ
--   ข้อความทั้งหมดอยู่ใน Config/GuideConfig · ฟังเหตุการณ์จาก GameEvents ไม่ล็อกระบบไหนเลย
--   Data.Tutorial = { Did = { [stepId] = true }, Done, Sack (ให้กระสอบฟรีแล้ว), Hints = { [id] = true } }
-- player attribute "FirstCustomer" = true ระหว่างรอขายตัวแรก (NPCService ส่งคนเข้าร้านแน่ ๆ และซื้อแน่ ๆ)
-- client: Remotes.GuideChanged (view | nil), Remotes.GuideHint (hintId), Remotes.GuideAction "Get" / "Skip"

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage.Shared.Config
local Furniture = require(Config.Furniture)
local GuideConfig = require(Config.GuideConfig)
local SackTypes = require(Config.SackTypes)
local ShirtTemplates = require(Config.ShirtTemplates)
local ShirtCare = require(script.Parent.Parent.Modules.ShirtCare)
local GameEvents = require(script.Parent.Parent.Modules.GameEvents)
local getRemote = require(script.Parent.Parent.Modules.Remote)
local DataService = require(script.Parent.DataService)
local DeliveryService = require(script.Parent.DeliveryService)
local PlotService = require(script.Parent.PlotService)
local SackService = require(script.Parent.SackService)
local StockService = require(script.Parent.StockService)
local ShopService = require(script.Parent.ShopService)

local NEAR_FACTORY = 90
local HINT_GAP = 25 -- วินาที: เว้นระยะระหว่างคำแนะนำ

local TutorialService = {}

local changed: RemoteEvent
local hintRemote: RemoteEvent
local sent: { [Player]: string } = {}
local lastHint: { [Player]: number } = {}

---------------------------------------------------------------------
-- ทูทอเรียล
---------------------------------------------------------------------

local function currentStep(data): (number?, GuideConfig.Step?)
	if data.Tutorial.Done then
		return nil, nil
	end
	for index, step in GuideConfig.Steps do
		if not data.Tutorial.Did[step.Id] then
			return index, step
		end
	end
	return nil, nil
end

local function pivotOf(model: Instance?): Vector3?
	if model and model:IsA("Model") then
		return model:GetPivot().Position
	end
	return nil
end

-- ของในร้านชิ้นแรกที่ตรงเงื่อนไข
local function shopModel(player: Player, accepts: (any) -> boolean): Vector3?
	local data = DataService:GetData(player)
	local plot = PlotService:GetPlot(player)
	local folder = plot and plot:FindFirstChild("Furniture")
	for id, entry in if data and folder then data.Furniture else {} do
		local def = Furniture.Get(entry.Type)
		if def and accepts(def) then
			local at = pivotOf((folder :: Instance):FindFirstChild(id))
			if at then
				return at
			end
		end
	end
	return nil
end

local function targetOf(player: Player, stepId: string): Vector3?
	if stepId == "Open" then
		local sack = SackService:GetPlacedSacks(player)[1]
		return sack and (sack :: any).Body.Position
	elseif stepId == "Hang" then
		return shopModel(player, function(def)
			return def.Slots > 0
		end)
	elseif stepId == "Sell" then
		return shopModel(player, function(def)
			return def.Role == "Counter"
		end)
	elseif stepId == "Store" then
		return shopModel(player, function(def)
			return def.Role == "SackZone"
		end)
	end
	-- ไปโกดัง: ยังไม่ขึ้นรถและอยู่ไกล ชี้ที่รถก่อน
	local shop = SackService:GetSaleSpot()
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if stepId == "Drive" and root and humanoid and not humanoid.SeatPart then
		local vehicle = pivotOf(SackService:GetVehicle(player))
		if vehicle and (vehicle - root.Position).Magnitude < 200 then
			return vehicle
		end
	end
	return shop
end

---------------------------------------------------------------------
-- เป้าหมายต่อไป
---------------------------------------------------------------------

local function count(set): number
	local n = 0
	for _ in set do
		n += 1
	end
	return n
end

local function slotsOf(furniture): number
	local n = 0
	for _, entry in furniture do
		local def = Furniture.Get(entry.Type)
		n += if def then def.Slots else 0
	end
	return n
end
local starterSlots = slotsOf(Furniture.Starter)

local MEASURE: { [string]: (any, any) -> (number, number) } = {
	Sold = function(data, arg)
		return data.Stats.ShirtsSold, arg
	end,
	Rack = function(data)
		return if slotsOf(data.Furniture) > starterSlots then 1 else 0, 1
	end,
	Stars = function(data, arg)
		return data.BestStars, arg
	end,
	Hire = function(data)
		return count(data.Staff), 1
	end,
	Deliver = function(data)
		return data.Stats.Delivered, 1
	end,
	Sack = function(data, arg)
		return if data.OpenedTypes[arg] then 1 else 0, 1
	end,
	Album = function(data, arg)
		return count(data.Collection), if arg > 0 then arg else #ShirtTemplates.List
	end,
	Vehicle = function(data)
		local owned = count(data.Vehicles)
		return if owned > (if data.Vehicles.Saleng then 1 else 0) then 1 else 0, 1
	end,
	Reward = function(data)
		return count(data.Rewards), 1
	end,
	Flex = function(data)
		for _, entry in data.Furniture do
			local def = Furniture.Get(entry.Type)
			if def and def.Group == "ของอวดรวย" then
				return 1, 1
			end
		end
		return 0, 1
	end,
}

local function makeView(player: Player, data)
	local index, step = currentStep(data)
	if step then
		return {
			Tutorial = true,
			Index = index,
			Total = #GuideConfig.Steps,
			Icon = step.Icon,
			Text = step.Text,
			Sub = step.Sub,
			Target = targetOf(player, step.Id),
		}
	end
	for _, goal in GuideConfig.Goals do
		local have, need = MEASURE[goal.Id](data, goal.Arg)
		if have < need then
			local sack = goal.Id == "Sack" and SackTypes.Get(goal.Arg)
			return {
				Icon = goal.Icon,
				Text = if sack then goal.Text:format(sack.DisplayName) else goal.Text,
				Sub = if sack then ("ใบละ ฿%s · %s"):format((tostring(sack.Price):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")), goal.Sub) else goal.Sub,
				Have = have,
				Need = need,
			}
		end
	end
	return nil
end

local function push(player: Player, force: boolean?)
	local data = DataService:GetData(player)
	if not data or not PlotService:GetPlot(player) then
		return
	end
	local view = makeView(player, data)
	local at = view and view.Target
	local signature = if view
		then ("%s|%s|%s|%s"):format(view.Text, tostring(view.Have), tostring(view.Need), if at then ("%d,%d"):format(at.X // 4, at.Z // 4) else "")
		else "none"
	if force or sent[player] ~= signature then
		sent[player] = signature
		changed:FireClient(player, view)
	end
end

local function setFirstCustomer(player: Player, data)
	local _, step = currentStep(data)
	player:SetAttribute("FirstCustomer", if step and step.Id == "Sell" then true else nil)
end

local function complete(player: Player, data, stepId: string)
	if data.Tutorial.Done or data.Tutorial.Did[stepId] then
		return
	end
	data.Tutorial.Did[stepId] = true
	for index, step in GuideConfig.Steps do
		if step.Id == stepId then
			GameEvents.Fire(player, "TutorialStep", { Index = index, Id = stepId })
		end
	end
	if not currentStep(data) then
		data.Tutorial.Done = true
		GameEvents.Fire(player, "TutorialDone", {})
	end
	setFirstCustomer(player, data)
	push(player)
end

---------------------------------------------------------------------
-- คำแนะนำตามจังหวะ
---------------------------------------------------------------------

local function hint(player: Player, data, id: string)
	if not data.Tutorial.Done or data.Tutorial.Hints[id] or os.clock() - (lastHint[player] or -math.huge) < HINT_GAP then
		return
	end
	lastHint[player] = os.clock()
	data.Tutorial.Hints[id] = true
	hintRemote:FireClient(player, id)
end

local function onEvent(player: Player, name: string, info)
	local data = DataService:GetData(player)
	if not data then
		return
	end
	if name == "SackOpened" then
		complete(player, data, "Open")
		-- ไม่ทับหน้าลุ้นเสื้อ: รอให้ดูของก่อน
		task.delay(10, function()
			if not player.Parent or not DataService:GetData(player) then
				return
			end
			if DeliveryService:HasMatch(player) then
				hint(player, data, "Delivery")
			end
			for _, shirt in info.Shirts do
				if ShirtCare.HasDefect(shirt, "stain") then
					hint(player, data, "Stain")
				elseif ShirtCare.HasDefect(shirt, "hole") or ShirtCare.HasDefect(shirt, "stretched") then
					hint(player, data, "Torn")
				end
			end
		end)
	elseif name == "Displayed" then
		complete(player, data, "Hang")
		if #ShopService:GetEmptySlots(player) == 0 then
			hint(player, data, "Racks")
		end
	elseif name == "Sold" then
		complete(player, data, "Sell")
	elseif name == "SackBought" then
		complete(player, data, "Drive")
		complete(player, data, "Buy")
	elseif name == "SackStored" and data.Tutorial.Did.Buy then
		complete(player, data, "Store")
	elseif name == "Hired" then
		if info.Role == "Stocker" and not StockService:HasRoom(player) then
			hint(player, data, "StockRoom")
		end
	elseif name == "StorageFull" then
		hint(player, data, "Shelf")
	elseif name == "CustomerLost" then
		if info.Reason == "Wait" and not data.Staff.Cashier then
			hint(player, data, "Cashier")
		elseif info.Reason == "Price" then
			hint(player, data, "Price")
		end
	end
end

---------------------------------------------------------------------
-- Start
---------------------------------------------------------------------

local function onPlot(player: Player)
	local data = DataService:GetData(player)
	if not data then
		return
	end
	local tutorial = data.Tutorial
	if not tutorial.Done and not tutorial.Sack and data.Stats.SacksOpened > 0 then
		tutorial.Done = true -- เล่นมาก่อนมีทูทอเรียล
	end
	if not tutorial.Done and not tutorial.Sack then
		tutorial.Sack = true
		SackService:GiveSack(player, GuideConfig.FreeSack)
		GameEvents.Fire(player, "TutorialStart", {})
	end
	setFirstCustomer(player, data)
	push(player, true)
end

-- ผู้เล่นอยู่ขั้นไหนของเกม (หน้าหลังบ้านใช้ดูว่าคนหลุดตรงไหน)
--   "Tut:<ขั้น>" ยังไม่จบทูทอเรียล · "Goal:<ข้อ>" เป้าหมายต่อไปข้อที่ทำอยู่ · "Goal:All" ครบทุกข้อ
function TutorialService:StageOf(data): string
	if not data.Tutorial.Done then
		local _, step = currentStep(data)
		return "Tut:" .. (if step then step.Id else "End")
	end
	for index, goal in GuideConfig.Goals do
		local have, need = MEASURE[goal.Id](data, goal.Arg)
		if have < need then
			return "Goal:" .. index
		end
	end
	return "Goal:All"
end

function TutorialService:Start()
	changed = getRemote("RemoteEvent", "GuideChanged")
	hintRemote = getRemote("RemoteEvent", "GuideHint")
	local remote = getRemote("RemoteFunction", "GuideAction") :: RemoteFunction
	remote.OnServerInvoke = function(player: Player, action: any)
		local data = DataService:GetData(player)
		if not data or not PlotService:GetPlot(player) then
			return nil
		end
		if action == "Skip" and not data.Tutorial.Done then
			data.Tutorial.Done = true
			GameEvents.Fire(player, "TutorialSkipped", {})
			setFirstCustomer(player, data)
			push(player, true)
		end
		return makeView(player, data)
	end
	GameEvents.Connect(onEvent)
	PlotService.PlotAssigned:Connect(function(player)
		onPlot(player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		sent[player] = nil
		lastHint[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(1)
			for _, player in Players:GetPlayers() do
				local data = DataService:GetData(player)
				local _, step = nil, nil
				if data then
					_, step = currentStep(data)
				end
				if step and step.Id == "Drive" then
					local spot = SackService:GetSaleSpot()
					local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
					if spot and root and (root.Position - spot).Magnitude < NEAR_FACTORY then
						complete(player, data, "Drive")
					end
				end
				local ok, err = pcall(push, player)
				if not ok then
					warn("[TutorialService] " .. tostring(err))
				end
			end
		end
	end)
end

return TutorialService
