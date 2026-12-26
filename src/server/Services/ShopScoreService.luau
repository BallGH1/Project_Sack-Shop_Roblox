-- ShopScoreService: ความน่าเข้าของร้าน (0..100) ดาว และบันทึกว่าลูกค้าหายไปเพราะอะไร
--
--   ความสวย 55 + บริการ 30 + หลากหลาย 10 + ของเต็มราว 5  (ตัวเลขทั้งหมดใน CustomerConfig.Score)
--   ความสวย   = Furniture.ShopBeauty × โบนัสหน้าร้านเรียบร้อย (ShopZones) สูงสุด +10%
--   บริการ    = ค่าเฉลี่ยเคลื่อนที่ของลูกค้าล่าสุด คิดเงินไวได้เต็ม รอไม่ไหวเดินออกได้ 0 (เซฟใน Data.Service)
--   หลากหลาย = จำนวนหมวดเสื้อที่วางอยู่
--   เต็มราว   = ช่องที่มีเสื้อ / ช่องที่ร้านมี (ร้านเล็กไม่เสียเปรียบ)
--
-- player attributes (HUD อ่าน): ShopStars, ShopScore
-- Remotes.GetShopReport (RemoteFunction): รายละเอียดสำหรับหน้าต่าง "ร้านของฉัน"

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CustomerConfig = require(ReplicatedStorage.Shared.Config.CustomerConfig)
local Furniture = require(ReplicatedStorage.Shared.Config.Furniture)
local StaffConfig = require(ReplicatedStorage.Shared.Config.StaffConfig)
local ShirtTemplates = require(ReplicatedStorage.Shared.Config.ShirtTemplates)
local ShopScore = require(ReplicatedStorage.Shared.Building.ShopScore)
local ShopZones = require(script.Parent.Parent.Modules.ShopZones)
local Notify = require(script.Parent.Parent.Modules.Notify)
local DataService = require(script.Parent.DataService)
local PlotService = require(script.Parent.PlotService)
local StockService = require(script.Parent.StockService)
local GameEvents = require(script.Parent.Parent.Modules.GameEvents)
local LedgerService = require(script.Parent.LedgerService)

local SCORE = CustomerConfig.Score

local ShopScoreService = {}

type Event = { At: number, Kind: string }

-- ยิงครั้งแรกที่ร้านถึงดาวใหม่ (RushService แจกช่วงคนแห่)
local starGained = Instance.new("BindableEvent")
ShopScoreService.StarGained = starGained.Event

local function findAd(id: string): any
	for _, ad in StaffConfig.Ads do
		if ad.Id == id then
			return ad
		end
	end
	return nil
end

local reports: { [Player]: any } = {}
local events: { [Player]: { Event } } = {}

---------------------------------------------------------------------
-- คิดคะแนน
---------------------------------------------------------------------

-- โบนัสหน้าร้านเรียบร้อย 0..1 + จำนวนของที่ทำให้รก
local function tidiness(data): (number, number, number, boolean)
	local zones = ShopZones.Build(data)
	local washers, sacks = 0, 0
	for _, entry in data.Furniture do
		local def = Furniture.Get(entry.Type)
		if def and def.Role == "Washer" and zones.FurnitureInFront(entry) then
			washers += 1
		end
	end
	for _, sack in data.PendingSacks do
		local storage = sack.F and data.Furniture[sack.F]
		if storage and zones.FurnitureInFront(storage) then
			sacks += 1
		end
	end
	local messy = washers * SCORE.TidyWasherCost + math.max(sacks - SCORE.TidySackFree, 0) * SCORE.TidySackCost
	return math.clamp(1 - messy, 0, 1), washers, sacks, zones.HasBackRoom
end

local function compute(player: Player)
	local data = DataService:GetData(player)
	local plot = PlotService:GetPlot(player)
	if not data or not plot then
		return nil
	end

	local rawBeauty = Furniture.ShopBeauty(plot:FindFirstChild("Furniture"))
	local tidy, washers, sacks, hasBackRoom = tidiness(data)
	local beauty = rawBeauty * (1 + SCORE.TidyBonus * tidy)

	local slots, used = 0, 0
	for _, entry in data.Furniture do
		local def = Furniture.Get(entry.Type)
		slots += if def then def.Slots else 0
	end
	local categories = {}
	local categoryCount = 0
	for _, entry in data.Displayed do
		local shirt = data.Shirts[entry.ShirtId]
		if shirt then
			used += 1
			local template = ShirtTemplates.Get(shirt.TemplateId)
			if template and not categories[template.Category] then
				categories[template.Category] = true
				categoryCount += 1
			end
		end
	end

	local points = {
		Beauty = ShopScore.BeautyPoints(beauty),
		Service = SCORE.Service * data.Service,
		Variety = SCORE.Variety * math.min(categoryCount / SCORE.VarietyFull, 1),
		FullRacks = if slots > 0 then SCORE.FullRacks * math.min(used / slots, 1) else 0,
	}
	local total = points.Beauty + points.Service + points.Variety + points.FullRacks
	-- โฆษณาเพิ่มแค่โอกาสคนเดินเข้า ไม่เพิ่มดาว
	local ad = if data.Ad.EndsAt > os.time() then findAd(data.Ad.Id) else nil
	local boosted = math.min(total + (if ad then ad.Points else 0), 100)
	return {
		Score = total,
		AdPoints = boosted - total,
		Stars = ShopScore.StarsOf(total),
		Chance = ShopScore.EnterChance(boosted),
		Points = points,
		Beauty = math.round(beauty),
		TidyBonus = SCORE.TidyBonus * tidy,
		FrontWashers = washers,
		FrontSacks = sacks,
		HasBackRoom = hasBackRoom,
		StockRoom = StockService:HasRoom(player),
		Categories = categoryCount,
		SlotsUsed = used,
		Slots = slots,
	}
