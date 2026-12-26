-- StaffService: พนักงานที่เดินทำงานในร้านจริง ๆ (แคชเชียร์ คนจัดของ คนซักซ่อม) ทำงานต่อแม้เจ้าของไม่อยู่
--   ค่าจ้าง เลเวล ส่วนแบ่ง อยู่ใน Config/StaffConfig · จ้างผ่าน ManageService · ไรเดอร์ขับไปส่งอยู่ใน DeliveryService
--
--   แคชเชียร์   ยืนหลังเคาน์เตอร์ มีคนรอ → คิดเงินให้ ต่อราคาตามที่เจ้าของสั่ง
--   คนจัดของ   หยิบเสื้อจากคลังไปแขวนช่องว่าง ตั้งราคาตามที่สั่ง ลดราคาตัวที่ลูกค้าบ่นว่าแพง
--   คนซักซ่อม  ใส่ผ้าเข้าเครื่อง เก็บผ้าที่ซักเสร็จ และเย็บรอยขาดที่มุมทำงานตัวเอง
-- คำสั่งของเจ้าของ (StaffConfig.Orders) อ่านสดทุกรอบงาน เปลี่ยนแล้วมีผลทันที · ไม่มีใครแตะเสื้อป้ายทองหรือเสื้อที่ล็อก
-- มุมทำงาน: เจ้าของเลือกให้ (entry.Spot) ถ้าไม่เลือก มีห้องหลังร้านจะไปยืนในนั้น ไม่มีก็หามุมว่างใกล้งานของตัวเอง
-- สั่งพัก = เดินออกจากร้านกลับบ้านไปเลย สั่งทำงานใหม่ค่อยเดินเข้ามา

local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CustomerConfig = require(ReplicatedStorage.Shared.Config.CustomerConfig)
local Furniture = require(ReplicatedStorage.Shared.Config.Furniture)
local Rarities = require(ReplicatedStorage.Shared.Config.Rarities)
local ShirtRules = require(ReplicatedStorage.Shared.Config.ShirtRules)
local ShirtTemplates = require(ReplicatedStorage.Shared.Config.ShirtTemplates)
local StaffConfig = require(ReplicatedStorage.Shared.Config.StaffConfig)
local PlacementRules = require(ReplicatedStorage.Shared.Building.PlacementRules)
local ShirtModel = require(ReplicatedStorage.Shared.Building.ShirtModel)
local ShopGrid = require(ReplicatedStorage.Shared.Building.ShopGrid)
local DataService = require(script.Parent.DataService)
local InventoryService = require(script.Parent.InventoryService)
local LedgerService = require(script.Parent.LedgerService)
local NPCService = require(script.Parent.NPCService)
local PlotService = require(script.Parent.PlotService)
local SewService = require(script.Parent.SewService)
local ShopService = require(script.Parent.ShopService)
local WashService = require(script.Parent.WashService)
local StockService = require(script.Parent.StockService)
local GameEvents = require(script.Parent.Parent.Modules.GameEvents)
local NpcKit = require(script.Parent.Parent.Modules.NpcKit)
local ShirtCare = require(script.Parent.Parent.Modules.ShirtCare)
local ShopZones = require(script.Parent.Parent.Modules.ShopZones)

local WALK_SPEED = 12
local NOTICE_EVERY = 75 -- วินาที: บ่นเรื่องเดิมซ้ำไม่ถี่กว่านี้

local StaffService = {}

type Worker = {
	Player: Player,
	Plot: Model,
	Role: StaffConfig.StaffRole,
	Npc: Model,
	Home: Vector3?,
	HomeRoom: boolean?, -- ตอนเลือกมุมนี้มีห้องหลังร้านหรือยัง
	NoticedAt: number,
	BlockedShelves: { [Model]: number }, -- ชั้นที่เดินไปไม่ถึง: ลองใหม่ได้ตอน os.clock เท่านี้
	Status: string, -- กำลังทำอะไรอยู่ (โชว์ในหน้าต่างจัดการร้าน)
	Stuck: boolean, -- ทำงานไม่ได้ เจ้าของต้องแก้อะไรสักอย่าง
}
local crews: { [Player]: { [string]: Worker } } = {}
local busyShirts: { [Player]: { [string]: boolean } } = {} -- เสื้อที่พนักงานคนใดคนหนึ่งถืออยู่

---------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------

local function alive(worker: Worker): boolean
	local crew = crews[worker.Player]
	return crew ~= nil and crew[worker.Role.Id] == worker and worker.Npc.Parent ~= nil
end

local function entryOf(worker: Worker): any
	local data = DataService:GetData(worker.Player)
	return data and data.Staff[worker.Role.Id]
end

local function statsOf(worker: Worker): { [string]: number }
	local entry = entryOf(worker)
	return worker.Role.Stats[math.clamp(if entry then entry.Level else 1, 1, StaffConfig.MaxLevel)]
end

local function resting(worker: Worker): boolean
	local entry = entryOf(worker)
	return entry == nil or entry.Off == true
end

local function orderOf(worker: Worker, orderId: string): string
	local data = DataService:GetData(worker.Player)
	return StaffConfig.Order(data and data.StaffSettings, worker.Role.Id, orderId)
