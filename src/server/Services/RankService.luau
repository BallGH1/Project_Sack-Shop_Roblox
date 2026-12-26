-- RankService: อันดับร้าน
--   ในเซิร์ฟ: ร้านทุกร้านตอนนี้ (รายได้รวม ดาว ความสวย ถูกใจ) กดไปเที่ยวร้านได้
--   ทั้งเกม: รายได้รวมสูงสุด จาก OrderedDataStore "TotalEarned_v1" (key = UserId)
--     ลงทะเบียน store นี้ใน Creator Hub > Leaderboards ได้ด้วย Roblox จะโชว์อันดับเพื่อน/โลกในรายชื่อผู้เล่นให้เอง
-- client: Remotes.RankAction (RemoteFunction) "Get" / "Visit", userId

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Furniture = require(ReplicatedStorage.Shared.Config.Furniture)
local ShopGrid = require(ReplicatedStorage.Shared.Building.ShopGrid)
local DataService = require(script.Parent.DataService)
local PlotService = require(script.Parent.PlotService)
local ShopScoreService = require(script.Parent.ShopScoreService)
local getRemote = require(script.Parent.Parent.Modules.Remote)

local STORE_NAME = "TotalEarned_v1"
local WRITE_EVERY = 120 -- วินาที
local TOP = 20
local VISIT_COOLDOWN = 8
local NEAR_PLOT = 130

local RankService = {}

local store: OrderedDataStore? = nil
local global: { { UserId: number, Name: string, Value: number } }? = nil
local names: { [number]: string } = {}
local written: { [Player]: number } = {}
local lastVisit: { [Player]: number } = {}

local function nameOf(userId: number): string
	local player = Players:GetPlayerByUserId(userId)
	if player then
		names[userId] = player.DisplayName
	elseif not names[userId] then
		local ok, name = pcall(Players.GetNameFromUserIdAsync, Players, userId)
		names[userId] = if ok then name else "ผู้เล่น " .. userId
	end
	return names[userId]
end

local function write(player: Player, total: number)
	if not store or written[player] == total then
		return
	end
	local ok = pcall(function()
		(store :: OrderedDataStore):SetAsync(tostring(player.UserId), math.floor(total))
	end)
	if ok and player.Parent then
		written[player] = total
	end
end

local function readTop()
	if not store then
		return
	end
	local ok, page = pcall(function()
		return (store :: OrderedDataStore):GetSortedAsync(false, TOP):GetCurrentPage()
	end)
	if not ok then
		return
	end
	local list = {}
	for _, item in page do
		local userId = tonumber(item.key)
		if userId then
			table.insert(list, { UserId = userId, Name = nameOf(userId), Value = item.value })
		end
	end
	global = list
end

local function shops()
	local list = {}
	for _, player in Players:GetPlayers() do
		local data = DataService:GetData(player)
		local plot = PlotService:GetPlot(player)
		if data and plot then
			table.insert(list, {
				UserId = player.UserId,
				Name = player.DisplayName,
				Value = data.Stats.TotalEarned,
				Stars = ShopScoreService:GetStars(player),
				Beauty = Furniture.ShopBeauty(plot:FindFirstChild("Furniture")),
				Likes = data.Stats.Likes,
			})
		end
	end
	table.sort(list, function(a, b)
		return a.Value > b.Value
	end)
	return list
end

-- ไปเที่ยวหน้าร้านคนอื่น (กลับร้านตัวเองได้เฉพาะตอนอยู่แถวร้านคนอื่น จะได้ไม่กลายเป็นทางลัดขนของ)
local function visit(player: Player, userId: any): (boolean, string)
	local target = type(userId) == "number" and Players:GetPlayerByUserId(userId)
	local plot = target and PlotService:GetPlot(target)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local data = DataService:GetData(player)
	if not target or not plot or not root or not humanoid or humanoid.Health <= 0 or not data then
		return false, "ไปร้านนี้ไม่ได้ตอนนี้"
	end
	if os.clock() - (lastVisit[player] or 0) < VISIT_COOLDOWN then
		return false, "เพิ่งย้ายที่ไป รอแป๊บนึง"
	end
	if humanoid.SeatPart then
		return false, "ลงจากรถก่อนนะ"
	end
	if #data.Cargo > 0 or #data.Deliveries > 0 then
		return false, "ยังมีของที่ต้องไปส่งอยู่ ส่งให้เสร็จก่อนนะ"
	end
	if target == player then
		local near = false
		for _, other in Players:GetPlayers() do
			local otherPlot = other ~= player and PlotService:GetPlot(other)
			if otherPlot and otherPlot.PrimaryPart and (otherPlot.PrimaryPart.Position - root.Position).Magnitude < NEAR_PLOT then
				near = true
			end
		end
		if not near then
			return false, "กลับร้านแบบนี้ได้ตอนอยู่ร้านคนอื่นเท่านั้น"
		end
	end
	local frame = ShopGrid.GetFrame(plot)
	if not frame then
		return false, "ไปร้านนี้ไม่ได้ตอนนี้"
	end
	lastVisit[player] = os.clock()
	local at = frame * Vector3.new(6, 4, -87)
	pcall(player.RequestStreamAroundAsync, player, at, 3);
	(character :: Model):PivotTo(CFrame.lookAt(at, at + frame.LookVector * -1))
	return true, if target == player then "กลับถึงร้านแล้ว" else ("ถึงร้านของ %s แล้ว กดถูกใจได้ที่ป้ายหน้าร้าน"):format(target.DisplayName)
end

function RankService:Start()
	local ok, result = pcall(function()
		return DataStoreService:GetOrderedDataStore(STORE_NAME)
	end)
	store = if ok and not DataService:IsMock() then result else nil

	local remote = getRemote("RemoteFunction", "RankAction") :: RemoteFunction
	remote.OnServerInvoke = function(player: Player, action: any, userId: any)
		if action == "Visit" then
			return visit(player, userId)
		end
		return { Shops = shops(), Global = global }
	end
	Players.PlayerRemoving:Connect(function(player)
		written[player] = nil
		lastVisit[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(5)
			for _, player in Players:GetPlayers() do
				local data = DataService:GetData(player)
				if data then
					write(player, data.Stats.TotalEarned)
				end
			end
			readTop()
			task.wait(WRITE_EVERY)
		end
	end)
end

return RankService
