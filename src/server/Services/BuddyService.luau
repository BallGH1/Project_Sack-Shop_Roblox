-- BuddyService: จำว่าเล่นกับเพื่อนคนไหนบ่อย (Roblox ไม่มีให้ถาม เลยจับเวลาเอง)
--   อยู่เซิร์ฟเดียวกับเพื่อน 1 นาที = นับให้ทั้งคู่ 1 นาที (Data.Buddies) เก็บเฉพาะคนที่เล่นด้วยกันบ่อยสุดไม่กี่คน
--   เพื่อนที่อยู่ในเซิร์ฟตอนนี้ + คนที่เล่นด้วยกันบ่อย → ส่งให้ NpcLooks เอาสกินไปใช้กับลูกค้าและพนักงาน
--   เลิกเป็นเพื่อนกัน หรือไม่ได้เล่นด้วยกันนานเกิน KeepDays วัน = ลบออก

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CONFIG = require(ReplicatedStorage.Shared.Config.CustomerConfig).Looks
local DataService = require(script.Parent.DataService)
local NpcLooks = require(script.Parent.Parent.Modules.NpcLooks)

local BuddyService = {}

local TICK = 60
local isFriend: { [Player]: { [number]: boolean } } = {} -- ถาม Roblox ครั้งเดียวต่อคู่ต่อรอบเล่น

local function areFriends(player: Player, userId: number): boolean
	local known = isFriend[player]
	if not known then
		return false
	end
	if known[userId] == nil then
		local ok, result = pcall(function()
			return player:IsFriendsWithAsync(userId)
		end)
		if not ok then
			return false -- ถามไม่ได้รอบนี้ ไว้ถามใหม่
		end
		known[userId] = result
	end
	return known[userId]
end

local function prune(data)
	local list = {}
	for id, entry in data.Buddies do
		if os.time() - entry.T > CONFIG.KeepDays * 86400 then
			data.Buddies[id] = nil
		else
			table.insert(list, { Id = id, Minutes = entry.M })
		end
	end
	table.sort(list, function(a, b)
		return a.Minutes > b.Minutes
	end)
	for index = CONFIG.RememberFriends + 1, #list do
		data.Buddies[list[index].Id] = nil
	end
	return list
end

-- รายชื่อที่เอาสกินมาใช้ได้: คนที่อยู่ด้วยกันตอนนี้มาก่อน แล้วคนที่เล่นด้วยกันบ่อยสุด
local function refresh(player: Player)
	local data = DataService:GetData(player)
	if not data or not isFriend[player] then
		return
	end
	local ids, seen = {}, {}
	for _, other in Players:GetPlayers() do
		if other ~= player and other.UserId > 0 and areFriends(player, other.UserId) then
			table.insert(ids, other.UserId)
			seen[other.UserId] = true
		end
	end
	for _, item in prune(data) do
		local id = tonumber(item.Id)
		if id and not seen[id] and item.Minutes >= CONFIG.FriendMinutes and #ids < CONFIG.FriendsPerPlayer then
			if areFriends(player, id) then
				table.insert(ids, id)
			elseif isFriend[player] and isFriend[player][id] == false then
				data.Buddies[item.Id] = nil -- เลิกเป็นเพื่อนกันแล้ว
			end
		end
	end
	if player.Parent then
		NpcLooks.SetFriends(player, ids)
	end
end

local function refreshAll()
	for _, player in Players:GetPlayers() do
		task.spawn(refresh, player)
	end
end

local function count()
	local players = Players:GetPlayers()
	for _, player in players do
		local data = DataService:GetData(player)
		for _, other in if data then players else {} do
			if other ~= player and other.UserId > 0 and areFriends(player, other.UserId) then
				local key = tostring(other.UserId)
				local entry = data.Buddies[key]
				if not entry then
					entry = { M = 0, T = 0 }
					data.Buddies[key] = entry
				end
				entry.M += TICK / 60
				entry.T = os.time()
			end
		end
	end
end

function BuddyService:Start()
	local function added(player: Player)
		isFriend[player] = {}
		if DataService:WaitForData(player) then
			refreshAll() -- คนที่อยู่ก่อนอาจเป็นเพื่อนกับคนที่เพิ่งเข้ามา
		end
	end
	Players.PlayerAdded:Connect(added)
	for _, player in Players:GetPlayers() do
		task.spawn(added, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		isFriend[player] = nil
	end)
	task.spawn(function()
		local rounds = 0
		while true do
			task.wait(TICK)
			count()
			rounds += 1
			if rounds % 5 == 0 then
				refreshAll()
			end
		end
	end)
end

return BuddyService