end

local function report(worker: Worker, text: string, stuck: boolean?)
	worker.Status, worker.Stuck = text, stuck == true
end

local function setBusy(player: Player, shirtId: string, busy: boolean)
	busyShirts[player] = busyShirts[player] or {}
	busyShirts[player][shirtId] = if busy then true else nil
end

local function rootOf(npc: Model): BasePart?
	return npc:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function walk(worker: Worker, target: Vector3)
	local root = rootOf(worker.Npc)
	if root and (Vector3.new(target.X, root.Position.Y, target.Z) - root.Position).Magnitude > 1.5 then
		NpcKit.WalkPath(worker.Npc, target)
	end
end

local function notice(worker: Worker, text: string)
	if os.clock() - worker.NoticedAt > NOTICE_EVERY then
		worker.NoticedAt = os.clock()
		NpcKit.Say(worker.Npc, text, 4)
	end
end

-- พนักงานคนนี้แตะเสื้อตัวนี้ได้ไหมตามที่เจ้าของสั่ง (ยังไม่ดูว่าว่างอยู่หรือเปล่า)
local function allowed(data, shirt, roleId: string): boolean
	if shirt.Gold or shirt.Locked then
		return false
	end
	local rarity, keep = Rarities.ByName[shirt.Rarity], Rarities.ByName[StaffConfig.Order(data.StaffSettings, roleId, "Keep")]
	return not (rarity and keep and rarity.Order >= keep.Order)
end

local function isFreeShirt(player: Player, shirt): boolean
	local busy = busyShirts[player]
	return not (busy and busy[shirt.Id]) and not ShopService:IsDisplayed(player, shirt.Id) and not SewService:IsSewing(player, shirt.Id)
end

function StaffService:MayTouch(player: Player, shirt, roleId: string): boolean
	local data = DataService:GetData(player)
	return data ~= nil and allowed(data, shirt, roleId) and isFreeShirt(player, shirt)
end

local function needsSew(shirt): string?
	for _, defectId in ShirtRules.SewDefects do
		if ShirtCare.HasDefect(shirt, defectId) then
			return defectId
		end
	end
	return nil
end

-- เสื้อตัวนี้มีงานให้คนซักซ่อมไหม: "Sew" | "Wash" | nil (ตามคำสั่งของเจ้าของ)
--   canWash = ร้านมีเครื่องซัก · ไม่มีเครื่อง ตัวที่ทั้งเปื้อนทั้งขาดก็ยังเย็บให้ก่อนได้
local function cleanerJob(data, shirt, canWash: boolean): string?
	if not allowed(data, shirt, "Cleaner") then
		return nil
	end
	local from = Rarities.ByName[StaffConfig.Order(data.StaffSettings, "Cleaner", "From")]
	if from and Rarities.Get(shirt.Rarity).Order < from.Order then
		return nil
	end
	local what = StaffConfig.Order(data.StaffSettings, "Cleaner", "Do")
	local stained = what ~= "Sew" and ShirtCare.HasDefect(shirt, "stain")
	if stained and canWash then
		return "Wash"
	elseif what ~= "Wash" and needsSew(shirt) then
		return "Sew"
	end
	return if stained then "Wash" else nil
end

---------------------------------------------------------------------
-- มุมทำงาน
---------------------------------------------------------------------

local function isFree(plot: Model, position: Vector3, size: Vector3): boolean
	local include = {}
	for _, name in { "Furniture", "Walls", "Posts" } do
		local folder = plot:FindFirstChild(name)
		if folder then
			table.insert(include, folder)
		end
	end
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = include
	params.RespectCanCollide = true
	return #workspace:GetPartBoundsInBox(CFrame.new(position + Vector3.new(0, 2.6, 0)), size, params) == 0
end

local function furnitureAt(plot: Model, data, accept: (any) -> boolean): Vector3?
	local folder = plot:FindFirstChild("Furniture")
	for id, entry in data.Furniture do
		local def = Furniture.Get(entry.Type)
		local model = def and accept(def) and folder and folder:FindFirstChild(id)
		if model and model:IsA("Model") then
			return model:GetPivot().Position
		end
	end
	return nil
end

local function canReach(from: Vector3, to: Vector3): boolean
	local path = PathfindingService:CreatePath({ AgentRadius = 1.4, AgentHeight = 5, AgentCanJump = false })
	local ok = pcall(function()
		path:ComputeAsync(from, to)
	end)
	return ok and path.Status == Enum.PathStatus.Success
end

-- จุดที่ลองยืนในช่องหนึ่ง (ห้องเล็กช่องเดียวมีชั้นแล้วยังเหลือที่ยืนแค่บางจุด)
local SPOT_OFFSETS = {}
for dx = -3, 3, 1.5 do
	for dz = -3, 3, 1.5 do
		table.insert(SPOT_OFFSETS, Vector3.new(dx, 0, dz))
	end
end