end

local function refresh(player: Player)
	local report = compute(player)
	local old = reports[player]
	reports[player] = report
	if not report then
		return
	end
	-- คะแนนแกว่งตรงรอยต่อดาวพอดี: ยังไม่ลดดาวจนกว่าจะต่ำกว่าเส้นไปหน่อย
	if old and old.Stars > report.Stars and report.Score >= CustomerConfig.Stars[old.Stars].Score - SCORE.StarSlack then
		report.Stars = old.Stars
	end
	local data = DataService:GetData(player)
	if data and report.Stars > data.BestStars then
		data.BestStars = report.Stars -- แจ้งเฉพาะครั้งแรกที่ถึงดาวนั้น (เฟส 3 ใช้แจกช่วงคนแห่)
		starGained:Fire(player, report.Stars)
		Notify(player, ("ร้านขึ้นเป็น %d ดาวแล้ว! %s"):format(report.Stars, CustomerConfig.Stars[report.Stars].Unlock), "success")
	end
	player:SetAttribute("ShopStars", report.Stars)
	player:SetAttribute("ShopScore", math.floor(report.Score + 0.5))
end

---------------------------------------------------------------------
-- API สำหรับ NPCService
---------------------------------------------------------------------

function ShopScoreService:GetChance(player: Player): number
	local report = reports[player]
	return if report then report.Chance else CustomerConfig.Stars[1].Chance
end

function ShopScoreService:GetStars(player: Player): number
	local report = reports[player]
	return if report then report.Stars else 1
end

-- value = คุณภาพบริการของลูกค้าคนนี้ 0..1
function ShopScoreService:AddService(player: Player, value: number)
	local data = DataService:GetData(player)
	if data then
		data.Service = math.clamp(data.Service + (value - data.Service) * SCORE.ServiceStep, 0, 1)
	end
end

-- kind = "Passed" | "Entered" | "Bought" | ชื่อเหตุผลใน CustomerConfig.Reasons
function ShopScoreService:Record(player: Player, kind: string)
	local list = events[player]
	if not list then
		list = {}
		events[player] = list
	end
	table.insert(list, { At = os.clock(), Kind = kind })
	LedgerService:Add(player, if CustomerConfig.Reasons[kind] then "Lost_" .. kind else kind)
	if CustomerConfig.Reasons[kind] then
		GameEvents.Fire(player, "CustomerLost", { Reason = kind })
	end
end

local function countEvents(player: Player): { [string]: number }
	local list = events[player]
	local counts = {}
	if not list then
		return counts
	end
	local cutoff = os.clock() - CustomerConfig.ReportWindow
	local keep = {}
	for _, event in list do
		if event.At >= cutoff then
			table.insert(keep, event)
			counts[event.Kind] = (counts[event.Kind] or 0) + 1
		end
	end
	events[player] = keep
	return counts
end

---------------------------------------------------------------------
-- Init / Start
---------------------------------------------------------------------

function ShopScoreService:Start()
	local remotes = ReplicatedStorage.Remotes
	local remote = remotes:FindFirstChild("GetShopReport")
	if not remote then
		remote = Instance.new("RemoteFunction")
		remote.Name = "GetShopReport"
		remote.Parent = remotes
	end
	local lastRequest: { [Player]: number } = {}
	remote.OnServerInvoke = function(player: Player)
		local now = os.clock()
		if now - (lastRequest[player] or 0) < 0.5 or not reports[player] then
			return nil
		end
		lastRequest[player] = now
		local report = table.clone(reports[player])
		report.Counts = countEvents(player)
		return report
	end

	Players.PlayerRemoving:Connect(function(player)
		reports[player] = nil
		events[player] = nil
		lastRequest[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(2)
			for _, player in Players:GetPlayers() do
				local ok, err = pcall(refresh, player)
				if not ok then
					warn("[ShopScoreService] " .. tostring(err))
				end
			end
		end
	end)
	-- ตัดรายการเก่าทิ้งเป็นระยะ (คนที่ไม่เคยเปิดหน้าต่างร้านจะได้ไม่สะสมไปเรื่อย ๆ)
	task.spawn(function()
		while true do
			task.wait(120)
			for player in events do
				countEvents(player)
			end
		end
	end)
end

return ShopScoreService
