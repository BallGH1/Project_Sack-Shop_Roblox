-- DailyService: ภารกิจรายวัน (Data.Daily) สุ่มใหม่ทุกวันตามเวลาไทย
--   Data.Daily = { Day, Tasks = { { Id, Goal, Have } }, Streak, LastDone }
--   ครบ 3 ข้อ → RushService:Give · ครบติดกันหลายวัน → กระสอบ (DailyConfig.Streak)
-- client: Remotes.DailyAction (RemoteFunction) "Get" และ Remotes.DailyChanged ส่งให้ทุกครั้งที่ขยับ

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DailyConfig = require(ReplicatedStorage.Shared.Config.DailyConfig)
local DataService = require(script.Parent.DataService)
local RushService = require(script.Parent.RushService)
local SackService = require(script.Parent.SackService)
local GameEvents = require(script.Parent.Parent.Modules.GameEvents)
local Notify = require(script.Parent.Parent.Modules.Notify)
local getRemote = require(script.Parent.Parent.Modules.Remote)

local DailyService = {}

local rng = Random.new()
local changed: RemoteEvent

local function today(): number
	return (os.time() + DailyConfig.DayOffset) // 86400
end

local function allDone(daily): boolean
	for _, task in daily.Tasks do
		if task.Have < task.Goal then
			return false
		end
	end
	return #daily.Tasks > 0
end

-- สุ่มภารกิจของวันนี้: ข้อแรกเป็นข้อง่ายเสมอ ข้ออื่นไม่ซ้ำกัน
local function roll(daily)
	daily.Day = today()
	daily.Tasks = {}
	local pool = table.clone(DailyConfig.Tasks)
	for index = 1, DailyConfig.PerDay do
		local choices = {}
		for _, task in pool do
			if index > 1 or task.Easy then
				table.insert(choices, task)
			end
		end
		local task = choices[rng:NextInteger(1, #choices)]
		table.remove(pool, table.find(pool, task))
		table.insert(daily.Tasks, { Id = task.Id, Goal = task.Goals[rng:NextInteger(1, #task.Goals)], Have = 0 })
	end
	if daily.LastDone < daily.Day - 1 then
		daily.Streak = 0 -- ขาดไปหนึ่งวัน เริ่มนับใหม่
	end
end

local function current(player: Player)
	local data = DataService:GetData(player)
	if not data then
		return nil
	end
	if data.Daily.Day ~= today() then
		roll(data.Daily)
	end
	return data.Daily
end

local function snapshot(player: Player)
	local daily = current(player)
	if not daily then
		return nil
	end
	return {
		Tasks = daily.Tasks,
		Done = daily.LastDone == daily.Day,
		Streak = daily.Streak,
		ResetIn = 86400 - (os.time() + DailyConfig.DayOffset) % 86400,
	}
end

local function finish(player: Player, daily)
	daily.LastDone = daily.Day
	daily.Streak += 1
	RushService:Give(player, "ภารกิจวันนี้ครบแล้ว!")
	local position = (daily.Streak - 1) % DailyConfig.StreakCycle + 1
	for _, reward in DailyConfig.Streak do
		if reward.Days == position then
			local message = SackService:GiveSack(player, reward.Sack)
			Notify(player, ("ทำภารกิจครบ %d วันติด ได้กระสอบฟรี! %s"):format(daily.Streak, message or ""), "success")
		end
	end
	GameEvents.Fire(player, "DailyDone", { Streak = daily.Streak })
end

local function onEvent(player: Player, name: string, info)
	local daily = current(player)
	if not daily or daily.LastDone == daily.Day then
		return
	end
	local moved = false
	for _, entry in daily.Tasks do
		local task = DailyConfig.Get(entry.Id)
		if task and task.Event == name and entry.Have < entry.Goal then
			entry.Have = math.min(entry.Goal, entry.Have + (if task.ByAmount then math.max(0, info.Amount or 1) else 1))
			moved = true
			if entry.Have >= entry.Goal then
				Notify(player, "ภารกิจสำเร็จ: " .. task.Text:format(tostring(entry.Goal)), "success")
			end
		end
	end
	if moved then
		if allDone(daily) then
			finish(player, daily)
		end
		changed:FireClient(player, snapshot(player))
	end
end

function DailyService:Start()
	changed = getRemote("RemoteEvent", "DailyChanged")
	local remote = getRemote("RemoteFunction", "DailyAction") :: RemoteFunction
	remote.OnServerInvoke = function(player: Player)
		return snapshot(player)
	end
	GameEvents.Connect(onEvent)
end

return DailyService
