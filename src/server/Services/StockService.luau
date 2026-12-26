-- StockService: คลังเสื้อที่มองเห็นได้จริง ชั้นกับราวเก็บเสื้อในร้าน (Furniture.Role = "ShirtCabinet")
--   จำนวนผ้าบนชั้น = เสื้อในคลังจริง เติมทีละชั้น (ในห้องหลังร้านก่อน) ตัวที่แขวนขายหรืออยู่ในเครื่องซักไม่นับ
--   ห้องหลังร้าน = ห้องที่ผนังกั้นจากหน้าร้าน (ShopZones) และมีประตูกับชั้นเก็บเสื้อ → คนจัดของทำงานไวขึ้น (StaffConfig.StockRoom)
--   ร้านที่ยังไม่มีชั้นฟรี (เซฟก่อนมีระบบนี้) หาที่ว่างวางให้ตอนเข้าเกม

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local Furniture = require(ReplicatedStorage.Shared.Config.Furniture)
local StaffConfig = require(ReplicatedStorage.Shared.Config.StaffConfig)
local ShopZones = require(script.Parent.Parent.Modules.ShopZones)
local Notify = require(script.Parent.Parent.Modules.Notify)
local DataService = require(script.Parent.DataService)
local PlotService = require(script.Parent.PlotService)

local StockService = {}

local TICK = 1

export type Shelf = { Model: Model, Stand: Vector3, LookAt: Vector3, Stored: number, InRoom: boolean }

local shelves: { [Player]: { Shelf } } = {}
local hasRoom: { [Player]: boolean } = {}

-- ชั้นนี้เก็บได้กี่ตัว (ชั้นที่ได้ฟรี = ความจุเริ่มต้นของคลัง)
local function holds(def): number
	return def.ShirtCapacity or GameConfig.Shirts.InventoryCapacity
end

local function countStored(data): number
	local count = 0
	for _ in data.Shirts do
		count += 1
	end
	for _, entry in data.Displayed do
		if data.Shirts[entry.ShirtId] then
			count -= 1
		end
	end
	return math.max(count, 0)
end

-- โชว์ผ้าบนชั้นตามจำนวนจริง (Part ชื่อ Stock เรียงด้วย StockIndex) แก้เฉพาะชิ้นที่เปลี่ยน
local function paint(model: Model, stored: number, capacity: number)
	local total = model:GetAttribute("StockParts") or 0
	local shown = math.ceil(total * math.clamp(stored / capacity, 0, 1))
	if model:GetAttribute("StockShown") == shown then
		return
	end
	model:SetAttribute("StockShown", shown)
	for _, part in model:GetChildren() do
		local index = part:GetAttribute("StockIndex")
		if index and part:IsA("BasePart") then
			part.Transparency = if index <= shown then 0 else 1
		end
	end
end

local function refresh(player: Player)
	local data = DataService:GetData(player)
	local plot = PlotService:GetPlot(player)
	local folder = plot and plot:FindFirstChild("Furniture")
	if not data or not folder or not plot:GetAttribute("Restored") then
		return
	end
	local zones = ShopZones.Build(data)
	local list = {}
	for id, entry in data.Furniture do
		local def = Furniture.Get(entry.Type)
		local model = def and def.Role == "ShirtCabinet" and folder:FindFirstChild(id)
		if model and model:IsA("Model") then
			table.insert(list, { Id = id, Def = def, InRoom = zones.InUsableRoom(entry), Model = model })
		end
	end
	table.sort(list, function(a, b)
		if a.InRoom ~= b.InRoom then
			return a.InRoom
		end
		local fixedA, fixedB = a.Def.Fixed == true, b.Def.Fixed == true
		if fixedA ~= fixedB then
			return fixedA
		end
		return a.Id < b.Id
	end)

	local stored = countStored(data)
	local left, capacity = stored, 0
	local result: { Shelf } = {}
	local room = false
	for _, item in list do
		local size = holds(item.Def)
		local here = math.min(left, size)
		left -= here
		capacity += size
		paint(item.Model, here, size)
		local hitbox = item.Model.PrimaryPart
		if hitbox and not CollectionService:HasTag(hitbox, "StockShelf") then
			hitbox:SetAttribute("OwnerUserId", player.UserId)
			CollectionService:AddTag(hitbox, "StockShelf") -- client ใส่ปุ่มเปิดคลังให้เจ้าของ
		end
		local pivot = item.Model:GetPivot()
		room = room or item.InRoom
		table.insert(result, {
			Model = item.Model,
			Stand = (pivot * CFrame.new(0, -item.Def.Size.Y / 2, -(item.Def.Size.Z / 2 + 1.7))).Position,
			LookAt = pivot.Position,
			Stored = here,
			InRoom = item.InRoom,
		})
	end
	for _, item in list do
		local label = item.Model:FindFirstChild("StockText", true)
		if label and label:IsA("TextLabel") then
			label.Text = ("คลังเสื้อ %d/%d"):format(stored, math.min(capacity, GameConfig.Shirts.MaxInventoryCapacity))
		end
	end
	shelves[player] = result
	if room and hasRoom[player] == false then
		Notify(player, ("ใช้ห้องหลังร้านได้แล้ว! คนจัดของถือเสื้อเพิ่มรอบละ %d ตัว"):format(StaffConfig.StockRoom.Carry), "success")
	end
	hasRoom[player] = room
end

-- ชั้นเก็บเสื้อในร้าน: ชั้นที่มีของมาก่อน ในนั้นเอาห้องหลังร้านก่อน
function StockService:GetShelves(player: Player): { Shelf }
	local list = table.clone(shelves[player] or {})
	table.sort(list, function(a, b)
		if (a.Stored > 0) ~= (b.Stored > 0) then
			return a.Stored > 0
		elseif a.InRoom ~= b.InRoom then
			return a.InRoom
		end
		return a.Stored > b.Stored
	end)
	return list
end

function StockService:HasRoom(player: Player): boolean
	return hasRoom[player] == true
end

local function forget(player: Player)
	shelves[player] = nil
	hasRoom[player] = nil
end

function StockService:Start()
	PlotService.PlotReleased:Connect(forget)
	Players.PlayerRemoving:Connect(forget)
	task.spawn(function()
		while true do
			for _, player in Players:GetPlayers() do
				local ok, err = pcall(refresh, player)
				if not ok then
					warn("[StockService] " .. tostring(err))
				end
			end
			task.wait(TICK)
		end
	end)
end

return StockService
