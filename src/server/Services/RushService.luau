-- RushService: ช่วงคนแห่ (แจกฟรี ไม่มีขาย) คนเดินผ่านถี่ขึ้นและเลี้ยวเข้าง่ายขึ้น 5 นาที
--   ได้จาก: ร้านถึงดาวใหม่ครั้งแรก · ภารกิจรายวันครบ · สุ่มทุก ๆ ราว 30 นาทีที่เล่น
--   บอกล่วงหน้า 30 วินาที · ได้ซ้อนกันเก็บไว้ได้ (Data.RushStored) ไม่หายตอนออกเกม · ปิดร้านอยู่จะรอจนเปิด
-- client อ่านจาก attribute ของผู้เล่น: RushStartsAt, RushEndsAt (workspace:GetServerTimeNow())

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local StaffConfig = require(ReplicatedStorage.Shared.Config.StaffConfig)
local DataService = require(script.Parent.DataService)
local PlotService = require(script.Parent.PlotService)
local ShopScoreService = require(script.Parent.ShopScoreService)
local GameEvents = require(script.Parent.Parent.Modules.GameEvents)
local Notify = require(script.Parent.Parent.Modules.Notify)

local CONFIG = StaffConfig.Rush

local RushService = {}

local rng = Random.new()
local played: { [Player]: number } = {} -- วินาทีที่เล่นจนกว่าจะสุ่มแจกรอบต่อไป

function RushService:IsActive(player: Player): boolean
	local now = workspace:GetServerTimeNow()
	return now >= (player:GetAttribute("RushStartsAt") or math.huge) and now < (player:GetAttribute("RushEndsAt") or 0)
end

-- แจก 1 รอบ (เริ่มเองเมื่อร้านพร้อม)
function RushService:Give(player: Player, why: string)
	local data = DataService:GetData(player)
	if not data or data.RushStored >= CONFIG.MaxStored then
		return
	end
	data.RushStored += 1
	Notify(player, why .. " ได้ช่วงคนแห่เข้าร้าน 5 นาที!", "success")
end

local function update(player: Player, dt: number)
	local data = DataService:GetData(player)
	local plot = PlotService:GetPlot(player)
	if not data or not plot or not plot:GetAttribute("Restored") then
		return
	end
	local left = (played[player] or rng:NextNumber(CONFIG.EveryMin, CONFIG.EveryMax)) - dt
	if left <= 0 then
		left = rng:NextNumber(CONFIG.EveryMin, CONFIG.EveryMax)
		if data.RushStored == 0 and not player:GetAttribute("RushEndsAt") then
			RushService:Give(player, "ร้านกำลังเป็นที่พูดถึง")
		end
	end
	played[player] = left

	local now = workspace:GetServerTimeNow()
	local endsAt = player:GetAttribute("RushEndsAt")
	if endsAt then
		if now >= endsAt then
			player:SetAttribute("RushStartsAt", nil)
			player:SetAttribute("RushEndsAt", nil)
			Notify(player, "ช่วงคนแห่จบแล้ว", "info")
		end
	elseif data.RushStored > 0 and data.Tutorial.Done and not player:GetAttribute("ShopClosed") then -- ระหว่างทูทอเรียลเก็บไว้ก่อน
		data.RushStored -= 1
		player:SetAttribute("RushStartsAt", now + CONFIG.Warning)
		player:SetAttribute("RushEndsAt", now + CONFIG.Warning + CONFIG.Duration)
		GameEvents.Fire(player, "RushStarted")
		Notify(player, ("อีก %d วิ คนจะแห่เข้าร้าน รีบเติมราวให้เต็ม!"):format(CONFIG.Warning), "success")
	end
end

function RushService:Start()
	ShopScoreService.StarGained:Connect(function(player, stars)
		RushService:Give(player, ("ร้านขึ้น %d ดาว"):format(stars))
	end)
	Players.PlayerRemoving:Connect(function(player)
		played[player] = nil
	end)
	task.spawn(function()
		while true do
			local dt = task.wait(1)
			for _, player in Players:GetPlayers() do
				update(player, dt)
			end
		end
	end)
end

return RushService
