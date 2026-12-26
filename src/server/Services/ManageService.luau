-- ManageService: หน้าต่าง "จัดการร้าน" ฝั่ง server
--   จ้าง/อัปพนักงาน (ตัวพนักงานอยู่ใน StaffService) · ซื้อโฆษณา · เปิด/ปิดร้าน · สรุปยอดขายรอบนี้
-- Remotes.ManageAction (RemoteFunction) คืน (สำเร็จ?, ข้อความ?, ข้อมูลล่าสุด)
--   ("Get") ("Hire", roleId) ("Toggle", roleId) ("Order", { Role, Order, Value }) ("Spot", { Role, Clear? }) ("BuyAd", id) ("Open", boolean)
-- หน้าร้านมีป้ายเปิด/ปิดตั้งริมทางเท้า เจ้าของกดสลับได้ คนอื่นกดถูกใจร้านได้

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local StaffConfig = require(ReplicatedStorage.Shared.Config.StaffConfig)
local ShopGrid = require(ReplicatedStorage.Shared.Building.ShopGrid)
local DataService = require(script.Parent.DataService)
local PlotService = require(script.Parent.PlotService)
local LedgerService = require(script.Parent.LedgerService)
local StaffService = require(script.Parent.StaffService)
local StockService = require(script.Parent.StockService)
local DeliveryService = require(script.Parent.DeliveryService)
local GameEvents = require(script.Parent.Parent.Modules.GameEvents)
local Notify = require(script.Parent.Parent.Modules.Notify)
local formatMoney = require(script.Parent.Parent.Modules.Money)
local getRemote = require(script.Parent.Parent.Modules.Remote)

local ManageService = {}

local lastAction: { [Player]: number } = {}
local signs: { [Model]: Model } = {}
local liked: { [Player]: { [number]: boolean } } = {} -- กดถูกใจร้านไหนไปแล้ว (รอบนี้)

---------------------------------------------------------------------
-- ป้ายเปิด/ปิดหน้าร้าน
---------------------------------------------------------------------

local OPEN, CLOSED = Color3.fromRGB(72, 160, 92), Color3.fromRGB(190, 70, 62)

local function makeSign(plot: Model): Model?
	local frame = ShopGrid.GetFrame(plot)
	if not frame then
		return nil
	end
	local model = Instance.new("Model")
	model.Name = "OpenSign"
	local function part(size: Vector3, offset: CFrame, color: Color3, material: Enum.Material): Part
		local p = Instance.new("Part")
		p.Size = size
		p.CFrame = frame * CFrame.new(-3.5, 0.4, -82) * offset
		p.Color = color
		p.Material = material
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Parent = model
		return p
	end
	local wood = Color3.fromRGB(120, 84, 56)
	local board = part(Vector3.new(3.2, 2, 0.2), CFrame.new(0, 2.3, 0), OPEN, Enum.Material.SmoothPlastic)
	board.Name = "Board"
	part(Vector3.new(3.6, 2.4, 0.14), CFrame.new(0, 2.3, 0.08), wood, Enum.Material.Wood)
	for _, x in { -1.4, 1.4 } do
		part(Vector3.new(0.24, 1.4, 0.24), CFrame.new(x, 0.5, 0.08), wood, Enum.Material.Wood)
	end
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 50
	gui.Parent = board
	local label = Instance.new("TextLabel")
	label.Name = "Text"
	label.Size = UDim2.fromScale(0.9, 0.8)
	label.Position = UDim2.fromScale(0.05, 0.1)
	label.BackgroundTransparency = 1
	label.TextScaled = true
	label.Font = Enum.Font.GothamBlack
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Parent = gui
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "SignPrompt"
	prompt.ObjectText = "ป้ายหน้าร้าน"
	prompt.HoldDuration = 0.4
	prompt.MaxActivationDistance = 8
	prompt.RequiresLineOfSight = false
	prompt.Parent = board
	model.PrimaryPart = board
	model.Parent = plot
	return model
end

