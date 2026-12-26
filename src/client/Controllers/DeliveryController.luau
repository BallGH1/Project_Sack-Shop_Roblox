-- DeliveryController: หน้าต่างงานส่งของ (ปุ่ม "งานส่ง" หรือกด J) และหมุดบอกปลายทางกลางฉาก
--   ซ้าย = งานบนกระดาน 3 งาน กดรับแล้วเลือกเสื้อ · ขวา = งานที่กำลังไปส่ง
-- server ตัดสินทุกอย่าง (Remotes.DeliveryAction / DeliveryChanged)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")
local DeliveryConfig = require(Config:WaitForChild("DeliveryConfig"))
local Rarities = require(Config:WaitForChild("Rarities"))
local ShirtCategories = require(Config:WaitForChild("ShirtCategories"))
local UI = script.Parent.Parent:WaitForChild("UI")
local Kit = require(UI:WaitForChild("Kit"))
local ShirtCard = require(UI:WaitForChild("ShirtCard"))
local Theme = require(UI:WaitForChild("Theme"))
local HudController = require(script.Parent:WaitForChild("HudController"))
local NotificationController = require(script.Parent:WaitForChild("NotificationController"))

local player = Players.LocalPlayer
local CENTER = Enum.TextXAlignment.Center
local CARD_SCALE = 0.62

local DeliveryController = {}

local window
local state: any = nil
local receivedAt = 0
local picking: string? = nil -- กำลังเลือกเสื้อให้งานไหน
local orderPage: Frame
local activePage: Frame
local pickPage: Frame
local pickTitle: TextLabel
local pickList: ScrollingFrame
local refreshText: TextLabel
local riderText: TextLabel
local markers: { [string]: BillboardGui } = {}

local render: () -> ()

local function setState(view: any)
	if view then
		state = view
		receivedAt = os.clock()
		render()
	end
end

local function request(action: string, a: any?, b: any?)
	local ok, message, view = Kit.Invoke("DeliveryAction", action, a, b)
	if message then
		NotificationController:Show(message, if ok then "success" else "error")
	end
	if ok and action == "Accept" then
		picking = nil
	end
	setState(view)
end

local function clear(parent: Instance)
	for _, child in parent:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

-- "⚽ กีฬา  Rare ขึ้นไป  สภาพ 40%+"
local function wishText(order): (string, Color3)
	local category = ShirtCategories.Get(order.Category)
	local rarity = Rarities.ByName[order.Rarity]
	return ("%s %s"):format(if category then category.Icon else "👕", if category then category.Name else order.Category), if rarity then rarity.Color else Theme.Colors.Text
end

---------------------------------------------------------------------
-- การ์ดงาน
---------------------------------------------------------------------

local function orderCard(index: number, order)
	local place = DeliveryConfig.Places[order.Place]
	local card = Kit.Panel(orderPage, UDim2.fromOffset(0, (index - 1) * 138), UDim2.new(1, 0, 0, 130))
	Kit.Badge(card, UDim2.fromOffset(12, 12), 46, place.Icon, Theme.Colors.PanelLighter)
	Theme.Text(card, { Position = UDim2.fromOffset(68, 10), Size = UDim2.new(1, -210, 0, 26), Font = Theme.Fonts.Title, TextSize = 19, TextTruncate = Enum.TextTruncate.AtEnd, Text = order.Person })
	Theme.Text(card, {
		Position = UDim2.fromOffset(68, 36),
		Size = UDim2.new(1, -210, 0, 22),
		TextSize = 15,
		TextColor3 = Theme.Colors.Muted,
		Text = ("%s  ห่าง %d ม."):format(place.Name, order.Distance // 3),
	})
	local wish, color = wishText(order)
	Theme.Text(card, { Position = UDim2.fromOffset(14, 66), Size = UDim2.new(1, -180, 0, 26), TextSize = 18, Text = "อยากได้ " .. wish })
	Theme.Text(card, {
		Position = UDim2.fromOffset(14, 94),
		Size = UDim2.new(1, -180, 0, 24),
		TextSize = 16,
		TextColor3 = Theme.Ink(color),
		Text = ("%s ขึ้นไป  สภาพ %d%% ขึ้นไป"):format(order.Rarity, order.Condition),
	})
	Theme.Text(card, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -14, 0, 14),
		Size = UDim2.fromOffset(150, 34),
		TextXAlignment = CENTER,
		Font = Theme.Fonts.Title,
		TextSize = 26,
		TextColor3 = Theme.Colors.Money,
		Text = Theme.FormatMoney(order.Pay),
	})
	local count = #order.Matches
	local button = Theme.Button(card, if count > 0 then ("เลือกเสื้อ (%d)"):format(count) else "ยังไม่มีเสื้อ", if count > 0 then "success" else "secondary", UDim2.fromOffset(150, 46))
	button.AnchorPoint = Vector2.new(1, 1)
	button.Position = UDim2.new(1, -14, 1, -12)
	button.TextSize = 18
	button.Activated:Connect(function()
		if count > 0 then
			picking = order.Id
			render()
		else
			NotificationController:Show("ยังไม่มีเสื้อที่ตรงกับงานนี้ในคลัง (ตัวที่แขวนขายอยู่ต้องเก็บกลับก่อน)", "info")
		end
	end)
