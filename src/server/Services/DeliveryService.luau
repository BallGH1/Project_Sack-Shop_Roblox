-- DeliveryService: งานส่งของ
--   กระดานของแต่ละคนมี 3 งาน เปลี่ยนใหม่ทุก 4 นาที · รับงาน = เลือกเสื้อ 1 ตัวจากคลังใส่รถ (ย้ายไป Data.Deliveries)
--   ถึงจุดส่งจะมีคนรับยืนรอ กด E ส่งของ ส่งไวได้โบนัส ส่งช้าไม่หัก ยกเลิกได้ เสื้อกลับคลัง
--   ไรเดอร์ (พนักงาน) รับงานที่เหลือบนกระดานไปส่งเองทีละงาน ขับมอเตอร์ไซค์ออกจากหน้าร้านให้เห็น
-- Remotes.DeliveryAction: ("Get") ("Accept", orderId, shirtId) ("Cancel", orderId) คืน (สำเร็จ?, ข้อความ?, ข้อมูล)
-- Remotes.DeliveryChanged: ข้อมูลล่าสุดเปลี่ยน (client ใช้ปักหมุดปลายทาง)

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DeliveryConfig = require(ReplicatedStorage.Shared.Config.DeliveryConfig)
local Rarities = require(ReplicatedStorage.Shared.Config.Rarities)
local ShirtCategories = require(ReplicatedStorage.Shared.Config.ShirtCategories)
local ShirtRules = require(ReplicatedStorage.Shared.Config.ShirtRules)
local ShirtTemplates = require(ReplicatedStorage.Shared.Config.ShirtTemplates)
local StaffConfig = require(ReplicatedStorage.Shared.Config.StaffConfig)
local ShopGrid = require(ReplicatedStorage.Shared.Building.ShopGrid)
local DataService = require(script.Parent.DataService)
local LedgerService = require(script.Parent.LedgerService)
local PlotService = require(script.Parent.PlotService)
local SewService = require(script.Parent.SewService)
local ShopService = require(script.Parent.ShopService)
local StaffService = require(script.Parent.StaffService)
local CarBuilder = require(script.Parent.Parent.Modules.CarBuilder)
local GameEvents = require(script.Parent.Parent.Modules.GameEvents)
local Mover = require(script.Parent.Parent.Modules.Mover)
local Notify = require(script.Parent.Parent.Modules.Notify)
local NpcKit = require(script.Parent.Parent.Modules.NpcKit)
local ShirtGenerator = require(script.Parent.Parent.Modules.ShirtGenerator)
local formatMoney = require(script.Parent.Parent.Modules.Money)
local getRemote = require(script.Parent.Parent.Modules.Remote)

local DeliveryService = {}

local rng = Random.new()
local PLACES = DeliveryConfig.Places

type Order = {
	Id: string,
	Place: number, -- ลำดับใน DeliveryConfig.Places
	Person: string,
	Category: string,
	Rarity: string, -- ขั้นต่ำ
	Condition: number, -- ขั้นต่ำ
	Pay: number,
	Distance: number,
}
type Board = { Orders: { Order }, RefreshAt: number }
local boards: { [Player]: Board } = {}
local startedAt: { [Player]: { [string]: number } } = {} -- [orderId] = เวลาที่รับงาน (เข้าเกมใหม่ = ไม่มีโบนัสความไว)
local receivers: { [Player]: { [string]: Model } } = {}
local riders: { [Player]: { Model: Model, Busy: boolean, Plot: Model, Status: string } } = {}
local lastAction: { [Player]: number } = {}
local changed: RemoteEvent

---------------------------------------------------------------------
-- งานบนกระดาน
---------------------------------------------------------------------

local function categoryOf(shirt): string?
	local template = ShirtTemplates.Get(shirt.TemplateId)
	return template and template.Category
end