-- หามุมยืนว่าง ๆ: อยากอยู่ใกล้ anchor ไม่ขวางคิว ไม่ชิดพนักงานคนอื่น และเดินไปถึงจริง
local function findHome(worker: Worker): Vector3?
	local data = DataService:GetData(worker.Player)
	local frame = ShopGrid.GetFrame(worker.Plot)
	local floorY = PlacementRules.FloorY(worker.Plot)
	local root = rootOf(worker.Npc)
	if not data or not frame or not floorY or not root then
		return nil
	end
	local zones = ShopZones.Build(data)
	local anchor = if worker.Role.Id == "Cleaner"
		then furnitureAt(worker.Plot, data, function(def)
			return def.Role == "Washer"
		end)
		else furnitureAt(worker.Plot, data, function(def)
			return def.Role == "ShirtCabinet"
		end)
	anchor = anchor
		or furnitureAt(worker.Plot, data, function(def)
			return def.Role == "SackZone"
		end)
		or frame.Position

	local avoid = {}
	local folder = worker.Plot:FindFirstChild("Furniture")
	for _, d in if folder then folder:GetDescendants() else {} do
		if d:IsA("BasePart") and (d.Name == "BrowsePoint" or d.Name == "CashierSpot" or d.Name:sub(1, 12) == "CheckoutSpot") then
			table.insert(avoid, d.Position)
		end
	end
	local walls = worker.Plot:FindFirstChild("Walls")
	for _, d in if walls then walls:GetDescendants() else {} do
		if d:IsA("BasePart") and d.Name == "DoorClear" then
			table.insert(avoid, d.Position) -- ไม่ยืนขวางประตู
		end
	end
	for _, other in crews[worker.Player] or {} do
		if other ~= worker and other.Home then
			table.insert(avoid, other.Home)
		end
	end

	local spots = {}
	for key in data.Land do
		local cx, cz = ShopGrid.ParseCell(key)
		if not cx or not cz then
			continue
		end
		local back = zones.HasBackRoom and not zones.IsFront(cx, cz)
		local roofed = data.Roofs[key] ~= nil
		local x, z = ShopGrid.CellCenter(cx, cz)
		for _, offset in SPOT_OFFSETS do
			local world = frame:PointToWorldSpace(Vector3.new(x, 0, z) + offset)
			local position = Vector3.new(world.X, floorY, world.Z)
			local score = -(Vector3.new(anchor.X, floorY, anchor.Z) - position).Magnitude
			score += if back then 200 elseif roofed then 60 else 0
			for _, other in avoid do
				local gap = Vector3.new(other.X - position.X, 0, other.Z - position.Z).Magnitude
				if gap < 5 then
					score -= (5 - gap) * 12
				end
			end
			table.insert(spots, { Position = position, Score = score })
		end
	end
	table.sort(spots, function(a, b)
		return a.Score > b.Score
	end)
	local checked = 0
	for _, spot in spots do
		if isFree(worker.Plot, spot.Position, Vector3.new(3, 4, 3)) then
			checked += 1
			if canReach(root.Position, spot.Position) then
				return spot.Position
			elseif checked >= 10 then
				break
			end
		end
	end
	return nil
end

-- จุดที่เจ้าของเลือกให้ยืน (nil = ไม่ได้เลือก หรือยืนไม่ได้แล้ว)
local function chosenSpot(worker: Worker): Vector3?
	local entry = entryOf(worker)
	local data = DataService:GetData(worker.Player)
	local frame, floorY = ShopGrid.GetFrame(worker.Plot), PlacementRules.FloorY(worker.Plot)
	local spot = entry and entry.Spot
	if not spot or not data or not frame or not floorY then
		return nil
	end
	local cx, cz = ShopGrid.CellAt(spot.X, spot.Z)
	if not cx or not cz or not data.Land[ShopGrid.CellKey(cx, cz)] then
		return nil
	end
	local world = frame:PointToWorldSpace(Vector3.new(spot.X, 0, spot.Z))
	local position = Vector3.new(world.X, floorY, world.Z)
	return if isFree(worker.Plot, position, Vector3.new(1.6, 4, 1.6)) then position else nil
end

-- กลับมุมตัวเอง (มุมเดิมโดนของวางทับก็หาใหม่)
local function goHome(worker: Worker)
	local chosen = chosenSpot(worker)
	if chosen then
		worker.Home = chosen
		walk(worker, chosen)
		return
	end
	local room = StockService:HasRoom(worker.Player)
	if worker.HomeRoom ~= room then
		worker.HomeRoom, worker.Home = room, nil -- เพิ่งมีห้องหลังร้าน (หรือทุบไป) หามุมใหม่
	end
	if not worker.Home or not isFree(worker.Plot, worker.Home, Vector3.new(2, 4, 2)) then
		worker.Home = findHome(worker)
	end
	if worker.Home and alive(worker) then
		walk(worker, worker.Home)
	end
end