local function refreshSign(player: Player)
	local plot = PlotService:GetPlot(player)
	local sign = plot and signs[plot]
	local board = sign and sign.PrimaryPart
	if not board then
		return
	end
	local closed = player:GetAttribute("ShopClosed") == true
	board.Color = if closed then CLOSED else OPEN;
	(board :: any).SurfaceGui.Text.Text = if closed then "ปิด" else "เปิด";
	(board :: any).SignPrompt.ActionText = if closed then "เปิดร้าน" else "ปิดร้าน / ถูกใจร้าน"
end

local function setOpen(player: Player, open: boolean): string
	player:SetAttribute("ShopClosed", if open then nil else true)
	refreshSign(player)
	return if open then "เปิดร้านแล้ว" else "ปิดร้านแล้ว คนที่อยู่ในร้านยังซื้อต่อได้"
end

local function like(visitor: Player, owner: Player)
	liked[visitor] = liked[visitor] or {}
	if liked[visitor][owner.UserId] then
		Notify(visitor, "ถูกใจร้านนี้ไปแล้ว", "info")
		return
	end
	local data = DataService:GetData(owner)
	if data then
		liked[visitor][owner.UserId] = true
		data.Stats.Likes += 1
		owner:SetAttribute("ShopLikes", data.Stats.Likes)
		Notify(visitor, "ถูกใจร้านของ " .. owner.DisplayName .. " แล้ว", "success")
		Notify(owner, visitor.DisplayName .. " ถูกใจร้านของคุณ ❤️", "success")
	end
end

local function onPlotAssigned(player: Player, plot: Model)
	local sign = makeSign(plot)
	if not sign then
		return
	end
	signs[plot] = sign
	refreshSign(player);
	(sign.PrimaryPart :: any).SignPrompt.Triggered:Connect(function(who)
		if who == player then
			Notify(player, setOpen(player, player:GetAttribute("ShopClosed") == true), "info")
		else
			like(who, player)
		end
	end)
end

---------------------------------------------------------------------
-- ข้อมูลและคำสั่ง
---------------------------------------------------------------------

local function snapshot(player: Player, data)
	local staff, orders = {}, {}
	local status = StaffService:GetStatus(player) :: { [string]: any }
	status.Rider = DeliveryService:GetRiderStatus(player)
	for _, role in StaffConfig.Roles do
		local entry = data.Staff[role.Id]
		if entry then
			local now = status[role.Id]
			staff[role.Id] = {
				Level = entry.Level,
				Off = entry.Off == true,
				Spot = entry.Spot ~= nil,
				Status = if now then now.Text elseif entry.Off then "พักอยู่ที่บ้าน" else "กำลังเดินมาที่ร้าน",
				Stuck = now ~= nil and now.Stuck,
			}
		end
		orders[role.Id] = {}
		for _, order in role.Orders do
			orders[role.Id][order.Id] = StaffConfig.Order(data.StaffSettings, role.Id, order.Id)
		end
	end
	return {
		Staff = staff,
		Orders = orders,
		StockRoom = StockService:HasRoom(player),
		Ad = if data.Ad.EndsAt > os.time() then { Id = data.Ad.Id, Left = data.Ad.EndsAt - os.time() } else nil,
		Open = not player:GetAttribute("ShopClosed"),
		RushStored = data.RushStored,
		Book = LedgerService:GetSession(player),
		Stats = data.Stats,
	}
end

local function hire(player: Player, data, roleId: any): (boolean, string)
	local role = StaffConfig.Get(roleId)
	if not role then
		return false, "ไม่รู้จักตำแหน่งนี้"
	end
	local current = data.Staff[role.Id]
	local level = (if current then current.Level else 0) + 1
	if level > StaffConfig.MaxLevel then
		return false, role.Name .. "เลเวลเต็มแล้ว"
	end
	local price = StaffConfig.PriceOf(role, level)
	if not DataService:TrySpend(player, price, if level == 1 then "HireStaff" else "UpgradeStaff") then
		return false, "เงินไม่พอ! ต้องใช้ " .. formatMoney(price)
	end
	if current then
		current.Level = level
	else
		data.Staff[role.Id] = { Level = level }
	end
	StaffService:Refresh(player)
	GameEvents.Fire(player, "Hired", { Role = role.Id, Level = level, Price = price })
	return true, if level == 1 then role.Name .. "มาเริ่มงานแล้ว!" else ("%sขึ้นเลเวล %d แล้ว"):format(role.Name, level)
