-- AdminService: หน้าหลังบ้านของแอดมิน (GameConfig.Admin.UserIds) ใช้ได้ทั้งใน Studio และเกมจริง
--   Remotes.AdminAction (RemoteFunction) ตรวจสิทธิ์ทุกครั้งที่ server ผู้เล่นทั่วไปเรียกไม่ได้ผล
--   "Overview", days        → สถิติรายวัน (MetricsService) + ขั้นทูทอเรียล/เป้าหมายไว้ทำกราฟ
--   "Players"               → คนในเซิร์ฟนี้ พร้อมเงิน ยอดขาย ขั้นที่อยู่
--   "Money", userId, amount → เพิ่ม/ลดเงิน (ลบได้ ไม่ต่ำกว่า 0) · "SetMoney" ตั้งเงินตรง ๆ
--   "Sack", userId, typeId  → ให้กระสอบ · "Rush", userId → แจกช่วงคนแห่ · "GoTo", userId → วาร์ปไปหาคนนั้น
-- เงินที่แอดมินให้ไม่นับเป็นรายได้ในอันดับร้าน (reason "Admin")

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local GuideConfig = require(ReplicatedStorage.Shared.Config.GuideConfig)
local SackTypes = require(ReplicatedStorage.Shared.Config.SackTypes)
local DataService = require(script.Parent.DataService)
local MetricsService = require(script.Parent.MetricsService)
local PlotService = require(script.Parent.PlotService)
local RushService = require(script.Parent.RushService)
local SackService = require(script.Parent.SackService)
local ShopScoreService = require(script.Parent.ShopScoreService)
local TutorialService = require(script.Parent.TutorialService)
local Notify = require(script.Parent.Parent.Modules.Notify)

local CONFIG = GameConfig.Admin

local AdminService = {}

local lastCall: { [Player]: number } = {}

function AdminService:IsAdmin(player: Player): boolean
	return table.find(CONFIG.UserIds, player.UserId) ~= nil
end

local function count(set): number
	local n = 0
	for _ in set do
		n += 1
	end
	return n
end

local function summary(player: Player)
	local data = DataService:GetData(player)
	if not data then
		return { UserId = player.UserId, Name = player.Name, DisplayName = player.DisplayName, Loading = true }
	end
	local plot = PlotService:GetPlot(player)
	local ok, stage = pcall(TutorialService.StageOf, TutorialService, data)
	return {
		UserId = player.UserId,
		Name = player.Name,
		DisplayName = player.DisplayName,
		Money = data.Money,
		Earned = data.Stats.TotalEarned,
		Sold = data.Stats.ShirtsSold,
		Opened = data.Stats.SacksOpened,
		PlayTime = data.Stats.PlayTime,
		Shirts = count(data.Shirts),
		Stars = ShopScoreService:GetStars(player),
		Plot = if plot then plot:GetAttribute("PlotId") else nil,
		Stage = if ok then stage else "?",
		Admin = AdminService:IsAdmin(player),
	}
end

local function target(userId: any): Player?
	return if type(userId) == "number" then Players:GetPlayerByUserId(userId) else nil
end

local function log(admin: Player, text: string)
	print(("[AdminService] %s (%d): %s"):format(admin.Name, admin.UserId, text))
end

local ACTIONS: { [string]: (Player, ...any) -> (boolean, any) } = {}

ACTIONS.Overview = function(_admin, days)
	days = if type(days) == "number" then math.clamp(math.floor(days), 1, 30) else 7
	local steps = {}
	for _, step in GuideConfig.Steps do
		table.insert(steps, { Id = step.Id, Text = step.Text })
	end
	local goals = {}
	for _, goal in GuideConfig.Goals do
		local sack = goal.Id == "Sack" and SackTypes.Get(goal.Arg)
		table.insert(goals, if sack then goal.Text:format(sack.DisplayName) else goal.Text)
	end
	local sacks = {}
	for _, sackType in SackTypes.List do
		table.insert(sacks, { Id = sackType.Id, Name = sackType.DisplayName })
	end
	local lengths = {}
	for _, bucket in MetricsService.Lengths do
		table.insert(lengths, bucket[2])
	end
	return true, {
		Live = MetricsService:IsLive(),
		Days = MetricsService:Read(days),
		Steps = steps,
		Goals = goals,
		Sacks = sacks,
		Lengths = lengths,
		Online = #Players:GetPlayers(),
	}
end

ACTIONS.Players = function()
	local list = {}
	for _, player in Players:GetPlayers() do
		table.insert(list, summary(player))
	end
	table.sort(list, function(a, b)
		return a.DisplayName:lower() < b.DisplayName:lower()
	end)
	return true, list
end

local function validAmount(amount: any): boolean
	return type(amount) == "number" and amount == amount and math.abs(amount) <= CONFIG.MaxMoneyChange and amount % 1 == 0
end

