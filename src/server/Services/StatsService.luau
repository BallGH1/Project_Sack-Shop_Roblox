-- StatsService: ส่งสถิติเข้า Analytics ของ Roblox (ดูใน Creator Hub > Analytics) และนับเวลาเล่น
--   Onboarding = คนใหม่หลุดที่ขั้นไหนของทูทอเรียล
--   Economy    = เงินเข้า/ออกจากอะไรบ้าง (รหัสเดียวกับ reason ของ DataService)
--   Custom     = กระสอบที่เปิด จ้างคน ซื้อรถ ภารกิจ รางวัลอัลบั้ม ฯลฯ
-- ไม่ส่งชื่อหรือข้อมูลส่วนตัวใด ๆ · ใน Studio ไม่ส่งอะไรออกไป

local AnalyticsService = game:GetService("AnalyticsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local GuideConfig = require(ReplicatedStorage.Shared.Config.GuideConfig)
local DataService = require(script.Parent.DataService)
local GameEvents = require(script.Parent.Parent.Modules.GameEvents)

local StatsService = {}

local ENABLED = not RunService:IsStudio()
local Flow = Enum.AnalyticsEconomyFlowType
local Field1 = Enum.AnalyticsCustomFieldKeys.CustomField01.Name

local function send(callback: () -> ())
	if ENABLED then
		local ok, err = pcall(callback)
		if not ok then
			warn("[StatsService] " .. tostring(err))
		end
	end
end

local function custom(player: Player, name: string, value: number?, field: string?)
	send(function()
		AnalyticsService:LogCustomEvent(player, name, value or 1, if field then { [Field1] = field } else nil)
	end)
end

local function onboarding(player: Player, step: number, name: string)
	send(function()
		AnalyticsService:LogOnboardingFunnelStepEvent(player, step, name)
	end)
end

-- เหตุการณ์ → ค่าที่แยกดูในกราฟ
local CUSTOM: { [string]: (any) -> string? } = {
	SackOpened = function(info)
		return info.TypeId
	end,
	Hired = function(info)
		return ("%s %d"):format(info.Role, info.Level)
	end,
	VehicleBought = function(info)
		return info.Id
	end,
	AdBought = function(info)
		return info.Id
	end,
	AlbumReward = function(info)
		return info.Id
	end,
	DailyDone = function(info)
		return "Streak " .. math.min(info.Streak, 7)
	end,
	CustomerLost = function(info)
		return info.Reason
	end,
	TutorialSkipped = function()
		return nil
	end,
	RushStarted = function()
		return nil
	end,
}

-- ลูกค้าหายเกิดบ่อย รวมยอดแล้วส่งทุกนาที
local lost: { [Player]: { [string]: number } } = {}

local function onEvent(player: Player, name: string, info)
	if name == "TutorialStart" then
		onboarding(player, 1, "Start")
	elseif name == "TutorialStep" then
		onboarding(player, info.Index + 1, info.Id)
	elseif name == "CustomerLost" then
		lost[player] = lost[player] or {}
		lost[player][info.Reason] = (lost[player][info.Reason] or 0) + 1
	elseif CUSTOM[name] then
		custom(player, name, 1, CUSTOM[name](info))
	end
end

local function flushLost(player: Player)
	for reason, amount in lost[player] or {} do
		custom(player, "CustomerLost", amount, reason)
	end
	lost[player] = nil
end

function StatsService:Start()
	assert(#GuideConfig.Steps < 99, "Analytics รองรับไม่เกิน 100 ขั้น")
	GameEvents.Connect(onEvent)
	DataService.MoneyMoved:Connect(function(player: Player, amount: number, balance: number, reason: string)
		send(function()
			AnalyticsService:LogEconomyEvent(
				player,
				if amount > 0 then Flow.Source else Flow.Sink,
				"Baht",
				math.abs(amount),
				balance,
				(if amount > 0 then Enum.AnalyticsEconomyTransactionType.Gameplay else Enum.AnalyticsEconomyTransactionType.Shop).Name,
				reason
			)
		end)
	end)
	Players.PlayerRemoving:Connect(flushLost)
	task.spawn(function()
		while true do
			task.wait(60)
			for _, player in Players:GetPlayers() do
				local data = DataService:GetData(player)
				if data then
					data.Stats.PlayTime += 60
				end
				flushLost(player)
			end
		end
	end)
end

return StatsService