-- เดินไปที่ชั้นเก็บเสื้อ (ห้องหลังร้านก่อน) คืนชั้นที่ไปถึง · ไปไม่ได้สักชั้นก็ไปหยิบที่มุมตัวเองแทน งานไม่หยุด
local function goToShelf(worker: Worker): StockService.Shelf?
	local root = rootOf(worker.Npc)
	local list = StockService:GetShelves(worker.Player)
	for _, shelf in list do
		if not root or os.clock() < (worker.BlockedShelves[shelf.Model] or 0) then
			continue
		end
		if isFree(worker.Plot, shelf.Stand, Vector3.new(1.4, 4, 1.4)) and canReach(root.Position, shelf.Stand) then
			walk(worker, shelf.Stand)
			if alive(worker) then
				NpcKit.Face(worker.Npc, shelf.LookAt)
				task.wait(0.4)
			end
			return shelf
		end
		worker.BlockedShelves[shelf.Model] = os.clock() + 15
	end
	goHome(worker)
	if #list > 0 and alive(worker) then
		notice(worker, "เดินไปที่ชั้นเก็บเสื้อไม่ได้ มีของหรือผนังขวางอยู่")
	end
	return nil
end

---------------------------------------------------------------------
-- ของที่ถือในมือ
---------------------------------------------------------------------

-- เสื้อบนไม้แขวน ถือห้อยข้างตัว (ทั้งโมเดลไม่ชน ไม่มีน้ำหนัก)
local function holdHanger(npc: Model, shirt)
	local hand = npc:FindFirstChild("RightHand") :: BasePart?
	if not hand then
		return
	end
	local model, size = ShirtModel.Build(shirt, Vector2.new(1.9, 2.2))
	model.Name = "HeldHanger"
	model:PivotTo(hand.CFrame * CFrame.new(0.5, -size.Y / 2 - 0.2, -0.5) * CFrame.Angles(0, math.pi / 2, 0) * model:GetPivot())
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = false
			d.Massless = true
			d.CanCollide, d.CanQuery, d.CanTouch = false, false, false
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = hand
			weld.Part1 = d
			weld.Parent = d
		end
	end
	model.Parent = npc
end

local function dropHanger(npc: Model)
	local held = npc:FindFirstChild("HeldHanger")
	if held then
		held:Destroy()
	end
end

---------------------------------------------------------------------
-- งานของแต่ละคน: ทำ 1 รอบ คืนวินาทีที่รอก่อนรอบต่อไป
---------------------------------------------------------------------

local jobs: { [string]: (Worker) -> number } = {}

local function ownerDistance(player: Player, position: Vector3): number
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	return if root then ((root :: BasePart).Position - position).Magnitude else math.huge
end

function jobs.Cashier(worker: Worker): number
	local player = worker.Player
	local folder = worker.Plot:FindFirstChild("Furniture")
	local spot, register = nil, nil
	for _, model in if folder then folder:GetChildren() else {} do
		if model:FindFirstChild("CashierSpot") then
			spot, register = model:FindFirstChild("CashierSpot") :: BasePart?, model:FindFirstChild("Register") :: BasePart?
			break
		end
	end
	if not spot or not register then
		report(worker, "ร้านยังไม่มีเคาน์เตอร์ วางเคาน์เตอร์ก่อน", true)
		goHome(worker)
		notice(worker, "ไม่มีเคาน์เตอร์ให้ยืนเลย")
		return 2
	end
	walk(worker, spot.Position)
	NpcKit.Face(worker.Npc, register.Position)

	-- ลูกค้าคนนี้ควรปล่อยให้เจ้าของคิดเองไหม
	local function leaveToOwner(waiting): string?
		if waiting.Waited >= StaffConfig.CashierWait then
			return nil
		end
		local distance = ownerDistance(player, register.Position)
		if distance <= StaffConfig.OwnerAtCounter and orderOf(worker, "OwnerHere") == "Wait" then
			return "คุณอยู่ที่เคาน์เตอร์ ปล่อยให้คุณคิดเอง"
		elseif waiting.Haggle and distance <= StaffConfig.AwayDistance and orderOf(worker, "Haggle") == "Owner" then
			return "ลูกค้าต่อราคา รอคุณมาคุย"
		end
		return nil
	end

	local waiting = NPCService:GetWaiting(player)
	if not waiting then
		report(worker, "รอลูกค้าที่เคาน์เตอร์")
		return 0.4
	end
	local reason = leaveToOwner(waiting)
	if reason then
		report(worker, reason)
		return 0.4
	end
	report(worker, "กำลังคิดเงิน")
	task.wait(statsOf(worker).Time)
	waiting = NPCService:GetWaiting(player)
	if alive(worker) and not resting(worker) and waiting and not leaveToOwner(waiting) then
		local result = NPCService:CashierCheckout(player, orderOf(worker, "Haggle"))
		if result == "Sold" then
			LedgerService:Add(player, "Cashier")
			NpcKit.Say(worker.Npc, "ขอบคุณนะ", 1.6)
		elseif result == "Walked" then
			NpcKit.Say(worker.Npc, "ลดให้กว่านี้ไม่ได้จริง ๆ", 2.2)
		end
	end
	return 0.2
end

-- คนซักซ่อมกำลังจะจัดการตัวนี้อยู่ไหม (อย่าเพิ่งเอาไปแขวน)
local function waitingForCleaner(player: Player, data, shirt): boolean
	local cleaner = data.Staff.Cleaner
	if not cleaner or cleaner.Off then
		return false
	end
	local canWash = #WashService:GetOwnMachines(player) > 0
	local job = cleanerJob(data, shirt, canWash)
	return job == "Sew" or (job == "Wash" and canWash)
