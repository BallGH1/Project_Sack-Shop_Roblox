-- StaffService: พนักงานที่เดินทำงานในร้านจริง ๆ (แคชเชียร์ คนจัดของ คนซักซ่อม) ทำงานต่อแม้เจ้าของไม่อยู่
--   ค่าจ้าง เลเวล ส่วนแบ่ง อยู่ใน Config/StaffConfig · จ้างผ่าน ManageService · ไรเดอร์ขับไปส่งอยู่ใน DeliveryService
--
--   แคชเชียร์   ยืนหลังเคาน์เตอร์ มีคนรอ → คิดเงินให้ (รับราคาที่ลูกค้าขอต่อเลย)
--   คนจัดของ   หยิบเสื้อจากคลังไปแขวนช่องว่าง ตั้งราคาตามที่เจ้าของเลือก
--   คนซักซ่อม  ใส่ผ้าเข้าเครื่อง เก็บผ้าที่ซักเสร็จ และเย็บรอยขาดที่มุมทำงานตัวเอง
-- ทุกคนไม่แตะเสื้อป้ายทองและเสื้อตั้งแต่ระดับ StaffSettings.Keep ขึ้นไป
-- มุมทำงาน: มีห้องหลังร้านจะไปยืนในนั้น ไม่มีก็หามุมว่างใกล้งานของตัวเอง

local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CustomerConfig = require(ReplicatedStorage.Shared.Config.CustomerConfig)
local Furniture = require(ReplicatedStorage.Shared.Config.Furniture)
local Rarities = require(ReplicatedStorage.Shared.Config.Rarities)
local ShirtRules = require(ReplicatedStorage.Shared.Config.ShirtRules)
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
	NoticedAt: number,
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

-- พนักงานแตะเสื้อตัวนี้ได้ไหม
function StaffService:MayTouch(player: Player, shirt): boolean
	local data = DataService:GetData(player)
	if not data or shirt.Gold or shirt.Locked then
		return false
	end
	local rarity, keep = Rarities.ByName[shirt.Rarity], Rarities.ByName[data.StaffSettings.Keep]
	if rarity and keep and rarity.Order >= keep.Order then
		return false
	end
	local busy = busyShirts[player]
	return not (busy and busy[shirt.Id]) and not ShopService:IsDisplayed(player, shirt.Id) and not SewService:IsSewing(player, shirt.Id)
end

local function needsSew(shirt): string?
	for _, defectId in ShirtRules.SewDefects do
		if ShirtCare.HasDefect(shirt, defectId) then
			return defectId
		end
	end
	return nil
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
		for _, offset in { Vector3.zero, Vector3.new(3, 0, 3), Vector3.new(-3, 0, 3), Vector3.new(3, 0, -3), Vector3.new(-3, 0, -3) } do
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
			local path = PathfindingService:CreatePath({ AgentRadius = 1.4, AgentHeight = 5, AgentCanJump = false })
			local ok = pcall(function()
				path:ComputeAsync(root.Position, spot.Position)
			end)
			if ok and path.Status == Enum.PathStatus.Success then
				return spot.Position
			elseif checked >= 5 then
				break
			end
		end
	end
	return nil
end

-- กลับมุมตัวเอง (มุมเดิมโดนของวางทับก็หาใหม่)
local function goHome(worker: Worker)
	if not worker.Home or not isFree(worker.Plot, worker.Home, Vector3.new(2, 4, 2)) then
		worker.Home = findHome(worker)
	end
	if worker.Home and alive(worker) then
		walk(worker, worker.Home)
	end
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

function jobs.Cashier(worker: Worker): number
	local folder = worker.Plot:FindFirstChild("Furniture")
	local spot, register = nil, nil
	for _, model in if folder then folder:GetChildren() else {} do
		if model:FindFirstChild("CashierSpot") then
			spot, register = model:FindFirstChild("CashierSpot"), model:FindFirstChild("Register")
			break
		end
	end
	if not spot then
		return 2
	end
	walk(worker, (spot :: BasePart).Position)
	if register then
		NpcKit.Face(worker.Npc, (register :: BasePart).Position)
	end
	if not NPCService:NeedsCashier(worker.Player) then
		return 0.4
	end
	task.wait(statsOf(worker).Time)
	if alive(worker) and not resting(worker) and NPCService:NeedsCashier(worker.Player) then
		if NPCService:CheckoutNext(worker.Player, true) then
			LedgerService:Add(worker.Player, "Cashier")
			NpcKit.Say(worker.Npc, "ขอบคุณค่ะ", 1.6)
		end
	end
	return 0.2
end

-- คนซักซ่อมกำลังจะจัดการตัวนี้อยู่ไหม (อย่าเพิ่งเอาไปแขวน)
local function waitingForCleaner(player: Player, shirt): boolean
	local data = DataService:GetData(player)
	local cleaner = data and data.Staff.Cleaner
	if not cleaner or cleaner.Off then
		return false
	end
	if needsSew(shirt) then
		return true
	end
	return ShirtCare.HasDefect(shirt, "stain") and #WashService:GetOwnMachines(player) > 0