ACTIONS.Money = function(admin, userId, amount)
	local player = target(userId)
	if not player or not DataService:IsLoaded(player) then
		return false, "ไม่เจอผู้เล่นคนนี้ในเซิร์ฟ"
	end
	if not validAmount(amount) or amount == 0 then
		return false, "จำนวนเงินไม่ถูกต้อง"
	end
	local money = DataService:GetMoney(player) or 0
	if amount > 0 then
		DataService:AddMoney(player, amount, "Admin")
	else
		DataService:SetMoney(player, math.max(0, money + amount))
	end
	log(admin, ("money %+d -> %s"):format(amount, player.Name))
	if player ~= admin then
		Notify(player, if amount > 0 then ("แอดมินให้เงิน ฿%d"):format(amount) else "แอดมินปรับเงินของคุณ", "info")
	end
	return true, ("ปรับเงิน %s แล้ว เหลือ ฿%d"):format(player.DisplayName, DataService:GetMoney(player) or 0)
end

ACTIONS.SetMoney = function(admin, userId, amount)
	local player = target(userId)
	if not player or not DataService:IsLoaded(player) then
		return false, "ไม่เจอผู้เล่นคนนี้ในเซิร์ฟ"
	end
	if not validAmount(amount) or amount < 0 then
		return false, "จำนวนเงินไม่ถูกต้อง"
	end
	DataService:SetMoney(player, amount)
	log(admin, ("set money %d -> %s"):format(amount, player.Name))
	return true, ("ตั้งเงิน %s เป็น ฿%d แล้ว"):format(player.DisplayName, amount)
end

ACTIONS.Sack = function(admin, userId, typeId)
	local player = target(userId)
	if not player or not DataService:IsLoaded(player) then
		return false, "ไม่เจอผู้เล่นคนนี้ในเซิร์ฟ"
	end
	if type(typeId) ~= "string" or not SackTypes.Get(typeId) then
		return false, "ไม่มีกระสอบแบบนี้"
	end
	local message = SackService:GiveSack(player, typeId)
	if not message then
		return false, "ให้กระสอบไม่สำเร็จ"
	end
	log(admin, ("sack %s -> %s"):format(typeId, player.Name))
	if player ~= admin then
		Notify(player, "แอดมินให้" .. SackTypes.Get(typeId).DisplayName .. " " .. message, "success")
	end
	return true, ("ให้%s กับ %s แล้ว (%s)"):format(SackTypes.Get(typeId).DisplayName, player.DisplayName, message)
end

ACTIONS.Rush = function(admin, userId)
	local player = target(userId)
	if not player or not DataService:IsLoaded(player) then
		return false, "ไม่เจอผู้เล่นคนนี้ในเซิร์ฟ"
	end
	RushService:Give(player, "แอดมินแจก")
	log(admin, "rush -> " .. player.Name)
	return true, "แจกช่วงคนแห่ให้ " .. player.DisplayName .. " แล้ว (เริ่มเมื่อร้านเปิดและจบทูทอเรียลแล้ว)"
end

ACTIONS.GoTo = function(admin, userId)
	local player = target(userId)
	local root = player and player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	local mine = admin.Character
	if not root or not root:IsA("BasePart") or not mine then
		return false, "ไปหาไม่ได้ตอนนี้"
	end
	local humanoid = mine:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.SeatPart then
		return false, "ลงจากรถก่อน"
	end
	local at = root.Position + root.CFrame.LookVector * 6
	pcall(admin.RequestStreamAroundAsync, admin, at, 3)
	mine:PivotTo(CFrame.lookAt(at, root.Position))
	return true, "ไปหา " .. player.DisplayName .. " แล้ว"
end

function AdminService:Start()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local remote = remotes:FindFirstChild("AdminAction")
	if not remote then
		remote = Instance.new("RemoteFunction")
		remote.Name = "AdminAction"
		remote.Parent = remotes
	end
	(remote :: RemoteFunction).OnServerInvoke = function(player: Player, action: any, ...)
		if not AdminService:IsAdmin(player) then
			return false, "ไม่มีสิทธิ์"
		end
		local now = os.clock()
		if now - (lastCall[player] or 0) < 0.25 then
			return false, "ช้าลงนิดนึง"
		end
		lastCall[player] = now
		local handler = type(action) == "string" and ACTIONS[action]
		if not handler then
			return false, "ไม่รู้จักคำสั่ง"
		end
		local ok, success, result = pcall(handler, player, ...)
		if not ok then
			warn("[AdminService] " .. tostring(success))
			return false, "เกิดข้อผิดพลาด ดู Output ของ server"
		end
		return success, result
	end

	local function mark(player: Player)
		if AdminService:IsAdmin(player) then
			player:SetAttribute("IsAdmin", true)
		end
	end
	Players.PlayerAdded:Connect(mark)
	Players.PlayerRemoving:Connect(function(player)
		lastCall[player] = nil
	end)
	for _, player in Players:GetPlayers() do
		mark(player)
	end
end

return AdminService
