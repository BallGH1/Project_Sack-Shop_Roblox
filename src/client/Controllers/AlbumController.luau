-- AlbumController: อัลบั้มสะสมเสื้อ (ปุ่ม "อัลบั้ม" แถบซ้าย หรือกด H)
-- โชว์เสื้อทุกแบบในเกม แยกตาม rarity
--   เคยได้แล้ว → รูปเสื้อเต็ม + ชื่อ (ขายไปแล้วก็ยังนับ)
--   ยังไม่เคยได้ → เงาดำ + "???"

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")
local Rarities = require(Config:WaitForChild("Rarities"))
local ShirtTemplates = require(Config:WaitForChild("ShirtTemplates"))
local Theme = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Theme"))
local ShirtCard = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("ShirtCard"))
local HudController = require(script.Parent:WaitForChild("HudController"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local AlbumController = {}

local gui: ScreenGui
local window
local scroll: ScrollingFrame
local totalFill: Frame
local loading = false

local function clearScroll()
	for _, child in scroll:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

local function makeCard(template, owned: boolean, rarityColor: Color3, parent: Instance)
	local card = Instance.new("Frame")
	card.BackgroundColor3 = if owned then Theme.Colors.PanelLight else Theme.Colors.Backdrop
	card.Parent = parent
	Theme.Corner(card, 12)
	Theme.Stroke(card, rarityColor, 2, if owned then 0 else 0.6)

	local imageId, cropHalf = ShirtCard.GetImage(template)
	if imageId > 0 then
		local image = Instance.new("ImageLabel")
		image.Size = UDim2.new(1, -16, 0, 98)
		image.Position = UDim2.fromOffset(8, 8)
		image.BackgroundTransparency = 1
		image.ScaleType = Enum.ScaleType.Fit
		image.Image = "rbxassetid://" .. imageId
		if cropHalf then
			ShirtCard.CropFront(image)
		end
		if not owned then
			-- เงาดำ: ยังไม่เคยได้
			image.ImageColor3 = Color3.new(0, 0, 0)
			image.ImageTransparency = 0.25
		end
		image.Parent = card
	else
		Theme.Text(card, {
			Size = UDim2.new(1, 0, 0, 98),
			Position = UDim2.fromOffset(0, 8),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextSize = 48,
			TextTransparency = if owned then 0 else 0.7,
			Text = if owned then "👕" else "❔",
		})
	end
	Theme.Text(card, {
		Position = UDim2.fromOffset(6, 110),
		Size = UDim2.new(1, -12, 0, 34),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		TextSize = 13,
		TextColor3 = if owned then Theme.Colors.Text else Theme.Colors.Muted,
		Text = if owned then template.DisplayName else "???",
	})
end

local function render(collected: { [string]: boolean })
	clearScroll()
	local total, owned = 0, 0

	-- เรียงจาก Mythic ลงมา (ของแรร์อยู่บนสุด ให้อยากสะสม)
	for i = #Rarities.List, 1, -1 do
		local rarity = Rarities.List[i]
		local templates = ShirtTemplates.ByRarity[rarity.Name] or {}
		local have = 0
		for _, template in templates do
			if collected[template.Id] then
				have += 1
			end
		end
		total += #templates
		owned += have

		local order = (#Rarities.List - i) * 2
		local header = Instance.new("Frame")
		header.LayoutOrder = order
		header.Size = UDim2.new(1, -8, 0, 44)
		header.BackgroundColor3 = Theme.Colors.PanelLighter
		header.Parent = scroll
		Theme.Corner(header, 10)
		Theme.Text(header, {
			Position = UDim2.fromOffset(14, 0),
			Size = UDim2.new(0.5, 0, 1, 0),
			Font = Theme.Fonts.Title,
			TextSize = 20,
			TextColor3 = rarity.Color,
			Text = rarity.Name,
		})
		local bar = Instance.new("Frame")
		bar.AnchorPoint = Vector2.new(1, 0.5)
		bar.Position = UDim2.new(1, -80, 0.5, 0)
		bar.Size = UDim2.fromOffset(160, 10)
		bar.BackgroundColor3 = Theme.Colors.Backdrop
		bar.Parent = header
		Theme.Corner(bar, 5)
		local fill = Instance.new("Frame")
		fill.Size = UDim2.fromScale(if #templates > 0 then have / #templates else 0, 1)
		fill.BackgroundColor3 = rarity.Color
		fill.Parent = bar
		Theme.Corner(fill, 5)
		Theme.Text(header, {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -12, 0.5, 0),
			Size = UDim2.fromOffset(60, 24),
			TextXAlignment = Enum.TextXAlignment.Right,
			Font = Theme.Fonts.Title,
			TextSize = 16,
			TextColor3 = if have == #templates and have > 0 then Theme.Colors.Success else Theme.Colors.Text,
			Text = ("%d/%d"):format(have, #templates),
		})

		local body = Instance.new("Frame")
		body.LayoutOrder = order + 1
		body.Size = UDim2.new(1, -8, 0, 0)
		body.AutomaticSize = Enum.AutomaticSize.Y
		body.BackgroundTransparency = 1
		body.Parent = scroll
		local grid = Instance.new("UIGridLayout")
		grid.CellSize = UDim2.fromOffset(124, 150)
		grid.CellPadding = UDim2.fromOffset(10, 10)
		grid.SortOrder = Enum.SortOrder.LayoutOrder
		grid.Parent = body
		for _, template in templates do
			makeCard(template, collected[template.Id] == true, rarity.Color, body)
		end
	end

	window.SubtitleLabel.Text = ("สะสมแล้ว %d / %d แบบ"):format(owned, total)
	totalFill.Size = UDim2.fromScale(if total > 0 then owned / total else 0, 1)
end

local function refresh()
	if loading then
		return
	end
	loading = true
	window.SubtitleLabel.Text = "กำลังโหลด..."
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
		window.SubtitleLabel.Text = "โหลดไม่สำเร็จ ลองเปิดใหม่อีกครั้ง"
		return
	end
	local collected = {}
	for _, templateId in result.Collection or {} do
		collected[templateId] = true
	end
	render(collected)
end

function AlbumController:Start()
	gui = Instance.new("ScreenGui")
	gui.Name = "AlbumGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 10
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	window = Theme.Window(gui, {
		Name = "AlbumWindow",
		Title = "อัลบั้มสะสมเสื้อ",
		Icon = "📖",
		Subtitle = "",
	})
	local bar = Instance.new("Frame")
	bar.Size = UDim2.new(1, 0, 0, 10)
	bar.BackgroundColor3 = Theme.Colors.PanelLighter
	bar.Parent = window.Body
	Theme.Corner(bar, 5)
	totalFill = Instance.new("Frame")
	totalFill.Size = UDim2.fromScale(0, 1)
	totalFill.BackgroundColor3 = Theme.Colors.Accent
	totalFill.Parent = bar
	Theme.Corner(totalFill, 5)

	local holder = Instance.new("Frame")
	holder.Position = UDim2.fromOffset(0, 20)
	holder.Size = UDim2.new(1, 0, 1, -20)
	holder.BackgroundTransparency = 1
	holder.Parent = window.Body
	scroll = Theme.Scroll(holder)
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 8)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = scroll
	Theme.Padding(scroll, 2, 4)

	local _, setActive = HudController:AddButton(3, "Album", "อัลบั้ม", Enum.KeyCode.H, Color3.fromRGB(47, 111, 224), function()
		window:Toggle()
	end)
	window.Opened:Connect(function()
		setActive(true)
		refresh()
	end)
	window.Closed:Connect(function()
		setActive(false)
	end)
end

return AlbumController
