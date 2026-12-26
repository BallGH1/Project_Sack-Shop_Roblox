-- InventoryService: คลังเสื้อของผู้เล่น (Data.Shirts) + ส่งรายการเสื้อให้ client
-- client ขอดูคลังผ่าน Remotes.GetInventory (RemoteFunction) และจะได้แค่ข้อมูลสาธารณะ (ไม่มี trueValue)

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local Furniture = require(ReplicatedStorage.Shared.Config.Furniture)
local DataService = require(script.Parent.DataService)
local ShirtGenerator = require(script.Parent.Parent.Modules.ShirtGenerator)
local GameEvents = require(script.Parent.Parent.Modules.GameEvents)
local ShirtRules = require(ReplicatedStorage.Shared.Config.ShirtRules)

local InventoryService = {}

local REQUEST_COOLDOWN = 0.3
local lastRequest: { [Player]: number } = {}

-- ความจุคลัง = ค่าเริ่มต้น + ชั้นเก็บเสื้อที่ซื้อเพิ่มทุกชั้น (without = id ของชิ้นที่ไม่นับ ใช้ตอนเช็คก่อนเก็บชั้น)
function InventoryService:GetCapacity(player: Player, without: string?): number
	local data = DataService:GetData(player)
	local capacity = GameConfig.Shirts.InventoryCapacity
	for id, entry in if data then data.Furniture else {} do
		local def = id ~= without and Furniture.Get(entry.Type)
		if def and def.ShirtCapacity then
			capacity += def.ShirtCapacity
		end
	end
	return math.min(capacity, GameConfig.Shirts.MaxInventoryCapacity)
end

function InventoryService:GetShirtCount(player: Player): number
	local data = DataService:GetData(player)
	if not data then
		return 0
	end
	local count = 0
	for _ in data.Shirts do
		count += 1
	end
	-- เสื้อที่อยู่ในเครื่องซักผ้าก็ยังนับว่าเป็นของในคลัง (ซักเสร็จจะกลับมา)
	for _, job in data.Washing or {} do
		count += #job.Shirts
	end
	return count
end

function InventoryService:HasSpaceFor(player: Player, amount: number): boolean
	return self:GetShirtCount(player) + amount <= self:GetCapacity(player)
end

-- จดลงอัลบั้ม: ช่องธรรมดา (เคยได้แบบนี้) ช่องสภาพดี (90% ขึ้นไป รวมที่ซักหรือเย็บจนถึง) ช่องป้ายทอง
function InventoryService:RecordAlbum(player: Player, shirt)
	local data = DataService:GetData(player)
	if not data then
		return
	end
	local page = data.Album[shirt.TemplateId]
	if not page then
		page = {}
		data.Album[shirt.TemplateId] = page
	end
	local isNew = not data.Collection[shirt.TemplateId]
	data.Collection[shirt.TemplateId] = true
	local fine = shirt.Condition >= ShirtRules.FineCondition and not page.Fine
	local gold = shirt.Gold == true and not page.Gold
	page.Fine = page.Fine or fine or nil
	page.Gold = page.Gold or gold or nil
	if isNew or fine or gold then
		GameEvents.Fire(player, "AlbumNew", { TemplateId = shirt.TemplateId, New = isNew, Fine = fine, Gold = gold })
	end
end

-- เพิ่มเสื้อเข้าคลัง + บันทึก Collection คืนรายการแบบ public
function InventoryService:AddShirts(player: Player, shirts: { ShirtGenerator.Shirt }): { ShirtGenerator.PublicShirt }
	local data = DataService:GetData(player)
	assert(data, "InventoryService:AddShirts called before data loaded")
	local public = {}
	for _, shirt in shirts do
		data.Shirts[shirt.Id] = shirt
		self:RecordAlbum(player, shirt)
		table.insert(public, ShirtGenerator.ToPublic(shirt))
	end
	return public
end

function InventoryService:GetPublicInventory(player: Player): { ShirtGenerator.PublicShirt }
	local data = DataService:GetData(player)
	local list = {}
	if data then
		local displayed = {}
		for _, entry in data.Displayed do
			displayed[entry.ShirtId] = true
		end
		for _, shirt in data.Shirts do
			local public = ShirtGenerator.ToPublic(shirt) :: any
			public.OnDisplay = displayed[shirt.Id] == true
			table.insert(list, public)
		end
	end
	return list
end

function InventoryService:Start()
	local remote = ReplicatedStorage.Remotes.GetInventory :: RemoteFunction
	remote.OnServerInvoke = function(player: Player)
		local now = os.clock()
		if now - (lastRequest[player] or 0) < REQUEST_COOLDOWN then
			return nil -- ขอถี่เกินไป
		end
		lastRequest[player] = now
		-- Collection = แบบเสื้อทุกแบบที่เคยได้ (ใช้ในอัลบั้มสะสม ขายไปแล้วก็ยังนับ)
		local data = DataService:GetData(player)
		local collection = {}
		if data then
			for templateId in data.Collection do
				table.insert(collection, templateId)
			end
		end
		return {
			Shirts = self:GetPublicInventory(player),
			Capacity = self:GetCapacity(player),
			Collection = collection,
			Album = if data then data.Album else {},
		}
	end

	game:GetService("Players").PlayerRemoving:Connect(function(player)
		lastRequest[player] = nil
	end)
end

return InventoryService