end

function jobs.Stocker(worker: Worker): number
	local player = worker.Player
	local data = DataService:GetData(player)
	local stats = statsOf(worker)
	local empty = ShopService:GetEmptySlots(player)
	if not data or #empty == 0 then
		goHome(worker)
		return stats.Rest
	end
	local ready = {}
	for _, shirt in data.Shirts do
		if StaffService:MayTouch(player, shirt) and not waitingForCleaner(player, shirt) then
			table.insert(ready, shirt)
		end
	end
	if #ready == 0 then
		goHome(worker)
		if alive(worker) then
			notice(worker, "ในคลังไม่มีเสื้อที่แขวนได้แล้ว")
		end
		return stats.Rest
	end
	table.sort(ready, function(a, b)
		return ShirtRules.Estimate(a) > ShirtRules.Estimate(b)
	end)

	local ratio = CustomerConfig.PriceButtons[2].Ratio
	for _, button in CustomerConfig.PriceButtons do
		if button.Id == data.StaffSettings.Band then
			ratio = button.Ratio
		end
	end
	local count = math.min(stats.Carry, #empty, #ready)
	local carrying = {}
	for i = 1, count do
		carrying[i] = ready[i]
		setBusy(player, ready[i].Id, true)
	end
	-- ไปหยิบเสื้อที่มุมเก็บของก่อน แล้วค่อยเดินออกมาแขวน
	goHome(worker)
	for i, shirt in carrying do
		if not alive(worker) then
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
	return stats.Rest
end

function jobs.Cleaner(worker: Worker): number
	local player = worker.Player
	local data = DataService:GetData(player)
	if not data then
		return 2
	end
	-- 1) เครื่องซัก: เก็บผ้าที่เสร็จ แล้วใส่ชุดใหม่
	for _, machine in WashService:GetOwnMachines(player) do
		local job = data.Washing[machine.Id]
		local stained = {}
		if machine.Free then
			for _, shirt in data.Shirts do
				if #stained < machine.Capacity and ShirtCare.HasDefect(shirt, "stain") and StaffService:MayTouch(player, shirt) then
					table.insert(stained, shirt.Id)
				end
			end
		end
		if machine.Ready or #stained > 0 then
			for _, id in stained do
				setBusy(player, id, true)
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
				end
			elseif WashService:StaffStart(player, machine.Id, stained) then
				NpcKit.Say(worker.Npc, ("ซัก %d ตัว"):format(#stained), 2)
			end
			return 1
		end
	end
	-- 2) เย็บรอยขาดทีละตัว
	for _, shirt in data.Shirts do
		local defect = needsSew(shirt)
		if defect and StaffService:MayTouch(player, shirt) then
			setBusy(player, shirt.Id, true)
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

local function run(worker: Worker)
	while alive(worker) do
		local rest = 1.5
		if resting(worker) then
			goHome(worker)
		else
			local ok, result = pcall(jobs[worker.Role.Id], worker)
			if ok then
				rest = result
			else
				warn(("[StaffService] %s สะดุด: %s"):format(worker.Role.Id, tostring(result)))
				busyShirts[worker.Player] = nil
				rest = 3
			end
		end
		task.wait(math.max(rest, 0.2))
	end
end

local function spawnWorker(player: Player, plot: Model, role: StaffConfig.StaffRole)
	local npc = NpcKit.Create({
		Shirt = role.Color,
		Pants = role.Pants,
		Label = role.Icon .. " " .. role.Name,
		LabelColor = role.Color:Lerp(Color3.new(1, 1, 1), 0.55),
	})
	local frame = ShopGrid.GetFrame(plot)
	if not npc or not frame then
		return
	end
	npc.Name = "Staff_" .. role.Id
	npc:SetAttribute("StaffRole", role.Id)
	npc:SetAttribute("OwnerUserId", player.UserId)
	dress(npc, role)
	local humanoid = npc:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.WalkSpeed = WALK_SPEED
	end
	-- เดินเข้าร้านมาจากทางเท้า
	local at = frame:PointToWorldSpace(Vector3.new(4 + #role.Id, 0, -86))
	NpcKit.Spawn(npc, at, frame.Position)
	local worker: Worker = { Player = player, Plot = plot, Role = role, Npc = npc, Home = nil, NoticedAt = os.clock() - NOTICE_EVERY + 20 }
	crews[player] = crews[player] or {}
	crews[player][role.Id] = worker
	task.spawn(run, worker)
end

-- ให้คนในร้านตรงกับที่จ้างไว้ (เรียกหลังจ้าง และตอนร้านโหลดเสร็จ)
function StaffService:Refresh(player: Player)
	local data = DataService:GetData(player)
	local plot = PlotService:GetPlot(player)
	if not data or not plot or not plot:GetAttribute("Restored") then
		return
	end
	for roleId in data.Staff do
		local role = StaffConfig.Get(roleId)
		local worker = crews[player] and crews[player][roleId]
		if role and jobs[roleId] and not (worker and alive(worker)) then
			spawnWorker(player, plot, role)
		end
	end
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
