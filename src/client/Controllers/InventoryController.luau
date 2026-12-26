-- InventoryController: หน้าต่าง "คลังเสื้อ" + "อัตราสุ่ม" (ปุ่มอยู่แถบซ้ายของ HudController)
--   คลังเสื้อ : ขอรายการจาก server (Remotes.GetInventory) แล้วแสดงเป็นการ์ด กรองตาม rarity ได้
--              กดการ์ด → แผงรายละเอียด (UI/ShirtDetail: เสื้อ 3D หมุนได้ + ตำหนิ + ราคา) ขึ้นด้านขวาของหน้าต่าง
--   อัตราสุ่ม : อ่านจาก SackTypes (เปิดเผยอัตราตามกฎ Roblox)

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")
local ShirtRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("ShirtRules"))
local GameConfig = require(Config:WaitForChild("GameConfig"))
local Rarities = require(Config:WaitForChild("Rarities"))
local SackTypes = require(Config:WaitForChild("SackTypes"))
local UI = script.Parent.Parent:WaitForChild("UI")
local ShirtCard = require(UI:WaitForChild("ShirtCard"))
local ShirtDetail = require(UI:WaitForChild("ShirtDetail"))
local Theme = require(UI:WaitForChild("Theme"))
local HudController = require(script.Parent:WaitForChild("HudController"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local InventoryController = {}

local gui: ScreenGui
local inventoryWindow
local dropRateWindow
local grid: ScrollingFrame
local filterBar: Frame
local capacityFill: Frame
local emptyLabel: TextLabel
local loading = false
local lastResult = nil
local currentFilter = "All"
local detail
local selectedId: string? = nil
local selectionStrokes: { [string]: UIStroke } = {}

---------------------------------------------------------------------
-- คลังเสื้อ
---------------------------------------------------------------------

local function renderGrid()
	for _, child in grid:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	if not lastResult then
		return
	end

	local shirts = {}
	for _, shirt in lastResult.Shirts do
		if currentFilter == "All" or shirt.Rarity == currentFilter then
			table.insert(shirts, shirt)
		end
	end
	ShirtCard.Sort(shirts)

	emptyLabel.Visible = #shirts == 0
	emptyLabel.Text = if #lastResult.Shirts == 0
		then "ยังไม่มีเสื้อ\nไปซื้อกระสอบที่โกดังก่อน"
		else "ไม่มีเสื้อระดับนี้"
	table.clear(selectionStrokes)
	for index, shirt in shirts do
		local card = ShirtCard.Create(shirt)
		card.LayoutOrder = index
		card.Parent = grid

		-- กรอบเข้มของการ์ดที่เลือกอยู่
		local ring = Instance.new("Frame")
		ring.Name = "Selection"
		ring.Size = UDim2.fromScale(1, 1)
		ring.BackgroundTransparency = 1
		ring.ZIndex = 9
		ring.Parent = card
		local ringCorner = Instance.new("UICorner")
		ringCorner.CornerRadius = UDim.new(0.065, 0)
		ringCorner.Parent = ring
		local ringStroke = Instance.new("UIStroke")
		ringStroke.Color = Theme.Colors.Edge
		ringStroke.Thickness = 4
		ringStroke.Enabled = shirt.Id == selectedId
		ringStroke.Parent = ring
		selectionStrokes[shirt.Id] = ringStroke

		local click = Instance.new("TextButton")
		click.Name = "Open"
		click.Size = UDim2.fromScale(1, 1)
		click.BackgroundTransparency = 1
		click.Text = ""
		click.ZIndex = 10
		click.Parent = card
		Theme.AttachHover(click)
		click.Activated:Connect(function()
			selectedId = shirt.Id
			for id, stroke in selectionStrokes do
				stroke.Enabled = id == selectedId
			end
			inventoryWindow:SetSideWidth(ShirtDetail.Width + 14)
			detail:Show(shirt)
		end)
	end
end

local function refreshInventory()
	if loading then
		return
	end
	loading = true
	inventoryWindow.SubtitleLabel.Text = "กำลังโหลด..."

	local remote = Remotes:WaitForChild("GetInventory") :: RemoteFunction
	local result
	for _ = 1, 3 do
		local ok, response = pcall(remote.InvokeServer, remote)
		if ok and response then
			result = response
			break
		end
		task.wait(0.4)
	end
	loading = false

	if not result then
		inventoryWindow.SubtitleLabel.Text = "โหลดไม่สำเร็จ ลองเปิดใหม่อีกครั้ง"
		return
	end
	lastResult = result
	local count, capacity = #result.Shirts, result.Capacity
	inventoryWindow.SubtitleLabel.Text = ("เสื้อ %d / %d ตัว"):format(count, capacity)
	capacityFill.Size = UDim2.fromScale(math.clamp(count / math.max(capacity, 1), 0, 1), 1)
	capacityFill.BackgroundColor3 = if count >= capacity then Theme.Colors.Danger else Theme.Colors.Accent
	if detail:IsOpen() then
		local current = nil
		for _, shirt in result.Shirts do
			if shirt.Id == selectedId then
				current = shirt
			end
		end
		if current then
			detail:Show(current)
		else
			detail:Hide()
		end
	end
	renderGrid()
end

local function buildInventoryWindow()
	inventoryWindow = Theme.Window(gui, {
		Name = "InventoryWindow",
		Title = "คลังเสื้อ",
		Glyph = "Shirt",
		GlyphColor = Color3.fromRGB(226, 132, 58),
		Subtitle = "",
	})
	local body = inventoryWindow.Body

	-- แถบความจุ
	local bar = Instance.new("Frame")
	bar.Size = UDim2.new(1, 0, 0, 8)
	bar.BackgroundColor3 = Theme.Colors.PanelLighter
	bar.Parent = body
	Theme.Corner(bar, 4)
	capacityFill = Instance.new("Frame")
	capacityFill.Size = UDim2.fromScale(0, 1)
	capacityFill.BackgroundColor3 = Theme.Colors.Accent
	capacityFill.Parent = bar
	Theme.Corner(capacityFill, 4)

	-- ปุ่มกรองตาม rarity
	filterBar = Instance.new("Frame")
	filterBar.Position = UDim2.fromOffset(0, 18)
	filterBar.Size = UDim2.new(1, 0, 0, 30)
	filterBar.BackgroundTransparency = 1
	filterBar.Parent = body
	local row = Instance.new("UIListLayout")
	row.FillDirection = Enum.FillDirection.Horizontal
	row.Padding = UDim.new(0, 6)
	row.SortOrder = Enum.SortOrder.LayoutOrder
	row.Parent = filterBar

	local filterButtons = {}
	local function addFilter(order: number, key: string, label: string, color: Color3)
		-- ชิปครีม: จุดสีตามระดับ + ชื่อ อันที่เลือกเป็นสีของระดับนั้นเต็มชิป
		local button = Instance.new("TextButton")
		button.LayoutOrder = order
		button.AutoButtonColor = false
		button.AutomaticSize = Enum.AutomaticSize.X
		button.Size = UDim2.fromOffset(0, 32)
		button.BackgroundColor3 = Theme.Colors.CreamTop
		button.Text = ""
		button.Parent = filterBar
		Theme.Corner(button, 16)
		Theme.Padding(button, 0, 12)
		local content = Instance.new("UIListLayout")
		content.FillDirection = Enum.FillDirection.Horizontal
		content.VerticalAlignment = Enum.VerticalAlignment.Center
		content.SortOrder = Enum.SortOrder.LayoutOrder
		content.Padding = UDim.new(0, 6)
		content.Parent = button
		if key ~= "All" then
			local dot = Instance.new("Frame")
			dot.Size = UDim2.fromOffset(12, 12)
			dot.BackgroundColor3 = color
			dot.Parent = button
			Theme.Corner(dot, 6)
			Theme.Stroke(dot, Theme.Colors.CreamTop, 1.5)
		end
		local text = Theme.Text(button, {
			LayoutOrder = 2,
			Size = UDim2.new(0, 0, 1, 0),
			AutomaticSize = Enum.AutomaticSize.X,
			TextSize = 14,
			Text = label,
		})
		Theme.Stroke(button, Theme.Colors.Stroke, 1.5)
		Theme.AttachHover(button)
		filterButtons[key] = function(active: boolean)
			button.BackgroundColor3 = if active then color:Lerp(Theme.Colors.Edge, 0.35) else Theme.Colors.CreamTop
			text.TextColor3 = if active then Color3.new(1, 1, 1) else Theme.Colors.Text
		end
		button.Activated:Connect(function()
			currentFilter = key
			for k, paint in filterButtons do
				paint(k == key)
			end
			renderGrid()
		end)
	end
	addFilter(0, "All", "ทั้งหมด", Theme.Colors.Text)
	for i, rarity in Rarities.List do
		addFilter(i, rarity.Name, rarity.Name, rarity.Color)
	end
	local odds = Theme.Button(body, "", "secondary", UDim2.fromOffset(136, 36))
	odds.AnchorPoint = Vector2.new(1, 0)
	odds.Position = UDim2.new(1, -4, 0, 16)
	odds.TextSize = 15
	Theme.ButtonIcon(odds, "Dice", "อัตราสุ่ม", 20)
	odds.Activated:Connect(function()
		inventoryWindow:Close()
		dropRateWindow:Open()
	end)
	filterButtons.All(true)

	local holder = Instance.new("Frame")
	holder.Position = UDim2.fromOffset(0, 58)
	holder.Size = UDim2.new(1, 0, 1, -58)
	holder.BackgroundTransparency = 1
	holder.Parent = body
	grid = Theme.Scroll(holder)
	local layout = Instance.new("UIGridLayout")
	layout.CellSize = UDim2.fromOffset(ShirtCard.Size.X, ShirtCard.Size.Y)
	layout.CellPadding = UDim2.fromOffset(12, 12)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = grid
	Theme.Padding(grid, 4)
	emptyLabel = Theme.Text(holder, {
		Size = UDim2.new(1, 0, 0, 120),
		Position = UDim2.fromOffset(0, 30),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = Theme.Colors.Muted,
		TextSize = 20,
		TextWrapped = true,
		Visible = false,
		Text = "",
	})

	inventoryWindow.Opened:Connect(refreshInventory)

	-- แผงรายละเอียดเสื้อ: ติดด้านขวาของหน้าต่างคลัง (ย่อ/ขยายไปพร้อมหน้าต่าง)
	detail = ShirtDetail.new(inventoryWindow.Frame)
	detail.Frame.Position = UDim2.new(1, 14, 0, 0)
	detail.Closed:Connect(function()
		selectedId = nil
		for _, stroke in selectionStrokes do
			stroke.Enabled = false
		end
		inventoryWindow:SetSideWidth(0)
	end)
	inventoryWindow.Closed:Connect(function()
		detail:Hide()
	end)
end

---------------------------------------------------------------------
-- อัตราสุ่ม
---------------------------------------------------------------------

local function buildDropRateWindow()
	dropRateWindow = Theme.Window(gui, {
		Name = "DropRateWindow",
		Title = "อัตราสุ่มของกระสอบ",
		Glyph = "Dice",
		GlyphColor = Color3.fromRGB(122, 94, 190),
		Subtitle = "โอกาสได้เสื้อแต่ละระดับต่อ 1 ตัว",
	})
	local scroll = Theme.Scroll(dropRateWindow.Body)
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 10)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = scroll
	Theme.Padding(scroll, 2, 4)

	-- กันดวงซวย: บอกเงื่อนไขให้ชัดในหน้าเดียวกับอัตราสุ่ม
	Theme.Text(scroll, {
		LayoutOrder = 0,
		Size = UDim2.new(1, -8, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y, -- จอแคบตัดเป็นหลายบรรทัด
		TextWrapped = true,
		TextSize = 15,
		TextColor3 = Theme.Colors.Muted,
		Text = ("กันดวงซวย: เปิดกระสอบแบบเดียวกันติดกัน %d ใบแล้วไม่เจอ Rare ขึ้นไปเลย ใบที่ %d การันตี Rare ขึ้นไปอย่างน้อย 1 ตัว"):format(
			GameConfig.Sacks.PityOpens,
			GameConfig.Sacks.PityOpens + 1
		),
	})
	Theme.Text(scroll, {
		LayoutOrder = 0,
		Size = UDim2.new(1, -8, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextWrapped = true,
		TextSize = 16,
		TextColor3 = Theme.Ink(Theme.Colors.Money),
		Text = ("★ ป้ายทอง: เสื้อทุกตัวจากกระสอบทุกแบบมีโอกาส 1 ใน %d (%g%%) ที่จะเป็นป้ายทอง มูลค่า %d เท่าของปกติ"):format(
			ShirtRules.GoldOdds,
			100 / ShirtRules.GoldOdds,
			ShirtRules.GoldValue
		),
	})

	for index, sackType in SackTypes.GetEnabled() do
		local card = Instance.new("Frame")
		card.LayoutOrder = index
		card.Size = UDim2.new(1, -8, 0, 96)
		card.BackgroundColor3 = Theme.Colors.PanelLight
		card.Parent = scroll
		Theme.Corner(card, 12)
		Theme.Stroke(card, sackType.Color, 2, 0.4)

		Theme.Text(card, {
			Position = UDim2.fromOffset(16, 10),
			Size = UDim2.new(0.6, 0, 0, 26),
			Font = Theme.Fonts.Title,
			TextSize = 20,
			TextColor3 = Theme.Ink(sackType.Color),
			Text = sackType.DisplayName,
		})
		Theme.Text(card, {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -16, 0, 10),
			Size = UDim2.new(0.4, 0, 0, 26),
			TextXAlignment = Enum.TextXAlignment.Right,
			TextColor3 = Theme.Colors.Money,
			TextSize = 18,
			Text = Theme.FormatMoney(sackType.Price) .. "  ·  " .. sackType.ShirtCount .. " ตัว",
		})

		-- แถบสัดส่วน rarity
		local bar = Instance.new("Frame")
		bar.Position = UDim2.fromOffset(16, 44)
		bar.Size = UDim2.new(1, -32, 0, 12)
		bar.BackgroundColor3 = Theme.Colors.PanelLighter
		bar.ClipsDescendants = true
		bar.Parent = card
		Theme.Corner(bar, 6)
		local barRow = Instance.new("UIListLayout")
		barRow.FillDirection = Enum.FillDirection.Horizontal
		barRow.SortOrder = Enum.SortOrder.LayoutOrder
		barRow.Parent = bar

		local legend = Instance.new("Frame")
		legend.Position = UDim2.fromOffset(16, 64)
		legend.Size = UDim2.new(1, -32, 0, 22)
		legend.BackgroundTransparency = 1
		legend.Parent = card
		local legendRow = Instance.new("UIListLayout")
		legendRow.FillDirection = Enum.FillDirection.Horizontal
		legendRow.Padding = UDim.new(0, 14)
		legendRow.SortOrder = Enum.SortOrder.LayoutOrder
		legendRow.Parent = legend

		for order, rarity in Rarities.List do
			local weight = sackType.RarityWeights[rarity.Name] or 0
			if weight > 0 then
				local segment = Instance.new("Frame")
				segment.LayoutOrder = order
				segment.BorderSizePixel = 0
				segment.Size = UDim2.fromScale(weight / 100, 1)
				segment.BackgroundColor3 = rarity.Color
				segment.Parent = bar
				Theme.Text(legend, {
					LayoutOrder = order,
					AutomaticSize = Enum.AutomaticSize.X,
					Size = UDim2.fromOffset(0, 22),
					TextSize = 14,
					TextColor3 = Theme.Ink(rarity.Color),
					Text = rarity.Name .. " " .. ("%g"):format(weight) .. "%",
				})
			end
		end
	end
end

---------------------------------------------------------------------
-- Start
---------------------------------------------------------------------

-- กด E ที่ชั้นเก็บเสื้อในร้านตัวเอง = เปิดคลัง (StockService ติด tag ไว้ · สร้างปุ่มฝั่ง client คนอื่นไม่เห็น)
local function watchShelves()
	local function added(hitbox: Instance)
		if hitbox:GetAttribute("OwnerUserId") ~= Players.LocalPlayer.UserId or hitbox:FindFirstChild("StockPrompt") then
			return
		end
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "StockPrompt"
		prompt.ActionText = "ดูคลังเสื้อ"
		prompt.ObjectText = "ชั้นเก็บเสื้อ"
		prompt.MaxActivationDistance = 7
		prompt.RequiresLineOfSight = false
		prompt.Parent = hitbox
		prompt.Triggered:Connect(function()
			if not inventoryWindow:IsOpen() then
				inventoryWindow:Toggle()
			end
		end)
	end
	CollectionService:GetInstanceAddedSignal("StockShelf"):Connect(added)
	for _, hitbox in CollectionService:GetTagged("StockShelf") do
		added(hitbox)
	end
end

function InventoryController:Start()
	gui = Instance.new("ScreenGui")
	gui.Name = "InventoryGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 10
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	buildInventoryWindow()
	buildDropRateWindow()
	watchShelves()

	local _, setInventoryActive = HudController:AddButton(1, "Inventory", "คลังเสื้อ", Enum.KeyCode.G, Color3.fromRGB(226, 132, 58), function()
		inventoryWindow:Toggle()
	end)
	inventoryWindow.Opened:Connect(function()
		setInventoryActive(true)
	end)
	inventoryWindow.Closed:Connect(function()
		setInventoryActive(false)
	end)

	-- เปิดกระสอบได้เสื้อใหม่ ถ้าคลังเปิดอยู่ให้รีเฟรช
	local sackOpened = Remotes:WaitForChild("SackOpened") :: RemoteEvent
	sackOpened.OnClientEvent:Connect(function()
		if inventoryWindow:IsOpen() then
			task.delay(0.5, refreshInventory)
		end
	end)
end

return InventoryController