local function fits(order: Order, shirt): boolean
	return categoryOf(shirt) == order.Category
		and Rarities.Get(shirt.Rarity).Order >= Rarities.Get(order.Rarity).Order
		and shirt.Condition >= order.Condition
end

-- หยิบตัวนี้ไปส่งได้ไหม (ไม่ได้แขวนขาย ไม่ได้กำลังเย็บ)
local function available(player: Player, shirt): boolean
	return not shirt.Locked and not ShopService:IsDisplayed(player, shirt.Id) and not SewService:IsSewing(player, shirt.Id)
end

local function pickWeighted(weights: { [string]: number }): string
	local total = 0
	for _, w in weights do
		total += w
	end
	local roll = rng:NextNumber() * total
	for name, w in weights do
		roll -= w
		if roll <= 0 then
			return name
		end
	end
	return (next(weights)) :: string
end

-- หมวดที่มีเสื้อระดับนี้ขึ้นไปจริง ๆ
local function rollCategory(rarityName: string): string
	local least = Rarities.Get(rarityName).Order
	local weights = {}
	for _, template in ShirtTemplates.List do
		local category = ShirtCategories.Get(template.Category)
		if category and category.WantWeight > 0 and Rarities.Get(template.Rarity).Order == least then
			weights[template.Category] = category.WantWeight
		end
	end
	return if next(weights) then pickWeighted(weights) else "Band"
end

local function shopPosition(player: Player): Vector3?
	local plot = PlotService:GetPlot(player)
	local frame = plot and ShopGrid.GetFrame(plot)
	return frame and frame:PointToWorldSpace(Vector3.new(0, 0, -80))
end