end

local function activeCard(index: number, order)
	local place = DeliveryConfig.Places[order.Place]
	local card = Kit.Panel(activePage, UDim2.fromOffset(0, 34 + (index - 1) * 126), UDim2.new(1, 0, 0, 118))
	Theme.Text(card, { Position = UDim2.fromOffset(14, 8), Size = UDim2.new(1, -28, 0, 26), Font = Theme.Fonts.Title, TextSize = 18, TextTruncate = Enum.TextTruncate.AtEnd, Text = place.Icon .. " " .. place.Name })
	Theme.Text(card, { Position = UDim2.fromOffset(14, 34), Size = UDim2.new(1, -28, 0, 22), TextSize = 14, TextColor3 = Theme.Colors.Muted, TextTruncate = Enum.TextTruncate.AtEnd, Text = order.ShirtName })
	Theme.Text(card, {
		Position = UDim2.fromOffset(14, 60),
		Size = UDim2.new(1, -120, 0, 24),
		TextSize = 18,
		TextColor3 = Theme.Colors.Money,
		Text = Theme.FormatMoney(order.Pay),
	})
	Theme.Text(card, {
		Position = UDim2.fromOffset(14, 86),
		Size = UDim2.new(1, -120, 0, 22),
		TextSize = 15,
		TextColor3 = if order.Bonus > 0 then Theme.Colors.Accent else Theme.Colors.Muted,
		Text = if order.Bonus > 0 then "ส่งไว +" .. Theme.FormatMoney(order.Bonus) else "ส่งเมื่อไหร่ก็ได้",
	})
	local button = Theme.Button(card, "ยกเลิก", "secondary", UDim2.fromOffset(86, 38))
	button.AnchorPoint = Vector2.new(1, 1)
	button.Position = UDim2.new(1, -12, 1, -12)
	button.TextSize = 16
	button.Activated:Connect(function()
		request("Cancel", order.Id)
	end)
end

---------------------------------------------------------------------
-- หมุดปลายทาง (ลอยอยู่กลางฉาก เห็นทะลุตึก)
---------------------------------------------------------------------

local function updateMarkers()
	local wanted = {}
	for _, order in if state then state.Active else {} do
		wanted[order.Id] = order
	end
	for id, marker in markers do
		if not wanted[id] then
			marker.Parent:Destroy()
			markers[id] = nil
		end
	end
	for id, order in wanted do
		if not markers[id] then
			local place = DeliveryConfig.Places[order.Place]
			local anchor = Instance.new("Part")
			anchor.Name = "DeliveryMarker"
			anchor.Anchored = true
			anchor.CanCollide, anchor.CanQuery, anchor.CanTouch = false, false, false
			anchor.Transparency = 1
			anchor.Size = Vector3.one
			anchor.Position = place.Position + Vector3.new(0, 14, 0)
			anchor.Parent = workspace
			local gui = Instance.new("BillboardGui")
			gui.Size = UDim2.fromOffset(150, 62)
			gui.AlwaysOnTop = true
			gui.LightInfluence = 0
			gui.Parent = anchor
			local pill = Kit.Panel(gui, UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), Theme.Colors.Panel, 16)
			pill.BackgroundTransparency = 0.12
			Theme.Stroke(pill, Theme.Colors.Accent, 2)
			Theme.Text(pill, { Name = "Title", Position = UDim2.fromOffset(6, 5), Size = UDim2.new(1, -12, 0, 26), TextXAlignment = CENTER, TextSize = 16, TextTruncate = Enum.TextTruncate.AtEnd, Text = place.Icon .. " " .. place.Name })
			Theme.Text(pill, { Name = "Info", Position = UDim2.fromOffset(6, 31), Size = UDim2.new(1, -12, 0, 24), TextXAlignment = CENTER, TextSize = 16, TextColor3 = Theme.Colors.Money, Text = "" })
			markers[id] = gui
		end
	end
