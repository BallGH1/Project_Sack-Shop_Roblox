-- DecorService: ซื้อ / วาง / ย้าย / ขายคืนของตกแต่งร้าน (ตัดสินบน server ทั้งหมด)
--
-- Remotes.DecorAction (RemoteFunction):
--   ("Place", typeId, payload)  ซื้อ + วางของชิ้นใหม่
--   ("Move", furnitureId, payload)
--   ("Remove", furnitureId)     ขายคืน ได้เงินกลับ RefundRate และเสื้อที่โชว์อยู่กลับเข้าคลัง
-- payload = ตำแหน่งบนพื้นผิว (ดู PlacementRules) ไม่ใช่ CFrame → server คำนวณตำแหน่งจริงเอง
--
-- Data.Furniture[furnitureId] = { Type, X, Z, Rot } (พื้น) หรือ { Type, Wall, Side, U, V } (ผนัง)
-- เก็บตำแหน่งเทียบกับแปลง (ShopGrid) ไม่ใช่พิกัดในแมพ → เข้าเซิร์ฟใหม่ได้ล็อตไหนก็วางกลับได้เหมือนเดิม
-- พื้น/ผนังของร้านเป็นของ BuildService (ต้องสร้างก่อนวางของ เพราะของติดผนังอ้างถึงผนัง)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local Furniture = require(ReplicatedStorage.Shared.Config.Furniture)
local FurnitureBuilder = require(ReplicatedStorage.Shared.Building.FurnitureBuilder)
local PlacementRules = require(ReplicatedStorage.Shared.Building.PlacementRules)
local ShopGrid = require(ReplicatedStorage.Shared.Building.ShopGrid)
local PathCheck = require(ReplicatedStorage.Shared.Building.PathCheck)
local OwnerProps = require(script.Parent.Parent.Modules.OwnerProps)
local GameEvents = require(script.Parent.Parent.Modules.GameEvents)
local DataService = require(script.Parent.DataService)
local PlotService = require(script.Parent.PlotService)
local ShopService = require(script.Parent.ShopService)
local NPCService = require(script.Parent.NPCService)
local BuildService = require(script.Parent.BuildService)
local SackService = require(script.Parent.SackService)
local InventoryService = require(script.Parent.InventoryService)

local CONFIG = GameConfig.Decor

local DecorService = {}

local lastAction: { [Player]: number } = {}

---------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------

local function formatMoney(amount: number): string
	local text = tostring(math.floor(amount))
	local formatted = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return "฿" .. (formatted:gsub("^,", ""))
end

local function getFolder(plot: Model): Folder
	local folder = plot:FindFirstChild("Furniture")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "Furniture"
		folder.Parent = plot
	end
	return folder :: Folder
end

local function countFurniture(data): number
	local count = 0
	for _ in data.Furniture do
		count += 1
	end
	return count
end

-- ของเริ่มต้นที่ได้ฟรี (entry.Free) ขายคืนไม่ได้เงิน กันปั๊มเงิน
local function refundFor(def, entry): number
	return if entry.Free then 0 else math.floor(def.Price * CONFIG.RefundRate)
end

local function hasType(data, typeId: string): boolean
	for _, entry in data.Furniture do
		if entry.Type == typeId then
			return true
		end
	end
	return false
end

local function countType(data, typeId: string): number
	local count = 0
	for _, entry in data.Furniture do
		if entry.Type == typeId then
			count += 1
		end
	end
	return count
end

-- เคาน์เตอร์ที่วางอยู่ตอนนี้ (id, entry, def) ร้านมีได้อันเดียวไม่ว่ารุ่นไหน
local function findCounter(data): (string?, any, any)
	for id, entry in data.Furniture do
		local def = Furniture.Get(entry.Type)
		if def and def.Role == "Counter" then
			return id, entry, def
		end
	end
	return nil, nil, nil
end