end

local function buyAd(player: Player, data, adId: any): (boolean, string)
	if data.Ad.EndsAt > os.time() then
		return false, "มีโฆษณาอยู่แล้ว รอให้หมดก่อนค่อยซื้อใหม่"
	end
	for _, ad in StaffConfig.Ads do
		if ad.Id == adId then
			if not DataService:TrySpend(player, ad.Price, "BuyAd") then
				return false, "เงินไม่พอ! ต้องใช้ " .. formatMoney(ad.Price)
			end
			data.Ad = { Id = ad.Id, EndsAt = os.time() + StaffConfig.AdDuration }
			GameEvents.Fire(player, "AdBought", { Id = ad.Id, Price = ad.Price })
			return true, ("ลง%sแล้ว คนเดินเข้าง่ายขึ้น %d นาที"):format(ad.Name, StaffConfig.AdDuration // 60)
		end
	end
	return false, "ไม่รู้จักโฆษณานี้"
end

local function act(player: Player, data, action: any, value: any): (boolean, string?)
	if action == "Get" then
		return true, nil
	elseif action == "Hire" then
		return hire(player, data, value)
	elseif action == "BuyAd" then
		return buyAd(player, data, value)
	elseif action == "Open" then
		return true, setOpen(player, value == true)
	elseif action == "Toggle" then
		local role = StaffConfig.Get(value)
		local entry = role and data.Staff[role.Id]
		if not role or not entry then
			return false, "ยังไม่ได้จ้างคนนี้"
		end
		entry.Off = if entry.Off then nil else true
		StaffService:Refresh(player)
		return true, if entry.Off then role.Name .. "กำลังกลับไปพัก" else role.Name .. "กำลังมาทำงาน"
	elseif action == "Order" and type(value) == "table" then
		if StaffConfig.IsChoice(value.Role, value.Order, value.Value) then
			local mine = data.StaffSettings[value.Role]
			if type(mine) ~= "table" then
				mine = {}
				data.StaffSettings[value.Role] = mine
			end
			mine[value.Order] = value.Value
			return true, nil
		end
	elseif action == "Spot" and type(value) == "table" then
		return StaffService:SetSpot(player, value.Role, value.Clear == true)
	end
	return false, "คำสั่งไม่ถูกต้อง"
end

function ManageService:Start()
	local remote = getRemote("RemoteFunction", "ManageAction") :: RemoteFunction
	remote.OnServerInvoke = function(player: Player, action: any, value: any)
		local data = DataService:GetData(player)
		if not data or not PlotService:GetPlot(player) then
			return false, "ยังโหลดข้อมูลไม่เสร็จ"
		end
		if action ~= "Get" then
			local now = os.clock()
			if now - (lastAction[player] or 0) < 0.25 then
				return false, "กดเร็วเกินไป", snapshot(player, data)
			end
			lastAction[player] = now
		end
		local ok, message = act(player, data, action, value)
		return ok, message, snapshot(player, data)
	end
	PlotService.PlotAssigned:Connect(onPlotAssigned)
	PlotService.PlotReleased:Connect(function(player, plot)
		if signs[plot] then
			signs[plot]:Destroy()
			signs[plot] = nil
		end
		player:SetAttribute("ShopClosed", nil)
	end)
	DataService.ProfileLoaded:Connect(function(player)
		local data = DataService:GetData(player)
		player:SetAttribute("ShopLikes", if data then data.Stats.Likes else 0)
	end)
	Players.PlayerRemoving:Connect(function(player)
		lastAction[player] = nil
		liked[player] = nil
	end)
end

return ManageService
