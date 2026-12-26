-- WashService: เครื่องซักผ้า (ตัดสินบน server ทั้งหมด)
--
-- เครื่องมี 2 แบบ หน้าตา/แอนิเมชันเดียวกัน (client ทำแอนิเมชันใน WashController)
--   own  : เครื่องที่ซื้อวางในร้าน (Furniture Role = "Washer") ซักฟรี ซักเสร็จต้องมากด E เก็บผ้า
--   city : เครื่องหยอดเหรียญที่ร้านซักผ้าในเมือง (Model ที่มี Attribute CityWasher = true)
--          จ่ายต่อรอบ ใช้ได้ทีละ 1 เครื่องต่อคน ซักเสร็จผ้ากลับเข้าคลังเอง (ออกเกมไปก็ไม่หาย)
--
-- ข้อมูล: Data.Washing[key] = { Shirts = {shirt...}, EndsAt = os.time(), Duration, Kind }
--   key = furnitureId (own) หรือ "city"
--   เสื้อที่อยู่ในเครื่องถูกย้ายออกจาก Data.Shirts ชั่วคราว (ขาย/วาง/เทรดไม่ได้ระหว่างซัก) แล้วคืนตอนซักเสร็จ
--
-- สถานะเครื่อง (Attribute บนโมเดล ให้ client ทำแอนิเมชัน):
--   WasherRef "own:<id>" / "city:<name>", WashState "Idle" | "Running" | "Done",
--   WashStart / WashEnd (workspace:GetServerTimeNow()), WashOwner (UserId)
--
-- Remotes:
--   OpenWashMenu (server → client)  : (ref, { Title, Capacity, Duration, Price })
--   WashAction   (RemoteFunction)    : ("Start", ref, {shirtId...}) | ("Collect", ref)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local Furniture = require(ReplicatedStorage.Shared.Config.Furniture)
local DataService = require(script.Parent.DataService)
local PlotService = require(script.Parent.PlotService)
local ShirtCare = require(script.Parent.Parent.Modules.ShirtCare)
local Notify = require(script.Parent.Parent.Modules.Notify)
local GameEvents = require(script.Parent.Parent.Modules.GameEvents)
local InventoryService = require(script.Parent.InventoryService)

local CONFIG = GameConfig.Laundry
local TAG = "Washer"

local WashService = {}

local openMenuRemote: RemoteEvent
local cityMachines: { [string]: Model } = {}
local cityUser: { [Model]: Player } = {}
local cityMachineOf: { [Player]: Model } = {}
local notifiedDone: { [Player]: { [string]: boolean } } = {}
local lastAction: { [Player]: number } = {}

---------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------

local function formatMoney(amount: number): string
	local text = tostring(math.floor(amount))
	local formatted = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return "฿" .. (formatted:gsub("^,", ""))
end

local function ensureRemote(name: string, className: string): Instance
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local remote = remotes:FindFirstChild(name)
	if not remote then
		remote = Instance.new(className)
		remote.Name = name
		remote.Parent = remotes
	end
	return remote
end

local function parseRef(ref: any): (string?, string?)
	if type(ref) ~= "string" or #ref > 80 then
		return nil
	end
	local kind, id = ref:match("^(%a+):(.+)$")
	if kind == "own" or kind == "city" then
		return kind, id
	end
	return nil
end

local function jobKey(kind: string, id: string): string
	return if kind == "city" then "city" else id
end

-- สเปกเครื่อง: (ชื่อ, ซักได้กี่ตัว, กี่วินาที, ค่าซัก)
local function machineSpec(kind: string, model: Model): (string, number, number, number)
	if kind == "city" then
		return "เครื่องซักผ้าหยอดเหรียญ", CONFIG.CityCapacity, CONFIG.CityDuration, CONFIG.CityPrice
	end
	local def = Furniture.Get(model:GetAttribute("FurnitureType") or "")
	return if def then def.DisplayName else "เครื่องซักผ้า", def and def.Capacity or 1, def and def.Duration or 60, 0
end

local function getMachine(player: Player, kind: string, id: string): Model?
	if kind == "city" then
		return cityMachines[id]
	end
	local plot = PlotService:GetPlot(player)
	local folder = plot and plot:FindFirstChild("Furniture")
	local model = folder and folder:FindFirstChild(id)
	if model and model:IsA("Model") and model:GetAttribute("WasherRef") == "own:" .. id then
		return model
	end
	return nil
end

local function isNear(player: Player, model: Model): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	return root ~= nil and (root.Position - model:GetPivot().Position).Magnitude <= CONFIG.InteractDistance
end