-- กระสอบที่ทั้งร้านเก็บได้ (กรอบเทป + ชั้นทุกอัน)
local function sackCapacity(data): number
	local total = 0
	for _, entry in data.Furniture do
		local def = Furniture.Get(entry.Type)
		total += def and def.SackCapacity or 0
	end
	return total
end

-- มีที่แขวนขายชิ้นอื่นเหลือในร้านไหม (กันเก็บที่แขวนชิ้นสุดท้ายแล้วไม่มีเงินซื้อใหม่)
local function hasOtherRack(data, exceptId: string): boolean
	for id, entry in data.Furniture do
		local def = id ~= exceptId and Furniture.Get(entry.Type)
		if def and def.Slots > 0 then
			return true
		end
	end
	return false
end

-- เคาน์เตอร์ที่มีลูกค้ายืนต่อคิวอยู่ ห้ามย้าย/เก็บ (ลูกค้าจะยืนค้างที่เดิม)
local function counterBusy(player: Player, def): boolean
	return def.Role == "Counter" and NPCService:HasQueue(player)
end

-- วางชิ้นนี้ที่ cframe แล้วลูกค้ายังเดินจากนอกร้านถึงเคาน์เตอร์ไหม (old = โมเดลเดิมตอนย้าย)
local function keepsPath(plot: Model, def, cframe: CFrame, old: Model?): boolean
	local preview = FurnitureBuilder.Build(def)
	preview:PivotTo(cframe)
	local ok = PathCheck.Allows(plot, {
		Add = { preview },
		Ignore = if old then { old } else nil,
		Counter = if def.Role == "Counter" then preview else nil,
	})
	preview:Destroy()
	return ok
end

local function spawnFurniture(player: Player, plot: Model, id: string, entry): Model?
	local def = Furniture.Get(entry.Type)
	if not def then
		return nil
	end
	local cframe = PlacementRules.ResolveEntry(plot, def, entry)
	if not cframe then
		return nil
	end
	local model = FurnitureBuilder.Build(def)
	model:SetAttribute("WallKey", entry.Wall) -- ของติดผนัง: ผนังช่วงไหน (ห้ามทุบผนังที่มีของติด)
	model:SetAttribute("Fixed", def.Fixed == true)
	model.Name = id
	model:SetAttribute("FurnitureId", id)
	model:SetAttribute("OwnerUserId", player.UserId)
	model:SetAttribute("Refund", refundFor(def, entry)) -- ให้ปุ่ม "ขายคืน" ฝั่ง client แสดงเงินถูก
	model:PivotTo(cframe)
	model.Parent = getFolder(plot)
	ShopService:SetupFurnitureSlots(player, plot, id, model, def)
	OwnerProps.Apply(player, model)
	return model
end

---------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------