end

local function categoryOf(shirt): string
	local template = ShirtTemplates.Get(shirt.TemplateId)
	return if template then template.Category else ""
end

-- เรียงเสื้อที่จะแขวนตามคำสั่ง "แขวนตัวไหนก่อน"
local function sortForRack(data, ready: { any }, how: string)
	local trend = ReplicatedStorage:GetAttribute("TrendCategory")
	table.sort(ready, function(a, b)
		if how == "Trend" then
			local hitA, hitB = categoryOf(a) == trend, categoryOf(b) == trend
			if hitA ~= hitB then
				return hitA
			end
		end
		local valueA, valueB = ShirtRules.Estimate(a), ShirtRules.Estimate(b)
		if valueA == valueB then
			return a.Id < b.Id
		end
		return if how == "Low" then valueA < valueB else valueA > valueB
	end)
	if how ~= "Variety" then
		return
	end
	-- หลายแนว: หยิบหมวดที่บนราวมีน้อยสุดก่อน ในหมวดเดียวกันเอาตัวแพงก่อน (เรียงไว้แล้ว)
	local shown: { [string]: number } = {}
	for _, entry in data.Displayed do
		local shirt = data.Shirts[entry.ShirtId]
		if shirt then
			local category = categoryOf(shirt)
			shown[category] = (shown[category] or 0) + 1
		end
	end
	local rest = table.clone(ready)
	for i = 1, math.min(#ready, 12) do -- แขวนรอบหนึ่งไม่เกินไม่กี่ตัว ไม่ต้องเรียงทั้งคลัง
		local best = 1
		for index, shirt in rest do
			if (shown[categoryOf(shirt)] or 0) < (shown[categoryOf(rest[best])] or 0) then
				best = index
			end
		end
		local shirt = table.remove(rest, best)
		local category = categoryOf(shirt)
		shown[category] = (shown[category] or 0) + 1
		ready[i] = shirt
	end
end

local function bandRatio(worker: Worker): number
	for _, button in CustomerConfig.PriceButtons do
		if button.Id == orderOf(worker, "Band") then
			return button.Ratio
		end
	end
	return 1
end

function jobs.Stocker(worker: Worker): number
	local player = worker.Player
	local data = DataService:GetData(player)
	local stats = statsOf(worker)
	if not data then
		return 2
	elseif ShopService:CountSlots(player) == 0 then
		report(worker, "ร้านยังไม่มีราวให้แขวน", true)
		goHome(worker)
		return stats.Rest
	end

	-- 1) ตัวที่ลูกค้าบ่นว่าแพง
	if orderOf(worker, "Markdown") == "On" then
		local key, price = ShopService:FindOverpriced(player, bandRatio(worker))
		local info = key and ShopService:GetBrowseInfo(player, key)
		if key and price and info then
			report(worker, "กำลังลดราคาตัวที่ลูกค้าบ่นว่าแพง")
			walk(worker, info.Point)
			NpcKit.Face(worker.Npc, info.LookAt)
			task.wait(0.5)
			if alive(worker) and ShopService:StaffReprice(player, key, price) then
				LedgerService:Add(player, "Markdowns")
				NpcKit.Say(worker.Npc, "ลดราคาให้หน่อย", 2)
			end
			return 1
		end
	end

	-- 2) แขวนเสื้อขึ้นช่องว่าง
	local empty = ShopService:GetEmptySlots(player)
	if #empty == 0 then
		report(worker, "ราวเต็มแล้ว รอช่องว่าง")
		goHome(worker)
		return math.min(stats.Rest, 3)
	end
	local ready = {}
	local kept, worn, cleaning, stock = 0, 0, 0, 0 -- ตัวที่แขวนไม่ได้ เพราะอะไรบ้าง
	local skipWorn = orderOf(worker, "Worn") == "Skip"
	for _, shirt in data.Shirts do
		if not isFreeShirt(player, shirt) then
			continue
		end
		stock += 1
		if not allowed(data, shirt, "Stocker") then
			kept += 1
		elseif waitingForCleaner(player, data, shirt) then
			cleaning += 1
		elseif skipWorn and (needsSew(shirt) or ShirtCare.HasDefect(shirt, "stain")) then
			worn += 1
		else
			table.insert(ready, shirt)
		end
	end
	if #ready == 0 then
		if stock == 0 then
			report(worker, "คลังไม่มีเสื้อเหลือ เปิดกระสอบเพิ่มได้เลย", true)
		elseif cleaning > 0 then
			report(worker, ("รอซักซ่อมอยู่ %d ตัว"):format(cleaning))
		elseif worn > kept then
			report(worker, ("เหลือแต่เสื้อเปื้อนหรือขาด %d ตัว ที่สั่งให้เก็บไว้"):format(worn), true)
		else
			report(worker, ("เหลือแต่เสื้อที่สั่งห้ามแตะ %d ตัว"):format(kept), true)
		end
		goHome(worker)
		if alive(worker) and worker.Stuck then
			notice(worker, "ในคลังไม่มีเสื้อที่แขวนได้แล้ว")
		end
		return math.min(stats.Rest, 3)
	end
	sortForRack(data, ready, orderOf(worker, "Pick"))

	report(worker, "กำลังไปหยิบเสื้อที่ชั้น")
	local shelf = goToShelf(worker)
	if not alive(worker) or resting(worker) then
		return 1
	end
	stats = StaffConfig.StatsOf(worker.Role, (entryOf(worker) :: any).Level, shelf ~= nil and shelf.InRoom)
	-- ระหว่างเดินมาเจ้าของอาจแขวนเอง ขาย หรือตั้งห้ามแตะไปแล้ว
	empty = ShopService:GetEmptySlots(player)
	for index = #ready, 1, -1 do
		local shirt = ready[index]
		if data.Shirts[shirt.Id] ~= shirt or not StaffService:MayTouch(player, shirt, "Stocker") then
			table.remove(ready, index)
		end
	end
	local ratio = bandRatio(worker)
	local count = math.min(stats.Carry, #empty, #ready)
	local carrying = {}
	for i = 1, count do
		carrying[i] = ready[i]
		setBusy(player, ready[i].Id, true)
	end
	report(worker, ("กำลังเอาเสื้อขึ้นราว %d ตัว"):format(count))
	for i, shirt in carrying do
		if not alive(worker) or resting(worker) then
			break
		end
		dropHanger(worker.Npc)
		holdHanger(worker.Npc, shirt)
		local info = ShopService:GetBrowseInfo(player, empty[i])
		if info then
			walk(worker, info.Point)
			NpcKit.Face(worker.Npc, info.LookAt)
			task.wait(0.5)
			if alive(worker) and ShopService:StaffHang(player, empty[i], shirt.Id, ShirtRules.QuickPrice(shirt, ratio)) then
				LedgerService:Add(player, "Stocker")
			end
		end
		dropHanger(worker.Npc)
	end
	for _, shirt in carrying do
		setBusy(player, shirt.Id, false)
	end
	report(worker, "พักแป๊บหนึ่ง เดี๋ยวไปหยิบมาเพิ่ม")
	return stats.Rest
end

function jobs.Cleaner(worker: Worker): number
	local player = worker.Player
	local data = DataService:GetData(player)
	if not data then
		return 2
	end
	local machines = WashService:GetOwnMachines(player)
	local toWash, toSew = {}, nil
	for _, shirt in data.Shirts do
		local job = if isFreeShirt(player, shirt) then cleanerJob(data, shirt, #machines > 0) else nil
		if job == "Wash" then
			table.insert(toWash, shirt.Id)
		elseif job == "Sew" then
			toSew = toSew or shirt
		end
	end

	-- 1) เครื่องซัก: เก็บผ้าที่เสร็จ แล้วใส่ชุดใหม่
	local running = 0
	for _, machine in machines do
		local job = data.Washing[machine.Id]
		local stained = if machine.Free then table.move(toWash, 1, machine.Capacity, 1, {}) else {}
		if machine.Ready or #stained > 0 then
			for _, id in stained do
				setBusy(player, id, true)
			end
			report(worker, if machine.Ready then "กำลังเก็บผ้าที่ซักเสร็จ" else ("กำลังเอาผ้าเข้าเครื่อง %d ตัว"):format(#stained))
			if not machine.Ready then
				goToShelf(worker) -- ไปหยิบผ้าเปื้อนที่ชั้นก่อน
			end
			local front = machine.Model:GetPivot() * CFrame.new(0, 0, -((machine.Model.PrimaryPart :: BasePart).Size.Z / 2 + 1.8))
			walk(worker, front.Position)
			NpcKit.Face(worker.Npc, machine.Model:GetPivot().Position)
			task.wait(0.8)
			for _, id in stained do
				setBusy(player, id, false)
			end
			if not alive(worker) then
				return 1
			end
			if machine.Ready then
				local count = if job then #job.Shirts else 0
				if WashService:StaffCollect(player, machine.Id) then
					LedgerService:Add(player, "Cleaner", count)
					report(worker, ("กำลังเอาผ้าสะอาดเก็บเข้าชั้น %d ตัว"):format(count))
					goToShelf(worker)
				end
			elseif WashService:StaffStart(player, machine.Id, stained) then
				NpcKit.Say(worker.Npc, ("ซัก %d ตัว"):format(#stained), 2)
			end
			return 1
		elseif not machine.Free then
			running += 1
		end
	end

	-- 2) เย็บรอยขาดทีละตัว
	local defect = toSew and needsSew(toSew)
	if toSew and defect then
		local shirt = toSew
		setBusy(player, shirt.Id, true)
		report(worker, "กำลังเย็บ " .. ShopService:GetShirtName(shirt))
		goHome(worker)
		local stats = statsOf(worker)
		NpcKit.Say(worker.Npc, "กำลังเย็บ" .. ShirtRules.Defects[defect].Name, stats.Sew)
		task.wait(stats.Sew)
		setBusy(player, shirt.Id, false)
		if alive(worker) and data.Shirts[shirt.Id] == shirt and not ShopService:IsDisplayed(player, shirt.Id) and ShirtCare.HasDefect(shirt, defect) then
			ShirtCare.Sew(shirt, defect, ShirtRules.RepairQuote(shirt.Rarity, shirt.Condition).MaxGain, stats.Quality)
			shirt.CleanedBy = true
			InventoryService:RecordAlbum(player, shirt)
			LedgerService:Add(player, "Cleaner")
			GameEvents.Fire(player, "Sewn", { Amount = 1, ByStaff = true })
		end
		return 0.5
	end

	if #toWash > 0 and #machines == 0 then
		report(worker, ("มีเสื้อเปื้อน %d ตัว แต่ร้านไม่มีเครื่องซัก"):format(#toWash), true)
		notice(worker, "ขอเครื่องซักผ้าหน่อย")
	elseif running > 0 then
		report(worker, "รอเครื่องซักเสร็จ")
	else
		report(worker, "ไม่มีเสื้อที่ต้องซักหรือเย็บ")
	end
	goHome(worker)
	return 2.5
end

---------------------------------------------------------------------
-- ตัวพนักงาน
---------------------------------------------------------------------

local function dress(npc: Model, role: StaffConfig.StaffRole)
	local torso = npc:FindFirstChild("UpperTorso") :: BasePart?
	if not torso then
		return
	end
	local s = torso.Size
	local dark = role.Color:Lerp(Color3.new(0, 0, 0), 0.35)
	if role.Id == "Cashier" or role.Id == "Cleaner" then
		-- ผ้ากันเปื้อน
		NpcKit.Wear(npc, "UpperTorso", Vector3.new(s.X * 0.8, s.Y * 1.05, 0.08), CFrame.new(0, -s.Y * 0.1, -s.Z / 2 - 0.05), Color3.fromRGB(244, 236, 218))
		NpcKit.Wear(npc, "LowerTorso", Vector3.new(s.X * 0.9, 1.1, 0.08), CFrame.new(0, -0.35, -s.Z / 2 - 0.05), Color3.fromRGB(244, 236, 218))
	end
	if role.Id == "Stocker" then
		NpcKit.Wear(npc, "UpperTorso", Vector3.new(s.X * 1.03, 0.22, s.Z * 1.06), CFrame.new(0, 0, 0), Color3.fromRGB(250, 220, 90))
	end
	NpcKit.Wear(npc, "UpperTorso", Vector3.new(0.5, 0.2, 0.06), CFrame.new(s.X * 0.22, s.Y * 0.25, -s.Z / 2 - 0.12), dark) -- ป้ายชื่อ
end

-- ให้พัก: เดินออกไปทางเท้าแล้วกลับบ้าน (สั่งทำงานใหม่ Refresh จะเรียกคนเดิมกลับมา)
local function leave(worker: Worker)
	report(worker, "กำลังกลับบ้าน")
	dropHanger(worker.Npc)
	NpcKit.Say(worker.Npc, "ไว้เจอกันนะ", 3)
	local frame = ShopGrid.GetFrame(worker.Plot)
	if frame then
		walk(worker, frame:PointToWorldSpace(Vector3.new(4 + #worker.Role.Id, 0, -86)))
	end
	if alive(worker) then
		crews[worker.Player][worker.Role.Id] = nil
	end
	worker.Npc:Destroy()
end

local function run(worker: Worker)
	while alive(worker) do
		if resting(worker) then
			leave(worker)
			return
		end
		local rest = 3
		local ok, result = pcall(jobs[worker.Role.Id], worker)
		if ok then
			rest = result
		else
			warn(("[StaffService] %s สะดุด: %s"):format(worker.Role.Id, tostring(result)))
			busyShirts[worker.Player] = nil
			dropHanger(worker.Npc)
			report(worker, "สะดุดนิดหน่อย กำลังเริ่มใหม่")
		end
		-- พักเป็นช่วงสั้น ๆ: สั่งพักงานหรือสั่งใหม่แล้วไม่ต้องรอจนครบรอบ
		local wake = os.clock() + math.max(rest, 0.2)
		while os.clock() < wake and alive(worker) and not resting(worker) do
			task.wait(math.min(0.5, math.max(wake - os.clock(), 0.05)))
		end
	end
end

local function spawnWorker(player: Player, plot: Model, role: StaffConfig.StaffRole)
	local npc = NpcKit.Create({
		Owner = player,
		Role = role :: any,
		Shirt = role.Color,
		Pants = role.Pants,
		Label = role.Icon .. " " .. role.Name,
		LabelColor = role.Color:Lerp(Color3.new(1, 1, 1), 0.55),
	})
	-- โหลดชุดนานหลายวินาทีได้ ระหว่างนั้นเจ้าของอาจออกเกมหรือปล่อยแปลงไปแล้ว
	local frame = ShopGrid.GetFrame(plot)
	if not npc or not frame or not player.Parent or PlotService:GetPlot(player) ~= plot then
		if npc then
			npc:Destroy()
		end
		return
	end
	npc.Name = "Staff_" .. role.Id
	npc:SetAttribute("StaffRole", role.Id)
	npc:SetAttribute("OwnerUserId", player.UserId)
	if npc:GetAttribute("Block") then
		dress(npc, role) -- โหลดยูนิฟอร์มจริงไม่ได้ ใส่ผ้ากันเปื้อนแบบชิ้นส่วนแทน
	end
	local humanoid = npc:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.WalkSpeed = WALK_SPEED
	end
	-- เดินเข้าร้านมาจากทางเท้า
	local at = frame:PointToWorldSpace(Vector3.new(4 + #role.Id, 0, -86))
	NpcKit.Spawn(npc, at, frame.Position)
	local worker: Worker = { Player = player, Plot = plot, Role = role, Npc = npc, Home = nil, NoticedAt = os.clock() - NOTICE_EVERY + 20, BlockedShelves = {}, Status = "กำลังเดินมาที่ร้าน", Stuck = false }
	crews[player] = crews[player] or {}
	crews[player][role.Id] = worker
	task.spawn(run, worker)
end

local hiring: { [string]: boolean } = {} -- กำลังโหลดตัวอยู่ (กันเรียกซ้ำเป็นสองคน)

-- ให้คนในร้านตรงกับที่จ้างไว้ (เรียกหลังจ้าง และตอนร้านโหลดเสร็จ)
function StaffService:Refresh(player: Player)
	local data = DataService:GetData(player)
	local plot = PlotService:GetPlot(player)
	if not data or not plot or not plot:GetAttribute("Restored") then
		return
	end
	for roleId, entry in data.Staff do
		local role = StaffConfig.Get(roleId)
		local worker = crews[player] and crews[player][roleId]
		local key = player.UserId .. roleId
		if role and jobs[roleId] and not entry.Off and not (worker and alive(worker)) and not hiring[key] then
			hiring[key] = true
			task.spawn(function()
				local ok, err = pcall(spawnWorker, player, plot, role)
				hiring[key] = nil
				if not ok then
					warn("[StaffService] เรียกพนักงานไม่ได้: " .. tostring(err))
				end
			end)
		end
	end
end

-- ตอนนี้แต่ละคนทำอะไรอยู่: [roleId] = { Text, Stuck } (ไรเดอร์ถามที่ DeliveryService)
function StaffService:GetStatus(player: Player): { [string]: { Text: string, Stuck: boolean } }
	local result = {}
	for roleId, worker in crews[player] or {} do
		result[roleId] = { Text = worker.Status, Stuck = worker.Stuck }
	end
	return result
end

-- ให้ยืนประจำตรงที่เจ้าของยืนอยู่ (clear = กลับไปหาที่เอง) คืน (สำเร็จ?, ข้อความ)
function StaffService:SetSpot(player: Player, roleId: any, clear: boolean): (boolean, string)
	local data = DataService:GetData(player)
	local plot = PlotService:GetPlot(player)
	local role = StaffConfig.Get(roleId)
	local entry = data and role and data.Staff[role.Id]
	if not data or not plot or not role or not role.Spot or not entry then
		return false, "คนนี้เลือกที่ยืนให้ไม่ได้"
	end
	local worker = crews[player] and crews[player][role.Id]
	if clear then
		entry.Spot = nil
		if worker then
			worker.Home = nil
		end
		return true, role.Name .. "จะหาที่ยืนเอง"
	end
	local frame, floorY = ShopGrid.GetFrame(plot), PlacementRules.FloorY(plot)
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not frame or not floorY or not root then
		return false, "ลองใหม่อีกที"
	end
	local at = frame:PointToObjectSpace(root.Position)
	local cx, cz = ShopGrid.CellAt(at.X, at.Z)
	if not cx or not cz or not data.Land[ShopGrid.CellKey(cx, cz)] then
		return false, "ไปยืนในร้านตรงจุดที่อยากให้เขาประจำก่อน"
	elseif not isFree(plot, Vector3.new(root.Position.X, floorY, root.Position.Z), Vector3.new(1.6, 4, 1.6)) then
		return false, "ตรงนี้ชิดของเกินไป ขยับออกมานิดหนึ่ง"
	end
	entry.Spot = { X = math.round(at.X * 10) / 10, Z = math.round(at.Z * 10) / 10 }
	if worker then
		worker.Home = nil
	end
	return true, role.Name .. "จะประจำตรงนี้"
end

local function dismiss(player: Player)
	local crew = crews[player]
	crews[player] = nil
	busyShirts[player] = nil
	for _, worker in crew or {} do
		worker.Npc:Destroy()
	end
end

function StaffService:Start()
	PlotService.PlotReleased:Connect(dismiss)
	Players.PlayerRemoving:Connect(dismiss)
	-- เช็กเป็นระยะ: ร้านเพิ่งโหลดเสร็จ หรือตัวพนักงานหลุดหาย (ตกแมพ) ก็เรียกกลับมา
	task.spawn(function()
		while true do
			task.wait(2)
			for _, player in Players:GetPlayers() do
				StaffService:Refresh(player)
			end
		end
	end)
end

return StaffService