local function updatePrompt(model: Model)
	local prompt = model:FindFirstChild("WashPrompt", true) :: ProximityPrompt?
	if not prompt then
		return
	end
	local state = model:GetAttribute("WashState")
	prompt.ActionText = if state == "Done" then "เก็บผ้า" elseif state == "Running" then "ดูเวลา" else "ซักผ้า"
end

local function setState(model: Model, state: string, job, owner: Player?)
	model:SetAttribute("WashState", state)
	if job then
		local endServer = workspace:GetServerTimeNow() + (job.EndsAt - os.time())
		model:SetAttribute("WashEnd", endServer)
		model:SetAttribute("WashStart", endServer - job.Duration)
		model:SetAttribute("WashCount", #job.Shirts)
	else
		model:SetAttribute("WashEnd", nil)
		model:SetAttribute("WashStart", nil)
		model:SetAttribute("WashCount", nil)
	end
	model:SetAttribute("WashOwner", if owner then owner.UserId else nil)
	updatePrompt(model)
end

-- ซักเสร็จ: แก้ตำหนิ แล้วคืนเสื้อเข้าคลัง คืนข้อความสรุป
local function finishJob(player: Player, data, key: string): string
	local job = data.Washing[key]
	data.Washing[key] = nil
	local before, after = 0, 0
	for _, shirt in job.Shirts do
		local oldCondition, newCondition = ShirtCare.Wash(shirt)
		before += oldCondition
		after += newCondition
		data.Shirts[shirt.Id] = shirt
		if job.ByStaff then
			shirt.CleanedBy = true -- ขายได้แล้วแบ่งให้คนซักซ่อม
		end
		InventoryService:RecordAlbum(player, shirt)
	end
	local count = #job.Shirts
	GameEvents.Fire(player, "Washed", { Amount = count, ByStaff = job.ByStaff })
	local gain = if count > 0 then math.round((after - before) / count) else 0
	return ("ซักเสร็จ %d ตัว คราบหายแล้ว! สภาพดีขึ้นเฉลี่ย +%d%%"):format(count, gain)
end

---------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------

local function start(player: Player, data, kind: string, id: string, shirtIds: any, byStaff: boolean?): (boolean, string)
	local model = getMachine(player, kind, id)
	if not model then
		return false, "ไม่พบเครื่องนี้"
	end
	if not byStaff and not isNear(player, model) then
		return false, "เดินเข้าไปใกล้เครื่องก่อน"
	end
	local key = jobKey(kind, id)
	if data.Washing[key] then
		return false, if kind == "city" then "คุณมีผ้าซักอยู่ที่ร้านซักผ้าแล้ว รอให้เสร็จก่อน" else "เครื่องนี้ยังมีผ้าอยู่"
	end
	if kind == "city" and cityUser[model] and cityUser[model] ~= player then
		return false, "เครื่องนี้มีคนใช้อยู่ ลองเครื่องอื่น"
	end
	local _, capacity, duration, price = machineSpec(kind, model)

	if type(shirtIds) ~= "table" or #shirtIds < 1 or #shirtIds > capacity then
		return false, ("เลือกเสื้อ 1-%d ตัว"):format(capacity)
	end
	local displayed = {}
	for _, entry in data.Displayed do
		displayed[entry.ShirtId] = true
	end
	local seen = {}
	for _, shirtId in shirtIds do
		local shirt = type(shirtId) == "string" and data.Shirts[shirtId]
		if not shirt or seen[shirtId] then
			return false, "มีเสื้อที่ไม่อยู่ในคลังแล้ว ลองเปิดเมนูใหม่"
		end
		if displayed[shirtId] then
			return false, "เสื้อที่แขวนขายอยู่ ต้องเก็บกลับคลังก่อนถึงจะซักได้"
		end
		if not ShirtCare.HasDefect(shirt, "stain") then
			return false, "ซักได้เฉพาะเสื้อที่มีคราบ"
		end
		seen[shirtId] = true
	end

	-- ตรวจครบแล้วค่อยหักเงิน (ไม่มี yield ระหว่างนี้)
	if price > 0 and not DataService:TrySpend(player, price, "CityLaundry") then
		return false, "เงินไม่พอ! ค่าซัก " .. formatMoney(price)
	end
	local job = { Shirts = {}, EndsAt = os.time() + duration, Duration = duration, Kind = kind, ByStaff = byStaff }
	for _, shirtId in shirtIds do
		table.insert(job.Shirts, data.Shirts[shirtId])
		data.Shirts[shirtId] = nil
	end
	data.Washing[key] = job
	if notifiedDone[player] then
		notifiedDone[player][key] = nil
	end
	if kind == "city" then
		cityUser[model] = player
		cityMachineOf[player] = model
	end
	setState(model, "Running", job, player)
	return true, ("เริ่มซัก %d ตัว รอ %d วินาที"):format(#job.Shirts, duration)
end

local function collect(player: Player, data, kind: string, id: string, byStaff: boolean?): (boolean, string)
	if kind ~= "own" then
		return false, "ผ้าที่ร้านซักผ้าจะกลับเข้าคลังเองตอนซักเสร็จ"
	end
	local model = getMachine(player, kind, id)
	local job = data.Washing[id]
	if not model or not job then
		return false, "เครื่องนี้ไม่มีผ้า"
	end
	if not byStaff and not isNear(player, model) then
		return false, "เดินเข้าไปใกล้เครื่องก่อน"
	end
	if os.time() < job.EndsAt then
		return false, ("ยังซักไม่เสร็จ อีก %d วินาที"):format(job.EndsAt - os.time())
	end
	local message = finishJob(player, data, id)
	setState(model, "Idle", nil, nil)
	return true, message
end

local function handleAction(player: Player, action: any, ref: any, payload: any): (boolean, string)
	local now = os.clock()
	if now - (lastAction[player] or 0) < 0.3 then
		return false, "กดเร็วเกินไป"
	end
	lastAction[player] = now
	local data = DataService:GetData(player)
	local kind, id = parseRef(ref)
	if not data or not kind or not id then
		return false, "คำสั่งไม่ถูกต้อง"
	end
	if action == "Start" then
		return start(player, data, kind, id, payload)
	elseif action == "Collect" then
		return collect(player, data, kind, id)
	end
	return false, "คำสั่งไม่ถูกต้อง"
end

-- กด E ที่เครื่อง
local function onPrompt(model: Model, player: Player)
	local kind, id = parseRef(model:GetAttribute("WasherRef"))
	local data = DataService:GetData(player)
	if not kind or not id or not data then
		return
	end
	if kind == "own" then
		if model:GetAttribute("OwnerUserId") ~= player.UserId then
			Notify(player, "เครื่องนี้เป็นของร้านอื่น", "error")
			return
		end
		local job = data.Washing[id]
		if job then
			if os.time() >= job.EndsAt then
				local ok, message = collect(player, data, kind, id)
				Notify(player, message, if ok then "success" else "error")
			else
				Notify(player, ("กำลังซักอยู่ อีก %d วินาที"):format(job.EndsAt - os.time()), "info")
			end
			return
		end
	else
		local user = cityUser[model]
		if user == player then
			local job = data.Washing.city
			local left = if job then math.max(job.EndsAt - os.time(), 0) else 0
			Notify(player, ("กำลังซักอยู่ อีก %d วินาที ซักเสร็จผ้ากลับเข้าคลังเอง"):format(left), "info")
			return
		elseif user then
			Notify(player, "เครื่องนี้มีคนใช้อยู่ ลองเครื่องอื่น", "error")
			return
		elseif data.Washing.city then
			Notify(player, "คุณมีผ้าซักอยู่ที่ร้านซักผ้าแล้ว รอให้เสร็จก่อน", "error")
			return
		end
	end
	local title, capacity, duration, price = machineSpec(kind, model)
	openMenuRemote:FireClient(player, kind .. ":" .. id, { Title = title, Capacity = capacity, Duration = duration, Price = price })
end

---------------------------------------------------------------------
-- ลงทะเบียนเครื่อง
---------------------------------------------------------------------

local function setupMachine(model: Model, ref: string, objectText: string)
	model:SetAttribute("WasherRef", ref)
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic -- client อ่านชิ้นส่วนเครื่องตอนแอนิเมชัน
	CollectionService:AddTag(model, TAG)
	local anchor = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
	if anchor and not anchor:FindFirstChild("WashPrompt") then
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "WashPrompt"
		prompt.ObjectText = objectText
		prompt.ActionText = "ซักผ้า"
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 8
		prompt.RequiresLineOfSight = false
		prompt.Parent = anchor
		prompt.Triggered:Connect(function(player)
			onPrompt(model, player)
		end)
	end
end

-- ของตกแต่งที่วางในร้าน: ถ้าเป็นเครื่องซักผ้าก็ใส่ปุ่ม + สถานะจากข้อมูลเจ้าของ
local function onFurnitureAdded(model: Instance)
	if not model:IsA("Model") then
		return
	end
	local def = Furniture.Get(model:GetAttribute("FurnitureType") or "")
	local id = model:GetAttribute("FurnitureId")
	if not def or def.Role ~= "Washer" or type(id) ~= "string" then
		return
	end
	setupMachine(model, "own:" .. id, def.DisplayName)
	local owner = Players:GetPlayerByUserId(model:GetAttribute("OwnerUserId") or 0)
	local data = owner and DataService:GetData(owner)
	local job = data and data.Washing[id]
	if job then
		setState(model, if os.time() >= job.EndsAt then "Done" else "Running", job, owner)
	else
		setState(model, "Idle", nil, nil)
	end
end

local function watchPlot(plot: Model)
	local function hook(folder: Instance)
		folder.ChildAdded:Connect(onFurnitureAdded)
		for _, child in folder:GetChildren() do
			onFurnitureAdded(child)
		end
	end
	local existing = plot:FindFirstChild("Furniture")
	if existing then
		hook(existing)
	end
	plot.ChildAdded:Connect(function(child)
		if child.Name == "Furniture" then
			hook(child)
		end
	end)
end

---------------------------------------------------------------------
-- Loop: แจ้งซักเสร็จ / คืนผ้าร้านซักผ้าในเมือง
---------------------------------------------------------------------

local function releaseCityMachine(player: Player)
	local model = cityMachineOf[player]
	cityMachineOf[player] = nil
	if model and cityUser[model] == player then
		cityUser[model] = nil
		setState(model, "Idle", nil, nil)
	end
end

local function update()
	local now = os.time()
	for _, player in Players:GetPlayers() do
		local data = DataService:GetData(player)
		if data then
			notifiedDone[player] = notifiedDone[player] or {}
			for key, job in data.Washing do
				if now >= job.EndsAt then
					if key == "city" then
						local message = finishJob(player, data, key)
						releaseCityMachine(player)
						Notify(player, "ร้านซักผ้า: " .. message, "success")
					elseif not notifiedDone[player][key] then
						notifiedDone[player][key] = true
						local model = getMachine(player, "own", key)
						if model then
							setState(model, "Done", job, player)
						end
						if not job.ByStaff then
							Notify(player, "เครื่องซักผ้าซักเสร็จแล้ว ไปกด E เก็บผ้าได้เลย", "success")
						end
					end
				end
			end
		end
	end
end

---------------------------------------------------------------------
-- Public
---------------------------------------------------------------------

-- เครื่องในร้านของผู้เล่น: { Id, Model, Capacity, Free, Ready } ให้คนซักซ่อมเลือกเครื่อง
function WashService:GetOwnMachines(player: Player): { any }
	local data = DataService:GetData(player)
	local list = {}
	for id, entry in if data then data.Furniture else {} do
		local def = Furniture.Get(entry.Type)
		local model = def and def.Role == "Washer" and getMachine(player, "own", id)
		if def and model then
			local job = data.Washing[id]
			table.insert(list, {
				Id = id,
				Model = model,
				Capacity = def.Capacity or 1,
				Free = job == nil,
				Ready = job ~= nil and os.time() >= job.EndsAt,
			})
		end
	end
	return list
end

function WashService:StaffStart(player: Player, id: string, shirtIds: { string }): boolean
	local data = DataService:GetData(player)
	return data ~= nil and (start(player, data, "own", id, shirtIds, true)) == true
end

function WashService:StaffCollect(player: Player, id: string): boolean
	local data = DataService:GetData(player)
	return data ~= nil and (collect(player, data, "own", id, true)) == true
end

-- เสื้อที่อยู่ในเครื่องซักผ้าทั้งหมด (นับรวมความจุคลัง)
function WashService:CountWashing(data): number
	local count = 0
	for _, job in data.Washing or {} do
		count += #job.Shirts
	end
	return count
end

---------------------------------------------------------------------
-- Init / Start
---------------------------------------------------------------------

function WashService:Init()
	openMenuRemote = ensureRemote("OpenWashMenu", "RemoteEvent") :: RemoteEvent
	ensureRemote("WashAction", "RemoteFunction")
end

function WashService:Start()
	local actionRemote = ReplicatedStorage.Remotes.WashAction :: RemoteFunction
	actionRemote.OnServerInvoke = handleAction

	-- เครื่องหยอดเหรียญในเมือง
	for _, model in workspace:GetDescendants() do
		if model:IsA("Model") and model:GetAttribute("CityWasher") == true then
			if cityMachines[model.Name] then
				warn("[WashService] ชื่อเครื่องซ้ำ: " .. model:GetFullName() .. " (ตั้งชื่อ CityWasher1, 2, ... ไม่ให้ซ้ำ)")
			else
				cityMachines[model.Name] = model
				setupMachine(model, "city:" .. model.Name, "เครื่องซักผ้าหยอดเหรียญ · " .. formatMoney(CONFIG.CityPrice))
				setState(model, "Idle", nil, nil)
			end
		end
	end

	for _, plot in PlotService:GetAllPlots() do
		watchPlot(plot)
	end

	Players.PlayerRemoving:Connect(function(player)
		releaseCityMachine(player)
		notifiedDone[player] = nil
		lastAction[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(1)
			update()
		end
	end)
end

return WashService