local function place(player: Player, data, plot: Model, typeId: any, payload: any): (boolean, string)
	local def = type(typeId) == "string" and Furniture.Get(typeId)
	if not def or def.Hidden then
		return false, "ไม่รู้จักของชิ้นนี้"
	end
	if def.Unique and hasType(data, def.Id) then
		return false, "ร้านมี" .. def.DisplayName .. "อยู่แล้ว"
	end
	if def.MaxCount and countType(data, def.Id) >= def.MaxCount then
		return false, ("มี%sได้สูงสุด %d อัน"):format(def.DisplayName, def.MaxCount)
	end
	if def.Reward and not data.Rewards[def.Id] then
		return false, "ของรางวัล ต้องเก็บเสื้อในอัลบั้มให้ครบหมวดก่อน"
	end
	-- ซื้อเคาน์เตอร์ใหม่ = เปลี่ยนแทนอันเดิม (คืนเงินอันเดิมให้ตามปกติ)
	local oldId, oldEntry, oldDef, oldModel = nil, nil, nil, nil
	if def.Role == "Counter" then
		oldId, oldEntry, oldDef = findCounter(data)
		oldModel = oldId and getFolder(plot):FindFirstChild(oldId)
		if oldDef and counterBusy(player, oldDef) then
			return false, "มีลูกค้ารอจ่ายเงินอยู่ คิดเงินให้เสร็จก่อนนะ"
		end
	end
	if not oldId and countFurniture(data) >= CONFIG.MaxFurniture then
		return false, ("วางของได้สูงสุด %d ชิ้น"):format(CONFIG.MaxFurniture)
	end
	if def.Role == "SackShelf" and sackCapacity(data) >= GameConfig.Sacks.MaxStored then
		return false, ("เก็บกระสอบได้สูงสุด %d ใบต่อร้าน ชั้นเต็มโควตาแล้ว"):format(GameConfig.Sacks.MaxStored)
	end
	if def.Role == "ShirtCabinet" and InventoryService:GetCapacity(player) >= GameConfig.Shirts.MaxInventoryCapacity then
		return false, ("คลังเสื้อใหญ่สุดแล้ว (%d ตัว)"):format(GameConfig.Shirts.MaxInventoryCapacity)
	end
	local entry = PlacementRules.Sanitize(def, payload)
	if not entry then
		return false, "ตำแหน่งไม่ถูกต้อง"
	end
	local cframe = PlacementRules.ResolveEntry(plot, def, entry)
	if not cframe then
		return false, "ตำแหน่งไม่ถูกต้อง"
	end
	local ok, reason = PlacementRules.Validate(plot, def, entry, cframe, oldModel)
	if not ok then
		return false, reason or "วางตรงนี้ไม่ได้"
	end
	if not keepsPath(plot, def, cframe, oldModel) then
		return false, PathCheck.BlockedMessage
	end
	-- ตรวจครบแล้วค่อยหักเงิน (ไม่มี yield ระหว่างนี้)
	if def.Price > 0 and not DataService:TrySpend(player, def.Price, "BuyFurniture") then
		return false, "เงินไม่พอ! ต้องใช้ " .. formatMoney(def.Price)
	end
	local message = "วาง" .. def.DisplayName .. "แล้ว!"
	if oldId then
		data.Furniture[oldId] = nil
		if oldModel then
			oldModel:Destroy()
		end
		local refund = refundFor(oldDef, oldEntry)
		if refund > 0 then
			DataService:AddMoney(player, refund, "SellFurniture")
			message ..= "  ได้ค่าอันเดิมคืน " .. formatMoney(refund)
		end
	end
	local id = HttpService:GenerateGUID(false)
	data.Furniture[id] = entry
	spawnFurniture(player, plot, id, entry)
	GameEvents.Fire(player, "FurniturePlaced", { Type = def.Id, Price = def.Price })
	return true, message
end

local function move(player: Player, data, plot: Model, id: any, payload: any): (boolean, string)
	local entry = type(id) == "string" and data.Furniture[id]
	local def = entry and Furniture.Get(entry.Type)
	local model = def and getFolder(plot):FindFirstChild(id)
	if not entry or not def or not model then
		return false, "ไม่พบของชิ้นนี้"
	end
	if ShopService:IsFurnitureBusy(player, id, def.Slots) then
		return false, "ลูกค้ากำลังถือเสื้อจากชิ้นนี้ไปจ่ายเงิน รอก่อนนะ"
	end
	if counterBusy(player, def) then
		return false, "มีลูกค้ารอจ่ายเงินอยู่ คิดเงินให้เสร็จก่อนนะ"
	end
	local newEntry = PlacementRules.Sanitize(def, payload)
	if not newEntry then
		return false, "ตำแหน่งไม่ถูกต้อง"
	end
	local cframe = PlacementRules.ResolveEntry(plot, def, newEntry)
	if not cframe then
		return false, "ตำแหน่งไม่ถูกต้อง"
	end
	local ok, reason = PlacementRules.Validate(plot, def, newEntry, cframe, model)
	if not ok then
		return false, reason or "วางตรงนี้ไม่ได้"
	end
	if not keepsPath(plot, def, cframe, model) then
		return false, PathCheck.BlockedMessage
	end
	newEntry.Free = entry.Free
	data.Furniture[id] = newEntry
	model:PivotTo(cframe)
	model:SetAttribute("WallKey", newEntry.Wall)
	ShopService:SetupFurnitureSlots(player, plot, id, model, def) -- วาดเสื้อตามตำแหน่งใหม่
	if def.SackCapacity then
		SackService:RepositionPlaced(player) -- กระสอบที่เก็บอยู่ย้ายตามกรอบ/ชั้น
	end
	return true, "ย้าย" .. def.DisplayName .. "แล้ว"
