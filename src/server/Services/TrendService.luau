-- TrendService: เทรนด์ของเมือง เปลี่ยนหมวดเสื้อทุก 10 นาที เหมือนกันทั้งเซิร์ฟ
--   เสื้อหมวดเทรนด์มีคนถามหามากขึ้น และลูกค้าจ่ายเพิ่มจากป้ายราคา (CustomerConfig.Trend.Pay)
-- client อ่านจาก attribute ของ ReplicatedStorage:
--   TrendCategory = id หมวด · TrendEndsAt = เวลาหมด (workspace:GetServerTimeNow())

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CustomerConfig = require(ReplicatedStorage.Shared.Config.CustomerConfig)
local ShirtCategories = require(ReplicatedStorage.Shared.Config.ShirtCategories)
local Notify = require(script.Parent.Parent.Modules.Notify)

local TrendService = {}

local rng = Random.new()
local current: string? = nil

local function pickNext(): string
	local total = 0
	for _, category in ShirtCategories.List do
		if category.Id ~= current then
			total += category.TrendWeight
		end
	end
	local roll = rng:NextNumber() * total
	for _, category in ShirtCategories.List do
		if category.Id ~= current and category.TrendWeight > 0 then
			roll -= category.TrendWeight
			if roll <= 0 then
				return category.Id
			end
		end
	end
	return "Band"
end

function TrendService:Get(): string?
	return current
end

function TrendService:Set(categoryId: string, announce: boolean?)
	local category = ShirtCategories.Get(categoryId)
	if not category then
		return
	end
	current = categoryId
	ReplicatedStorage:SetAttribute("TrendEndsAt", workspace:GetServerTimeNow() + CustomerConfig.Trend.Duration)
	ReplicatedStorage:SetAttribute("TrendCategory", categoryId)
	if announce then
		local text = ("เทรนด์ใหม่: %s %s ลูกค้าจ่ายเพิ่ม %d%%"):format(category.Icon, category.Name, math.round(CustomerConfig.Trend.Pay * 100))
		for _, player in Players:GetPlayers() do
			if not player:GetAttribute("InMenu") then
				Notify(player, text, "info")
			end
		end
	end
end

function TrendService:Init()
	self:Set(pickNext())
end

function TrendService:Start()
	task.spawn(function()
		while true do
			task.wait(1)
			if workspace:GetServerTimeNow() >= (ReplicatedStorage:GetAttribute("TrendEndsAt") or 0) then
				TrendService:Set(pickNext(), true)
			end
		end
	end)
end

return TrendService