end

-- โบนัสความไวตอนนี้ (คิดเองให้ตัวเลขเดินทุกวินาที server คิดจริงตอนส่งมอบ)
local function bonusNow(order): number
	if not order.Elapsed then
		return 0
	end
	local par = DeliveryConfig.ParBase + order.Distance / DeliveryConfig.ParSpeed
	local ratio = (order.Elapsed + os.clock() - receivedAt) / par
	local rate = DeliveryConfig.FastBonus * math.clamp((DeliveryConfig.SlowAfter - ratio) / (DeliveryConfig.SlowAfter - 1), 0, 1)
	return math.round(order.Pay * rate)
end

local function tickMarkers()
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	for _, order in if state then state.Active else {} do
		local marker = markers[order.Id]
		local pill = marker and marker:FindFirstChildOfClass("Frame")
		if pill then
			local distance = if root then (root.Position - DeliveryConfig.Places[order.Place].Position).Magnitude else 0
			local bonus = bonusNow(order);
			(pill :: any).Info.Text = ("%d ม.  %s"):format(distance // 3, Theme.FormatMoney(order.Pay + bonus))
			marker.Enabled = not player:GetAttribute("InMenu")
		end
	end
end

---------------------------------------------------------------------
-- วาดหน้าต่าง
---------------------------------------------------------------------

function render()
	updateMarkers()
	if not window or not window:IsOpen() or not state then
		return
	end
	local order = nil
	for _, o in state.Orders do
		if o.Id == picking then
			order = o
		end
	end
	if not order then
		picking = nil
	end
	pickPage.Visible = order ~= nil
	orderPage.Visible = order == nil
	if order then
		pickTitle.Text = ("เลือกเสื้อให้ %s  จ่าย %s"):format(order.Person, Theme.FormatMoney(order.Pay))
		clear(pickList)
		for index, shirt in order.Matches do
			local holder = Instance.new("TextButton")
			holder.Text = ""
			holder.BackgroundTransparency = 1
			holder.LayoutOrder = index
			holder.Parent = pickList
			local card = ShirtCard.Create(shirt)
			local scale = Instance.new("UIScale")
			scale.Scale = CARD_SCALE
			scale.Parent = card
			card.Parent = holder
			holder.Activated:Connect(function()
				request("Accept", order.Id, shirt.Id)
			end)
		end
	else
		clear(orderPage)
		for index, o in state.Orders do
			orderCard(index, o)
		end
		if #state.Orders == 0 then
			Theme.Text(orderPage, { Size = UDim2.new(1, 0, 0, 60), TextXAlignment = CENTER, TextSize = 18, TextColor3 = Theme.Colors.Muted, Text = "งานหมดกระดานแล้ว เดี๋ยวมีมาใหม่" })
		end
	end
	clear(activePage)
	Theme.Text(activePage, {
		Size = UDim2.new(1, 0, 0, 26),
		TextSize = 17,
		TextColor3 = Theme.Colors.AccentDark,
		Text = ("กำลังไปส่ง %d/%d"):format(#state.Active, DeliveryConfig.MaxCarry),
	})
	for index, o in state.Active do
		activeCard(index, o)
	end
	if #state.Active == 0 then
		local hint = Theme.Text(activePage, {
			Position = UDim2.fromOffset(0, 34),
			Size = UDim2.new(1, 0, 0, 110),
			TextSize = 16,
			TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top,
			Font = Theme.Fonts.Body,
			TextColor3 = Theme.Colors.Muted,
			Text = "รับงานจากฝั่งซ้าย แล้วขับไปส่งตามป้ายบอกทาง ยิ่งส่งไวยิ่งได้เงินเพิ่ม ส่งช้าไม่โดนหัก",
		})
		hint.LineHeight = 1.15
	end
	riderText.Text = if state.Rider == "Busy"
		then "🛵 ไรเดอร์กำลังไปส่งของ"
		elseif state.Rider == "Ready" then "🛵 ไรเดอร์รองานที่ตรงกับเสื้อในคลัง"
		elseif state.Rider == "Off" then "🛵 ไรเดอร์พักอยู่"
		else "จ้างไรเดอร์มาช่วยส่งได้ที่ปุ่มจัดการร้าน"
end

local function buildWindow(gui: ScreenGui)
	window = Theme.Window(gui, {
		Name = "DeliveryWindow",
		Title = "งานส่งของ",
		Subtitle = "คนทั้งเมืองสั่งเสื้อ จ่ายดีกว่าหน้าร้าน",
		Glyph = "Box",
		GlyphColor = Color3.fromRGB(170, 116, 72),
		MaxSize = Vector2.new(860, 560),
	})
	local left = Instance.new("Frame")
	left.Size = UDim2.new(0.62, -8, 1, 0)
	left.BackgroundTransparency = 1
	left.Parent = window.Body
	refreshText = Theme.Text(left, { Size = UDim2.new(1, 0, 0, 26), TextSize = 16, TextColor3 = Theme.Colors.AccentDark, Text = "" })
	orderPage = Instance.new("Frame")
	orderPage.Position = UDim2.fromOffset(0, 34)
	orderPage.Size = UDim2.new(1, 0, 1, -34)
	orderPage.BackgroundTransparency = 1
	orderPage.Parent = left

	pickPage = Instance.new("Frame")
	pickPage.Position = UDim2.fromOffset(0, 34)
	pickPage.Size = UDim2.new(1, 0, 1, -34)
	pickPage.BackgroundTransparency = 1
	pickPage.Visible = false
	pickPage.Parent = left
	pickTitle = Theme.Text(pickPage, { Size = UDim2.new(1, -110, 0, 38), TextSize = 17, TextTruncate = Enum.TextTruncate.AtEnd, Text = "" })
	local back = Theme.Button(pickPage, "กลับ", "secondary", UDim2.fromOffset(100, 38))
	back.AnchorPoint = Vector2.new(1, 0)
	back.Position = UDim2.fromScale(1, 0)
	back.Activated:Connect(function()
		picking = nil
		render()
	end)
	pickList = Theme.Scroll(pickPage)
	pickList.Position = UDim2.fromOffset(0, 46)
	pickList.Size = UDim2.new(1, 0, 1, -46)
	pickList.AutomaticCanvasSize = Enum.AutomaticSize.Y
	pickList.CanvasSize = UDim2.new()
	local layout = Instance.new("UIGridLayout")
	layout.CellSize = UDim2.fromOffset(math.ceil(ShirtCard.Size.X * CARD_SCALE), math.ceil(ShirtCard.Size.Y * CARD_SCALE))
	layout.CellPadding = UDim2.fromOffset(8, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = pickList

	activePage = Instance.new("Frame")
	activePage.AnchorPoint = Vector2.new(1, 0)
	activePage.Position = UDim2.fromScale(1, 0)
	activePage.Size = UDim2.new(0.38, -8, 1, -34)
	activePage.BackgroundTransparency = 1
	activePage.Parent = window.Body
	riderText = Theme.Text(window.Body, {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.fromScale(1, 1),
		Size = UDim2.new(0.38, -8, 0, 28),
		TextSize = 14,
		TextColor3 = Theme.Colors.Muted,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Text = "",
	})
end

function DeliveryController:Open()
	window:Open()
end

function DeliveryController:Start()
	local gui = Instance.new("ScreenGui")
	gui.Name = "DeliveryGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 12
	gui.Parent = player:WaitForChild("PlayerGui")
	buildWindow(gui)

	local _, setActive = HudController:AddButton(4, "Delivery", "งานส่ง", Enum.KeyCode.J, Color3.fromRGB(170, 116, 72), function()
		window:Toggle()
	end)
	local token = 0
	window.Opened:Connect(function()
		setActive(true)
		token += 1
		local mine = token
		while window:IsOpen() and mine == token do
			-- เลือกเสื้ออยู่ไม่ต้องวาดใหม่ (รายการจะได้ไม่เด้งกลับบนสุด)
			if not picking then
				request("Get")
			end
			task.wait(3)
		end
	end)
	window.Closed:Connect(function()
		setActive(false)
		picking = nil
	end)

	local changed = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("DeliveryChanged") :: RemoteEvent
	changed.OnClientEvent:Connect(setState)
	task.spawn(function()
		while true do
			if state then
				tickMarkers()
				refreshText.Text = "งานชุดใหม่ในอีก " .. Kit.Clock(state.RefreshIn - (os.clock() - receivedAt))
			end
			task.wait(0.25)
		end
	end)
	-- ปุ่มส่งของของคนอื่นไม่ต้องขึ้นให้เห็น
	local npcs = workspace:WaitForChild("NPCs", 60)
	if npcs then
		local function hide(d: Instance)
			if d:IsA("ProximityPrompt") and d.Name == "HandOver" and d:GetAttribute("OwnerUserId") ~= player.UserId then
				d.Enabled = false
			end
		end
		npcs.DescendantAdded:Connect(hide)
		for _, d in npcs:GetDescendants() do
			hide(d)
		end
	end
end

return DeliveryController