end

local function remove(player: Player, data, plot: Model, id: any): (boolean, string)
	local entry = type(id) == "string" and data.Furniture[id]
	local def = entry and Furniture.Get(entry.Type)
	if not entry or not def then
		return false, "ไม่พบของชิ้นนี้"
	end
	if def.Fixed then
		return false, def.DisplayName .. "เก็บไม่ได้ ย้ายได้อย่างเดียว"
	end
	if ShopService:IsFurnitureBusy(player, id, def.Slots) then
		return false, "ลูกค้ากำลังถือเสื้อจากชิ้นนี้ไปจ่ายเงิน รอก่อนนะ"
	end
	if counterBusy(player, def) then
		return false, "มีลูกค้ารอจ่ายเงินอยู่ คิดเงินให้เสร็จก่อนนะ"
	end
	if data.Washing and data.Washing[id] then
		return false, "ในเครื่องยังมีผ้าอยู่ เก็บผ้าออกก่อนนะ"
	end
	if def.Role == "Counter" then
		return false, "ร้านต้องมีเคาน์เตอร์ ซื้ออันใหม่มาเปลี่ยนแทนได้เลย"
	end
	if def.Slots > 0 and not hasOtherRack(data, id) then
		return false, "นี่คือที่แขวนขายชิ้นสุดท้าย ซื้อชิ้นใหม่ก่อนแล้วค่อยเก็บนะ"
	end
	if def.ShirtCapacity and InventoryService:GetShirtCount(player) > InventoryService:GetCapacity(player, id) then
		return false, "เสื้อในคลังเยอะเกินกว่าจะเก็บชั้นนี้ ขายเสื้อออกก่อนนะ"
	end
	if def.SackCapacity and not SackService:VacateStorage(player, id) then
		return false, "ยังไม่มีที่ว่างพอให้ย้ายกระสอบบนชั้นนี้ เปิดกระสอบก่อนนะ"
	end
	local returned = ShopService:ClearFurnitureSlots(player, id, def.Slots)
	data.Furniture[id] = nil
	local model = getFolder(plot):FindFirstChild(id)
	if model then
		model:Destroy()
	end
	local refund = refundFor(def, entry)
	if refund > 0 then
		DataService:AddMoney(player, refund, "SellFurniture")
	end
	local message = if refund > 0 then "ขาย" .. def.DisplayName .. "คืน ได้ " .. formatMoney(refund) else "เก็บ" .. def.DisplayName .. "ออกแล้ว"
	if returned > 0 then
		message ..= (" (เสื้อ %d ตัวกลับเข้าคลัง)"):format(returned)
	end
	return true, message
end

local function handleAction(player: Player, action: any, a: any, b: any): (boolean, string)
	local now = os.clock()
	if now - (lastAction[player] or 0) < 0.3 then
		return false, "กดเร็วเกินไป"
	end
	lastAction[player] = now

	local data = DataService:GetData(player)
	local plot = PlotService:GetPlot(player)
	if not data or not plot then
		return false, "ยังโหลดข้อมูลไม่เสร็จ"
	end
	if action == "Place" then
		return place(player, data, plot, a, b)
	elseif action == "Move" then
		return move(player, data, plot, a, b)
	elseif action == "Remove" then
		return remove(player, data, plot, a)
	end
	return false, "คำสั่งไม่ถูกต้อง"