local function makeOrder(player: Player, data, used: { [number]: boolean }): Order
	local home = shopPosition(player) or Vector3.zero
	local choices = {}
	for index, place in PLACES do
		if not used[index] and ((place.Position - home) * Vector3.new(1, 0, 1)).Magnitude >= DeliveryConfig.MinDistance then
			table.insert(choices, index)
		end
	end
	local index = choices[rng:NextInteger(1, #choices)]
	used[index] = true
	local place = PLACES[index]
	local distance = math.round(((place.Position - home) * Vector3.new(1, 0, 1)).Magnitude)

	local category, rarity, condition = nil, nil, nil
	if rng:NextNumber() < DeliveryConfig.OwnedChance then
		-- งานที่ทำได้เลยจากเสื้อที่มี
		local mine = {}
		for _, shirt in data.Shirts do
			local cat = ShirtCategories.Get(categoryOf(shirt))
			if cat and cat.WantWeight > 0 and not shirt.Gold and Rarities.Get(shirt.Rarity).Order <= Rarities.Get(DeliveryConfig.MaxRarity).Order then
				table.insert(mine, shirt)
			end
		end
		if #mine > 0 then
			local shirt = mine[rng:NextInteger(1, #mine)]
			category, rarity = categoryOf(shirt), shirt.Rarity
			condition = math.clamp(math.floor(shirt.Condition / 10) * 10, 10, 80)
		end
	end
	if not category then
		local tier = DeliveryConfig.Tiers[1]
		for _, t in DeliveryConfig.Tiers do
			if data.Stats.TotalEarned >= t.Earned then
				tier = t
			end
		end
		rarity = pickWeighted(tier.Weights)
		category = rollCategory(rarity)
		condition = DeliveryConfig.Conditions[rng:NextInteger(1, #DeliveryConfig.Conditions)]
	end
	local r = Rarities.Get(rarity)
	local value = (r.MinPrice + r.MaxPrice) / 2 * ShirtRules.ConditionMultiplier(math.min(condition + 10, 100))
	return {
		Id = HttpService:GenerateGUID(false),
		Place = index,
		Person = place.People[rng:NextInteger(1, #place.People)],
		Category = category,
		Rarity = rarity,
		Condition = condition,
		Pay = math.round(value * DeliveryConfig.PayRate + distance * DeliveryConfig.DistancePay),
		Distance = distance,
	}
end

local function getBoard(player: Player, data): Board
	local board = boards[player]
	if not board or os.clock() >= board.RefreshAt then
		local used = {}
		for _, entry in data.Deliveries do
			used[entry.Order.Place] = true
		end
		local orders = {}
		for i = 1, DeliveryConfig.OrderCount do
			orders[i] = makeOrder(player, data, used)
		end
		board = { Orders = orders, RefreshAt = os.clock() + DeliveryConfig.Refresh }
		boards[player] = board
	end
	return board :: Board
end

---------------------------------------------------------------------
-- ข้อมูลที่ส่งให้ client
---------------------------------------------------------------------

local function parTime(order: Order): number
	return DeliveryConfig.ParBase + order.Distance / DeliveryConfig.ParSpeed
end

local function bonusRate(player: Player, order: Order): number
	local since = startedAt[player] and startedAt[player][order.Id]
	if not since then
		return 0
	end
	local ratio = (os.clock() - since) / parTime(order)
	return DeliveryConfig.FastBonus * math.clamp((DeliveryConfig.SlowAfter - ratio) / (DeliveryConfig.SlowAfter - 1), 0, 1)
end

local function snapshot(player: Player, data)
	local board = getBoard(player, data)
	local orders = {}
	for _, order in board.Orders do
		local matches = {}
		for _, shirt in data.Shirts do
			if fits(order, shirt) and available(player, shirt) then
				table.insert(matches, ShirtGenerator.ToPublic(shirt))
			end
		end
		table.sort(matches, function(a, b)
			return ShirtRules.Estimate(a) < ShirtRules.Estimate(b)
		end)
		while #matches > 12 do
			table.remove(matches)
		end
		local view = table.clone(order) :: any
		view.Matches = matches
		table.insert(orders, view)
	end
	local active = {}
	for _, entry in data.Deliveries do
		if not entry.Rider then
			local since = startedAt[player] and startedAt[player][entry.Order.Id]
			local view = table.clone(entry.Order)
			view.ShirtName = ShopService:GetShirtName(entry.Shirt)
			view.Bonus = math.round(entry.Order.Pay * bonusRate(player, entry.Order))
			view.Elapsed = if since then os.clock() - since else nil
			table.insert(active, view)
		end
	end
	local rider = riders[player]
	return {
		Orders = orders,
		Active = active,
		RefreshIn = math.max(0, board.RefreshAt - os.clock()),
		Rider = if data.Staff.Rider then (if data.Staff.Rider.Off then "Off" elseif rider and rider.Busy then "Busy" else "Ready") else nil,
	}
end

local function push(player: Player)
	local data = DataService:GetData(player)
	if data and PlotService:GetPlot(player) then
		changed:FireClient(player, snapshot(player, data))
	end
end

---------------------------------------------------------------------
-- คนรับของ
---------------------------------------------------------------------

local function dropReceiver(player: Player, orderId: string)
	local npc = receivers[player] and receivers[player][orderId]
	if npc then
		receivers[player][orderId] = nil
		npc:Destroy()
	end
end

local function removeEntry(data, orderId: string): any
	for index, entry in data.Deliveries do
		if entry.Order.Id == orderId then
			return table.remove(data.Deliveries, index)
		end
	end
	return nil
end

-- จ่ายเงินเมื่อของถึงมือ คืนยอดที่เข้ากระเป๋า
local function payOut(player: Player, data, entry, bonus: number, riderCut: number): number
	local gross = entry.Order.Pay + bonus
	local cut = math.floor(gross * riderCut)
	LedgerService:Add(player, "Cut_Rider", cut)
	local cleaner = entry.Shirt.CleanedBy and StaffConfig.Get("Cleaner")
	if cleaner then
		local share = math.floor(gross * cleaner.Cut)
		cut += share
		LedgerService:Add(player, "Cut_Cleaner", share)
	end
	DataService:AddMoney(player, gross - cut, "Delivery")
	data.Stats.Delivered += 1
	LedgerService:Add(player, "Money", gross - cut)
	LedgerService:Add(player, "Cut", cut)
	LedgerService:Add(player, "Delivered")
	GameEvents.Fire(player, "Delivered", { Amount = gross - cut, ByStaff = riderCut > 0 })
	return gross - cut
end

local function handOver(player: Player, orderId: string)
	local data = DataService:GetData(player)
	local npc = receivers[player] and receivers[player][orderId]
	local entry = data and removeEntry(data, orderId)
	if not data or not entry or not npc then
		return
	end
	local bonus = math.round(entry.Order.Pay * bonusRate(player, entry.Order))
	local got = payOut(player, data, entry, bonus, 0)
	if startedAt[player] then
		startedAt[player][orderId] = nil
	end
	Notify(player, ("ส่งของแล้ว +%s%s"):format(formatMoney(got), if bonus > 0 then (" (ส่งไว +%s)"):format(formatMoney(bonus)) else ""), "success")
	receivers[player][orderId] = nil
	local prompt = npc:FindFirstChild("HandOver", true)
	if prompt then
		prompt:Destroy()
	end
	NpcKit.Say(npc, DeliveryConfig.Thanks[rng:NextInteger(1, #DeliveryConfig.Thanks)], 4)
	task.delay(5, function()
		npc:Destroy()
	end)
	push(player)
end

local function spawnReceiver(player: Player, order: Order)
	local place = PLACES[order.Place]
	local npc = NpcKit.Create({ Label = place.Icon .. " " .. order.Person, LabelColor = Color3.fromRGB(255, 220, 140) })
	if not npc then
		return
	end
	local ground = Mover.Ground(place.Position)
	npc.Name = "Receiver"
	NpcKit.Spawn(npc, ground, ground + place.Face)
	local root = npc:FindFirstChild("HumanoidRootPart") :: BasePart
	root.Anchored = true
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "HandOver"
	prompt.ActionText = "ส่งของ"
	prompt.ObjectText = order.Person
	prompt.HoldDuration = 0.4
	prompt.MaxActivationDistance = 14
	prompt.RequiresLineOfSight = false
	prompt:SetAttribute("OwnerUserId", player.UserId)
	prompt.Parent = root
	prompt.Triggered:Connect(function(who)
		if who == player then
			handOver(player, order.Id)
		else
			Notify(who, "ของชิ้นนี้เป็นงานของ " .. player.DisplayName, "info")
		end
	end)
	receivers[player] = receivers[player] or {}
	receivers[player][order.Id] = npc
end

---------------------------------------------------------------------
-- รับงาน / ยกเลิก
---------------------------------------------------------------------

local function findOrder(player: Player, data, orderId: any): (Order?, number?)
	for index, order in getBoard(player, data).Orders do
		if order.Id == orderId then
			return order, index
		end
	end
	return nil, nil
end

local function accept(player: Player, data, orderId: any, shirtId: any): (boolean, string)
	local order, index = findOrder(player, data, orderId)
	if not order or not index then
		return false, "งานนี้หมดเวลาไปแล้ว"
	end
	local carrying = 0
	for _, entry in data.Deliveries do
		carrying += if entry.Rider then 0 else 1
	end
	if carrying >= DeliveryConfig.MaxCarry then
		return false, ("รับไปส่งพร้อมกันได้ %d งาน"):format(DeliveryConfig.MaxCarry)
	end
	local home = shopPosition(player)
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not home or not root or (root.Position - home).Magnitude > DeliveryConfig.AcceptDistance then
		return false, "ต้องอยู่ที่ร้านถึงจะหยิบเสื้อไปส่งได้"
	end
	local shirt = type(shirtId) == "string" and data.Shirts[shirtId]
	if not shirt or not fits(order, shirt) or not available(player, shirt) then
		return false, "เสื้อตัวนี้ใช้กับงานนี้ไม่ได้"
	end
	table.remove(getBoard(player, data).Orders, index)
	data.Shirts[shirtId] = nil
	table.insert(data.Deliveries, { Order = order, Shirt = shirt })
	startedAt[player] = startedAt[player] or {}
	startedAt[player][order.Id] = os.clock()
	spawnReceiver(player, order)
	return true, ("รับงานแล้ว ไปส่งที่%s ดูป้ายบอกทางได้เลย"):format(PLACES[order.Place].Name)
end

local function cancel(player: Player, data, orderId: any): (boolean, string)
	for _, entry in data.Deliveries do
		if entry.Order.Id == orderId and not entry.Rider then
			removeEntry(data, orderId)
			data.Shirts[entry.Shirt.Id] = entry.Shirt
			dropReceiver(player, orderId)
			return true, "ยกเลิกงานแล้ว เสื้อกลับเข้าคลัง"
		end
	end
	return false, "ไม่พบงานนี้"
end

---------------------------------------------------------------------
-- ไรเดอร์
---------------------------------------------------------------------

local BIKE_X = -27 -- จอดริมทางเท้าหน้าร้าน (พิกัด local ของแปลง)
local BIKE_Z = -92

local buildingRider: { [Player]: boolean } = {}

local function buildRider(player: Player, plot: Model)
	local role = StaffConfig.Get("Rider") :: any
	local frame = ShopGrid.GetFrame(plot)
	local npc = frame and NpcKit.Create({ Owner = player, Role = role, Shirt = role.Color, Pants = role.Pants, Label = role.Icon .. " " .. role.Name, LabelColor = role.Color:Lerp(Color3.new(1, 1, 1), 0.55), NoHair = true })
	if not npc or not frame then
		return
	end
	if not player.Parent or PlotService:GetPlot(player) ~= plot then
		npc:Destroy() -- เจ้าของออกไประหว่างโหลดชุด
		return
	end
	local bike = CarBuilder.Bike(role.Color)
	bike:SetAttribute("OwnerUserId", player.UserId)
	bike.Parent = Mover.Folder()
	-- นั่งคร่อมมอเตอร์ไซค์: ยึดทั้งตัวไว้กับที่แล้วให้รถพาไป
	NpcKit.Helmet(npc, role.Color)
	npc.Name = "Rider"
	local root = npc:FindFirstChild("HumanoidRootPart") :: BasePart
	local humanoid = npc:FindFirstChildOfClass("Humanoid") :: Humanoid
	root.Anchored = true
	npc:PivotTo((bike:FindFirstChild("Seat") :: BasePart).CFrame * CFrame.new(0, 1.1, 0))
	npc.Parent = bike
	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = humanoid
	local sit = Instance.new("Animation")
	sit.AnimationId = "rbxassetid://2506281703"
	local ok, track = pcall(function()
		return (animator :: Animator):LoadAnimation(sit)
	end)
	if ok then
		track.Looped = true
		track.Priority = Enum.AnimationPriority.Action
		track:Play(0)
	end
	local at = Mover.Ground(frame:PointToWorldSpace(Vector3.new(BIKE_X, 1, BIKE_Z)))
	bike:PivotTo(CFrame.lookAt(at, at + frame.RightVector))
	riders[player] = { Model = bike, Busy = false, Plot = plot, Status = "รองานที่กระดาน" }
end

local function dropRider(player: Player)
	local rider = riders[player]
	riders[player] = nil
	if rider then
		rider.Model:Destroy()
	end
end

-- ขับออกจากหน้าร้านไปส่ง หายไปตามเวลาจริง แล้วขับกลับมา
local function deliverByRider(player: Player, rider, entry)
	rider.Busy = true
	rider.Status = "กำลังไปส่งที่" .. PLACES[entry.Order.Place].Name
	local data = DataService:GetData(player)
	local frame = ShopGrid.GetFrame(rider.Plot) :: CFrame
	local level = math.clamp(data.Staff.Rider.Level, 1, StaffConfig.MaxLevel)
	local total = (StaffConfig.Get("Rider") :: any).Stats[level].Time
	local function at(x: number, z: number): Vector3
		return Mover.Ground(frame:PointToWorldSpace(Vector3.new(x, 1, z)))
	end
	local leave = os.clock()
	Mover.Drive(rider.Model, { at(BIKE_X, BIKE_Z), at(BIKE_X + 8, -97), at(BIKE_X + 16, -100), at(140, -100) }, 34)
	if riders[player] ~= rider then
		return -- เจ้าของออกเกมไปแล้ว เสื้อคืนคลังตอนเข้ารอบหน้า
	end
	rider.Model:PivotTo(CFrame.new(0, -400, 0)) -- ออกไปส่งนอกสายตา
	task.wait(math.max(total - (os.clock() - leave) - 5, 1))
	if riders[player] ~= rider then
		return
	end
	local back = at(-140, -100)
	rider.Model:PivotTo(CFrame.lookAt(back, back + frame.RightVector))
	Mover.Drive(rider.Model, { back, at(BIKE_X - 16, -100), at(BIKE_X - 8, -97), at(BIKE_X, BIKE_Z) }, 34)
	if riders[player] ~= rider or not removeEntry(data, entry.Order.Id) then
		return
	end
	local role = StaffConfig.Get("Rider") :: any
	local got = payOut(player, data, entry, 0, role.Cut)
	LedgerService:Add(player, "Rider")
	Notify(player, ("ไรเดอร์ส่งของที่%sแล้ว +%s"):format(PLACES[entry.Order.Place].Name, formatMoney(got)), "success")
	rider.Busy = false
	push(player)
end

local function updateRider(player: Player, plot: Model)
	local data = DataService:GetData(player)
	local hired = data and data.Staff.Rider
	if not data or not hired then
		return
	end
	if hired.Off then
		-- ให้พัก: ส่งงานที่ถืออยู่ให้เสร็จก่อนค่อยกลับบ้าน
		if riders[player] and not riders[player].Busy then
			dropRider(player)
		end
		return
	end
	if not riders[player] then
		if not buildingRider[player] then
			buildingRider[player] = true
			task.spawn(function() -- โหลดชุดนาน ไม่ให้ร้านอื่นรอ
				local ok, err = pcall(buildRider, player, plot)
				buildingRider[player] = nil
				if not ok then
					warn("[DeliveryService] เรียกไรเดอร์ไม่ได้: " .. tostring(err))
				end
			end)
		end
		return
	end
	local rider = riders[player]
	if not rider or rider.Busy then
		return
	end
	local board = getBoard(player, data)
	local settings = data.StaffSettings
	if #board.Orders <= (tonumber(StaffConfig.Order(settings, "Rider", "Leave")) or 0) then
		rider.Status = "งานที่เหลือเก็บไว้ให้คุณ รอกระดานเปลี่ยน"
		return
	end
	local takeAll = StaffConfig.Order(settings, "Rider", "Take") == "All"
	local take = 1 - StaffConfig.Get("Rider").Cut
	local cheap = 0 -- มีเสื้อตรงแต่ขายเองคุ้มกว่า
	for index, order in board.Orders do
		local best, bestValue = nil, math.huge
		for _, shirt in data.Shirts do
			if fits(order, shirt) and StaffService:MayTouch(player, shirt, "Rider") then
				local value = ShirtRules.Estimate(shirt)
				if value < bestValue then
					best, bestValue = shirt, value
				end
			end
		end
		if best and not takeAll and order.Pay * take < bestValue * 0.9 then
			cheap += 1
		elseif best then
			table.remove(board.Orders, index)
			data.Shirts[best.Id] = nil
			local entry = { Order = order, Shirt = best, Rider = true }
			table.insert(data.Deliveries, entry)
			push(player)
			task.spawn(deliverByRider, player, rider, entry)
			return
		end
	end
	rider.Status = if cheap > 0 then ("มี %d งานที่ค่าจ้างไม่คุ้ม เก็บเสื้อไว้ขายดีกว่า"):format(cheap) else "ไม่มีเสื้อที่ตรงกับงานบนกระดาน"
end

-- ไรเดอร์ทำอะไรอยู่ (ManageService) nil = ยังไม่มาทำงาน
function DeliveryService:GetRiderStatus(player: Player): { Text: string, Stuck: boolean }?
	local rider = riders[player]
	local data = DataService:GetData(player)
	if not rider or not data then
		return nil
	end
	local leaving = rider.Busy and data.Staff.Rider and data.Staff.Rider.Off
	return { Text = if leaving then "ส่งงานนี้เสร็จแล้วจะกลับบ้าน" else rider.Status, Stuck = false }
end

---------------------------------------------------------------------
-- Init / Start
---------------------------------------------------------------------

-- เข้าเกมใหม่: ของที่ไรเดอร์ถือค้างไว้กลับคลัง งานที่เรารับเองส่งต่อได้ (ไม่มีโบนัสความไวแล้ว)
local function resume(player: Player)
	local data = DataService:WaitForData(player)
	local plot = data and PlotService:WaitForPlot(player)
	if not data or not plot then
		return
	end
	for index = #data.Deliveries, 1, -1 do
		local entry = data.Deliveries[index]
		if entry.Rider or not PLACES[entry.Order.Place] then
			table.remove(data.Deliveries, index)
			data.Shirts[entry.Shirt.Id] = entry.Shirt
		else
			spawnReceiver(player, entry.Order)
		end
	end
	push(player)
end

local function cleanup(player: Player)
	for orderId in table.clone(receivers[player] or {}) do
		dropReceiver(player, orderId)
	end
	receivers[player] = nil
	boards[player] = nil
	startedAt[player] = nil
	lastAction[player] = nil
	dropRider(player)
end

-- มีเสื้อที่ตรงกับงานบนกระดานอยู่ไหม (TutorialService ใช้ตอนแนะนำงานส่ง)
function DeliveryService:HasMatch(player: Player): boolean
	local data = DataService:GetData(player)
	if not data or not PlotService:GetPlot(player) then
		return false
	end
	for _, order in getBoard(player, data).Orders do
		for _, shirt in data.Shirts do
			if fits(order, shirt) and available(player, shirt) then
				return true
			end
		end
	end
	return false
end

function DeliveryService:Start()
	changed = getRemote("RemoteEvent", "DeliveryChanged")
	local remote = getRemote("RemoteFunction", "DeliveryAction") :: RemoteFunction
	remote.OnServerInvoke = function(player: Player, action: any, a: any, b: any)
		local data = DataService:GetData(player)
		if not data or not PlotService:GetPlot(player) then
			return false, "ยังโหลดข้อมูลไม่เสร็จ"
		end
		if action ~= "Get" then
			local now = os.clock()
			if now - (lastAction[player] or 0) < 0.2 then
				return false, "กดเร็วเกินไป", snapshot(player, data)
			end
			lastAction[player] = now
		end
		local ok, message = true, nil
		if action == "Accept" then
			ok, message = accept(player, data, a, b)
		elseif action == "Cancel" then
			ok, message = cancel(player, data, a)
		end
		local view = snapshot(player, data)
		if action ~= "Get" then
			changed:FireClient(player, view)
		end
		return ok, message, view
	end

	PlotService.PlotReleased:Connect(cleanup)
	Players.PlayerRemoving:Connect(cleanup)
	Players.PlayerAdded:Connect(function(player)
		task.spawn(resume, player)
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(resume, player)
	end
	task.spawn(function()
		while true do
			task.wait(2)
			for _, player in Players:GetPlayers() do
				local plot = PlotService:GetPlot(player)
				if plot and plot:GetAttribute("Restored") then
					updateRider(player, plot)
				end
			end
		end
	end)
end

return DeliveryService