end

---------------------------------------------------------------------
-- Player lifecycle
---------------------------------------------------------------------

-- ชั้นเก็บเสื้อฟรี: ร้านที่เซฟไว้ก่อนมีชั้นนี้ หาที่ว่างในร้านวางให้ (ในร่มก่อน) ไม่มีที่ว่างเลยรอเข้าเกมรอบหน้า
local function giveStockShelf(player: Player, data, plot: Model)
	local def = Furniture.Get("StockShelf")
	if not def or hasType(data, def.Id) then
		return
	end
	local spots = {}
	for key in data.Land do
		local cx, cz = ShopGrid.ParseCell(key)
		if cx and cz then
			local x, z = ShopGrid.CellCenter(cx, cz)
			for dx = -4, 4, 2 do
				for dz = -4, 4 do -- ละเอียดกว่าแนวลึก จะได้ชิดผนังหลัง
					for rot = 0, 3 do
						-- ในร่มก่อน แล้วลึกเข้าไปหลังร้าน
						table.insert(spots, { X = x + dx, Z = z + dz, Rot = rot, Score = (if data.Roofs[key] then 1000 else 0) + z + dz - rot * 0.1 })
					end
				end
			end
		end
	end
	table.sort(spots, function(a, b)
		return a.Score > b.Score
	end)
	local pathChecks = 0
	for index, spot in spots do
		local entry = PlacementRules.Sanitize(def, spot) :: any
		local cframe = entry and PlacementRules.ResolveEntry(plot, def, entry)
		if cframe and PlacementRules.Validate(plot, def, entry, cframe) then
			pathChecks += 1
			if keepsPath(plot, def, cframe) then
				entry.Free = true
				local id = HttpService:GenerateGUID(false)
				data.Furniture[id] = entry
				spawnFurniture(player, plot, id, entry)
				return
			elseif pathChecks >= 12 then
				return
			end
		end
		if index % 400 == 0 then
			task.wait()
			if player.Parent == nil or hasType(data, def.Id) then
				return
			end
		end
	end
end

-- เข้าเกม: วางของตกแต่งกลับตามที่บันทึกไว้ แล้วให้ ShopService วาดเสื้อที่โชว์อยู่
local function restore(player: Player)
	local data = DataService:WaitForData(player)
	if not data then
		return
	end
	local plot = PlotService:WaitForPlot(player) -- ผู้เล่นเลือกแปลงจากหน้าเมนูก่อน
	if not plot or player.Parent == nil then
		return
	end
	BuildService:Render(player, plot) -- พื้น + ผนังก่อน (ของติดผนังอ้างถึงผนัง)
	for id, entry in data.Furniture do
		if not spawnFurniture(player, plot, id, entry) then
			warn(("[DecorService] วางของตกแต่ง %s (%s) ของ %s ไม่ได้"):format(id, tostring(entry.Type), player.Name))
		end
	end
	giveStockShelf(player, data, plot)
	ShopService:RestoreDisplay(player)
	plot:SetAttribute("Restored", true) -- ของในร้านวางครบแล้ว (SackService รอสัญญาณนี้)
end

local function onPlotReleased(player: Player, plot: Model)
	lastAction[player] = nil
	plot:SetAttribute("Restored", nil)
	local folder = plot:FindFirstChild("Furniture")
	if folder then
		folder:ClearAllChildren()
	end
end

---------------------------------------------------------------------
-- Init / Start
---------------------------------------------------------------------

function DecorService:Start()
	local remote = ReplicatedStorage.Remotes.DecorAction :: RemoteFunction
	remote.OnServerInvoke = handleAction

	PlotService.PlotReleased:Connect(onPlotReleased)
	Players.PlayerAdded:Connect(function(player)
		task.spawn(restore, player)
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(restore, player)
	end
end

return DecorService
